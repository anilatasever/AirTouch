import AirTouchCore
import AirTouchSystem
import SwiftUI

struct TouchVisualizerView: View {
    var appState: AppState

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                VStack(alignment: .leading, spacing: 4) {
                    Text(L10n.tr("visualizer.title"))
                        .font(.title3.bold())
                    Text(L10n.tr("visualizer.subtitle"))
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }

                // Live Trackpad / Magic Mouse Surface Canvas
                ZStack(alignment: .topLeading) {
                    RoundedRectangle(cornerRadius: 16)
                        .fill(Color(nsColor: .controlBackgroundColor))
                        .overlay(
                            RoundedRectangle(cornerRadius: 16)
                                .strokeBorder(Color.secondary.opacity(0.35), lineWidth: 1.5)
                        )

                    Canvas { context, size in
                        drawOverlayZones(in: context, size: size)
                        if let snap = appState.visualizerSnapshot {
                            drawTouches(snap: snap, in: context, size: size)
                        }
                    }
                    .clipShape(RoundedRectangle(cornerRadius: 16))

                    if let snap = appState.visualizerSnapshot {
                        HStack(spacing: 10) {
                            statusPill("\(snap.frame.deviceKind == .trackpad ? "Trackpad" : "Magic Mouse") • \(snap.filtered.frame.activeCount) / \(snap.frame.activeCount)")
                            if snap.filtered.rejectedPalmCount > 0 {
                                statusPill("\(L10n.tr("visualizer.palmRejected")): \(snap.filtered.rejectedPalmCount)", color: .orange)
                            }
                            if snap.filtered.isTypingSuppressed {
                                statusPill(L10n.tr("visualizer.typingGuard"), color: .purple)
                            }
                        }
                        .padding(10)
                    }
                }
                .frame(height: 230)

                // Live calibration telemetry
                if let snap = appState.visualizerSnapshot {
                    HStack(spacing: 16) {
                        Text(String(format: "X range: [%.3f … %.3f]", snap.minSeenX, snap.maxSeenX))
                        Text(String(format: "Y range: [%.3f … %.3f]", snap.minSeenY, snap.maxSeenY))
                        if let last = appState.lastTrigger {
                            Spacer()
                            Text(L10n.format("menu.lastTrigger", last.ruleName, last.latencyMilliseconds))
                                .foregroundStyle(.green)
                        }
                    }
                    .font(.caption.monospaced())
                    .foregroundStyle(.secondary)
                }

                GroupBox(L10n.tr("visualizer.sensitivity")) {
                    VStack(spacing: 10) {
                        sliderRow(
                            "Tap Max Duration",
                            value: binding(\.sensitivity.tapMaxDuration),
                            range: 0.10...0.45,
                            format: "%.2f s"
                        )
                        sliderRow(
                            "Swipe Min Distance",
                            value: floatBinding(\.sensitivity.swipeMinDistance),
                            range: 0.06...0.30,
                            format: "%.2f"
                        )
                        sliderRow(
                            "Pinch Scale Delta",
                            value: floatBinding(\.sensitivity.pinchMinScaleDelta),
                            range: 0.10...0.40,
                            format: "%.2f"
                        )
                        sliderRow(
                            "Hold Duration",
                            value: binding(\.sensitivity.holdMinDuration),
                            range: 0.30...1.00,
                            format: "%.2f s"
                        )
                        sliderRow(
                            "Corner Zone Size",
                            value: floatBinding(\.sensitivity.cornerSize),
                            range: 0.10...0.28,
                            format: "%.2f"
                        )
                    }
                    .padding(6)
                }

