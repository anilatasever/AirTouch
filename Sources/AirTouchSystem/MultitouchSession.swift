import AirTouchCore
import CMultitouchBridge
import CoreGraphics
import Foundation
import os

public struct TriggerEventSummary: Sendable, Equatable {
    public let ruleName: String
    public let trigger: GestureTrigger?
    public let action: Action
    public let latencyMilliseconds: Double
    public let timestamp: Date

    public init(
        ruleName: String,
        trigger: GestureTrigger? = nil,
        action: Action,
        latencyMilliseconds: Double,
        timestamp: Date = Date()
    ) {
        self.ruleName = ruleName
        self.trigger = trigger
        self.action = action
        self.latencyMilliseconds = latencyMilliseconds
        self.timestamp = timestamp
    }
}

public enum GestureDiagnosticOutcome: Sendable, Equatable {
    case matched(ruleName: String)
    case noMatchingRule
    case blockedAccessibility
    case blockedFullScreen
    case blockedSecureInput
    case blockedPaused
    case blockedExcludedApp
}

public struct GestureDiagnosticEvent: Sendable, Equatable {
    public let trigger: GestureTrigger
    public let modifiers: KeyModifiers
    public let outcome: GestureDiagnosticOutcome
    public let frontmostBundleID: String?
    public let timestamp: Date

    public init(
        trigger: GestureTrigger,
        modifiers: KeyModifiers,
        outcome: GestureDiagnosticOutcome,
        frontmostBundleID: String?,
        timestamp: Date = Date()
    ) {
        self.trigger = trigger
        self.modifiers = modifiers
        self.outcome = outcome
        self.frontmostBundleID = frontmostBundleID
        self.timestamp = timestamp
    }
}

public struct VisualizerSnapshot: Sendable {
    public let frame: TouchFrame
    public let filtered: FilteredTouchFrame
    public let activeModifiers: KeyModifiers
    public let minSeenX: Float
    public let maxSeenX: Float
    public let minSeenY: Float
    public let maxSeenY: Float
}

public enum PauseMode: Sendable, Equatable {
    case active
    case pausedIndefinitely
    case pausedUntil(Date)

    public var isPaused: Bool {
        switch self {
        case .active:
            return false
        case .pausedIndefinitely:
            return true
        case .pausedUntil(let date):
            return Date() < date
        }
    }
}

/// Coordinates CMultitouchBridge, PalmFilter, GestureEngine, ClickTap, FrontmostApp,
/// DeviceMonitor, Drag-to-Snap, GlobalHotkeyManager, and ActionExecutor with strict QoS separation,
/// O(1) indexed rule resolution, allocation-free gesture recognition, and zero idle polling.
///
/// Concurrency safety (`@unchecked Sendable`):
/// - Engine state (`palmFilter`, `gestureEngine`, `ruleMatcher`, `currentConfig`, …) is only
///   mutated on the serial `engineQueue`.
/// - UI/OS coordinators are `@MainActor`-isolated and checked by the compiler.
/// - Lifecycle references (`deviceMonitor`, `clickTap`) are guarded by `lifecycleLock`;
///   the action executor lives in an `OSAllocatedUnfairLock`.
/// Any new stored property must follow one of these rules (verified under TSan in CI).
public final class MultitouchSession: @unchecked Sendable {
    public typealias VisualizerCallback = @MainActor @Sendable (VisualizerSnapshot) -> Void
    public typealias TriggerCallback = @MainActor @Sendable (TriggerEventSummary) -> Void
    public typealias StateChangeCallback = @MainActor @Sendable () -> Void

    private let engineQueue = DispatchQueue(label: "com.local.airtouch.engine", qos: .userInteractive)
    private let configQueue = DispatchQueue(label: "com.local.airtouch.config", qos: .utility)

    private let frontmostMonitor = FrontmostAppMonitor()
    private let lifecycleLock = NSLock()
    private var deviceMonitor: DeviceMonitor?
    private var clickTap: ClickTapManager?
    private let actionExecutorBox: OSAllocatedUnfairLock<ActionExecutor?> = OSAllocatedUnfairLock(initialState: nil)

    // MainActor-owned UI/OS coordinators (lazily created on MainActor so nonisolated init stays strict-concurrency clean)
    @MainActor private var snapPreview: WindowSnapPreviewController?
    @MainActor private var hotkeyManager: GlobalHotkeyManager?
    @MainActor private var dragStartWindowKey: String?
    @MainActor private var dragStartWindowOrigin: Rect2D?
    @MainActor private var dragConfirmedWindowMove = false
    @MainActor private var activeDragSnapTarget: DragSnapTarget?
    @MainActor private var lastDragCheckTime: CFAbsoluteTime = 0

    @MainActor
    private func ensureSnapPreview() -> WindowSnapPreviewController {
        if let existing = snapPreview { return existing }
        let created = WindowSnapPreviewController()
        snapPreview = created
        return created
    }

    @MainActor
    private func ensureHotkeyManager() -> GlobalHotkeyManager {
        if let existing = hotkeyManager { return existing }
        let created = GlobalHotkeyManager()
        hotkeyManager = created
        return created
    }

    // Engine state mutated exclusively on `engineQueue`
    private var palmFilter = PalmFilter()
    private var gestureEngine = GestureEngine()
    private var ruleMatcher = RuleMatcher(rules: [])
    private var systemPreferences = SystemTrackpadPreferences.readCurrent()
    private var currentConfig = AirTouchConfig.defaultConfig()
    private var lastVisualizerEmitTime: Double = 0
    private var minSeenX: Float = 0.5
    private var maxSeenX: Float = 0.5
    private var minSeenY: Float = 0.5
    private var maxSeenY: Float = 0.5
    private var lastTwoFingerMods: KeyModifiers = []
    private var lastTwoFingerModsAt: Double = 0

    // Fast lock-free check so 120Hz touch loop skips visualizer lock acquisition when settings are closed
    private let visualizerActiveFlag = OSAllocatedUnfairLock(initialState: false)

