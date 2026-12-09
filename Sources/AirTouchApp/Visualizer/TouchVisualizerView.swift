import AirTouchCore
import AirTouchSystem
import SwiftUI

struct TouchVisualizerView: View {
    var appState: AppState

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 18) {
                HStack(spacing: 12) {
                    Image(systemName: "waveform.path.ecg.rectangle")
                        .font(.title2.weight(.medium))
                        .foregroundStyle(Color.accentColor)
                        .frame(width: 38, height: 38)
                        .background(Color.accentColor.opacity(0.12), in: RoundedRectangle(cornerRadius: 10))
                    VStack(alignment: .leading, spacing: 2) {
                        Text(L10n.tr("visualizer.title"))
                            .font(.title3.bold())
                        Text(L10n.tr("visualizer.subtitle"))
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                    Spacer()
                    Button(L10n.tr("visualizer.resetCalibration")) {
                        appState.resetVisualizerCalibration()
                    }
                    .controlSize(.small)
                }

                // Sleek tactile anodized Trackpad / Magic Mouse hardware surface
                ZStack(alignment: .top) {
                    RoundedRectangle(cornerRadius: 18)
                        .fill(
                            LinearGradient(
                                colors: [
                                    Color(red: 0.11, green: 0.13, blue: 0.19),
                                    Color(red: 0.06, green: 0.07, blue: 0.11)
                                ],
                                startPoint: .top,
                                endPoint: .bottom
                            )
                        )
                        .overlay(
                            RoundedRectangle(cornerRadius: 18)
                                .strokeBorder(Color.white.opacity(0.14), lineWidth: 1.5)
                        )
                        .shadow(color: .black.opacity(0.18), radius: 8, y: 3)

                    Canvas { context, size in
                        drawSubtleGrid(in: context, size: size)
                        drawOverlayZones(in: context, size: size)
                        if let snap = appState.visualizerSnapshot {
                            drawTouches(snap: snap, in: context, size: size)
                        }
                    }
                    .clipShape(RoundedRectangle(cornerRadius: 18))

                    if let snap = appState.visualizerSnapshot {
                        HStack(spacing: 8) {
                            statusPill(
                                "\(snap.frame.deviceKind == .trackpad ? "Trackpad" : "Magic Mouse") • \(snap.filtered.frame.activeCount)/\(snap.frame.activeCount)",
                                color: .cyan
                            )
                            if !snap.activeModifiers.isEmpty {
                                statusPill(
                                    L10n.format("visualizer.modifiersHeld", ShortcutFormatter.formatModifiers(snap.activeModifiers)),
                                    color: .blue
                                )
                            }
                            if snap.filtered.rejectedPalmCount > 0 {
                                statusPill("\(L10n.tr("visualizer.palmRejected")): \(snap.filtered.rejectedPalmCount)", color: .orange)
                            }
                            if snap.filtered.isTypingSuppressed {
                                statusPill(L10n.tr("visualizer.typingGuard"), color: .purple)
                            }
                        }
                        .padding(.top, 10)
                        .padding(.horizontal, 12)
                    } else {
                        VStack(spacing: 8) {
                            Image(systemName: "hand.tap")
                                .font(.title)
                                .foregroundStyle(.white.opacity(0.28))
                            Text(L10n.tr("visualizer.waitingTouch"))
                                .font(.callout)
                                .foregroundStyle(.white.opacity(0.45))
                        }
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                    }
                }
                .frame(height: 250)

                // Live calibration & trigger/diagnostic telemetry bar
                HStack(spacing: 14) {
                    if let snap = appState.visualizerSnapshot {
                        Text(String(format: "X: [%.3f … %.3f]", snap.minSeenX, snap.maxSeenX))
                        Text(String(format: "Y: [%.3f … %.3f]", snap.minSeenY, snap.maxSeenY))
                    }
                    Spacer()
                    if let diag = appState.lastDiagnostic {
                        diagnosticBadge(diag)
                    } else if let last = appState.lastTrigger {
                        HStack(spacing: 5) {
                            Circle().fill(Color.green).frame(width: 6, height: 6)
                            Text(L10n.format("menu.lastTrigger", last.ruleName, last.latencyMilliseconds))
                                .foregroundStyle(.green)
                        }
                    }
                }
                .font(.caption.monospaced())
                .foregroundStyle(.secondary)

                GroupBox {
                    VStack(spacing: 10) {
                        sliderRow(
                            L10n.tr("visualizer.tapMaxDuration"),
                            value: binding(\.sensitivity.tapMaxDuration),
                            range: 0.10...0.45,
                            format: "%.2f s"
                        )
                        sliderRow(
                            L10n.tr("visualizer.swipeMinDistance"),
                            value: floatBinding(\.sensitivity.swipeMinDistance),
                            range: 0.06...0.30,
                            format: "%.2f"
                        )
                        sliderRow(
                            L10n.tr("visualizer.pinchScaleDelta"),
                            value: floatBinding(\.sensitivity.pinchMinScaleDelta),
                            range: 0.10...0.40,
                            format: "%.2f"
                        )
                        sliderRow(
                            L10n.tr("visualizer.rotateMinAngle"),
                            value: floatBinding(\.sensitivity.rotateMinAngle),
                            range: 0.15...0.75,
                            format: "%.2f rad"
                        )
                        sliderRow(
                            L10n.tr("visualizer.holdDuration"),
                            value: binding(\.sensitivity.holdMinDuration),
                            range: 0.30...1.00,
                            format: "%.2f s"
                        )
                        sliderRow(
                            L10n.tr("visualizer.cornerSize"),
                            value: floatBinding(\.sensitivity.cornerSize),
                            range: 0.10...0.28,
                            format: "%.2f"
                        )
                    }
                    .padding(8)
                } label: {
                    Label(L10n.tr("visualizer.sensitivity"), systemImage: "dial.medium")
                        .font(.headline)
                }

                GroupBox {
                    VStack(alignment: .leading, spacing: 10) {
                        Toggle(L10n.tr("visualizer.palmToggle"), isOn: Binding(
                            get: { appState.config.palmRejection.enabled },
                            set: { newVal in
                                var cfg = appState.config
                                cfg.palmRejection.enabled = newVal
                                appState.saveConfig(cfg)
                            }
                        ))
                        .toggleStyle(.switch)

                        sliderRow(
                            L10n.tr("visualizer.typingGuardWindow"),
                            value: binding(\.palmRejection.typingGuardSeconds),
                            range: 0.0...0.60,
                            format: "%.2f s"
                        )
                        sliderRow(
                            L10n.tr("visualizer.maxPalmMajor"),
                            value: floatBinding(\.palmRejection.maxMajorAxis),
                            range: 10.0...40.0,
                            format: "%.1f"
                        )
                        sliderRow(
                            L10n.tr("visualizer.edgeStrip"),
                            value: floatBinding(\.palmRejection.edgeExclusionWidth),
                            range: 0.0...0.18,
                            format: "%.2f"
                        )
                    }
                    .padding(8)
                } label: {
                    Label(L10n.tr("visualizer.palmSettings"), systemImage: "hand.raised.fingers.spread")
                        .font(.headline)
                }
            }
            .padding(22)
        }
    }

    private func drawSubtleGrid(in context: GraphicsContext, size: CGSize) {
        let cols = 8
        let rows = 5
        var grid = Path()
        for c in 1..<cols {
            let x = CGFloat(c) * size.width / CGFloat(cols)
            grid.move(to: CGPoint(x: x, y: 0))
            grid.addLine(to: CGPoint(x: x, y: size.height))
        }
        for r in 1..<rows {
            let y = CGFloat(r) * size.height / CGFloat(rows)
            grid.move(to: CGPoint(x: 0, y: y))
            grid.addLine(to: CGPoint(x: size.width, y: y))
        }
        context.stroke(grid, with: .color(.white.opacity(0.04)), lineWidth: 1)
    }

    private func drawOverlayZones(in context: GraphicsContext, size: CGSize) {
        let edgeW = CGFloat(appState.config.palmRejection.edgeExclusionWidth) * size.width
        let lowerH = 0.48 * size.height
        if edgeW > 0 && appState.config.palmRejection.enabled {
            let leftPalm = CGRect(x: 0, y: size.height - lowerH, width: edgeW, height: lowerH)
            let rightPalm = CGRect(x: size.width - edgeW, y: size.height - lowerH, width: edgeW, height: lowerH)
            context.fill(Path(leftPalm), with: .color(.orange.opacity(0.14)))
            context.fill(Path(rightPalm), with: .color(.orange.opacity(0.14)))
        }

        let cs = CGFloat(appState.config.sensitivity.cornerSize)
        let cw = cs * size.width
        let ch = cs * size.height
        let corners: [(CornerRegion, CGRect)] = [
            (.topLeft, CGRect(x: 0, y: 0, width: cw, height: ch)),
            (.topRight, CGRect(x: size.width - cw, y: 0, width: cw, height: ch)),
            (.bottomLeft, CGRect(x: 0, y: size.height - ch, width: cw, height: ch)),
            (.bottomRight, CGRect(x: size.width - cw, y: size.height - ch, width: cw, height: ch))
        ]
        for (region, rect) in corners {
            context.fill(Path(rect), with: .color(.cyan.opacity(0.05)))
            context.stroke(
                Path(rect),
                with: .color(.cyan.opacity(0.32)),
                style: StrokeStyle(lineWidth: 1, dash: [4, 3])
            )
            let label = Text(L10n.label(for: region))
                .font(.system(size: 9.5, weight: .medium))
                .foregroundStyle(.cyan.opacity(0.55))
            context.draw(label, at: CGPoint(x: rect.midX, y: rect.midY), anchor: .center)
        }
    }

    private func drawTouches(snap: VisualizerSnapshot, in context: GraphicsContext, size: CGSize) {
        let filter = PalmFilter(config: appState.config.palmRejection)
        for i in 0..<snap.frame.touches.count {
            let pt = snap.frame.touches[i]
            guard pt.phase.isActive else { continue }
            let px = CGFloat(pt.x) * size.width
            let py = (1.0 - CGFloat(pt.y)) * size.height
            let w = max(18, CGFloat(pt.majorAxis) * 2.5)
            let h = max(14, CGFloat(pt.minorAxis) * 2.5)
            let rejected = filter.isPalmContact(pt, deviceKind: snap.frame.deviceKind)
            let color: Color = rejected ? .orange : .cyan

            var ctx = context
            ctx.translateBy(x: px, y: py)
            ctx.rotate(by: Angle(radians: Double(-pt.angle)))

            let halo = Path(ellipseIn: CGRect(x: -w * 0.72, y: -h * 0.72, width: w * 1.44, height: h * 1.44))
            ctx.fill(halo, with: .color(color.opacity(0.16)))

            let ellipse = Path(ellipseIn: CGRect(x: -w / 2, y: -h / 2, width: w, height: h))
            ctx.fill(ellipse, with: .color(color.opacity(0.45)))
            ctx.stroke(ellipse, with: .color(color), lineWidth: 2)

            let core = Path(ellipseIn: CGRect(x: -3, y: -3, width: 6, height: 6))
            ctx.fill(core, with: .color(.white))
        }
    }

    @ViewBuilder
    private func diagnosticBadge(_ diag: GestureDiagnosticEvent) -> some View {
        let modStr = diag.modifiers.isEmpty ? "" : "\(ShortcutFormatter.formatModifiers(diag.modifiers)) + "
        let trigLabel = "\(modStr)\(L10n.shortLabel(for: diag.trigger))"
        let (color, text): (Color, String) = {
            switch diag.outcome {
            case .matched(let ruleName):
                return (.green, L10n.format("visualizer.diag.matched", ruleName))
            case .noMatchingRule:
                return (.secondary, "\(trigLabel) — \(L10n.tr("visualizer.diag.noRule"))")
            case .blockedAccessibility:
                return (.red, "\(trigLabel) — \(L10n.tr("visualizer.diag.blockedAccessibility"))")
            case .blockedFullScreen:
                return (.orange, "\(trigLabel) — \(L10n.tr("visualizer.diag.blockedFullScreen"))")
            case .blockedSecureInput:
                return (.orange, "\(trigLabel) — \(L10n.tr("visualizer.diag.blockedSecureInput"))")
            case .blockedPaused:
                return (.yellow, "\(trigLabel) — \(L10n.tr("visualizer.diag.blockedPaused"))")
            case .blockedExcludedApp:
                return (.orange, "\(trigLabel) — \(L10n.tr("visualizer.diag.blockedExcluded"))")
            }
        }()

        HStack(spacing: 5) {
            Circle().fill(color).frame(width: 6, height: 6)
            Text(text)
                .foregroundStyle(color)
                .lineLimit(1)
        }
    }

    private func statusPill(_ text: String, color: Color) -> some View {
        Text(text)
            .font(.caption.monospaced().weight(.medium))
            .foregroundStyle(.white)
            .padding(.horizontal, 9)
            .padding(.vertical, 3.5)
            .background(color.opacity(0.28), in: Capsule())
            .overlay(Capsule().strokeBorder(color.opacity(0.45), lineWidth: 0.8))
    }

    private func sliderRow(
        _ title: String,
        value: Binding<Double>,
        range: ClosedRange<Double>,
        format: String
    ) -> some View {
        HStack {
            Text(title)
                .font(.callout)
                .frame(width: 210, alignment: .leading)
            Slider(value: value, in: range)
            Text(String(format: format, value.wrappedValue))
                .font(.caption.monospacedDigit())
                .foregroundStyle(.secondary)
                .frame(width: 68, alignment: .trailing)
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
