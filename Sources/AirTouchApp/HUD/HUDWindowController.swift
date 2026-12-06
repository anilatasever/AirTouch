import AppKit
import Foundation

/// Minimal, non-activating HUD overlay built with pure AppKit NSPanel (zero SwiftUI retention).
@MainActor
final class HUDWindowController {
    private var panel: NSPanel?
    private var imageView: NSImageView?
    private var labelField: NSTextField?
    private var hideWorkItem: DispatchWorkItem?

    func show(symbolName: String, title: String) {
        hideWorkItem?.cancel()

        let hudPanel = ensurePanel()
        if let img = NSImage(systemSymbolName: symbolName, accessibilityDescription: title) {
            let config = NSImage.SymbolConfiguration(pointSize: 28, weight: .medium)
            imageView?.image = img.withSymbolConfiguration(config)
        }
        labelField?.stringValue = title

        if let screen = NSScreen.main ?? NSScreen.screens.first {
            let size = hudPanel.frame.size
            let x = screen.visibleFrame.midX - size.width / 2.0
            let y = screen.visibleFrame.minY + 96.0
            hudPanel.setFrameOrigin(NSPoint(x: x.rounded(), y: y.rounded()))
        }

        hudPanel.alphaValue = 1.0
        hudPanel.orderFrontRegardless()

        let work = DispatchWorkItem { [weak self] in
            guard let self else { return }
            NSAnimationContext.runAnimationGroup({ ctx in
                ctx.duration = 0.22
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
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.45, execute: work)
    }

    private func ensurePanel() -> NSPanel {
        if let panel { return panel }

        let size = NSSize(width: 240, height: 84)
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
        visual.layer?.cornerRadius = 16
        visual.layer?.masksToBounds = true

        let imgView = NSImageView(frame: NSRect(x: 100, y: 36, width: 40, height: 34))
        imgView.imageScaling = .scaleProportionallyDown
        imgView.contentTintColor = .labelColor

        let lbl = NSTextField(labelWithString: "")
        lbl.frame = NSRect(x: 12, y: 12, width: size.width - 24, height: 20)
        lbl.alignment = .center
        lbl.font = NSFont.systemFont(ofSize: 13, weight: .semibold)
        lbl.textColor = .labelColor
        lbl.lineBreakMode = .byTruncatingTail

        visual.addSubview(imgView)
        visual.addSubview(lbl)
        p.contentView = visual

        self.panel = p
        self.imageView = imgView
        self.labelField = lbl
        return p
    }
}
