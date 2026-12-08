import AirTouchCore
import Combine
import SwiftUI

/// Crisp miniature macOS Trackpad icon highlighting the exact physical corner (TL / TR / BL / BR).
struct TrackpadCornerIcon: View {
    let corner: CornerRegion
    var activeColor: Color = .accentColor

    var body: some View {
        Canvas { ctx, size in
            let outer = CGRect(origin: .zero, size: size).insetBy(dx: 0.75, dy: 0.75)
            let outerPath = Path(roundedRect: outer, cornerRadius: 3.5)
            ctx.fill(outerPath, with: .color(.secondary.opacity(0.08)))
            ctx.stroke(outerPath, with: .color(.secondary.opacity(0.65)), lineWidth: 1.1)

            let inner = outer.insetBy(dx: 2.0, dy: 2.0)
            let cw = inner.width * 0.42
            let ch = inner.height * 0.44

            func rect(for c: CornerRegion) -> CGRect {
                switch c {
                case .topLeft:
                    return CGRect(x: inner.minX, y: inner.minY, width: cw, height: ch)
                case .topRight:
                    return CGRect(x: inner.maxX - cw, y: inner.minY, width: cw, height: ch)
                case .bottomLeft:
                    return CGRect(x: inner.minX, y: inner.maxY - ch, width: cw, height: ch)
                case .bottomRight:
                    return CGRect(x: inner.maxX - cw, y: inner.maxY - ch, width: cw, height: ch)
                }
            }

            // Faint inactive corner guides so orientation reads as a 4-corner trackpad at a glance
            for other in CornerRegion.allCases where other != corner {
                let r = rect(for: other)
                ctx.fill(Path(roundedRect: r, cornerRadius: 1.4), with: .color(.secondary.opacity(0.18)))
            }

            // Active highlighted corner quadrant + tactile dot
            let activeRect = rect(for: corner)
            ctx.fill(Path(roundedRect: activeRect, cornerRadius: 1.8), with: .color(activeColor))

            let dotSize = min(activeRect.width, activeRect.height) * 0.44
            let dotRect = CGRect(
                x: activeRect.midX - dotSize / 2,
                y: activeRect.midY - dotSize / 2,
                width: dotSize,
                height: dotSize
            )
            ctx.fill(Path(ellipseIn: dotRect), with: .color(.white.opacity(0.92)))
        }
    }
}

private enum CornerInteractionMode: CaseIterable, Identifiable {
    case physicalClick
    case oneFingerTap
    case threeFingerTap

    var id: Self { self }

    static func from(_ trigger: GestureTrigger) -> CornerInteractionMode {
        switch trigger {
        case .trackpadCornerClick:
            return .physicalClick
        case .trackpadCornerTap(_, let fingers):
            return fingers == 3 ? .threeFingerTap : .oneFingerTap
        default:
            return .physicalClick
        }
    }

    func makeTrigger(corner: CornerRegion) -> GestureTrigger {
        switch self {
        case .physicalClick:
            return .trackpadCornerClick(corner: corner)
        case .oneFingerTap:
            return .trackpadCornerTap(corner: corner, fingers: 1)
        case .threeFingerTap:
            return .trackpadCornerTap(corner: corner, fingers: 3)
        }
    }

    var titleKey: String {
        switch self {
        case .physicalClick: return "editor.corner.modeClick"
        case .oneFingerTap: return "editor.corner.modeTap1"
        case .threeFingerTap: return "editor.corner.modeTap3"
        }
    }

    var symbolName: String {
        switch self {
        case .physicalClick: return "cursorarrow.click.2"
        case .oneFingerTap: return "hand.tap"
        case .threeFingerTap: return "hand.tap.fill"
        }
    }
}

@MainActor
private final class CornerPickerHoverState: ObservableObject {
    @Published var hoveredCorner: CornerRegion? = nil
    @Published var hoveredMode: CornerInteractionMode? = nil
}

