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

/// Event-driven frontmost application & Space tracker (zero polling).
/// Also remembers the most recent non-AirTouch external app for Window Quick-Test & 1-click Exclude.
///
/// Concurrency safety (`@unchecked Sendable`): every mutable property is read and written only
/// while holding `lock`; full-screen probing runs on the private serial `probeQueue`.
public final class FrontmostAppMonitor: @unchecked Sendable {
    private let lock = NSLock()
    private let probeQueue = DispatchQueue(label: "com.local.airtouch.fullscreenprobe", qos: .utility)
    private var snapshot: FrontmostAppSnapshot
    private var lastExternalSnapshot: FrontmostAppSnapshot?
    private var cachedFullScreen: Bool = false
    private var appObserverToken: NSObjectProtocol?
    private var spaceObserverToken: NSObjectProtocol?

    public init() {
        let initialApp = NSWorkspace.shared.frontmostApplication
        let initialSnap = FrontmostAppSnapshot(
            bundleID: initialApp?.bundleIdentifier,
            localizedName: initialApp?.localizedName,
            processID: initialApp?.processIdentifier ?? 0
        )
        self.snapshot = initialSnap
        if initialSnap.processID > 0 && initialSnap.processID != getpid() {
            self.lastExternalSnapshot = initialSnap
        }
    }

    public func start() {
        stop()

        let wsCenter = NSWorkspace.shared.notificationCenter
        let appToken = wsCenter.addObserver(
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
            if updated.processID > 0 && updated.processID != getpid() {
                self.lastExternalSnapshot = updated
            }
            self.lock.unlock()
            self.refreshFullScreenAsync(for: updated.processID)
        }

        let spaceToken = wsCenter.addObserver(
            forName: NSWorkspace.activeSpaceDidChangeNotification,
            object: nil,
            queue: nil
        ) { [weak self] _ in
            guard let self else { return }
            let pid = self.currentSnapshot().processID
            self.refreshFullScreenAsync(for: pid)
        }

        lock.lock()
        appObserverToken = appToken
        spaceObserverToken = spaceToken
        let initialPID = snapshot.processID
        lock.unlock()

        refreshFullScreenAsync(for: initialPID)
    }

    public func stop() {
        lock.lock()
        let appTok = appObserverToken
        let spaceTok = spaceObserverToken
        appObserverToken = nil
        spaceObserverToken = nil
        lock.unlock()

        let wsCenter = NSWorkspace.shared.notificationCenter
        if let appTok { wsCenter.removeObserver(appTok) }
        if let spaceTok { wsCenter.removeObserver(spaceTok) }
    }

    public func currentSnapshot() -> FrontmostAppSnapshot {
        lock.lock()
        defer { lock.unlock() }
        return snapshot
    }

    public func lastExternalApp() -> FrontmostAppSnapshot? {
        lock.lock()
        defer { lock.unlock() }
        return lastExternalSnapshot
    }

    /// Lock-only non-blocking fullscreen state read (safe inside CGEventTap callbacks without AX/WindowServer IPC).
    public func cachedFullScreenState() -> Bool {
        lock.lock()
        defer { lock.unlock() }
        return cachedFullScreen
    }

    public func updateCachedFullScreen(_ value: Bool) {
        lock.lock()
        cachedFullScreen = value
        lock.unlock()
    }

    public func refreshFullScreenAsync(for pid: pid_t) {
        probeQueue.async { [weak self] in
            guard let self else { return }
            let fs = Self.isFrontmostAppFullScreen(pid: pid)
            self.lock.lock()
            if self.snapshot.processID == pid {
                self.cachedFullScreen = fs
            }
            self.lock.unlock()
        }
    }

    /// Detects whether the frontmost application is currently in fullscreen mode
    /// using Accessibility (`AXFullScreen`) with a fallback to CGWindowList bounds
    /// (requires NO Screen Recording permission — only bounds & owner PID are inspected).
    public static func isFrontmostAppFullScreen(pid: pid_t) -> Bool {
        guard pid > 0 else { return false }

        if AXIsProcessTrusted() {
            let appElem = AXUIElementCreateApplication(pid)
            AXUIElementSetMessagingTimeout(appElem, 0.50)
            var focusedWindowRef: CFTypeRef?
            let err = AXUIElementCopyAttributeValue(appElem, "AXFocusedWindow" as CFString, &focusedWindowRef)
            if err == .success,
               let windowObj = focusedWindowRef,
               CFGetTypeID(windowObj) == AXUIElementGetTypeID() {
                let winElem = unsafeDowncast(windowObj as AnyObject, to: AXUIElement.self)
                AXUIElementSetMessagingTimeout(winElem, 0.50)
                var fsRef: CFTypeRef?
                if AXUIElementCopyAttributeValue(winElem, "AXFullScreen" as CFString, &fsRef) == .success,
                   let fsObj = fsRef,
                   CFGetTypeID(fsObj) == CFBooleanGetTypeID() {
                    let cfBool = unsafeDowncast(fsObj as AnyObject, to: CFBoolean.self)
                    return CFBooleanGetValue(cfBool)
                }
            }
        }

        guard let windowInfoList = CGWindowListCopyWindowInfo(
            [.optionOnScreenOnly, .excludeDesktopElements],
            kCGNullWindowID
        ) as? [[String: Any]] else {
            return false
        }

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
