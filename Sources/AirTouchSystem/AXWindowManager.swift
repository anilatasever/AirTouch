import AirTouchCore
import AppKit
import ApplicationServices
import Foundation

@MainActor
public final class AXWindowManager {
    private var undoStack = WindowUndoStack()

    public init() {}

    @discardableResult
    public func perform(
        _ action: WindowAction,
        gap: Double = 0.0,
        repeatedCycling: Bool = false,
        targetPID: pid_t? = nil
    ) -> Bool {
        guard PermissionManager.isAccessibilityGranted() else { return false }
        guard !SecurityContextGuard.isSecureInputActive() else { return false }
        guard let (appElem, winElem, winKey) = resolveTargetWindow(targetPID: targetPID) else { return false }

        switch action {
        case .minimize:
            return AXUIElementSetAttributeValue(winElem, "AXMinimized" as CFString, kCFBooleanTrue) == .success

        case .close:
            var btnRef: CFTypeRef?
            guard AXUIElementCopyAttributeValue(winElem, "AXCloseButton" as CFString, &btnRef) == .success,
                  let btnElem = Self.asAXUIElement(btnRef) else {
                return false
            }
            return AXUIElementPerformAction(btnElem, "AXPress" as CFString) == .success

        case .toggleFullScreen:
            var fsRef: CFTypeRef?
            let currentFS: Bool
            if AXUIElementCopyAttributeValue(winElem, "AXFullScreen" as CFString, &fsRef) == .success,
               let b = Self.asBool(fsRef) {
                currentFS = b
            } else {
                currentFS = false
            }
            return AXUIElementSetAttributeValue(
                winElem,
                "AXFullScreen" as CFString,
                currentFS ? kCFBooleanFalse : kCFBooleanTrue
            ) == .success

        case .undo:
            guard let previous = undoStack.pop(forKey: winKey) else { return false }
            return applyFrame(previous, to: winElem, appElement: appElem)

        default:
            guard let currentRect = readAXRect(of: winElem) else { return false }
            let screens = currentScreenDescriptors()
            let effectiveAction = repeatedCycling
                ? WindowGeometry.cycledAction(for: action, currentWindowAXRect: currentRect, screens: screens, gap: gap)
                : action
            guard let target = WindowGeometry.targetAXRect(
                for: effectiveAction,
                currentWindowAXRect: currentRect,
                screens: screens,
                gap: gap
            ) else {
                return false
            }

            if applyFrame(target, to: winElem, appElement: appElem) {
                undoStack.push(currentRect, forKey: winKey)
                return true
            }
            return false
        }
    }

    /// Reads the current focused external window's AX frame (used to verify genuine window dragging in Drag-to-Snap).
    public func focusedExternalWindowRect() -> (key: String, rect: Rect2D)? {
        guard PermissionManager.isAccessibilityGranted(),
              !SecurityContextGuard.isSecureInputActive(),
              let (_, winElem, key) = resolveTargetWindow(targetPID: nil),
              let rect = readAXRect(of: winElem) else {
            return nil
        }
        return (key, rect)
    }

