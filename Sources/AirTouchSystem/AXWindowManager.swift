import AirTouchCore
import AppKit
import ApplicationServices
import Foundation

@MainActor
public final class AXWindowManager {
    private var undoStack = WindowUndoStack()

    public init() {}

    @discardableResult
    public func perform(_ action: WindowAction, gap: Double = 0.0) -> Bool {
        guard PermissionManager.isAccessibilityGranted() else { return false }
        guard let (appElem, winElem, winKey) = focusedWindow() else { return false }

        switch action {
        case .minimize:
            return AXUIElementSetAttributeValue(winElem, "AXMinimized" as CFString, kCFBooleanTrue) == .success

        case .close:
            var btnRef: CFTypeRef?
            guard AXUIElementCopyAttributeValue(winElem, "AXCloseButton" as CFString, &btnRef) == .success,
                  let btnObj = btnRef else {
                return false
            }
            let btnElem = unsafeDowncast(btnObj as AnyObject, to: AXUIElement.self)
            return AXUIElementPerformAction(btnElem, "AXPress" as CFString) == .success

        case .toggleFullScreen:
            var fsRef: CFTypeRef?
            let currentFS: Bool
            if AXUIElementCopyAttributeValue(winElem, "AXFullScreen" as CFString, &fsRef) == .success,
               let b = fsRef as? Bool {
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
            guard let target = WindowGeometry.targetAXRect(
                for: action,
                currentWindowAXRect: currentRect,
                screens: screens,
                gap: gap
            ) else {
                return false
            }

            undoStack.push(currentRect, forKey: winKey)
            return applyFrame(target, to: winElem, appElement: appElem)
        }
    }

    public func clearUndoHistory() {
        undoStack.clear()
    }

    // MARK: - Private AX Helpers

    private func focusedWindow() -> (AXUIElement, AXUIElement, String)? {
        let systemWide = AXUIElementCreateSystemWide()
        var appRef: CFTypeRef?
        guard AXUIElementCopyAttributeValue(systemWide, "AXFocusedApplication" as CFString, &appRef) == .success,
              let appObj = appRef else {
            return nil
        }
        let appElem = unsafeDowncast(appObj as AnyObject, to: AXUIElement.self)

        var pid: pid_t = 0
        AXUIElementGetPid(appElem, &pid)

        var winRef: CFTypeRef?
        guard AXUIElementCopyAttributeValue(appElem, "AXFocusedWindow" as CFString, &winRef) == .success,
              let winObj = winRef else {
            return nil
        }
        let winElem = unsafeDowncast(winObj as AnyObject, to: AXUIElement.self)

        // Build stable per-window key for Undo Stack
        var titleRef: CFTypeRef?
        let title: String
        if AXUIElementCopyAttributeValue(winElem, "AXTitle" as CFString, &titleRef) == .success,
           let s = titleRef as? String {
            title = s
        } else {
            title = "default"
        }
        let key = "\(pid):\(title)"
        return (appElem, winElem, key)
    }

    private func readAXRect(of window: AXUIElement) -> Rect2D? {
        var posRef: CFTypeRef?
        var sizeRef: CFTypeRef?
        guard AXUIElementCopyAttributeValue(window, "AXPosition" as CFString, &posRef) == .success,
              AXUIElementCopyAttributeValue(window, "AXSize" as CFString, &sizeRef) == .success,
              let posObj = posRef,
              let sizeObj = sizeRef else {
            return nil
        }

        let posVal = unsafeDowncast(posObj as AnyObject, to: AXValue.self)
        let sizeVal = unsafeDowncast(sizeObj as AnyObject, to: AXValue.self)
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
           let flag = enhancedRef as? Bool, flag {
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

        // 2-stage cross-monitor move: Position -> Size -> Position
        let p1 = AXUIElementSetAttributeValue(window, "AXPosition" as CFString, posVal)
        let s1 = AXUIElementSetAttributeValue(window, "AXSize" as CFString, sizeVal)
        let p2 = AXUIElementSetAttributeValue(window, "AXPosition" as CFString, posVal)
        return p1 == .success || s1 == .success || p2 == .success
    }

    private func currentScreenDescriptors() -> [ScreenDescriptor] {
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
}