/// Interactive anodized MacBook Trackpad visual corner selector replacing flat text lists.
struct TrackpadCornerPickerView: View {
    let selectedTrigger: GestureTrigger
    let requiredModifiers: KeyModifiers
    let systemPreferences: SystemTrackpadPreferences
    let cornerSize: Float
    let onHoverTrigger: ((GestureTrigger?) -> Void)?
    let onSelectTrigger: (GestureTrigger) -> Void

    @StateObject private var hoverState = CornerPickerHoverState()

    private var activeCorner: CornerRegion {
        selectedTrigger.cornerRegion ?? .topLeft
    }

    private var activeMode: CornerInteractionMode {
        CornerInteractionMode.from(selectedTrigger)
    }

    private var previewMode: CornerInteractionMode {
        hoverState.hoveredMode ?? activeMode
    }

    private var previewCorner: CornerRegion {
        hoverState.hoveredCorner ?? activeCorner
    }

    private var oneFingerTapHasWarning: Bool {
        ConflictDetector.evaluate(
            trigger: .trackpadCornerTap(corner: activeCorner, fingers: 1),
            requiredModifiers: requiredModifiers,
            preferences: systemPreferences
        ).severity == .warning
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            // 1. Interaction Mode Selector (Physical Click / 1-Finger Tap / 3-Finger Tap)
            HStack(spacing: 6) {
                ForEach(CornerInteractionMode.allCases) { mode in
                    modePill(mode)
                }
            }

            // 2. Interactive Anodized Trackpad Surface with live animated finger ripples on hovered/selected corner
            TimelineView(.animation(minimumInterval: 1.0 / 60.0)) { timeline in
                let cycle = 1.65
                let phase = (timeline.date.timeIntervalSinceReferenceDate.truncatingRemainder(dividingBy: cycle) + cycle)
                    .truncatingRemainder(dividingBy: cycle) / cycle
                let surfacePressed = previewMode == .physicalClick && phase >= 0.22 && phase <= 0.56
                let pressScale: CGFloat = surfacePressed ? CGFloat(1.0 - 0.018 * sin(((phase - 0.22) / 0.34) * .pi)) : 1.0

                ZStack {
                    // Sleek MacBook Force Touch Trackpad glass surface
                    RoundedRectangle(cornerRadius: 15)
                        .fill(
                            LinearGradient(
                                colors: [
                                    Color(red: 0.13, green: 0.15, blue: 0.20),
                                    Color(red: 0.07, green: 0.08, blue: 0.12)
                                ],
                                startPoint: .top,
                                endPoint: .bottom
                            )
                        )
                        .overlay(
                            RoundedRectangle(cornerRadius: 15)
                                .strokeBorder(
                                    surfacePressed ? Color.accentColor.opacity(0.75) : Color.white.opacity(0.16),
                                    lineWidth: surfacePressed ? 1.6 : 1.3
                                )
                        )
                        .shadow(color: .black.opacity(0.18), radius: 5, y: 2)

                    // Subtle center Trackpad orientation watermark & active corner zone ratio
                    VStack(spacing: 2.5) {
                        Image(systemName: "rectangle.and.hand.point.up.left")
                            .font(.system(size: 14, weight: .medium))
                            .foregroundStyle(.white.opacity(0.22))
                        Text(L10n.tr("editor.device.trackpad").uppercased())
                            .font(.system(size: 8.5, weight: .bold, design: .rounded))
                            .tracking(1.2)
                            .foregroundStyle(.white.opacity(0.26))
                        Text(L10n.format("editor.corner.zoneBadge", Int((cornerSize * 100.0).rounded())))
                            .font(.system(size: 8.5, weight: .medium, design: .monospaced))
                            .foregroundStyle(.white.opacity(0.34))
                    }
                    .allowsHitTesting(false)

                    // 4 Directly Clickable Physical Corners
                    VStack(spacing: 0) {
                        HStack(spacing: 0) {
                            cornerPad(.topLeft, phase: phase)
                            Spacer(minLength: 40)
                            cornerPad(.topRight, phase: phase)
                        }
                        Spacer(minLength: 14)
                        HStack(spacing: 0) {
                            cornerPad(.bottomLeft, phase: phase)
                            Spacer(minLength: 40)
                            cornerPad(.bottomRight, phase: phase)
                        }
                    }
                    .padding(9)
                }
                .scaleEffect(pressScale)
            }
            .frame(minHeight: 138, idealHeight: 152, maxHeight: 162)

            // 3. Concise hint
            HStack(spacing: 5) {
                Image(systemName: "hand.point.up.left.fill")
                    .font(.caption2)
                    .foregroundStyle(.secondary)
                Text(L10n.tr("editor.corner.hint"))
                    .font(.caption2)
                    .foregroundStyle(.secondary)
                Spacer()
            }
        }
    }

    private func modePill(_ mode: CornerInteractionMode) -> some View {
        let isSelected = activeMode == mode
        let showWarning = (mode == .oneFingerTap && oneFingerTapHasWarning)
        return Button {
            onSelectTrigger(mode.makeTrigger(corner: activeCorner))
        } label: {
            HStack(spacing: 4) {
                Image(systemName: mode.symbolName)
                    .font(.system(size: 10.5, weight: .semibold))
                Text(L10n.tr(mode.titleKey))
                    .font(.system(size: 11, weight: isSelected ? .semibold : .medium))
                    .lineLimit(1)
                if showWarning {
                    Image(systemName: "exclamationmark.triangle.fill")
                        .font(.system(size: 9))
                        .foregroundStyle(.orange)
                }
            }
            .padding(.horizontal, 7)
            .padding(.vertical, 6)
            .frame(maxWidth: .infinity)
            .foregroundStyle(isSelected ? Color.accentColor : .primary)
            .background(
                isSelected ? Color.accentColor.opacity(0.15) : Color(nsColor: .windowBackgroundColor),
                in: RoundedRectangle(cornerRadius: 7)
            )
            .overlay(
                RoundedRectangle(cornerRadius: 7)
                    .strokeBorder(
                        isSelected ? Color.accentColor.opacity(0.8) : Color.secondary.opacity(0.20),
                        lineWidth: isSelected ? 1.3 : 1
                    )
            )
        }
        .buttonStyle(.plain)
        .onHover { hovering in
            if hovering {
                hoverState.hoveredMode = mode
                onHoverTrigger?(mode.makeTrigger(corner: activeCorner))
            } else if hoverState.hoveredMode == mode {
                hoverState.hoveredMode = nil
                onHoverTrigger?(hoverState.hoveredCorner.map { activeMode.makeTrigger(corner: $0) })
            }
        }
    }

    private func cornerPad(_ corner: CornerRegion, phase: Double) -> some View {
        let isSelected = activeCorner == corner
        let isHovered = hoverState.hoveredCorner == corner
        let isAnimating = previewCorner == corner
        let isTop = (corner == .topLeft || corner == .topRight)
        let isLeft = (corner == .topLeft || corner == .bottomLeft)
        let isWarn = isSelected && activeMode == .oneFingerTap && oneFingerTapHasWarning

        return Button {
            onSelectTrigger(activeMode.makeTrigger(corner: corner))
        } label: {
            VStack(alignment: isLeft ? .leading : .trailing, spacing: 5) {
                if !isTop {
                    Spacer(minLength: 0)
                }

                HStack(spacing: 5) {
                    if !isLeft {
                        Spacer(minLength: 0)
                    }
                    fingerGlyph(isSelected: isSelected, isAnimating: isAnimating, phase: phase)
                    if isSelected {
                        Image(systemName: isWarn ? "exclamationmark.triangle.fill" : "checkmark.circle.fill")
                            .font(.system(size: 11, weight: .bold))
                            .foregroundStyle(isWarn ? .orange : .white)
                    }
                    if isLeft {
                        Spacer(minLength: 0)
                    }
                }

                Text(L10n.label(for: corner))
                    .font(.system(size: 11.5, weight: isSelected ? .bold : .medium))
                    .foregroundStyle(isSelected ? .white : .white.opacity(isHovered ? 0.90 : 0.62))
                    .lineLimit(1)

                if isTop {
                    Spacer(minLength: 0)
                }
            }
            .padding(.horizontal, 10)
            .padding(.vertical, 7)
            .frame(width: 112, height: 54)
            .background(
                RoundedRectangle(cornerRadius: 11)
                    .fill(
                        isSelected
                            ? Color.accentColor.opacity(0.38)
                            : Color.white.opacity(isHovered ? 0.13 : 0.05)
                    )
            )
            .overlay(
                RoundedRectangle(cornerRadius: 11)
                    .strokeBorder(
                        isSelected
                            ? Color.accentColor
                            : Color.white.opacity(isHovered ? 0.35 : 0.14),
                        style: StrokeStyle(
                            lineWidth: isSelected ? 1.8 : 1.0,
                            dash: isSelected ? [] : [4, 3]
                        )
                    )
            )
            .shadow(color: isSelected ? Color.accentColor.opacity(0.30) : .clear, radius: 6)
        }
        .buttonStyle(.plain)
        .onHover { hovering in
            if hovering {
                hoverState.hoveredCorner = corner
                onHoverTrigger?(previewMode.makeTrigger(corner: corner))
            } else if hoverState.hoveredCorner == corner {
                hoverState.hoveredCorner = nil
                onHoverTrigger?(nil)
            }
        }
    }

    @ViewBuilder
    private func fingerGlyph(isSelected: Bool, isAnimating: Bool, phase: Double) -> some View {
        let tint: Color = (isSelected || isAnimating) ? .white : .white.opacity(0.45)
        let rippleActive = isAnimating && phase >= 0.18 && phase <= 0.76
        let ru = rippleActive ? (phase - 0.18) / 0.58 : 0.0
        let tapDown = isAnimating && phase >= 0.16 && phase <= 0.48
        let dotScale: CGFloat = isAnimating ? (tapDown ? 0.88 : 1.06) : 1.0

        switch previewMode {
        case .physicalClick:
            ZStack {
                if rippleActive {
                    Circle()
                        .strokeBorder(Color.cyan.opacity((1.0 - ru) * 0.9), lineWidth: 1.5)
                        .frame(width: CGFloat(12 + ru * 14), height: CGFloat(12 + ru * 14))
                }
                Circle()
                    .strokeBorder(tint.opacity(0.75), lineWidth: 1.4)
                    .frame(width: 15, height: 15)
                Circle()
                    .fill(tint)
                    .frame(width: 7, height: 7)
                    .scaleEffect(dotScale)
            }
            .frame(width: 24, height: 20)
        case .oneFingerTap:
            ZStack {
                if rippleActive {
                    Circle()
                        .strokeBorder(Color.cyan.opacity((1.0 - ru) * 0.9), lineWidth: 1.4)
                        .frame(width: CGFloat(10 + ru * 14), height: CGFloat(10 + ru * 14))
                }
                Circle()
                    .fill(tint)
                    .frame(width: 9, height: 9)
                    .scaleEffect(dotScale)
                    .opacity(isAnimating ? (tapDown ? 1.0 : 0.45) : 0.65)
            }
            .frame(width: 24, height: 20)
        case .threeFingerTap:
            ZStack {
                if rippleActive {
                    Circle()
                        .strokeBorder(Color.cyan.opacity((1.0 - ru) * 0.85), lineWidth: 1.3)
                        .frame(width: CGFloat(16 + ru * 12), height: CGFloat(16 + ru * 12))
                }
                HStack(spacing: 3) {
                    Circle().fill(tint).frame(width: 5.5, height: 5.5)
                    Circle().fill(tint).frame(width: 6.5, height: 6.5).offset(y: -2)
                    Circle().fill(tint).frame(width: 5.5, height: 5.5)
                }
                .scaleEffect(dotScale)
                .opacity(isAnimating ? (tapDown ? 1.0 : 0.45) : 0.65)
            }
            .frame(width: 28, height: 20)
        }
    }
}