    public func currentScreenDescriptors() -> [ScreenDescriptor] {
        NSScreen.screens.enumerated().map { idx, screen in
            let id = (screen.deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")] as? NSNumber)?.uint32Value ?? UInt32(idx)
            let isPrimary = screen.frame.origin == .zero
            return ScreenDescriptor(
                id: id,
                fullFrameAppKit: Rect2D(
                    x: screen.frame.origin.x,
                    y: screen.frame.origin.y,
                    width: screen.frame.size.width,
                    height: screen.frame.size.height
                ),
                visibleFrameAppKit: Rect2D(
                    x: screen.visibleFrame.origin.x,
                    y: screen.visibleFrame.origin.y,
                    width: screen.visibleFrame.size.width,
                    height: screen.visibleFrame.size.height
                ),
                isPrimary: isPrimary
            )
        }
    }

    public func clearUndoHistory() {
        undoStack.clear()
    }

    // MARK: - Private Type-Safe CF/AX Helpers

    private static func asAXUIElement(_ ref: CFTypeRef?) -> AXUIElement? {
        guard let ref, CFGetTypeID(ref) == AXUIElementGetTypeID() else {
            return nil
        }
        return unsafeDowncast(ref as AnyObject, to: AXUIElement.self)
    }

    private static func asAXValue(_ ref: CFTypeRef?) -> AXValue? {
        guard let ref, CFGetTypeID(ref) == AXValueGetTypeID() else {
            return nil
        }
        return unsafeDowncast(ref as AnyObject, to: AXValue.self)
    }

    private static func asBool(_ ref: CFTypeRef?) -> Bool? {
        guard let ref, CFGetTypeID(ref) == CFBooleanGetTypeID() else {
            return nil
        }
        let cfBool = unsafeDowncast(ref as AnyObject, to: CFBoolean.self)
        return CFBooleanGetValue(cfBool)
    }

    private func resolveTargetWindow(targetPID: pid_t?) -> (AXUIElement, AXUIElement, String)? {
        let appElem: AXUIElement
        var pid: pid_t = 0

        if let explicitPID = targetPID {
            pid = explicitPID
            let bundleID = NSRunningApplication(processIdentifier: pid)?.bundleIdentifier
            guard SecurityContextGuard.canManipulateApplication(bundleID: bundleID, pid: pid) else {
                return nil
            }
            appElem = AXUIElementCreateApplication(pid)
            AXUIElementSetMessagingTimeout(appElem, 1.0)
        } else {
            let systemWide = AXUIElementCreateSystemWide()
            var appRef: CFTypeRef?
            guard AXUIElementCopyAttributeValue(systemWide, "AXFocusedApplication" as CFString, &appRef) == .success,
                  let focused = Self.asAXUIElement(appRef) else {
                return nil
            }
            AXUIElementSetMessagingTimeout(focused, 1.0)
            AXUIElementGetPid(focused, &pid)
            let bundleID = NSRunningApplication(processIdentifier: pid)?.bundleIdentifier
            guard SecurityContextGuard.canManipulateApplication(bundleID: bundleID, pid: pid) else {
                return nil
            }
            appElem = focused
        }

        var winRef: CFTypeRef?
        if AXUIElementCopyAttributeValue(appElem, "AXFocusedWindow" as CFString, &winRef) != .success {
            _ = AXUIElementCopyAttributeValue(appElem, "AXMainWindow" as CFString, &winRef)
        }
        guard let winElem = Self.asAXUIElement(winRef) else {
            return nil
        }
        AXUIElementSetMessagingTimeout(winElem, 1.0)

        let key = "\(pid):\(CFHash(winElem))"
        return (appElem, winElem, key)
    }

    private func readAXRect(of window: AXUIElement) -> Rect2D? {
        var posRef: CFTypeRef?
        var sizeRef: CFTypeRef?
        guard AXUIElementCopyAttributeValue(window, "AXPosition" as CFString, &posRef) == .success,
              AXUIElementCopyAttributeValue(window, "AXSize" as CFString, &sizeRef) == .success,
              let posVal = Self.asAXValue(posRef),
              let sizeVal = Self.asAXValue(sizeRef) else {
            return nil
        }

        var point = CGPoint.zero
        var size = CGSize.zero
        guard AXValueGetValue(posVal, .cgPoint, &point),
              AXValueGetValue(sizeVal, .cgSize, &size) else {
            return nil
        }
        return Rect2D(x: point.x, y: point.y, width: size.width, height: size.height)
    }

    /// Temporarily disables AXEnhancedUserInterface (fixes Electron/Chrome/Safari animation lag)
    /// and applies 2-stage Position -> Size -> Position so cross-monitor moves never clip.
    private func applyFrame(_ target: Rect2D, to window: AXUIElement, appElement: AXUIElement) -> Bool {
        guard target.x.isFinite, target.y.isFinite,
              target.width.isFinite, target.height.isFinite,
              target.width > 0, target.height > 0 else {
            return false
        }
        var enhancedRef: CFTypeRef?
        var hadEnhancedUI = false
        if AXUIElementCopyAttributeValue(appElement, "AXEnhancedUserInterface" as CFString, &enhancedRef) == .success,
           let flag = Self.asBool(enhancedRef), flag {
            hadEnhancedUI = true
            AXUIElementSetAttributeValue(appElement, "AXEnhancedUserInterface" as CFString, kCFBooleanFalse)
        }
        defer {
            if hadEnhancedUI {
                AXUIElementSetAttributeValue(appElement, "AXEnhancedUserInterface" as CFString, kCFBooleanTrue)
            }
        }

        var pos = CGPoint(x: target.x.rounded(), y: target.y.rounded())
        var size = CGSize(width: target.width.rounded(), height: target.height.rounded())

        guard let posVal = AXValueCreate(.cgPoint, &pos),
              let sizeVal = AXValueCreate(.cgSize, &size) else {
            return false
        }

        let p1 = AXUIElementSetAttributeValue(window, "AXPosition" as CFString, posVal)
        let s1 = AXUIElementSetAttributeValue(window, "AXSize" as CFString, sizeVal)
        let p2 = AXUIElementSetAttributeValue(window, "AXPosition" as CFString, posVal)
        return p1 == .success || s1 == .success || p2 == .success
    }
}
