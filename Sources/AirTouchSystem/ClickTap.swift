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

    public init(
        cornerSize: Float = SensitivitySettings.default.cornerSize,
        dragToSnapEnabled: Bool = false,
        fnMiddleDragEnabled: Bool = false
    ) {
        self.cornerSize = cornerSize
        self.dragToSnapEnabled = dragToSnapEnabled
        self.fnMiddleDragEnabled = fnMiddleDragEnabled
    }

    public var needsDragMask: Bool {
        dragToSnapEnabled || fnMiddleDragEnabled
    }
}

/// Mouse-only CGEventTap (ZERO keyboard events) supporting:
/// - Trackpad 3/4/5-finger physical clicks & 4-corner physical clicks
/// - Magic Mouse 2/3-finger clicks & middle-strip physical click
/// - Extra Mouse Buttons 3/4/5 remapping
/// - Modifier + Left Click (including `fn` + Left Click / Middle-Click Drag)
/// - Opt-in Drag-to-Snap window edge/corner snapping (drag mask enabled ONLY when opt-in active!)
/// Tracks suppressed down-events so matching `mouseUp` is always suppressed (zero orphan mouseUp).
/// Automatically re-enables ONLY on `.tapDisabledByTimeout` (never overrides `.tapDisabledByUserInput`).
public final class ClickTapManager: @unchecked Sendable {
    public typealias PhysicalClickNotifier = @Sendable (DeviceKind, UInt64) -> Void
    public typealias ClickRuleHandler = @Sendable (GestureTrigger) -> Bool
    public typealias StatusObserver = @Sendable (ClickTapStatus) -> Void
    public typealias DragEventHandler = @Sendable (CGPoint) -> Void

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
    private let onStatusChange: StatusObserver
    private let onDragStart: DragEventHandler
    private let onDragMove: DragEventHandler
    private let onDragEnd: DragEventHandler

    // Accessed exclusively on the dedicated ClickTap RunLoop thread
    private var suppressedLeftDown = false
    private var suppressedRightDown = false
    private var suppressedOtherButtonsMask: UInt32 = 0
    private var activeFnMiddleDrag = false
    private var activeDragTracking = false
    private var activeMachPortOnThread: CFMachPort?

    public init(
        options: ClickTapOptions = ClickTapOptions(),
        onPhysicalClick: @escaping PhysicalClickNotifier,
        onTriggerClick: @escaping ClickRuleHandler,
        onStatusChange: @escaping StatusObserver,
        onDragStart: @escaping DragEventHandler = { _ in },
        onDragMove: @escaping DragEventHandler = { _ in },
        onDragEnd: @escaping DragEventHandler = { _ in }
    ) {
        self.state.options = options
        self.onPhysicalClick = onPhysicalClick
        self.onTriggerClick = onTriggerClick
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
        let wasRunning = state.status == .running
        state.options = newOptions
        lock.unlock()

        // Restart tap ONLY if drag event mask membership actually changed
        if wasRunning && oldNeedsDrag != newOptions.needsDragMask {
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

            // 1. fn + Left Click/Drag -> True Middle-Click Drag (if enabled and not in Secure Input)
            if opts.fnMiddleDragEnabled &&
                event.flags.contains(.maskSecondaryFn) &&
                !SecurityContextGuard.isSecureInputActive() {
                if EventPoster.postMiddleMousePhase(.otherMouseDown, at: event.location) {
                    activeFnMiddleDrag = true
                    suppressedLeftDown = true
                    return nil
                }
            }

            // 2. Modifier + Left Click custom rules (fn / ctrl / opt / cmd)
            if let modTrigger = matchingModifierTrigger(from: event.flags),
               onTriggerClick(modTrigger) {
                suppressedLeftDown = true
                return nil
            }

            // 3. Trackpad 3, 4, or 5 palm-filtered finger physical click
            let tpFingers = Int(snap.trackpadActiveFingers)
            if tpFingers >= 3 && tpFingers <= 5 {
                if onTriggerClick(.trackpadClick(fingers: tpFingers)) {
                    suppressedLeftDown = true
                    return nil
                }
            }

            // 4. Trackpad 1-finger corner physical click (cleanly suppresses normal click!)
            if tpFingers == 1 {
                if let corner = CornerRegion.detect(
                    x: snap.trackpadCentroidX,
                    y: snap.trackpadCentroidY,
                    cornerSize: opts.cornerSize
                ), onTriggerClick(.trackpadCornerClick(corner: corner)) {
                    suppressedLeftDown = true
                    return nil
                }
            }

            // 5. Magic Mouse 2 or 3 finger physical click, or 1-finger middle strip physical click
            let mmFingers = Int(snap.magicMouseActiveFingers)
            if mmFingers == 2 || mmFingers == 3 {
                if onTriggerClick(.magicMouseClick(fingers: mmFingers)) {
                    suppressedLeftDown = true
                    return nil
                }
            } else if mmFingers == 1 {
                let inMiddleStrip = snap.magicMouseCentroidX >= 0.30 && snap.magicMouseCentroidX <= 0.70 &&
                                    snap.magicMouseCentroidY >= 0.25 && snap.magicMouseCentroidY <= 0.78
                if inMiddleStrip && onTriggerClick(.magicMouseMiddleClick) {
                    suppressedLeftDown = true
                    return nil
                }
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
            at_bridge_record_physical_click()
            let snap = at_bridge_get_atomic_snapshot()
            let deviceKind: DeviceKind = snap.lastIsMagicMouse ? .magicMouse : .trackpad
            onPhysicalClick(deviceKind, snap.lastDeviceID)

            let tpFingers = Int(snap.trackpadActiveFingers)
            if tpFingers >= 3 && tpFingers <= 5 {
                if onTriggerClick(.trackpadClick(fingers: tpFingers)) {
                    suppressedRightDown = true
                    return nil
                }
            }
            let mmFingers = Int(snap.magicMouseActiveFingers)
            if mmFingers == 2 || mmFingers == 3 {
                if onTriggerClick(.magicMouseClick(fingers: mmFingers)) {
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
                if onTriggerClick(.mouseButton(button: logicalButton)) {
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

        default:
            return Unmanaged.passUnretained(event)
        }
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
