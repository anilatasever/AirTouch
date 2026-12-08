import AirTouchCore
import AppKit
import Foundation

/// Pure AppKit translucent glass window-snap preview overlay (zero SwiftUI retention, non-activating).
@MainActor
public final class WindowSnapPreviewController {
    private var panel: NSPanel?
    private var currentAXRect: Rect2D?

    public init() {}

    public func show(axRect: Rect2D, screens: [ScreenDescriptor]) {
        guard axRect.width > 20, axRect.height > 20 else {
            hide()
            return
        }
        let pHeight = WindowGeometry.primaryHeight(in: screens)
        let appKitRect = WindowGeometry.axToAppKit(axRect, primaryScreenHeight: pHeight)
        let nsRect = NSRect(
            x: appKitRect.x.rounded(),
            y: appKitRect.y.rounded(),
            width: appKitRect.width.rounded(),
            height: appKitRect.height.rounded()
        )

        let p = ensurePanel(initialFrame: nsRect)
        let wasHidden = !p.isVisible
        currentAXRect = axRect

        if wasHidden {
            p.setFrame(nsRect, display: true)
            p.alphaValue = 0.0
            p.orderFrontRegardless()
            NSAnimationContext.runAnimationGroup { ctx in
                ctx.duration = 0.14
                ctx.timingFunction = CAMediaTimingFunction(name: .easeOut)
                p.animator().alphaValue = 1.0
            }
        } else {
            NSAnimationContext.runAnimationGroup { ctx in
                ctx.duration = 0.12
                ctx.timingFunction = CAMediaTimingFunction(name: .easeInEaseOut)
                p.animator().setFrame(nsRect, display: true)
                p.animator().alphaValue = 1.0
            }
        }
    }

    public func hide() {
        currentAXRect = nil
        guard let p = panel, p.isVisible else { return }
        NSAnimationContext.runAnimationGroup({ ctx in
            ctx.duration = 0.10
            p.animator().alphaValue = 0.0
        }, completionHandler: { [weak self] in
            Task { @MainActor [weak self] in
                if self?.currentAXRect == nil {
                    self?.panel?.orderOut(nil)
                }
            }
        })
    }

    public var isVisible: Bool {
        currentAXRect != nil
    }

    private func ensurePanel(initialFrame: NSRect) -> NSPanel {
        if let panel { return panel }

        let p = NSPanel(
            contentRect: initialFrame,
            styleMask: [.borderless, .nonactivatingPanel],
            backing: .buffered,
            defer: false
        )
        p.level = .floating
        p.isOpaque = false
        p.backgroundColor = .clear
        p.hasShadow = true
        p.ignoresMouseEvents = true
        p.collectionBehavior = [.canJoinAllSpaces, .stationary, .ignoresCycle]

        let container = NSVisualEffectView(frame: NSRect(origin: .zero, size: initialFrame.size))
        container.autoresizingMask = [.width, .height]
        container.material = .hudWindow
        container.state = .active
        container.blendingMode = .behindWindow
        container.wantsLayer = true
        container.layer?.cornerRadius = 14
        container.layer?.masksToBounds = true
        container.layer?.borderWidth = 2.0
        container.layer?.borderColor = NSColor.controlAccentColor.withAlphaComponent(0.75).cgColor
        container.layer?.backgroundColor = NSColor.controlAccentColor.withAlphaComponent(0.14).cgColor

        p.contentView = container
        self.panel = p
        return p
    }
}