    // Dedicated micro-lock for 2-finger Trackpad tap/scroll suppression timing (avoids UI lock contention)
    private struct TwoFingerTimingState: Sendable {
        var trackpadPrevActiveCount: Int = 0
        var trackpadSessionPeakFingers: Int = 0
        var trackpadSessionStartAt: CFAbsoluteTime = 0
        var lastShortTwoFingerLiftAt: CFAbsoluteTime = 0
        var lastTwoFingerTapRuleAt: CFAbsoluteTime = 0
        var lastTwoFingerSwipeRuleAt: CFAbsoluteTime = 0
    }
    private let twoFingerTiming = OSAllocatedUnfairLock(initialState: TwoFingerTimingState())

    // Thread-safe observable snapshot for UI & O(1) ClickTap matching (pure Sendable)
    private struct SharedState: Sendable {
        var config: AirTouchConfig = .defaultConfig()
        var cachedRuleMatcher: RuleMatcher = RuleMatcher(rules: [])
        var bridgeStatus: ATBridgeStatus = ATBridgeStatusIdle
        var clickTapStatus: ClickTapStatus = .stopped
        var devices: [AttachedDevice] = []
        var systemPrefs: SystemTrackpadPreferences = .readCurrent()
        var pauseMode: PauseMode = .active
        var visualizerCallback: VisualizerCallback?
        var triggerCallback: TriggerCallback?
        var stateChangeCallback: StateChangeCallback?
        var lastTrigger: TriggerEventSummary?
        var lastDiagnostic: GestureDiagnosticEvent?
        var lastConfigSaveError: String?
        var pendingConfigLoadOutcome: ConfigLoadOutcome?
        /// False when the on-disk config could not be read safely: never overwrite it this session.
        var persistenceEnabled: Bool = true
        var secureInputActive: Bool = false
        var activeHotkeyCount: Int = 0
    }

    private let shared = OSAllocatedUnfairLock(initialState: SharedState())

    /// Bounded auto-recovery after the C bridge trips its ABI sanity guard.
    /// A real ABI mismatch (e.g. a macOS update changed MultitouchSupport) keeps tripping, so recovery
    /// gives up after `bridgeRecoveryDelays.count` attempts instead of looping forever.
    private struct BridgeRecoveryState: Sendable {
        var attempts: Int = 0
        var lastAttemptAt: CFAbsoluteTime = 0
        var scheduled: Bool = false
    }
    private let bridgeRecovery = OSAllocatedUnfairLock(initialState: BridgeRecoveryState())
    private static let bridgeRecoveryDelays: [TimeInterval] = [2, 5, 15]
    private static let bridgeRecoveryResetInterval: CFAbsoluteTime = 300
    private let pauseWorkLock = NSLock()
    private var pauseWorkItem: DispatchWorkItem?

    public init() {
        let (loaded, loadOutcome) = ConfigStore.loadWithRecovery()
        let initialMatcher = RuleMatcher(
            rules: loaded.rules,
            excludedAppBundleIDs: Set(loaded.excludedAppBundleIDs),
            pauseInFullScreen: loaded.pauseInFullScreen
        )
        self.currentConfig = loaded
        self.palmFilter = PalmFilter(config: loaded.palmRejection)
        self.gestureEngine = GestureEngine(
            sensitivity: loaded.sensitivity,
            twoFingerOptions: TwoFingerRecognitionOptions(
                allowTap: initialMatcher.hasEnabledTwoFingerTapRules,
                allowSwipe: initialMatcher.hasEnabledTwoFingerScrollRules,
                allowHold: initialMatcher.hasEnabledTwoFingerHoldRules
            )
        )
        self.ruleMatcher = initialMatcher
        self.shared.withLock { st in
            st.config = loaded
            st.cachedRuleMatcher = initialMatcher
            st.systemPrefs = self.systemPreferences
            st.secureInputActive = SecurityContextGuard.isSecureInputActive()
            if loadOutcome != .loaded {
                st.pendingConfigLoadOutcome = loadOutcome
            }
            if case .unreadable = loadOutcome {
                st.persistenceEnabled = false
            }
        }
        Self.syncBridgePalmFilter(loaded.palmRejection)
    }

    private static func syncBridgePalmFilter(_ cfg: PalmRejectionConfig) {
        at_bridge_set_palm_filter(
            ATPalmFilterParams(
                enabled: cfg.enabled,
                maxMajorAxis: cfg.maxMajorAxis,
                maxMinorAxis: cfg.maxMinorAxis,
                edgeExclusionWidth: cfg.edgeExclusionWidth
            )
        )
    }

    private static func makeClickTapOptions(from config: AirTouchConfig, matcher: RuleMatcher) -> ClickTapOptions {
        ClickTapOptions(
            cornerSize: config.sensitivity.cornerSize,
            dragToSnapEnabled: config.dragToSnapEnabled,
            fnMiddleDragEnabled: config.fnMiddleDragEnabled,
            twoFingerScrollSuppressionEnabled: matcher.hasEnabledTwoFingerScrollRules
        )
    }

    /// Reads current hardware modifier flags via WindowServer shared state (zero keyboard tap, zero Input Monitoring).
    private static func currentActiveModifiers() -> KeyModifiers {
        let flags = CGEventSource.flagsState(.combinedSessionState)
        var mods: KeyModifiers = []
        if flags.contains(.maskCommand) { mods.insert(.command) }
        if flags.contains(.maskAlternate) { mods.insert(.option) }
        if flags.contains(.maskControl) { mods.insert(.control) }
        if flags.contains(.maskShift) { mods.insert(.shift) }
        return mods
    }

    @MainActor
    public func attachActionExecutor(_ executor: ActionExecutor) {
        actionExecutorBox.withLock { $0 = executor }
    }

    public func setCallbacks(
        onTrigger: TriggerCallback?,
        onStateChange: StateChangeCallback?
    ) {
        shared.withLock { st in
            st.triggerCallback = onTrigger
            st.stateChangeCallback = onStateChange
        }
    }

    /// Enables or disables live visualizer stream (only active while Visualizer tab is open).
    public func setVisualizerCallback(_ callback: VisualizerCallback?) {
        let isActive = (callback != nil)
        visualizerActiveFlag.withLock { $0 = isActive }
        at_bridge_set_visualizer_active(isActive)
        shared.withLock { st in
            st.visualizerCallback = callback
        }
    }