                GroupBox(L10n.tr("visualizer.palmSettings")) {
                    VStack(spacing: 10) {
                        Toggle("Palm & Typing Guard", isOn: Binding(
                            get: { appState.config.palmRejection.enabled },
                            set: { newVal in
                                var cfg = appState.config
                                cfg.palmRejection.enabled = newVal
                                appState.saveConfig(cfg)
                            }
                        ))

                        sliderRow(
                            "Typing Guard Window",
                            value: binding(\.palmRejection.typingGuardSeconds),
                            range: 0.0...0.60,
                            format: "%.2f s"
                        )
                        sliderRow(
                            "Max Palm Major Axis",
                            value: floatBinding(\.palmRejection.maxMajorAxis),
                            range: 10.0...40.0,
                            format: "%.1f"
                        )
                        sliderRow(
                            "Side Edge Strip",
                            value: floatBinding(\.palmRejection.edgeExclusionWidth),
                            range: 0.0...0.18,
                            format: "%.2f"
                        )
                    }
                    .padding(6)
                }
            }
            .padding(20)
        }
    }

    private func drawOverlayZones(in context: GraphicsContext, size: CGSize) {
        let edgeW = CGFloat(appState.config.palmRejection.edgeExclusionWidth) * size.width
        let lowerH = 0.48 * size.height
        if edgeW > 0 && appState.config.palmRejection.enabled {
            let leftPalm = CGRect(x: 0, y: size.height - lowerH, width: edgeW, height: lowerH)
            let rightPalm = CGRect(x: size.width - edgeW, y: size.height - lowerH, width: edgeW, height: lowerH)
            context.fill(Path(leftPalm), with: .color(.orange.opacity(0.08)))
            context.fill(Path(rightPalm), with: .color(.orange.opacity(0.08)))
        }

        let cs = CGFloat(appState.config.sensitivity.cornerSize)
        let cw = cs * size.width
        let ch = cs * size.height
        let corners = [
            CGRect(x: 0, y: 0, width: cw, height: ch),
            CGRect(x: size.width - cw, y: 0, width: cw, height: ch),
            CGRect(x: 0, y: size.height - ch, width: cw, height: ch),
            CGRect(x: size.width - cw, y: size.height - ch, width: cw, height: ch)
        ]
        for rect in corners {
            context.stroke(
                Path(rect),
                with: .color(.accentColor.opacity(0.25)),
                style: StrokeStyle(lineWidth: 1, dash: [4, 3])
            )
        }
    }

    private func drawTouches(snap: VisualizerSnapshot, in context: GraphicsContext, size: CGSize) {
        let filter = PalmFilter(config: appState.config.palmRejection)
        for i in 0..<snap.frame.touches.count {
            let pt = snap.frame.touches[i]
            guard pt.phase.isActive else { continue }
            let px = CGFloat(pt.x) * size.width
            // MultitouchSupport Y=0 is bottom, Y=1 is top -> flip for Canvas top-left origin
            let py = (1.0 - CGFloat(pt.y)) * size.height
            let w = max(14, CGFloat(pt.majorAxis) * 2.4)
            let h = max(12, CGFloat(pt.minorAxis) * 2.4)
            let rejected = filter.isPalmContact(pt, deviceKind: snap.frame.deviceKind)

            var ctx = context
            ctx.translateBy(x: px, y: py)
            ctx.rotate(by: Angle(radians: Double(-pt.angle)))
            let ellipse = Path(ellipseIn: CGRect(x: -w / 2, y: -h / 2, width: w, height: h))
            let color: Color = rejected ? .orange : .accentColor
            ctx.fill(ellipse, with: .color(color.opacity(0.35)))
            ctx.stroke(ellipse, with: .color(color), lineWidth: 2)
        }
    }

    private func statusPill(_ text: String, color: Color = .secondary) -> some View {
        Text(text)
            .font(.caption.monospaced())
            .padding(.horizontal, 8)
            .padding(.vertical, 3)
            .background(color.opacity(0.18), in: Capsule())
    }

    private func sliderRow(
        _ title: String,
        value: Binding<Double>,
        range: ClosedRange<Double>,
        format: String
    ) -> some View {
        HStack {
            Text(title)
                .frame(width: 165, alignment: .leading)
            Slider(value: value, in: range)
            Text(String(format: format, value.wrappedValue))
                .font(.caption.monospaced())
                .frame(width: 56, alignment: .trailing)
        }
    }

    private func binding(_ keyPath: WritableKeyPath<AirTouchConfig, Double>) -> Binding<Double> {
        Binding(
            get: { appState.config[keyPath: keyPath] },
            set: { newVal in
                var cfg = appState.config
                cfg[keyPath: keyPath] = newVal
                appState.saveConfig(cfg)
            }
        )
    }

    private func floatBinding(_ keyPath: WritableKeyPath<AirTouchConfig, Float>) -> Binding<Double> {
        Binding(
            get: { Double(appState.config[keyPath: keyPath]) },
            set: { newVal in
                var cfg = appState.config
                cfg[keyPath: keyPath] = Float(newVal)
                appState.saveConfig(cfg)
            }
        )
    }
}
