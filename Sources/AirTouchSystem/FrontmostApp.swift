import AppKit
import ApplicationServices
import Foundation
import os

public struct FrontmostAppSnapshot: Sendable, Equatable {
    public let bundleID: String?
    public let localizedName: String?
    public let processID: pid_t

    public init(bundleID: String?, localizedName: String?, processID: pid_t) {
        self.bundleID = bundleID
        self.localizedName = localizedName
        self.processID = processID
    }
}

/// Event-driven frontmost application tracker (zero polling).
public final class FrontmostAppMonitor: @unchecked Sendable {
    private let lock = NSLock()
    private var snapshot: FrontmostAppSnapshot
    private var observerToken: NSObjectProtocol?

    public init() {
        let initialApp = NSWorkspace.shared.frontmostApplication
        self.snapshot = FrontmostAppSnapshot(
            bundleID: initialApp?.bundleIdentifier,
            localizedName: initialApp?.localizedName,
            processID: initialApp?.processIdentifier ?? 0
        )
    }

    public func start() {
        let token = NSWorkspace.shared.notificationCenter.addObserver(
            forName: NSWorkspace.didActivateApplicationNotification,
            object: nil,
            queue: nil
        ) { [weak self] note in
            guard let self else { return }
            let app = note.userInfo?[NSWorkspace.applicationUserInfoKey] as? NSRunningApplication
                ?? NSWorkspace.shared.frontmostApplication
            let updated = FrontmostAppSnapshot(
                bundleID: app?.bundleIdentifier,
                localizedName: app?.localizedName,
                processID: app?.processIdentifier ?? 0
            )
            self.lock.lock()
            self.snapshot = updated
            self.lock.unlock()
        }
        lock.lock()
        let old = observerToken
        observerToken = token
        lock.unlock()
        if let old {
            NSWorkspace.shared.notificationCenter.removeObserver(old)
        }
    }

    public func stop() {
        lock.lock()
        let token = observerToken
        observerToken = nil
        lock.unlock()
        if let token {
            NSWorkspace.shared.notificationCenter.removeObserver(token)
        }
    }

    public func currentSnapshot() -> FrontmostAppSnapshot {
        lock.lock()
        defer { lock.unlock() }
        return snapshot
    }

    /// Detects whether the frontmost application is currently in fullscreen mode
    /// using Accessibility (`AXFullScreen`) with a fallback to CGWindowList bounds
    /// (requires NO Screen Recording permission — only bounds & owner PID are inspected).
    public static func isFrontmostAppFullScreen(pid: pid_t) -> Bool {
        guard pid > 0 else { return false }

        // 1. Fast path via Accessibility AXFullScreen attribute (with strict CFGetTypeID verification)
        if AXIsProcessTrusted() {
            let appElem = AXUIElementCreateApplication(pid)
            var focusedWindowRef: CFTypeRef?
            let err = AXUIElementCopyAttributeValue(appElem, "AXFocusedWindow" as CFString, &focusedWindowRef)
            if err == .success,
               let windowObj = focusedWindowRef,
               CFGetTypeID(windowObj) == AXUIElementGetTypeID() {
                let winElem = unsafeDowncast(windowObj as AnyObject, to: AXUIElement.self)
                var fsRef: CFTypeRef?
                if AXUIElementCopyAttributeValue(winElem, "AXFullScreen" as CFString, &fsRef) == .success,
                   let fsObj = fsRef,
                   CFGetTypeID(fsObj) == CFBooleanGetTypeID() {
                    let cfBool = unsafeDowncast(fsObj as AnyObject, to: CFBoolean.self)
                    return CFBooleanGetValue(cfBool)
                }
            }
        }

        // 2. Fallback: CGWindowList bounds check (bounds + PID do not need Screen Recording)
        guard let windowInfoList = CGWindowListCopyWindowInfo(
            [.optionOnScreenOnly, .excludeDesktopElements],
            kCGNullWindowID
        ) as? [[String: Any]] else {
            return false
        }

        // Build list of display bounds in Quartz coordinates
        var displayCount: UInt32 = 0
        CGGetActiveDisplayList(0, nil, &displayCount)
        guard displayCount > 0 else { return false }
        var displays = [CGDirectDisplayID](repeating: 0, count: Int(displayCount))
        CGGetActiveDisplayList(displayCount, &displays, &displayCount)
        let displayBounds = displays.map { CGDisplayBounds($0) }

        for info in windowInfoList {
            guard let ownerPID = info[kCGWindowOwnerPID as String] as? pid_t,
                  ownerPID == pid,
                  let layer = info[kCGWindowLayer as String] as? Int,
                  layer == 0,
                  let boundsDict = info[kCGWindowBounds as String] as? [String: Any],
                  let rect = CGRect(dictionaryRepresentation: boundsDict as CFDictionary) else {
                continue
            }
            for screenRect in displayBounds {
                let widthMatch = abs(rect.width - screenRect.width) <= 2.0
                let heightMatch = abs(rect.height - screenRect.height) <= 2.0
                let originMatch = abs(rect.origin.x - screenRect.origin.x) <= 2.0 &&
                                  abs(rect.origin.y - screenRect.origin.y) <= 2.0
                if widthMatch && heightMatch && originMatch {
                    return true
                }
            }
        }

        return false
    }

    deinit {
        stop()
    }
}