    public func resetVisualizerBounds() {
        engineQueue.async { [weak self] in
            guard let self else { return }
            self.minSeenX = 0.5
            self.maxSeenX = 0.5
            self.minSeenY = 0.5
            self.maxSeenY = 0.5
        }
    }

    public func start() {
        frontmostMonitor.start()
        refreshSystemPreferences()

        let refcon = Unmanaged.passUnretained(self).toOpaque()
        let frameHandler: ATFrameHandler = { rawPtr, ctx in
            guard let ctx else { return }
            let session = Unmanaged<MultitouchSession>.fromOpaque(ctx).takeUnretainedValue()
            let frameCopy = rawPtr.pointee
            session.enqueueRawFrame(frameCopy)
        }
        let statusHandler: ATStatusHandler = { status, ctx in
            guard let ctx else { return }
            let session = Unmanaged<MultitouchSession>.fromOpaque(ctx).takeUnretainedValue()
            session.handleBridgeStatus(status)
        }

        let status = at_bridge_start(frameHandler, statusHandler, refcon)
        handleBridgeStatus(status)
        refreshAttachedDevices()

        let (initialConfig, initialMatcher) = shared.withLock { ($0.config, $0.cachedRuleMatcher) }
        let tap = ClickTapManager(
            options: Self.makeClickTapOptions(from: initialConfig, matcher: initialMatcher),
            onPhysicalClick: { [weak self] deviceKind, deviceID in
                guard let self else { return }
                self.engineQueue.async {
                    self.gestureEngine.notifyPhysicalClick(deviceKind: deviceKind, deviceID: deviceID)
                }
            },
            onTriggerClick: { [weak self] trigger, modifiers in
                guard let self else { return false }
                return self.handlePhysicalClickTriggerSync(trigger, modifiers: modifiers)
            },
            onSuppressTwoFingerScroll: { [weak self] dx, dy, modifiers, tpFingers, isMomentum in
                guard let self else { return false }
                return self.shouldSuppressTwoFingerScrollSync(
                    deltaX: dx,
                    deltaY: dy,
                    modifiers: modifiers,
                    trackpadActiveFingers: tpFingers,
                    isMomentum: isMomentum
                )
            },
            onSuppressTwoFingerTapClick: { [weak self] modifiers in
                guard let self else { return false }
                return self.shouldSuppressTwoFingerTapClickSync(modifiers: modifiers)
            },
            onStatusChange: { [weak self] tapStatus in
                self?.shared.withLock { $0.clickTapStatus = tapStatus }
                self?.notifyStateChange()
            },
            onDragStart: { [weak self] point in
                Task { @MainActor [weak self] in
                    self?.handleDragStart(at: point)
                }
            },
            onDragMove: { [weak self] point in
                Task { @MainActor [weak self] in
                    self?.handleDragMove(at: point)
                }
            },
            onDragEnd: { [weak self] point in
                Task { @MainActor [weak self] in
                    self?.handleDragEnd(at: point)
                }
            }
        )

        let monitor = DeviceMonitor(
            onWillSleep: { [weak self] in
                guard let self else { return }
                at_bridge_suspend()
                self.engineQueue.async { [weak self] in
                    self?.gestureEngine.reset()
                }
                self.lifecycleLock.lock()
                let currentTap = self.clickTap
                self.lifecycleLock.unlock()
                currentTap?.stop()
                Task { @MainActor [weak self] in
                    self?.snapPreview?.hide()
                }
            },
            onReloadNeeded: { [weak self] in
                guard let self else { return }
                self.reconcileExpiredPauseIfNeeded()
                let st = at_bridge_reload()
                self.handleBridgeStatus(st)
                self.refreshAttachedDevices()
                self.refreshSystemPreferences()
                self.lifecycleLock.lock()
                let currentTap = self.clickTap
                self.lifecycleLock.unlock()
                currentTap?.start()
            }
        )

        lifecycleLock.lock()
        let oldTap = self.clickTap
        let oldMonitor = self.deviceMonitor
        self.clickTap = tap
        self.deviceMonitor = monitor
        lifecycleLock.unlock()

        oldMonitor?.stop()
        oldTap?.stop()
        tap.start()
        monitor.start()

        Task { @MainActor [weak self] in
            self?.reconfigureHotkeys(using: initialConfig)
        }
    }

    public func stop() {
        lifecycleLock.lock()
        let mon = deviceMonitor
        let tap = clickTap
        deviceMonitor = nil
        clickTap = nil
        lifecycleLock.unlock()

        mon?.stop()
        tap?.stop()
        at_bridge_stop()
        frontmostMonitor.stop()
        pauseWorkLock.lock()
        pauseWorkItem?.cancel()
        pauseWorkItem = nil
        pauseWorkLock.unlock()

        Task { @MainActor [weak self] in
            self?.hotkeyManager?.stop()
            self?.snapPreview?.hide()
        }

        shared.withLock { st in
            st.bridgeStatus = ATBridgeStatusIdle
            st.clickTapStatus = .stopped
            st.devices = []
            st.activeHotkeyCount = 0
        }
    }

    deinit {
        stop()
    }

    public func reloadDevicesAndPermissions() {
        reconcileExpiredPauseIfNeeded()
        refreshSystemPreferences()
        let st = at_bridge_reload()
        handleBridgeStatus(st)
        refreshAttachedDevices()
        lifecycleLock.lock()
        let currentTap = clickTap
        lifecycleLock.unlock()
        currentTap?.start()
        let cfg = shared.withLock { $0.config }
        Task { @MainActor [weak self] in
            self?.reconfigureHotkeys(using: cfg)
        }
        notifyStateChange()
    }

    private func reconcileExpiredPauseIfNeeded() {
        let expired = shared.withLock { st -> Bool in
            if case .pausedUntil(let until) = st.pauseMode, Date() >= until {
                return true
            }
            return false
        }
        if expired {
            setPauseMode(.active)
        }
    }

    public func refreshSystemPreferences() {
        let prefs = SystemTrackpadPreferences.readCurrent()
        let secInput = SecurityContextGuard.isSecureInputActive()
        shared.withLock { st in
            st.systemPrefs = prefs
            st.secureInputActive = secInput
        }
        engineQueue.async { [weak self] in
            self?.systemPreferences = prefs
        }
        notifyStateChange()
    }

