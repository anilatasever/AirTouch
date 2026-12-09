import AppKit
import Foundation
import IOKit
import os

/// Monitors macOS sleep/wake cycles and AppleMultitouchDevice IORegistry attach/detach events
/// WITHOUT opening HID devices (requires ZERO Input Monitoring permission).
///
/// Concurrency safety (`@unchecked Sendable`): all mutable state lives in `state`, which is only
/// read or written while holding `lock`; IOKit callbacks are delivered on the private serial `queue`.
public final class DeviceMonitor: @unchecked Sendable {
    public typealias ReloadHandler = @Sendable () -> Void
    public typealias SleepHandler = @Sendable () -> Void

    /// Retained heap box passed to IOKit's C callback so a racing callback can never dereference
    /// a freed `DeviceMonitor` (eliminates use-after-free across `stop()` / `deinit`).
    /// `@unchecked Sendable`: the only mutable field (`monitor`) is guarded by `lock`.
    private final class IOKitCallbackBox: @unchecked Sendable {
        private let lock = NSLock()
        private weak var monitor: DeviceMonitor?

        init(monitor: DeviceMonitor) {
            self.monitor = monitor
        }

        func invalidate() {
            lock.lock()
            monitor = nil
            lock.unlock()
        }

        func currentMonitor() -> DeviceMonitor? {
            lock.lock()
            defer { lock.unlock() }
            return monitor
        }
    }

    private let onReloadNeeded: ReloadHandler
    private let onWillSleep: SleepHandler
    private let queue = DispatchQueue(label: "com.local.airtouch.devicemonitor", qos: .utility)
    private let queueSpecificKey = DispatchSpecificKey<UInt8>()

    /// `@unchecked Sendable` because it holds non-Sendable IOKit/NSObject handles;
    /// it is only ever accessed while holding `DeviceMonitor.lock`.
    private struct State: @unchecked Sendable {
        var wakeObserver: NSObjectProtocol?
        var sleepObserver: NSObjectProtocol?
        var notifyPort: IONotificationPortRef?
        var addedIterator: io_iterator_t = 0
        var removedIterator: io_iterator_t = 0
        var callbackBox: Unmanaged<IOKitCallbackBox>?
        var pendingReloadWork: DispatchWorkItem?
        var isRunning = false
    }

    private let lock = NSLock()
    private var state = State()

    public init(
        onWillSleep: @escaping SleepHandler,
        onReloadNeeded: @escaping ReloadHandler
    ) {
        self.onWillSleep = onWillSleep
        self.onReloadNeeded = onReloadNeeded
        self.queue.setSpecific(key: queueSpecificKey, value: 1)
    }

    public func start() {
        stop()

        let wsCenter = NSWorkspace.shared.notificationCenter
        let wakeObs = wsCenter.addObserver(
            forName: NSWorkspace.didWakeNotification,
            object: nil,
            queue: nil
        ) { [weak self] _ in
            // Allow hardware drivers a short settle window after lid open / wake
            self?.scheduleReload(delay: 0.60)
        }

        let sleepObs = wsCenter.addObserver(
            forName: NSWorkspace.willSleepNotification,
            object: nil,
            queue: nil
        ) { [weak self] _ in
            self?.onWillSleep()
        }

        let port = IONotificationPortCreate(kIOMainPortDefault)
        var addedIter: io_iterator_t = 0
        var removedIter: io_iterator_t = 0
        var retainedBox: Unmanaged<IOKitCallbackBox>?

        if let port {
            IONotificationPortSetDispatchQueue(port, queue)
            let box = Unmanaged.passRetained(IOKitCallbackBox(monitor: self))
            retainedBox = box
            let refcon = box.toOpaque()

            let matchCallback: IOServiceMatchingCallback = { userInfo, iterator in
                var drained = false
                while case let svc = IOIteratorNext(iterator), svc != 0 {
                    IOObjectRelease(svc)
                    drained = true
                }
                if drained, let userInfo {
                    let cbBox = Unmanaged<IOKitCallbackBox>.fromOpaque(userInfo).takeUnretainedValue()
                    cbBox.currentMonitor()?.scheduleReload(delay: 0.40)
                }
            }

            if let matchAdd = IOServiceMatching("AppleMultitouchDevice") {
                let kr = IOServiceAddMatchingNotification(
                    port,
                    kIOFirstMatchNotification,
                    matchAdd,
                    matchCallback,
                    refcon,
                    &addedIter
                )
                if kr == KERN_SUCCESS {
                    // Drain initial iterator to arm notifications without triggering redundant startup reload
                    while case let svc = IOIteratorNext(addedIter), svc != 0 {
                        IOObjectRelease(svc)
                    }
                }
            }

            if let matchRemove = IOServiceMatching("AppleMultitouchDevice") {
                let kr = IOServiceAddMatchingNotification(
                    port,
                    kIOTerminatedNotification,
                    matchRemove,
                    matchCallback,
                    refcon,
                    &removedIter
                )
                if kr == KERN_SUCCESS {
                    while case let svc = IOIteratorNext(removedIter), svc != 0 {
                        IOObjectRelease(svc)
                    }
                }
            }
        }

        lock.lock()
        state.wakeObserver = wakeObs
        state.sleepObserver = sleepObs
        state.notifyPort = port
        state.addedIterator = addedIter
        state.removedIterator = removedIter
        state.callbackBox = retainedBox
        state.isRunning = true
        lock.unlock()
    }

    public func stop() {
        let wsCenter = NSWorkspace.shared.notificationCenter
        lock.lock()
        state.isRunning = false
        state.pendingReloadWork?.cancel()
        state.pendingReloadWork = nil
        let wakeObs = state.wakeObserver
        let sleepObs = state.sleepObserver
        let added = state.addedIterator
        let removed = state.removedIterator
        let port = state.notifyPort
        let box = state.callbackBox
        state.wakeObserver = nil
        state.sleepObserver = nil
        state.addedIterator = 0
        state.removedIterator = 0
        state.notifyPort = nil
        state.callbackBox = nil
        lock.unlock()

        box?.takeUnretainedValue().invalidate()
        if let wakeObs { wsCenter.removeObserver(wakeObs) }
        if let sleepObs { wsCenter.removeObserver(sleepObs) }
        if added != 0 { IOObjectRelease(added) }
        if removed != 0 { IOObjectRelease(removed) }
        if let port { IONotificationPortDestroy(port) }

        // Release callback box AFTER draining all previously enqueued IOKit callbacks on `queue`.
        if let box {
            if DispatchQueue.getSpecific(key: queueSpecificKey) != nil {
                box.release()
            } else {
                queue.sync {
                    box.release()
                }
            }
        }
    }

    private func scheduleReload(delay: TimeInterval) {
        let work = DispatchWorkItem { [weak self] in
            self?.onReloadNeeded()
        }
        lock.lock()
        guard state.isRunning else {
            lock.unlock()
            return
        }
        state.pendingReloadWork?.cancel()
        state.pendingReloadWork = work
        lock.unlock()
        queue.asyncAfter(deadline: .now() + delay, execute: work)
    }

    deinit {
        stop()
    }
}
