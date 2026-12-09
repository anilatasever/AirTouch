import AirTouchCore
import CMultitouchBridge
import CoreGraphics
import Foundation
import os

public enum ClickTapStatus: Sendable, Equatable {
    case stopped
    case running
    case permissionDenied
    case disabledByUserInput
}

public struct ClickTapOptions: Sendable, Equatable {
    public var cornerSize: Float
    public var dragToSnapEnabled: Bool
    public var fnMiddleDragEnabled: Bool
    public var twoFingerScrollSuppressionEnabled: Bool

    public init(
        cornerSize: Float = SensitivitySettings.default.cornerSize,
        dragToSnapEnabled: Bool = false,
        fnMiddleDragEnabled: Bool = false,
        twoFingerScrollSuppressionEnabled: Bool = false
    ) {
        self.cornerSize = cornerSize
        self.dragToSnapEnabled = dragToSnapEnabled
        self.fnMiddleDragEnabled = fnMiddleDragEnabled
        self.twoFingerScrollSuppressionEnabled = twoFingerScrollSuppressionEnabled
    }

    public var needsDragMask: Bool {
        dragToSnapEnabled || fnMiddleDragEnabled
    }

    public var needsScrollMask: Bool {
        twoFingerScrollSuppressionEnabled
    }
}

/// Mouse & scroll-only CGEventTap (ZERO keyboard events) supporting:
/// - Trackpad 2/3/4/5-finger physical clicks & 4-corner physical clicks
/// - Trackpad 2-finger tap right-click suppression & axis-aware 2-finger scroll suppression
/// - Magic Mouse 2/3-finger clicks & middle-strip physical click
/// - Extra Mouse Buttons 3/4/5 remapping
/// - Modifier + Left Click (including `fn` + Left Click / Middle-Click Drag)
/// - Opt-in Drag-to-Snap window edge/corner snapping (drag mask enabled ONLY when opt-in active!)
/// Tracks suppressed down-events so matching `mouseUp` is always suppressed (zero orphan mouseUp).
/// Automatically re-enables ONLY on `.tapDisabledByTimeout` (never overrides `.tapDisabledByUserInput`).
///
/// Concurrency safety (`@unchecked Sendable`): lifecycle state (`state`) is guarded by `lock`;
/// per-event suppression flags are touched exclusively on the dedicated tap RunLoop thread;
/// all callbacks handed in by the owner are `@Sendable`.
public final class ClickTapManager: @unchecked Sendable {
    public typealias PhysicalClickNotifier = @Sendable (DeviceKind, UInt64) -> Void
    public typealias ClickRuleHandler = @Sendable (GestureTrigger, KeyModifiers) -> Bool
    public typealias ScrollSuppressHandler = @Sendable (Double, Double, KeyModifiers, Int, Bool) -> Bool
    public typealias TapClickSuppressHandler = @Sendable (KeyModifiers) -> Bool
    public typealias StatusObserver = @Sendable (ClickTapStatus) -> Void
    public typealias DragEventHandler = @Sendable (CGPoint) -> Void

    /// `@unchecked Sendable`: the only mutable field (`manager`) is guarded by `lock`.
    private final class TapCallbackBox: @unchecked Sendable {
        private let lock = NSLock()
        private weak var manager: ClickTapManager?

        init(manager: ClickTapManager) {
            self.manager = manager
        }

        func invalidate() {
            lock.lock()
            manager = nil
            lock.unlock()
        }

        func currentManager() -> ClickTapManager? {
            lock.lock()
            defer { lock.unlock() }
            return manager
        }
    }

    /// `@unchecked Sendable` because it holds Thread/CFRunLoop/CFMachPort handles;
    /// it is only ever accessed while holding `ClickTapManager.lock`.
    private struct RuntimeState: @unchecked Sendable {
        var thread: Thread?
        var runLoop: CFRunLoop?
        var machPort: CFMachPort?
        var finishedSem: DispatchSemaphore?
        var callbackBox: TapCallbackBox?
        var stopping: Bool = false
        var status: ClickTapStatus = .stopped
        var options: ClickTapOptions = ClickTapOptions()
    }

    private let lock = NSLock()
    private var state = RuntimeState()
    private let onPhysicalClick: PhysicalClickNotifier
    private let onTriggerClick: ClickRuleHandler
    private let onSuppressTwoFingerScroll: ScrollSuppressHandler
    private let onSuppressTwoFingerTapClick: TapClickSuppressHandler
    private let onStatusChange: StatusObserver
    private let onDragStart: DragEventHandler
    private let onDragMove: DragEventHandler
    private let onDragEnd: DragEventHandler