    // MARK: - Config & Pause Management

    public func getConfig() -> AirTouchConfig {
        shared.withLock { $0.config }
    }

    public func getLastExternalApp() -> FrontmostAppSnapshot? {
        frontmostMonitor.lastExternalApp()
    }

    /// Applies a new config. Returns false (and records a user-visible error) if it fails validation,
    /// in which case nothing is applied or written.
    @discardableResult
    public func updateConfig(_ newConfig: AirTouchConfig, persist: Bool = true) -> Bool {
        do {
            try newConfig.validate()
        } catch {
            shared.withLock { $0.lastConfigSaveError = "\(error)" }
            notifyStateChange()
            return false
        }

        let newMatcher = RuleMatcher(
            rules: newConfig.rules,
            excludedAppBundleIDs: Set(newConfig.excludedAppBundleIDs),
            pauseInFullScreen: newConfig.pauseInFullScreen
        )

        shared.withLock { st in
            st.config = newConfig
            st.cachedRuleMatcher = newMatcher
        }
        Self.syncBridgePalmFilter(newConfig.palmRejection)

        lifecycleLock.lock()
        let currentTap = clickTap
        lifecycleLock.unlock()
        currentTap?.updateOptions(Self.makeClickTapOptions(from: newConfig, matcher: newMatcher))

        Task { @MainActor [weak self] in
            self?.reconfigureHotkeys(using: newConfig)
        }

        engineQueue.async { [weak self] in
            guard let self else { return }
            self.currentConfig = newConfig
            self.palmFilter = PalmFilter(config: newConfig.palmRejection)
            self.gestureEngine.sensitivity = newConfig.sensitivity
            self.gestureEngine.twoFingerOptions = TwoFingerRecognitionOptions(
                allowTap: newMatcher.hasEnabledTwoFingerTapRules,
                allowSwipe: newMatcher.hasEnabledTwoFingerScrollRules,
                allowHold: newMatcher.hasEnabledTwoFingerHoldRules
            )
            self.ruleMatcher = newMatcher
        }
        let canPersist = shared.withLock { $0.persistenceEnabled }
        if persist && canPersist {
            configQueue.async { [weak self] in
                do {
                    try ConfigStore.save(newConfig)
                    self?.shared.withLock { $0.lastConfigSaveError = nil }
                } catch {
                    self?.shared.withLock { $0.lastConfigSaveError = "\(error)" }
                    self?.notifyStateChange()
                }
            }
        }
        notifyStateChange()
        return true
    }

    public func setPauseMode(_ mode: PauseMode) {
        let delay: TimeInterval?
        let work: DispatchWorkItem?
        if case .pausedUntil(let date) = mode {
            delay = max(1.0, date.timeIntervalSinceNow)
            work = DispatchWorkItem { [weak self] in
                self?.setPauseMode(.active)
            }
        } else {
            delay = nil
            work = nil
        }

        pauseWorkLock.lock()
        pauseWorkItem?.cancel()
        pauseWorkItem = work
        pauseWorkLock.unlock()

        shared.withLock { $0.pauseMode = mode }

        if let delay, let work {
            configQueue.asyncAfter(deadline: .now() + delay, execute: work)
        }

        if mode.isPaused {
            engineQueue.async { [weak self] in
                self?.gestureEngine.reset()
            }
            Task { @MainActor [weak self] in
                self?.snapPreview?.hide()
            }
        }
        notifyStateChange()
    }

    public func getBridgeStatus() -> ATBridgeStatus {
        shared.withLock { $0.bridgeStatus }
    }

    public func getClickTapStatus() -> ClickTapStatus {
        shared.withLock { $0.clickTapStatus }
    }

    public func getAttachedDevices() -> [AttachedDevice] {
        shared.withLock { $0.devices }
    }

    public func getSystemPreferences() -> SystemTrackpadPreferences {
        shared.withLock { $0.systemPrefs }
    }

    public func getPauseMode() -> PauseMode {
        shared.withLock { $0.pauseMode }
    }

    public func getLastTrigger() -> TriggerEventSummary? {
        shared.withLock { $0.lastTrigger }
    }

    public func getLastDiagnostic() -> GestureDiagnosticEvent? {
        shared.withLock { $0.lastDiagnostic }
    }

    public func isFrontmostFullScreen() -> Bool {
        frontmostMonitor.cachedFullScreenState()
    }

    public func getActiveHotkeyCount() -> Int {
        shared.withLock { $0.activeHotkeyCount }
    }

    public func consumeConfigSaveError() -> String? {
        shared.withLock { st in
            let err = st.lastConfigSaveError
            st.lastConfigSaveError = nil
            return err
        }
    }

    /// Returns (once) the outcome of the startup config load if it was not a clean load.
    public func consumeConfigLoadOutcome() -> ConfigLoadOutcome? {
        shared.withLock { st in
            let outcome = st.pendingConfigLoadOutcome
            st.pendingConfigLoadOutcome = nil
            return outcome
        }
    }

    public func getSecureInputActive() -> Bool {
        shared.withLock { $0.secureInputActive }
    }

    private func updateSecureInputIndicator(_ active: Bool) {
        let changed = shared.withLock { st -> Bool in
            if st.secureInputActive != active {
                st.secureInputActive = active
                return true
            }
            return false
        }
        if changed {
            notifyStateChange()
        }
    }

    // MARK: - Carbon Window Hotkeys (Non-Keylogging)

    @MainActor
    private func reconfigureHotkeys(using config: AirTouchConfig) {
        let manager = ensureHotkeyManager()
        manager.configure(
            enabled: config.windowHotkeysEnabled,
            bindings: config.windowHotkeys
        ) { [weak self] action in
            self?.handleWindowHotkeyTriggered(action)
        }
        let count = manager.activeCount
        shared.withLock { $0.activeHotkeyCount = count }
        notifyStateChange()
    }

