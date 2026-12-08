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

/// Mouse-only CGEventTap (ZERO keyboard events) for N-finger physical clicks and click-vs-tap disambiguation.
/// Tracks `suppressedLeftDown`/`suppressedRightDown` so matching `mouseUp` is always suppressed too (zero orphan mouseUp).
/// Automatically re-enables ONLY on `.tapDisabledByTimeout` (never overrides `.tapDisabledByUserInput`).
public final class ClickTapManager: @unchecked Sendable {
    public typealias PhysicalClickNotifier = @Sendable (DeviceKind, UInt64) -> Void
    public typealias ClickRuleHandler = @Sendable (GestureTrigger) -> Bool
    public typealias StatusObserver = @Sendable (ClickTapStatus) -> Void

    /// Stack-owned weak-reference box inside `runEventTapLoop` so C event tap callbacks can NEVER
    /// dereference a freed `ClickTapManager` across `stop()` / `deinit`.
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
    }

    private let lock = NSLock()
    private var state = RuntimeState()
    private let onPhysicalClick: PhysicalClickNotifier
    private let onTriggerClick: ClickRuleHandler
    private let onStatusChange: StatusObserver

    // Accessed exclusively on the dedicated ClickTap RunLoop thread
    private var suppressedLeftDown = false
    private var suppressedRightDown = false
    private var activeMachPortOnThread: CFMachPort?

    public init(
        onPhysicalClick: @escaping PhysicalClickNotifier,
        onTriggerClick: @escaping ClickRuleHandler,
        onStatusChange: @escaping StatusObserver
    ) {
        self.onPhysicalClick = onPhysicalClick
        self.onTriggerClick = onTriggerClick
        self.onStatusChange = onStatusChange
    }

    public func currentStatus() -> ClickTapStatus {
        lock.lock()
        defer { lock.unlock() }
        return state.status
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

    private func updateStatus(_ status: ClickTapStatus) {
        lock.lock()
        state.status = status
        lock.unlock()
        onStatusChange(status)
    }

    private func runEventTapLoop(readySemaphore: DispatchSemaphore, callbackBox: TapCallbackBox) {
        // Strictly mouse button events ONLY — zero keyboard events!
        let mask: CGEventMask =
            (1 << CGEventType.leftMouseDown.rawValue) |
            (1 << CGEventType.leftMouseUp.rawValue) |
            (1 << CGEventType.rightMouseDown.rawValue) |
            (1 << CGEventType.rightMouseUp.rawValue)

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

        // Guard against stop() racing before runLoop/machPort publication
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

        // Clean teardown on exit (callbackBox remains alive on stack until AFTER invalidation)
        CGEvent.tapEnable(tap: tap, enable: false)
        CFMachPortInvalidate(tap)
        callbackBox.invalidate()
        activeMachPortOnThread = nil
        suppressedLeftDown = false
        suppressedRightDown = false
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
            // Respect user/system disable — do NOT forcibly re-enable.
            updateStatus(.disabledByUserInput)
            return Unmanaged.passUnretained(event)
        }

        // Ignore AirTouch's own synthesized clicks
        if event.getIntegerValueField(.eventSourceUserData) == EventPoster.syntheticEventTag {
            return Unmanaged.passUnretained(event)
        }

        switch type {
        case .leftMouseDown:
            at_bridge_record_physical_click()
            let snap = at_bridge_get_atomic_snapshot()
            let deviceKind = DeviceKind.classify(
                isBuiltIn: snap.lastIsBuiltIn,
                familyID: snap.lastFamilyID,
                surfaceWidth: 0,
                surfaceHeight: 0
            )
            onPhysicalClick(deviceKind, snap.lastDeviceID)

            // 3, 4, or 5 palm-filtered finger physical click on trackpad
            let tpFingers = Int(snap.trackpadActiveFingers)
            if tpFingers >= 3 && tpFingers <= 5 {
                let trigger = GestureTrigger.trackpadClick(fingers: tpFingers)
                if onTriggerClick(trigger) {
                    suppressedLeftDown = true
                    return nil
                }
            }
            return Unmanaged.passUnretained(event)

        case .leftMouseUp:
            if suppressedLeftDown {
                suppressedLeftDown = false
                return nil
            }
            return Unmanaged.passUnretained(event)

        case .rightMouseDown:
            at_bridge_record_physical_click()
            let snap = at_bridge_get_atomic_snapshot()
            let deviceKind = DeviceKind.classify(
                isBuiltIn: snap.lastIsBuiltIn,
                familyID: snap.lastFamilyID,
                surfaceWidth: 0,
                surfaceHeight: 0
            )
            onPhysicalClick(deviceKind, snap.lastDeviceID)

            let tpFingers = Int(snap.trackpadActiveFingers)
            if tpFingers >= 3 && tpFingers <= 5 {
                let trigger = GestureTrigger.trackpadClick(fingers: tpFingers)
                if onTriggerClick(trigger) {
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

        default:
            return Unmanaged.passUnretained(event)
        }
    }
}