    // Accessed exclusively on the dedicated ClickTap RunLoop thread
    private var suppressedLeftDown = false
    private var suppressedRightDown = false
    private var suppressedOtherButtonsMask: UInt32 = 0
    private var suppressedCurrentScrollStream = false
    private var activeFnMiddleDrag = false
    private var activeDragTracking = false
    private var activeMachPortOnThread: CFMachPort?

    public init(
        options: ClickTapOptions = ClickTapOptions(),
        onPhysicalClick: @escaping PhysicalClickNotifier,
        onTriggerClick: @escaping ClickRuleHandler,
        onSuppressTwoFingerScroll: @escaping ScrollSuppressHandler = { _, _, _, _, _ in false },
        onSuppressTwoFingerTapClick: @escaping TapClickSuppressHandler = { _ in false },
        onStatusChange: @escaping StatusObserver,
        onDragStart: @escaping DragEventHandler = { _ in },
        onDragMove: @escaping DragEventHandler = { _ in },
        onDragEnd: @escaping DragEventHandler = { _ in }
    ) {
        self.state.options = options
        self.onPhysicalClick = onPhysicalClick
        self.onTriggerClick = onTriggerClick
        self.onSuppressTwoFingerScroll = onSuppressTwoFingerScroll
        self.onSuppressTwoFingerTapClick = onSuppressTwoFingerTapClick
        self.onStatusChange = onStatusChange
        self.onDragStart = onDragStart
        self.onDragMove = onDragMove
        self.onDragEnd = onDragEnd
    }

    public func currentStatus() -> ClickTapStatus {
        lock.lock()
        defer { lock.unlock() }
        return state.status
    }

    public func updateOptions(_ newOptions: ClickTapOptions) {
        lock.lock()
        let oldNeedsDrag = state.options.needsDragMask
        let oldNeedsScroll = state.options.needsScrollMask
        let wasRunning = state.status == .running
        state.options = newOptions
        lock.unlock()

        // Restart tap ONLY if event mask membership actually changed
        if wasRunning && (oldNeedsDrag != newOptions.needsDragMask || oldNeedsScroll != newOptions.needsScrollMask) {
            start()
        }
    }

    public func start() {
        stop()

        guard PermissionManager.isAccessibilityGranted() else {
            updateStatus(.permissionDenied)
            return
        }

        let readySem = DispatchSemaphore(value: 0)
        let finishedSem = DispatchSemaphore(value: 0)
        let box = TapCallbackBox(manager: self)
        let thread = Thread { [weak self] in
            defer { finishedSem.signal() }
            guard let self else {
                readySem.signal()
                return
            }
            self.runEventTapLoop(readySemaphore: readySem, callbackBox: box)
        }
        thread.name = "com.local.airtouch.clicktap"
        thread.qualityOfService = .userInteractive

        lock.lock()
        state.stopping = false
        state.thread = thread
        state.finishedSem = finishedSem
        state.callbackBox = box
        lock.unlock()
        thread.start()
        _ = readySem.wait(timeout: .now() + .seconds(2))
    }

    public func stop() {
        lock.lock()
        state.stopping = true
        let rl = state.runLoop
        let port = state.machPort
        let thread = state.thread
        let finishedSem = state.finishedSem
        let box = state.callbackBox
        state.runLoop = nil
        state.machPort = nil
        state.thread = nil
        state.finishedSem = nil
        state.callbackBox = nil
        state.status = .stopped
        lock.unlock()

        box?.invalidate()
        if let port {
            CGEvent.tapEnable(tap: port, enable: false)
            CFMachPortInvalidate(port)
        }
        if let rl {
            CFRunLoopStop(rl)
        }
        if let finishedSem, let thread, thread != Thread.current {
            _ = finishedSem.wait(timeout: .now() + .seconds(2))
        }
    }

    deinit {
        stop()
    }

    private func currentOptions() -> ClickTapOptions {
        lock.lock()
        defer { lock.unlock() }
        return state.options
    }

    private func updateStatus(_ status: ClickTapStatus) {
        lock.lock()
        state.status = status
        lock.unlock()
        onStatusChange(status)
    }