    @MainActor
    private func handleWindowHotkeyTriggered(_ action: WindowAction) {
        let recognizedAt = CFAbsoluteTimeGetCurrent()
        let (cfg, pauseMode, triggerCb) = shared.withLock { ($0.config, $0.pauseMode, $0.triggerCallback) }
        guard !pauseMode.isPaused else { return }

        let appSnap = frontmostMonitor.currentSnapshot()
        let secActive = SecurityContextGuard.isSecureInputActive()
        updateSecureInputIndicator(secActive)
        guard !secActive && !SecurityContextGuard.isProtectedSecurityApp(appSnap.bundleID) else { return }
        if cfg.pauseInFullScreen && frontmostMonitor.cachedFullScreenState() { return }
        if let bid = appSnap.bundleID, cfg.excludedAppBundleIDs.contains(bid) { return }

        let executor = actionExecutorBox.withLock { $0 }
        let executed = executor?.execute(
            .window(action),
            windowGap: cfg.sensitivity.windowGap,
            repeatedSnapCycling: cfg.repeatedSnapCyclingEnabled
        ) ?? false
        guard executed else { return }

        let latencyMs = max(0.0, (CFAbsoluteTimeGetCurrent() - recognizedAt) * 1000.0)
        if cfg.hapticFeedbackEnabled {
            HapticFeedback.performTriggerPulse(strength: cfg.hapticStrength)
        }
        let summary = TriggerEventSummary(
            ruleName: action.rawValue,
            trigger: nil,
            action: .window(action),
            latencyMilliseconds: latencyMs
        )
        shared.withLock { $0.lastTrigger = summary }
        triggerCb?(summary)
    }

    // MARK: - Drag-to-Snap Coordinator (MainActor, Zero Blocking on ClickTap Thread)

    @MainActor
    private func handleDragStart(at location: CGPoint) {
        dragStartWindowKey = nil
        dragStartWindowOrigin = nil
        dragConfirmedWindowMove = false
        activeDragSnapTarget = nil
        lastDragCheckTime = 0
        snapPreview?.hide()

        let (cfg, pauseMode) = shared.withLock { ($0.config, $0.pauseMode) }
        guard cfg.dragToSnapEnabled, !pauseMode.isPaused else { return }
        guard !SecurityContextGuard.isSecureInputActive() else { return }

        let executor = actionExecutorBox.withLock { $0 }
        if let info = executor?.windowManager.focusedExternalWindowRect() {
            // Only consider window-drag candidates if pointer started inside the window frame
            if info.rect.containsPoint(x: location.x, y: location.y) {
                dragStartWindowKey = info.key
                dragStartWindowOrigin = info.rect
            }
        }
    }

    @MainActor
    private func handleDragMove(at location: CGPoint) {
        guard let startKey = dragStartWindowKey, let startRect = dragStartWindowOrigin else { return }

        let now = CFAbsoluteTimeGetCurrent()
        if (now - lastDragCheckTime) < 0.032 { // ~30Hz throttle for zero CPU spike during dragging
            return
        }
        lastDragCheckTime = now

        let (cfg, pauseMode) = shared.withLock { ($0.config, $0.pauseMode) }
        guard cfg.dragToSnapEnabled, !pauseMode.isPaused,
              !SecurityContextGuard.isSecureInputActive() else {
            snapPreview?.hide()
            activeDragSnapTarget = nil
            return
        }

        let executor = actionExecutorBox.withLock { $0 }
        guard let wm = executor?.windowManager else { return }

        let screens = wm.currentScreenDescriptors()
        guard let target = WindowGeometry.dragSnapTarget(
            cursorAXPointX: location.x,
            y: location.y,
            screens: screens,
            gap: cfg.sensitivity.windowGap
        ) else {
            if activeDragSnapTarget != nil {
                activeDragSnapTarget = nil
                snapPreview?.hide()
            }
            return
        }

        // Verify the focused window actually moved (proves window drag vs text selection / icon drag!)
        if !dragConfirmedWindowMove {
            guard let current = wm.focusedExternalWindowRect(),
                  current.key == startKey else {
                return
            }
            let dx = abs(current.rect.x - startRect.x)
            let dy = abs(current.rect.y - startRect.y)
            let dw = abs(current.rect.width - startRect.width)
            let dh = abs(current.rect.height - startRect.height)
            // Must be moving (not resizing)
            if (dx > 8.0 || dy > 8.0) && dw < 2.0 && dh < 2.0 {
                dragConfirmedWindowMove = true
            } else {
                return
            }
        }

        if activeDragSnapTarget != target {
            activeDragSnapTarget = target
            ensureSnapPreview().show(axRect: target.previewAXRect, screens: screens)
        }
    }

