import AppKit
import Foundation

/// Sleek, non-activating glass-pill HUD overlay built with pure AppKit NSPanel (zero SwiftUI retention).
@MainActor
final class HUDWindowController {
    private var panel: NSPanel?
    private var visualView: NSVisualEffectView?
    private var imageView: NSImageView?
    private var labelField: NSTextField?
    private var hideWorkItem: DispatchWorkItem?

    func show(symbolName: String, title: String) {
        hideWorkItem?.cancel()

        let hudPanel = ensurePanel()
        if let img = NSImage(systemSymbolName: symbolName, accessibilityDescription: title) {
            let config = NSImage.SymbolConfiguration(pointSize: 20, weight: .semibold)
            imageView?.image = img.withSymbolConfiguration(config)
        }
        labelField?.stringValue = title

        // Dynamically size pill width cleanly around title text
        let textWidth = (title as NSString).size(withAttributes: [
            .font: NSFont.systemFont(ofSize: 13.5, weight: .semibold)
        ]).width
        let pillWidth = min(360.0, max(168.0, ceil(textWidth) + 74.0))
        let pillHeight: CGFloat = 48.0
        let newSize = NSSize(width: pillWidth, height: pillHeight)

        hudPanel.setContentSize(newSize)
        visualView?.frame = NSRect(origin: .zero, size: newSize)
        imageView?.frame = NSRect(x: 16, y: 10, width: 28, height: 28)
        labelField?.frame = NSRect(x: 50, y: 14, width: pillWidth - 66, height: 20)

        if let screen = NSScreen.main ?? NSScreen.screens.first {
            let x = screen.visibleFrame.midX - pillWidth / 2.0
            let y = screen.visibleFrame.minY + 84.0
            hudPanel.setFrameOrigin(NSPoint(x: x.rounded(), y: y.rounded()))
        }

        if !hudPanel.isVisible {
            hudPanel.alphaValue = 0.0
            hudPanel.orderFrontRegardless()
            NSAnimationContext.runAnimationGroup { ctx in
                ctx.duration = 0.12
                ctx.timingFunction = CAMediaTimingFunction(name: .easeOut)
                hudPanel.animator().alphaValue = 1.0
            }
        } else {
            hudPanel.alphaValue = 1.0
            hudPanel.orderFrontRegardless()
        }

        let work = DispatchWorkItem { [weak self] in
            guard let self else { return }
            NSAnimationContext.runAnimationGroup({ ctx in
                ctx.duration = 0.20
                ctx.timingFunction = CAMediaTimingFunction(name: .easeIn)
                self.panel?.animator().alphaValue = 0.0
            }, completionHandler: { [weak self] in
                Task { @MainActor [weak self] in
                    if self?.panel?.alphaValue == 0.0 {
                        self?.panel?.orderOut(nil)
                    }
                }
            })
        }
        hideWorkItem = work
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.55, execute: work)
    }

    private func ensurePanel() -> NSPanel {
        if let panel { return panel }

        let size = NSSize(width: 240, height: 48)
        let p = NSPanel(
            contentRect: NSRect(origin: .zero, size: size),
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

        let visual = NSVisualEffectView(frame: NSRect(origin: .zero, size: size))
        visual.material = .hudWindow
        visual.state = .active
        visual.blendingMode = .behindWindow
        visual.wantsLayer = true
        visual.layer?.cornerRadius = 24
        visual.layer?.masksToBounds = true
        visual.layer?.borderWidth = 1.0
        visual.layer?.borderColor = NSColor.white.withAlphaComponent(0.18).cgColor

        let imgView = NSImageView(frame: NSRect(x: 16, y: 10, width: 28, height: 28))
        imgView.imageScaling = .scaleProportionallyDown
        imgView.contentTintColor = .controlAccentColor

        let lbl = NSTextField(labelWithString: "")
        lbl.frame = NSRect(x: 50, y: 14, width: size.width - 66, height: 20)
        lbl.alignment = .left
        lbl.font = NSFont.systemFont(ofSize: 13.5, weight: .semibold)
        lbl.textColor = .labelColor
        lbl.lineBreakMode = .byTruncatingTail

        visual.addSubview(imgView)
        visual.addSubview(lbl)
        p.contentView = visual

        self.panel = p
        self.visualView = visual
        self.imageView = imgView
        self.labelField = lbl
        return p
    }
}