    private func runEventTapLoop(readySemaphore: DispatchSemaphore, callbackBox: TapCallbackBox) {
        let opts = currentOptions()
        // Strictly mouse button/drag events ONLY — ZERO keyboard events!
        var mask: CGEventMask =
            (1 << CGEventType.leftMouseDown.rawValue) |
            (1 << CGEventType.leftMouseUp.rawValue) |
            (1 << CGEventType.rightMouseDown.rawValue) |
            (1 << CGEventType.rightMouseUp.rawValue) |
            (1 << CGEventType.otherMouseDown.rawValue) |
            (1 << CGEventType.otherMouseUp.rawValue)

        if opts.needsDragMask {
            mask |= (1 << CGEventType.leftMouseDragged.rawValue)
        }
        if opts.needsScrollMask {
            mask |= (1 << CGEventType.scrollWheel.rawValue)
        }

        let refcon = Unmanaged.passUnretained(callbackBox).toOpaque()
        let callback: CGEventTapCallBack = { _, type, event, userInfo in
            guard let userInfo else { return Unmanaged.passUnretained(event) }
            let box = Unmanaged<TapCallbackBox>.fromOpaque(userInfo).takeUnretainedValue()
            guard let manager = box.currentManager() else {
                return Unmanaged.passUnretained(event)
            }
            return manager.handleEvent(type: type, event: event)
        }

        guard let tap = CGEvent.tapCreate(
            tap: .cgSessionEventTap,
            place: .headInsertEventTap,
            options: .defaultTap,
            eventsOfInterest: mask,
            callback: callback,
            userInfo: refcon
        ) else {
            updateStatus(.permissionDenied)
            readySemaphore.signal()
            return
        }

        let source = CFMachPortCreateRunLoopSource(kCFAllocatorDefault, tap, 0)
        let currentRL = CFRunLoopGetCurrent()
        CFRunLoopAddSource(currentRL, source, .commonModes)
        CGEvent.tapEnable(tap: tap, enable: true)

        activeMachPortOnThread = tap
        suppressedLeftDown = false
        suppressedRightDown = false
        suppressedOtherButtonsMask = 0
        suppressedCurrentScrollStream = false
        activeFnMiddleDrag = false
        activeDragTracking = false

        lock.lock()
        let alreadyStopping = state.stopping
        if !alreadyStopping {
            state.runLoop = currentRL
            state.machPort = tap
            state.status = .running
        }
        lock.unlock()

        if alreadyStopping {
            CGEvent.tapEnable(tap: tap, enable: false)
            CFMachPortInvalidate(tap)
            activeMachPortOnThread = nil
            readySemaphore.signal()
            return
        }

        onStatusChange(.running)
        readySemaphore.signal()

        CFRunLoopRun()

        CGEvent.tapEnable(tap: tap, enable: false)
        CFMachPortInvalidate(tap)
        callbackBox.invalidate()
        activeMachPortOnThread = nil
        suppressedLeftDown = false
        suppressedRightDown = false
        suppressedOtherButtonsMask = 0
        suppressedCurrentScrollStream = false
        activeFnMiddleDrag = false
        activeDragTracking = false
        withExtendedLifetime(callbackBox) {}
    }

