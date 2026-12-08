import AirTouchCore
import CMultitouchBridge
import CoreGraphics
import Foundation
import os

public struct TriggerEventSummary: Sendable, Equatable {
    public let ruleName: String
    public let trigger: GestureTrigger
    public let action: Action
    public let latencyMilliseconds: Double
    public let timestamp: Date

    public init(
        ruleName: String,
        trigger: GestureTrigger,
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

public struct VisualizerSnapshot: Sendable {
    public let frame: TouchFrame
    public let filtered: FilteredTouchFrame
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
/// DeviceMonitor, and ActionExecutor with strict QoS separation and zero idle polling.
public final class MultitouchSession: @unchecked Sendable {
    public typealias VisualizerCallback = @MainActor @Sendable (VisualizerSnapshot) -> Void
    public typealias TriggerCallback = @MainActor @Sendable (TriggerEventSummary) -> Void
    public typealias StateChangeCallback = @MainActor @Sendable () -> Void

    // Dedicated high-priority serial queue for zero-allocation gesture recognition
    private let engineQueue = DispatchQueue(label: "com.local.airtouch.engine", qos: .userInteractive)
    private let configQueue = DispatchQueue(label: "com.local.airtouch.config", qos: .utility)

    private let frontmostMonitor = FrontmostAppMonitor()
    private let lifecycleLock = NSLock()
    private var deviceMonitor: DeviceMonitor?
    private var clickTap: ClickTapManager?
    private let actionExecutorBox: OSAllocatedUnfairLock<ActionExecutor?> = OSAllocatedUnfairLock(initialState: nil)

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

    // Thread-safe observable snapshot for UI (pure Sendable)
    private struct SharedState: Sendable {
        var config: AirTouchConfig = .defaultConfig()
        var bridgeStatus: ATBridgeStatus = ATBridgeStatusIdle
        var clickTapStatus: ClickTapStatus = .stopped
        var devices: [AttachedDevice] = []
        var systemPrefs: SystemTrackpadPreferences = .readCurrent()
        var pauseMode: PauseMode = .active
        var visualizerCallback: VisualizerCallback?
        var triggerCallback: TriggerCallback?
        var stateChangeCallback: StateChangeCallback?
        var lastTrigger: TriggerEventSummary?
        var lastConfigSaveError: String?
        var secureInputActive: Bool = false
    }

    private let shared = OSAllocatedUnfairLock(initialState: SharedState())
    private let pauseWorkLock = NSLock()
    private var pauseWorkItem: DispatchWorkItem?

    public init() {
        let loaded = (try? ConfigStore.load()) ?? .defaultConfig()
        self.currentConfig = loaded
        self.palmFilter = PalmFilter(config: loaded.palmRejection)
        self.gestureEngine = GestureEngine(sensitivity: loaded.sensitivity)
        self.ruleMatcher = RuleMatcher(
            rules: loaded.rules,
            excludedAppBundleIDs: Set(loaded.excludedAppBundleIDs),
            pauseInFullScreen: loaded.pauseInFullScreen
        )
        self.shared.withLock { st in
            st.config = loaded
            st.systemPrefs = self.systemPreferences
            st.secureInputActive = SecurityContextGuard.isSecureInputActive()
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
        shared.withLock { st in
            st.visualizerCallback = callback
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

        let tap = ClickTapManager(
            onPhysicalClick: { [weak self] deviceKind, deviceID in
                guard let self else { return }
                self.engineQueue.async {
                    self.gestureEngine.notifyPhysicalClick(deviceKind: deviceKind, deviceID: deviceID)
                }
            },
            onTriggerClick: { [weak self] trigger in
                guard let self else { return false }
                return self.handlePhysicalClickTriggerSync(trigger)
            },
            onStatusChange: { [weak self] tapStatus in
                self?.shared.withLock { $0.clickTapStatus = tapStatus }
                self?.notifyStateChange()
            }
        )

        let monitor = DeviceMonitor(
            onWillSleep: { [weak self] in
                guard let self else { return }
                // Suspend (not full stop) so C bridge preserves registered frame/status callbacks for wake reload!
                at_bridge_suspend()
                self.engineQueue.async { [weak self] in
                    self?.gestureEngine.reset()
                }
                self.lifecycleLock.lock()
                let currentTap = self.clickTap
                self.lifecycleLock.unlock()
                currentTap?.stop()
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

        shared.withLock { st in
            st.bridgeStatus = ATBridgeStatusIdle
            st.clickTapStatus = .stopped
            st.devices = []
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

    public func updateConfig(_ newConfig: AirTouchConfig, persist: Bool = true) {
        do {
            try newConfig.validate()
        } catch {
            return
        }

        shared.withLock { $0.config = newConfig }
        Self.syncBridgePalmFilter(newConfig.palmRejection)
        engineQueue.async { [weak self] in
            guard let self else { return }
            self.currentConfig = newConfig
            self.palmFilter = PalmFilter(config: newConfig.palmRejection)
            self.gestureEngine.sensitivity = newConfig.sensitivity
            self.ruleMatcher = RuleMatcher(
                rules: newConfig.rules,
                excludedAppBundleIDs: Set(newConfig.excludedAppBundleIDs),
                pauseInFullScreen: newConfig.pauseInFullScreen
            )
        }
        if persist {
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

    public func consumeConfigSaveError() -> String? {
        shared.withLock { st in
            let err = st.lastConfigSaveError
            st.lastConfigSaveError = nil
            return err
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

    // MARK: - Hot Path Processing

    private func enqueueRawFrame(_ raw: ATRawFrame) {
        engineQueue.async { [weak self] in
            self?.processOnEngineQueue(raw)
        }
    }

    private func processOnEngineQueue(_ raw: ATRawFrame) {
        let frame = TouchFrame(rawFrame: raw)

        // Synchronous lock-free check against ClickTap timestamp so rapid click+lift never races across queues
        if at_bridge_seconds_since_last_click() < 0.16 {
            let snap = at_bridge_get_atomic_snapshot()
            if snap.lastDeviceID == 0 || snap.lastDeviceID == frame.deviceID {
                gestureEngine.notifyPhysicalClick(deviceKind: frame.deviceKind, deviceID: frame.deviceID)
            }
        }

        // Read seconds since last keyboard press WITHOUT tapping keyboard or requesting Input Monitoring
        let secondsSinceKeyDown = CGEventSource.secondsSinceLastEventType(.combinedSessionState, eventType: .keyDown)
        let filtered = palmFilter.filter(frame: frame, secondsSinceLastKeyDown: secondsSinceKeyDown)

        // Update live visualizer ONLY when Settings Visualizer window is open (zero cost when closed)
        let visCallback = shared.withLock { $0.visualizerCallback }
        if let visCallback {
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
                let snapshot = VisualizerSnapshot(
                    frame: frame,
                    filtered: filtered,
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
        // Never fire gestures while Secure Event Input is active or a macOS security/auth UI is frontmost
        let secActive = SecurityContextGuard.isSecureInputActive()
        updateSecureInputIndicator(secActive)
        guard !secActive && !SecurityContextGuard.isProtectedSecurityApp(appSnap.bundleID) else {
            return
        }

        let isFS: Bool
        if ruleMatcher.pauseInFullScreen {
            let detectedFS = FrontmostAppMonitor.isFrontmostAppFullScreen(pid: appSnap.processID)
            frontmostMonitor.updateCachedFullScreen(detectedFS)
            isFS = detectedFS
        } else {
            isFS = false
        }

        let currentPaused = shared.withLock { $0.pauseMode.isPaused }
        guard let matchedRule = ruleMatcher.match(
            recognition: recognition,
            frontmostBundleID: appSnap.bundleID,
            isFullScreen: isFS,
            isPaused: currentPaused,
            systemPreferences: systemPreferences
        ) else {
            return
        }

        dispatchMatchedRule(matchedRule, recognizedAt: recognizeWallClock)
    }

    /// Synchronous decision for ClickTap (runs on ClickTap RunLoop thread) to know whether to suppress mouseDown.
    /// Never performs blocking AX/WindowServer IPC on the event tap thread (uses cached fullscreen state).
    private func handlePhysicalClickTriggerSync(_ trigger: GestureTrigger) -> Bool {
        let (cfg, prefs, pauseMode) = shared.withLock { ($0.config, $0.systemPrefs, $0.pauseMode) }
        guard !pauseMode.isPaused else { return false }

        let appSnap = frontmostMonitor.currentSnapshot()
        let secActive = SecurityContextGuard.isSecureInputActive()
        updateSecureInputIndicator(secActive)
        guard !secActive && !SecurityContextGuard.isProtectedSecurityApp(appSnap.bundleID) else {
            return false
        }

        let isFS = cfg.pauseInFullScreen ? frontmostMonitor.cachedFullScreenState() : false
        if cfg.pauseInFullScreen {
            frontmostMonitor.refreshFullScreenAsync(for: appSnap.processID)
        }

        let matcher = RuleMatcher(
            rules: cfg.rules,
            excludedAppBundleIDs: Set(cfg.excludedAppBundleIDs),
            pauseInFullScreen: cfg.pauseInFullScreen
        )
        guard let rule = matcher.match(
            trigger: trigger,
            frontmostBundleID: appSnap.bundleID,
            isFullScreen: isFS,
            isPaused: false,
            systemPreferences: prefs
        ) else {
            return false
        }

        let recognizedAt = CFAbsoluteTimeGetCurrent()
        dispatchMatchedRule(rule, recognizedAt: recognizedAt)
        return true
    }

    private func dispatchMatchedRule(_ rule: GestureRule, recognizedAt: CFAbsoluteTime) {
        let (cfg, triggerCb) = shared.withLock { ($0.config, $0.triggerCallback) }
        let executor = actionExecutorBox.withLock { $0 }

        Task { @MainActor in
            let executed = executor?.execute(rule.action, windowGap: cfg.sensitivity.windowGap) ?? false
            guard executed else { return }

            let latencyMs = max(0.0, (CFAbsoluteTimeGetCurrent() - recognizedAt) * 1000.0)
            if cfg.hapticFeedbackEnabled {
                HapticFeedback.performTriggerPulse()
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