    @MainActor
    private func handleDragEnd(at _: CGPoint) {
        let pending = activeDragSnapTarget
        let confirmed = dragConfirmedWindowMove
        dragStartWindowKey = nil
        dragStartWindowOrigin = nil
        dragConfirmedWindowMove = false
        activeDragSnapTarget = nil
        snapPreview?.hide()

        guard confirmed, let target = pending else { return }
        let (cfg, pauseMode, triggerCb) = shared.withLock { ($0.config, $0.pauseMode, $0.triggerCallback) }
        guard cfg.dragToSnapEnabled, !pauseMode.isPaused else { return }

        let recognizedAt = CFAbsoluteTimeGetCurrent()
        let executor = actionExecutorBox.withLock { $0 }
        // Delay 15ms so macOS WindowServer finishes ending the drag gesture before AX resize lands
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.015) { [weak self] in
            guard let self else { return }
            let executed = executor?.execute(
                .window(target.action),
                windowGap: cfg.sensitivity.windowGap,
                repeatedSnapCycling: false
            ) ?? false
            guard executed else { return }
            let latencyMs = max(0.0, (CFAbsoluteTimeGetCurrent() - recognizedAt) * 1000.0)
            if cfg.hapticFeedbackEnabled {
                HapticFeedback.performTriggerPulse(strength: cfg.hapticStrength)
            }
            let summary = TriggerEventSummary(
                ruleName: target.action.rawValue,
                trigger: nil,
                action: .window(target.action),
                latencyMilliseconds: latencyMs
            )
            self.shared.withLock { $0.lastTrigger = summary }
            triggerCb?(summary)
        }
    }

    // MARK: - Hot Path Processing

    private func enqueueRawFrame(_ raw: ATRawFrame) {
        // Track rapid 2-finger Trackpad lift synchronously on HID thread (including 2 -> 1 -> 0 stagger)
        // so Tap-to-Click rightMouseDown suppression never races with engineQueue scheduling.
        let snap = at_bridge_get_atomic_snapshot()
        let tpActive = Int(snap.trackpadActiveFingers)
        let now = CFAbsoluteTimeGetCurrent()
        twoFingerTiming.withLock { st in
            if tpActive > 0 && st.trackpadPrevActiveCount == 0 {
                st.trackpadSessionStartAt = now
                st.trackpadSessionPeakFingers = tpActive
            } else if tpActive > st.trackpadSessionPeakFingers {
                st.trackpadSessionPeakFingers = tpActive
            }
            if st.trackpadSessionPeakFingers == 2 &&
                tpActive < st.trackpadPrevActiveCount &&
                (now - st.trackpadSessionStartAt) <= 0.35 {
                st.lastShortTwoFingerLiftAt = now
            }
            if tpActive == 0 {
                st.trackpadSessionPeakFingers = 0
            }
            st.trackpadPrevActiveCount = tpActive
        }

        engineQueue.async { [weak self] in
            self?.processOnEngineQueue(raw)
        }
    }

    private func recordDiagnostic(
        trigger: GestureTrigger,
        modifiers: KeyModifiers,
        outcome: GestureDiagnosticOutcome,
        bundleID: String?,
        forceNotify: Bool
    ) {
        let diag = GestureDiagnosticEvent(
            trigger: trigger,
            modifiers: modifiers,
            outcome: outcome,
            frontmostBundleID: bundleID
        )
        shared.withLock { $0.lastDiagnostic = diag }
        if forceNotify || visualizerActiveFlag.withLock({ $0 }) {
            notifyStateChange()
        }
    }

    private func processOnEngineQueue(_ raw: ATRawFrame) {
        let frame = TouchFrame(rawFrame: raw)
        let visActive = visualizerActiveFlag.withLock { $0 }

        // Fast idle short-circuit: zero CGEventSource or lock overhead when idle with 0 touches and Visualizer closed
        if frame.activeCount == 0 && !gestureEngine.hasActiveSession && !visActive {
            return
        }

        // Synchronous lock-free check against ClickTap timestamp so rapid click+lift never races across queues
        // (scoped strictly to the matching device so external mouse clicks never cancel Trackpad taps).
        if at_bridge_seconds_since_last_click() < 0.16 {
            let snap = at_bridge_get_atomic_snapshot()
            let sameDevice = (snap.lastDeviceID != 0 && snap.lastDeviceID == frame.deviceID) ||
                (frame.deviceKind == .trackpad && !snap.lastIsMagicMouse && snap.trackpadLastDeviceID == frame.deviceID && frame.deviceID != 0)
            if sameDevice {
                gestureEngine.notifyPhysicalClick(deviceKind: frame.deviceKind, deviceID: frame.deviceID)
            }
        }

        // Query typing guard ONLY when enabled & active (zero keyboard tap, zero Input Monitoring)
        let secondsSinceKeyDown: Double?
        if palmFilter.config.enabled && palmFilter.config.typingGuardSeconds > 0 {
            secondsSinceKeyDown = CGEventSource.secondsSinceLastEventType(.combinedSessionState, eventType: .keyDown)
        } else {
            secondsSinceKeyDown = nil
        }
        let filtered = palmFilter.filter(frame: frame, secondsSinceLastKeyDown: secondsSinceKeyDown)

        let hasAnyTwoFingerRules = ruleMatcher.hasEnabledTwoFingerScrollRules ||
            ruleMatcher.hasEnabledTwoFingerTapRules ||
            ruleMatcher.hasEnabledTwoFingerHoldRules

        let activeModsForFrame: KeyModifiers?
        var recentTwoFingerMods: KeyModifiers = []
        if frame.deviceKind == .trackpad && (hasAnyTwoFingerRules || visActive) &&
            (filtered.frame.activeCount == 2 || filtered.frame.activeCount == 0) {
            let mods = Self.currentActiveModifiers()
            activeModsForFrame = mods
            if filtered.frame.activeCount == 2 {
                lastTwoFingerMods = mods
                lastTwoFingerModsAt = frame.timestamp
            } else {
                if (frame.timestamp - lastTwoFingerModsAt) <= 0.22 {
                    recentTwoFingerMods = lastTwoFingerMods
                }
                lastTwoFingerMods = []
            }
            let allowTap = ruleMatcher.hasTwoFingerTapRule(forModifiers: mods) ||
                (!recentTwoFingerMods.isEmpty && ruleMatcher.hasTwoFingerTapRule(forModifiers: recentTwoFingerMods))
            gestureEngine.twoFingerOptions = TwoFingerRecognitionOptions(
                allowTap: allowTap || visActive,
                allowSwipe: ruleMatcher.hasTwoFingerSwipeRule(forModifiers: mods),
                allowHold: ruleMatcher.hasTwoFingerHoldRule(forModifiers: mods)
            )
        } else {
            activeModsForFrame = visActive ? Self.currentActiveModifiers() : nil
            if !hasAnyTwoFingerRules && !visActive {
                gestureEngine.twoFingerOptions = TwoFingerRecognitionOptions(
                    allowTap: false,
                    allowSwipe: false,
                    allowHold: false
                )
            }
        }

        // Update live visualizer ONLY when Settings Visualizer window is open (zero cost when closed)
        if visActive, let visCallback = shared.withLock({ $0.visualizerCallback }) {
            for i in 0..<frame.touches.count where frame.touches[i].phase.isActive {
                let pt = frame.touches[i]
                if pt.x < minSeenX { minSeenX = pt.x }
                if pt.x > maxSeenX { maxSeenX = pt.x }
                if pt.y < minSeenY { minSeenY = pt.y }
                if pt.y > maxSeenY { maxSeenY = pt.y }
            }
            let now = CFAbsoluteTimeGetCurrent()
            if (now - lastVisualizerEmitTime) >= 0.016 || frame.activeCount == 0 {
                lastVisualizerEmitTime = now
                let visMods = activeModsForFrame ?? Self.currentActiveModifiers()
                let snapshot = VisualizerSnapshot(
                    frame: frame,
                    filtered: filtered,
                    activeModifiers: visMods,
                    minSeenX: minSeenX,
                    maxSeenX: maxSeenX,
                    minSeenY: minSeenY,
                    maxSeenY: maxSeenY
                )
                Task { @MainActor in
                    visCallback(snapshot)
                }
            }
        }

        guard let recognition = gestureEngine.process(filtered) else {
            return
        }

        let recognizeWallClock = CFAbsoluteTimeGetCurrent()
        let appSnap = frontmostMonitor.currentSnapshot()
        let activeMods = activeModsForFrame ?? Self.currentActiveModifiers()
        let secActive = SecurityContextGuard.isSecureInputActive()
        updateSecureInputIndicator(secActive)
        guard !secActive && !SecurityContextGuard.isProtectedSecurityApp(appSnap.bundleID) else {
            recordDiagnostic(
                trigger: recognition.primary,
                modifiers: activeMods,
                outcome: .blockedSecureInput,
                bundleID: appSnap.bundleID,
                forceNotify: false
            )
            return
        }

        // Use cached fullscreen state for <2ms latency, then refresh asynchronously in background
        let isFS: Bool
        if ruleMatcher.pauseInFullScreen {
            isFS = frontmostMonitor.cachedFullScreenState()
            frontmostMonitor.refreshFullScreenAsync(for: appSnap.processID)
        } else {
            isFS = false
        }

        let currentPaused = shared.withLock { $0.pauseMode.isPaused }
        if currentPaused {
            recordDiagnostic(
                trigger: recognition.primary,
                modifiers: activeMods,
                outcome: .blockedPaused,
                bundleID: appSnap.bundleID,
                forceNotify: false
            )
            return
        }
        if ruleMatcher.pauseInFullScreen && isFS {
            recordDiagnostic(
                trigger: recognition.primary,
                modifiers: activeMods,
                outcome: .blockedFullScreen,
                bundleID: appSnap.bundleID,
                forceNotify: false
            )
            return
        }
        if let bid = appSnap.bundleID, ruleMatcher.excludedAppBundleIDs.contains(bid) {
            recordDiagnostic(
                trigger: recognition.primary,
                modifiers: activeMods,
                outcome: .blockedExcludedApp,
                bundleID: appSnap.bundleID,
                forceNotify: false
            )
            return
        }

        // Match exact active modifiers first; if user released a 2F-tap modifier key a few ms early on lift,
        // fall back cleanly to the modifier held during touchdown.
        var matchedMods = activeMods
        var matchedRule = ruleMatcher.match(
            recognition: recognition,
            frontmostBundleID: appSnap.bundleID,
            isFullScreen: isFS,
            isPaused: false,
            systemPreferences: systemPreferences,
            activeModifiers: activeMods
        )
        if matchedRule == nil && activeMods.isEmpty && !recentTwoFingerMods.isEmpty {
            if let fallbackRule = ruleMatcher.match(
                recognition: recognition,
                frontmostBundleID: appSnap.bundleID,
                isFullScreen: isFS,
                isPaused: false,
                systemPreferences: systemPreferences,
                activeModifiers: recentTwoFingerMods
            ) {
                matchedRule = fallbackRule
                matchedMods = recentTwoFingerMods
            }
        }

        guard let rule = matchedRule else {
            if visActive {
                recordDiagnostic(
                    trigger: recognition.primary,
                    modifiers: activeMods,
                    outcome: .noMatchingRule,
                    bundleID: appSnap.bundleID,
                    forceNotify: false
                )
            }
            return
        }

        if !PermissionManager.isAccessibilityGranted() {
            recordDiagnostic(
                trigger: rule.trigger,
                modifiers: matchedMods,
                outcome: .blockedAccessibility,
                bundleID: appSnap.bundleID,
                forceNotify: true
            )
            return
        }

        switch rule.trigger {
        case .trackpadTap(let f) where f == 2:
            twoFingerTiming.withLock { $0.lastTwoFingerTapRuleAt = recognizeWallClock }
        case .trackpadSwipe(let f, _) where f == 2:
            twoFingerTiming.withLock { $0.lastTwoFingerSwipeRuleAt = recognizeWallClock }
        default:
            break
        }

        recordDiagnostic(
            trigger: rule.trigger,
            modifiers: matchedMods,
            outcome: .matched(ruleName: rule.name),
            bundleID: appSnap.bundleID,
            forceNotify: false
        )
        dispatchMatchedRule(rule, recognizedAt: recognizeWallClock)
    }

    /// Synchronous O(1) zero-allocation decision for ClickTap (runs on ClickTap RunLoop thread).
    /// Never performs blocking AX/WindowServer IPC on the event tap thread.
    private func handlePhysicalClickTriggerSync(_ trigger: GestureTrigger, modifiers: KeyModifiers) -> Bool {
        let (matcher, prefs, pauseMode) = shared.withLock {
            ($0.cachedRuleMatcher, $0.systemPrefs, $0.pauseMode)
        }
        guard !pauseMode.isPaused else { return false }

        let appSnap = frontmostMonitor.currentSnapshot()
        let secActive = SecurityContextGuard.isSecureInputActive()
        updateSecureInputIndicator(secActive)
        guard !secActive && !SecurityContextGuard.isProtectedSecurityApp(appSnap.bundleID) else {
            return false
        }

        let isFS = matcher.pauseInFullScreen ? frontmostMonitor.cachedFullScreenState() : false
        if matcher.pauseInFullScreen {
            frontmostMonitor.refreshFullScreenAsync(for: appSnap.processID)
        }

        guard let rule = matcher.match(
            trigger: trigger,
            frontmostBundleID: appSnap.bundleID,
            isFullScreen: isFS,
            isPaused: false,
            systemPreferences: prefs,
            activeModifiers: modifiers
        ) else {
            return false
        }

        let recognizedAt = CFAbsoluteTimeGetCurrent()
        dispatchMatchedRule(rule, recognizedAt: recognizedAt)
        return true
    }

    /// Synchronous O(1) axis-aware 2-finger scroll suppression check for ClickTap.
    private func shouldSuppressTwoFingerScrollSync(
        deltaX: Double,
        deltaY: Double,
        modifiers: KeyModifiers,
        trackpadActiveFingers: Int,
        isMomentum: Bool
    ) -> Bool {
        let now = CFAbsoluteTimeGetCurrent()
        if isMomentum {
            return twoFingerTiming.withLock { (now - $0.lastTwoFingerSwipeRuleAt) <= 0.35 }
        }
        guard trackpadActiveFingers == 2 else { return false }

        let (matcher, prefs, pauseMode) = shared.withLock {
            ($0.cachedRuleMatcher, $0.systemPrefs, $0.pauseMode)
        }
        guard matcher.hasEnabledTwoFingerScrollRules, !pauseMode.isPaused else { return false }

        let appSnap = frontmostMonitor.currentSnapshot()
        guard !SecurityContextGuard.isSecureInputActive(),
              !SecurityContextGuard.isProtectedSecurityApp(appSnap.bundleID) else {
            return false
        }

        let isFS = matcher.pauseInFullScreen ? frontmostMonitor.cachedFullScreenState() : false
        return matcher.shouldSuppressTwoFingerScroll(
            deltaX: deltaX,
            deltaY: deltaY,
            activeModifiers: modifiers,
            frontmostBundleID: appSnap.bundleID,
            isFullScreen: isFS,
            isPaused: false,
            systemPreferences: prefs
        )
    }

    /// Synchronous O(1) check suppressing macOS Tap-to-Click rightMouseDown right after a 2-finger Trackpad Tap rule.
    private func shouldSuppressTwoFingerTapClickSync(modifiers: KeyModifiers) -> Bool {
        let now = CFAbsoluteTimeGetCurrent()
        let (recentTapRule, recentShortLift) = twoFingerTiming.withLock {
            ((now - $0.lastTwoFingerTapRuleAt) <= 0.25, (now - $0.lastShortTwoFingerLiftAt) <= 0.16)
        }
        if recentTapRule {
            return true
        }
        guard recentShortLift else { return false }

        let (matcher, prefs, pauseMode) = shared.withLock {
            ($0.cachedRuleMatcher, $0.systemPrefs, $0.pauseMode)
        }
        guard matcher.hasEnabledTwoFingerTapRules, !pauseMode.isPaused else { return false }

        let appSnap = frontmostMonitor.currentSnapshot()
        guard !SecurityContextGuard.isSecureInputActive(),
              !SecurityContextGuard.isProtectedSecurityApp(appSnap.bundleID) else {
            return false
        }

        let isFS = matcher.pauseInFullScreen ? frontmostMonitor.cachedFullScreenState() : false
        return matcher.match(
            trigger: .trackpadTap(fingers: 2),
            frontmostBundleID: appSnap.bundleID,
            isFullScreen: isFS,
            isPaused: false,
            systemPreferences: prefs,
            activeModifiers: modifiers
        ) != nil
    }

    private func dispatchMatchedRule(_ rule: GestureRule, recognizedAt: CFAbsoluteTime) {
        let (cfg, triggerCb) = shared.withLock { ($0.config, $0.triggerCallback) }
        let executor = actionExecutorBox.withLock { $0 }

        Task { @MainActor in
            let executed = executor?.execute(
                rule.action,
                windowGap: cfg.sensitivity.windowGap,
                repeatedSnapCycling: cfg.repeatedSnapCyclingEnabled
            ) ?? false
            guard executed else { return }

            let latencyMs = max(0.0, (CFAbsoluteTimeGetCurrent() - recognizedAt) * 1000.0)
            if cfg.hapticFeedbackEnabled {
                HapticFeedback.performTriggerPulse(strength: cfg.hapticStrength)
            }

            let summary = TriggerEventSummary(
                ruleName: rule.name,
                trigger: rule.trigger,
                action: rule.action,
                latencyMilliseconds: latencyMs
            )
            self.shared.withLock { $0.lastTrigger = summary }
            triggerCb?(summary)
        }
    }

    private func handleBridgeStatus(_ status: ATBridgeStatus) {
        shared.withLock { $0.bridgeStatus = status }
        notifyStateChange()
        if status == ATBridgeStatusSanityTripped {
            scheduleBridgeRecovery()
        }
    }

    /// May be called on the MultitouchSupport HID thread from inside the frame callback, so it must
    /// never reload synchronously (reload drains in-flight callbacks, including the caller).
    private func scheduleBridgeRecovery() {
        let now = CFAbsoluteTimeGetCurrent()
        let delay: TimeInterval? = bridgeRecovery.withLock { st in
            guard !st.scheduled else { return nil }
            if st.lastAttemptAt > 0 && (now - st.lastAttemptAt) > Self.bridgeRecoveryResetInterval {
                st.attempts = 0
            }
            guard st.attempts < Self.bridgeRecoveryDelays.count else { return nil }
            let d = Self.bridgeRecoveryDelays[st.attempts]
            st.attempts += 1
            st.scheduled = true
            return d
        }
        guard let delay else { return }

        configQueue.asyncAfter(deadline: .now() + delay) { [weak self] in
            guard let self else { return }
            self.bridgeRecovery.withLock { st in
                st.scheduled = false
                st.lastAttemptAt = CFAbsoluteTimeGetCurrent()
            }
            // Only recover while the session is started (stop() clears clickTap).
            self.lifecycleLock.lock()
            let isStarted = self.clickTap != nil
            self.lifecycleLock.unlock()
            guard isStarted else { return }

            let st = at_bridge_reload()
            self.engineQueue.async { [weak self] in
                self?.gestureEngine.reset()
            }
            self.handleBridgeStatus(st)
            self.refreshAttachedDevices()
        }
    }

    private func refreshAttachedDevices() {
        var rawDevices = [ATDeviceInfo](
            repeating: ATDeviceInfo(deviceID: 0, familyID: 0, surfaceWidth: 0, surfaceHeight: 0, isBuiltIn: false),
            count: Int(AT_MAX_DEVICES)
        )
        let count = rawDevices.withUnsafeMutableBufferPointer { buf in
            at_bridge_copy_devices(buf.baseAddress, Int32(buf.count))
        }
        let attached = (0..<max(0, Int(count))).map { AttachedDevice(info: rawDevices[$0]) }
        shared.withLock { $0.devices = attached }
    }

    private func notifyStateChange() {
        let cb = shared.withLock { $0.stateChangeCallback }
        if let cb {
            Task { @MainActor in
                cb()
            }
        }
    }
}