    private func handleEvent(type: CGEventType, event: CGEvent) -> Unmanaged<CGEvent>? {
        if type == .tapDisabledByTimeout {
            if let tap = activeMachPortOnThread {
                CGEvent.tapEnable(tap: tap, enable: true)
            }
            return Unmanaged.passUnretained(event)
        }

        if type == .tapDisabledByUserInput {
            updateStatus(.disabledByUserInput)
            return Unmanaged.passUnretained(event)
        }

        // Ignore AirTouch's own synthesized clicks
        if event.getIntegerValueField(.eventSourceUserData) == EventPoster.syntheticEventTag {
            return Unmanaged.passUnretained(event)
        }

        let opts = currentOptions()

        switch type {
        case .leftMouseDown:
            at_bridge_record_physical_click()
            let snap = at_bridge_get_atomic_snapshot()
            let deviceKind: DeviceKind = snap.lastIsMagicMouse ? .magicMouse : .trackpad
            onPhysicalClick(deviceKind, snap.lastDeviceID)
            let mods = Self.extractModifiers(from: event.flags)
            let tpFingers = Int(snap.trackpadActiveFingers)
            let mmFingers = Int(snap.magicMouseActiveFingers)

            // 1. fn + Left Click/Drag -> True Middle-Click Drag (if enabled and not in Secure Input)
            if opts.fnMiddleDragEnabled &&
                tpFingers <= 1 &&
                event.flags.contains(.maskSecondaryFn) &&
                !SecurityContextGuard.isSecureInputActive() {
                if EventPoster.postMiddleMousePhase(.otherMouseDown, at: event.location) {
                    activeFnMiddleDrag = true
                    suppressedLeftDown = true
                    return nil
                }
            }

            // 2. Trackpad 2, 3, 4, or 5 palm-filtered finger physical click (checked before generic Modifier+Click so e.g. Opt+2F Click wins)
            if tpFingers >= 2 && tpFingers <= 5 {
                if onTriggerClick(.trackpadClick(fingers: tpFingers), mods) {
                    suppressedLeftDown = true
                    return nil
                }
            }

            // 3. Trackpad 1-finger corner physical click (cleanly suppresses normal click!)
            if tpFingers == 1 {
                if let corner = CornerRegion.detect(
                    x: snap.trackpadCentroidX,
                    y: snap.trackpadCentroidY,
                    cornerSize: opts.cornerSize
                ), onTriggerClick(.trackpadCornerClick(corner: corner), mods) {
                    suppressedLeftDown = true
                    return nil
                }
            }

            // 4. Magic Mouse 2 or 3 finger physical click, or 1-finger middle strip physical click
            if mmFingers == 2 || mmFingers == 3 {
                if onTriggerClick(.magicMouseClick(fingers: mmFingers), mods) {
                    suppressedLeftDown = true
                    return nil
                }
            } else if mmFingers == 1 {
                let inMiddleStrip = snap.magicMouseCentroidX >= 0.30 && snap.magicMouseCentroidX <= 0.70 &&
                                    snap.magicMouseCentroidY >= 0.25 && snap.magicMouseCentroidY <= 0.78
                if inMiddleStrip && onTriggerClick(.magicMouseMiddleClick, mods) {
                    suppressedLeftDown = true
                    return nil
                }
            }

            // 5. Modifier + Left Click custom rules (fn / ctrl / opt / cmd)
            if let modTrigger = matchingModifierTrigger(from: event.flags),
               onTriggerClick(modTrigger, mods) {
                suppressedLeftDown = true
                return nil
            }

            // 6. Opt-in Drag-to-Snap tracking
            if opts.dragToSnapEnabled {
                activeDragTracking = true
                onDragStart(event.location)
            }
            return Unmanaged.passUnretained(event)

        case .leftMouseDragged:
            if activeFnMiddleDrag {
                _ = EventPoster.postMiddleMousePhase(.otherMouseDragged, at: event.location)
                return nil
            }
            if activeDragTracking && opts.dragToSnapEnabled {
                onDragMove(event.location)
            }
            return Unmanaged.passUnretained(event)

        case .leftMouseUp:
            if activeFnMiddleDrag {
                activeFnMiddleDrag = false
                suppressedLeftDown = false
                _ = EventPoster.postMiddleMousePhase(.otherMouseUp, at: event.location)
                return nil
            }
            if suppressedLeftDown {
                suppressedLeftDown = false
                return nil
            }
            if activeDragTracking {
                activeDragTracking = false
                onDragEnd(event.location)
            }
            return Unmanaged.passUnretained(event)

        case .rightMouseDown:
            let snap = at_bridge_get_atomic_snapshot()
            let mods = Self.extractModifiers(from: event.flags)
            let tpFingers = Int(snap.trackpadActiveFingers)

            // If macOS Tap-to-Click synthesized rightMouseDown during or right after a 2-finger Trackpad Tap
            // (including 2 -> 1 -> 0 staggered finger lift), suppress the context menu WITHOUT recording
            // a physical click so the tap completes cleanly.
            if tpFingers <= 1 && onSuppressTwoFingerTapClick(mods) {
                suppressedRightDown = true
                return nil
            }

            at_bridge_record_physical_click()
            let deviceKind: DeviceKind = snap.lastIsMagicMouse ? .magicMouse : .trackpad
            onPhysicalClick(deviceKind, snap.lastDeviceID)

            if tpFingers >= 2 && tpFingers <= 5 {
                if onTriggerClick(.trackpadClick(fingers: tpFingers), mods) {
                    suppressedRightDown = true
                    return nil
                }
            } else if tpFingers == 1 {
                // Support Trackpad 1-finger corner click even when macOS Secondary Click is set to bottom corner
                if let corner = CornerRegion.detect(
                    x: snap.trackpadCentroidX,
                    y: snap.trackpadCentroidY,
                    cornerSize: opts.cornerSize
                ), onTriggerClick(.trackpadCornerClick(corner: corner), mods) {
                    suppressedRightDown = true
                    return nil
                }
            }
            let mmFingers = Int(snap.magicMouseActiveFingers)
            if mmFingers == 2 || mmFingers == 3 {
                if onTriggerClick(.magicMouseClick(fingers: mmFingers), mods) {
                    suppressedRightDown = true
                    return nil
                }
            }
            return Unmanaged.passUnretained(event)

        case .rightMouseUp:
            if suppressedRightDown {
                suppressedRightDown = false
                return nil
            }
            return Unmanaged.passUnretained(event)

        case .otherMouseDown:
            let rawBtn = event.getIntegerValueField(.mouseEventButtonNumber)
            // macOS buttonNumber: 2 = Button 3 (Middle), 3 = Button 4 (Back), 4 = Button 5 (Forward)
            if rawBtn >= 2 && rawBtn <= 4 {
                let logicalButton = Int(rawBtn) + 1
                let mods = Self.extractModifiers(from: event.flags)
                if onTriggerClick(.mouseButton(button: logicalButton), mods) {
                    suppressedOtherButtonsMask |= (1 << UInt32(rawBtn))
                    return nil
                }
            }
            return Unmanaged.passUnretained(event)

        case .otherMouseUp:
            let rawBtn = event.getIntegerValueField(.mouseEventButtonNumber)
            if rawBtn >= 2 && rawBtn <= 4 {
                let bit: UInt32 = 1 << UInt32(rawBtn)
                if (suppressedOtherButtonsMask & bit) != 0 {
                    suppressedOtherButtonsMask &= ~bit
                    return nil
                }
            }
            return Unmanaged.passUnretained(event)

        case .scrollWheel:
            guard opts.twoFingerScrollSuppressionEnabled,
                  event.getIntegerValueField(.scrollWheelEventIsContinuous) != 0 else {
                return Unmanaged.passUnretained(event)
            }
            let scrollPhase = event.getIntegerValueField(.scrollWheelEventScrollPhase)
            let momentumPhase = event.getIntegerValueField(.scrollWheelEventMomentumPhase)
            let dx = event.getDoubleValueField(.scrollWheelEventPointDeltaAxis2)
            let dy = event.getDoubleValueField(.scrollWheelEventPointDeltaAxis1)
            let mods = Self.extractModifiers(from: event.flags)
            let snap = at_bridge_get_atomic_snapshot()
            let tpFingers = Int(snap.trackpadActiveFingers)

            if momentumPhase != 0 {
                let shouldSuppress = suppressedCurrentScrollStream ||
                    onSuppressTwoFingerScroll(dx, dy, mods, tpFingers, true)
                if momentumPhase == 3 { // kCGMomentumScrollPhaseEnd
                    suppressedCurrentScrollStream = false
                }
                return shouldSuppress ? nil : Unmanaged.passUnretained(event)
            }

            if scrollPhase == 128 || scrollPhase == 1 { // MayBegin / Began
                suppressedCurrentScrollStream = false
            }

            if scrollPhase == 4 || scrollPhase == 8 { // Ended / Cancelled
                if suppressedCurrentScrollStream || onSuppressTwoFingerScroll(dx, dy, mods, tpFingers, true) {
                    return nil
                }
                return Unmanaged.passUnretained(event)
            }

            if tpFingers == 2 && onSuppressTwoFingerScroll(dx, dy, mods, tpFingers, false) {
                suppressedCurrentScrollStream = true
                return nil
            }
            return Unmanaged.passUnretained(event)

        default:
            return Unmanaged.passUnretained(event)
        }
    }

    private static func extractModifiers(from flags: CGEventFlags) -> KeyModifiers {
        var mods: KeyModifiers = []
        if flags.contains(.maskCommand) { mods.insert(.command) }
        if flags.contains(.maskAlternate) { mods.insert(.option) }
        if flags.contains(.maskControl) { mods.insert(.control) }
        if flags.contains(.maskShift) { mods.insert(.shift) }
        return mods
    }

    private func matchingModifierTrigger(from flags: CGEventFlags) -> GestureTrigger? {
        let relevant: CGEventFlags = [.maskSecondaryFn, .maskControl, .maskAlternate, .maskCommand, .maskShift]
        let masked = flags.intersection(relevant)
        if masked == .maskSecondaryFn {
            return .modifierClick(modifier: .fn)
        }
        if masked == .maskControl {
            return .modifierClick(modifier: .control)
        }
        if masked == .maskAlternate {
            return .modifierClick(modifier: .option)
        }
        if masked == .maskCommand {
            return .modifierClick(modifier: .command)
        }
        return nil
    }
}
