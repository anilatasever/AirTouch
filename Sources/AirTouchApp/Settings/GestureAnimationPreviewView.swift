import AirTouchCore
import SwiftUI

/// Real-time 60fps interactive gesture tutorial animation previewing every Trackpad,
/// Magic Mouse, and Mouse/Modifier gesture right inside the Rule Studio.
/// Lives strictly inside the Editor sheet (0% CPU / memory overhead when closed).
struct GestureAnimationPreviewView: View {
    let trigger: GestureTrigger
    let requiredModifiers: KeyModifiers
    let isHoveringCandidate: Bool
    var isEmbeddedInDock: Bool = false

    var body: some View {
        HStack(spacing: 12) {
            TimelineView(.animation(minimumInterval: 1.0 / 60.0)) { timeline in
                let cycleDuration: Double = animationCycleDuration
                let phase = (timeline.date.timeIntervalSinceReferenceDate.truncatingRemainder(dividingBy: cycleDuration) + cycleDuration)
                    .truncatingRemainder(dividingBy: cycleDuration) / cycleDuration
                stageCanvas(phase: phase)
            }
            .frame(width: 132, height: 82)

            VStack(alignment: .leading, spacing: 4) {
                HStack(spacing: 6) {
                    Text(L10n.tr(isHoveringCandidate ? "editor.anim.badgeHover" : "editor.anim.badgeLive"))
                        .font(.system(size: 9.5, weight: .bold, design: .rounded))
                        .foregroundStyle(isHoveringCandidate ? Color.accentColor : .secondary)
                        .padding(.horizontal, 6)
                        .padding(.vertical, 2)
                        .background(
                            (isHoveringCandidate ? Color.accentColor : Color.secondary).opacity(0.14),
                            in: Capsule()
                        )

                    if let modBadge = effectiveModifierBadge {
                        Text(modBadge)
                            .font(.system(size: 9.5, weight: .bold, design: .rounded))
                            .foregroundStyle(.white)
                            .padding(.horizontal, 5)
                            .padding(.vertical, 1.5)
                            .background(Color.accentColor, in: RoundedRectangle(cornerRadius: 4))
                    }

                    Spacer(minLength: 0)
                }

                Text(L10n.shortLabel(for: trigger))
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundStyle(.primary)
                    .lineLimit(1)

                Text(howToInstruction)
                    .font(.system(size: 11))
                    .foregroundStyle(.secondary)
                    .lineLimit(2)
                    .fixedSize(horizontal: false, vertical: true)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .padding(.horizontal, isEmbeddedInDock ? 4 : 10)
        .padding(.vertical, isEmbeddedInDock ? 2 : 8)
        .background(
            isEmbeddedInDock ? Color.clear : Color(nsColor: .windowBackgroundColor),
            in: RoundedRectangle(cornerRadius: 10)
        )
        .overlay(
            RoundedRectangle(cornerRadius: 10)
                .strokeBorder(
                    isEmbeddedInDock
                        ? Color.clear
                        : (isHoveringCandidate ? Color.accentColor.opacity(0.55) : Color.secondary.opacity(0.18)),
                    lineWidth: isEmbeddedInDock ? 0 : 1
                )
        )
    }

    private var animationCycleDuration: Double {
        switch trigger {
        case .trackpadHold:
            return 2.1
        case .trackpadSwipe, .magicMouseSwipe, .magicMouseThreeFingerSwipe,
             .trackpadPinch, .trackpadRotate:
            return 1.9
        default:
            return 1.75
        }
    }

    private var effectiveModifierBadge: String? {
        if case .modifierClick(let mod) = trigger {
            switch mod {
            case .fn: return "fn"
            case .control: return "⌃"
            case .option: return "⌥"
            case .command: return "⌘"
            }
        }
        if !requiredModifiers.isEmpty {
            return ShortcutFormatter.formatModifiers(requiredModifiers)
        }
        return nil
    }

    private var howToInstruction: String {
        let base: String
        switch trigger {
        case .trackpadTap(let f), .magicMouseTap(let f):
            base = L10n.format("editor.anim.tap", f)
        case .trackpadClick(let f), .magicMouseClick(let f):
            base = L10n.format("editor.anim.click", f)
        case .trackpadTipTap(let r, let side):
            base = L10n.format("editor.anim.tipTap", r, L10n.label(for: side).lowercased())
        case .magicMouseTipTap(let side):
            base = L10n.format("editor.anim.tipTap", 1, L10n.label(for: side).lowercased())
        case .trackpadSwipe(let f, let dir):
            base = L10n.format("editor.anim.swipe", f, L10n.label(for: dir).lowercased())
        case .magicMouseSwipe(let dir):
            base = L10n.format("editor.anim.swipe", 2, L10n.label(for: dir).lowercased())
        case .magicMouseThreeFingerSwipe(let dir):
            base = L10n.format("editor.anim.swipe", 3, L10n.label(for: dir).lowercased())
        case .trackpadPinch(let f, let dir):
            base = L10n.format(dir == .in ? "editor.anim.pinchIn" : "editor.anim.pinchOut", f)
        case .trackpadRotate(let f, let dir):
            base = L10n.format(dir == .clockwise ? "editor.anim.rotateCW" : "editor.anim.rotateCCW", f)
        case .trackpadHold(let f):
            base = L10n.format("editor.anim.hold", f)
        case .trackpadCornerClick(let c):
            base = L10n.format("editor.anim.cornerClick", L10n.label(for: c))
        case .trackpadCornerTap(let c, let f):
            base = L10n.format("editor.anim.cornerTap", L10n.label(for: c), f)
        case .magicMouseMiddleTap:
            base = L10n.tr("editor.anim.mmMiddleTap")
        case .magicMouseMiddleClick:
            base = L10n.tr("editor.anim.mmMiddleClick")
        case .mouseButton(let btn):
            base = L10n.format("editor.anim.mouseBtn", btn)
        case .modifierClick(let mod):
            return L10n.format("editor.anim.modClick", L10n.label(for: mod))
        }
        if !requiredModifiers.isEmpty {
            return L10n.format("editor.anim.withMods", ShortcutFormatter.formatModifiers(requiredModifiers), base)
        }
        return base
    }

    // MARK: - Animated Hardware + Finger Choreography

    @ViewBuilder
    private func stageCanvas(phase: Double) -> some View {
        let hasKeycap = (effectiveModifierBadge != nil)
        let pressScale: CGFloat = surfacePressScale(phase: phase)

        ZStack {
            Canvas { ctx, size in
                let padRect: CGRect
                if hasKeycap {
                    // Leave sleek left slot for animated held modifier keycap
                    let keyRect = CGRect(x: 4, y: (size.height - 24) / 2, width: 26, height: 24)
                    drawModifierKeycap(in: &ctx, rect: keyRect, phase: phase)
                    let deviceArea = CGRect(x: 36, y: 3, width: size.width - 39, height: size.height - 6)
                    padRect = deviceBounds(in: deviceArea)
                } else {
                    let deviceArea = CGRect(x: 4, y: 3, width: size.width - 8, height: size.height - 6)
                    padRect = deviceBounds(in: deviceArea)
                }

                // Apply subtle physical click surface depression when animating Force Click
                if pressScale < 0.999 {
                    ctx.translateBy(x: padRect.midX, y: padRect.midY)
                    ctx.scaleBy(x: pressScale, y: pressScale)
                    ctx.translateBy(x: -padRect.midX, y: -padRect.midY)
                }

                drawHardwareSurface(in: &ctx, rect: padRect, isPressed: pressScale < 0.99)
                drawGestureMotion(in: &ctx, rect: padRect, phase: phase)
            }
        }
    }

    private func deviceBounds(in area: CGRect) -> CGRect {
        switch trigger.deviceKind {
        case .trackpad:
            return area
        case .magicMouse, .mouse:
            let w = min(area.width, area.height * 0.68)
            return CGRect(x: area.midX - w / 2, y: area.minY, width: w, height: area.height)
        }
    }

    private func surfacePressScale(phase: Double) -> CGFloat {
        switch trigger {
        case .trackpadClick, .magicMouseClick, .magicMouseMiddleClick,
             .trackpadCornerClick, .modifierClick:
            if phase >= 0.22 && phase <= 0.56 {
                let u = sin(((phase - 0.22) / 0.34) * .pi)
                return CGFloat(1.0 - 0.045 * u)
            }
            return 1.0
        default:
            return 1.0
        }
    }

    private func drawModifierKeycap(in ctx: inout GraphicsContext, rect: CGRect, phase: Double) {
        let held = phase >= 0.06 && phase <= 0.84
        let depressedRect = held ? rect.offsetBy(dx: 0, dy: 1.0) : rect
        let bg = Path(roundedRect: depressedRect, cornerRadius: 5.5)
        ctx.fill(bg, with: .color(held ? Color.accentColor.opacity(0.85) : Color.secondary.opacity(0.22)))
        ctx.stroke(bg, with: .color(held ? Color.accentColor : Color.secondary.opacity(0.45)), lineWidth: 1.0)
        if let label = effectiveModifierBadge {
            let txt = Text(label)
                .font(.system(size: label.count > 2 ? 8 : 10.5, weight: .bold, design: .rounded))
                .foregroundStyle(held ? .white : .secondary)
            ctx.draw(txt, at: CGPoint(x: depressedRect.midX, y: depressedRect.midY), anchor: .center)
        }
    }

    private func drawHardwareSurface(in ctx: inout GraphicsContext, rect: CGRect, isPressed: Bool) {
        let cornerRadius: CGFloat = (trigger.deviceKind == .trackpad) ? 10 : (rect.width * 0.44)
        let shape = Path(roundedRect: rect, cornerRadius: cornerRadius)

        let gradient = Gradient(colors: [
            Color(red: 0.14, green: 0.16, blue: 0.22),
            Color(red: 0.07, green: 0.08, blue: 0.12)
        ])
        ctx.fill(
            shape,
            with: .linearGradient(
                gradient,
                startPoint: CGPoint(x: rect.midX, y: rect.minY),
                endPoint: CGPoint(x: rect.midX, y: rect.maxY)
            )
        )
        ctx.stroke(
            shape,
            with: .color(isPressed ? Color.accentColor.opacity(0.85) : Color.white.opacity(0.20)),
            lineWidth: isPressed ? 1.6 : 1.1
        )

        switch trigger.deviceKind {
        case .trackpad:
            // Subtle top-edge hinge indicator showing keyboard side
            let barW = rect.width * 0.28
            let bar = Path(roundedRect: CGRect(x: rect.midX - barW / 2, y: rect.minY + 3.5, width: barW, height: 2), cornerRadius: 1)
            ctx.fill(bar, with: .color(.white.opacity(0.12)))

        case .magicMouse:
            // Subtle vertical middle strip guide for Magic Mouse middle gestures
            if trigger == .magicMouseMiddleTap || trigger == .magicMouseMiddleClick {
                let strip = CGRect(x: rect.midX - 6, y: rect.minY + 12, width: 12, height: rect.height * 0.45)
                ctx.fill(Path(roundedRect: strip, cornerRadius: 4), with: .color(Color.accentColor.opacity(0.18)))
                ctx.stroke(
                    Path(roundedRect: strip, cornerRadius: 4),
                    with: .color(Color.accentColor.opacity(0.45)),
                    style: StrokeStyle(lineWidth: 0.8, dash: [2.5, 2])
                )
            } else {
                var seam = Path()
                seam.move(to: CGPoint(x: rect.minX + 6, y: rect.minY + rect.height * 0.42))
                seam.addLine(to: CGPoint(x: rect.maxX - 6, y: rect.minY + rect.height * 0.42))
                ctx.stroke(seam, with: .color(.white.opacity(0.08)), lineWidth: 0.8)
            }

        case .mouse:
            // Standard mouse split + wheel + side thumb buttons (4 & 5)
            var horiz = Path()
            horiz.move(to: CGPoint(x: rect.minX + 3, y: rect.minY + rect.height * 0.38))
            horiz.addLine(to: CGPoint(x: rect.maxX - 3, y: rect.minY + rect.height * 0.38))
            ctx.stroke(horiz, with: .color(.white.opacity(0.16)), lineWidth: 0.8)

            var vert = Path()
            vert.move(to: CGPoint(x: rect.midX, y: rect.minY + 3))
            vert.addLine(to: CGPoint(x: rect.midX, y: rect.minY + rect.height * 0.38))
            ctx.stroke(vert, with: .color(.white.opacity(0.16)), lineWidth: 0.8)

            let wheel = CGRect(x: rect.midX - 3.5, y: rect.minY + 9, width: 7, height: 14)
            ctx.fill(Path(roundedRect: wheel, cornerRadius: 3), with: .color(.white.opacity(0.20)))

            // Side Back (4) & Forward (5) thumb buttons on left edge
            let sideFwd = CGRect(x: rect.minX - 2.5, y: rect.minY + rect.height * 0.42, width: 4.5, height: 11)
            let sideBack = CGRect(x: rect.minX - 2.5, y: rect.minY + rect.height * 0.58, width: 4.5, height: 11)
            ctx.fill(Path(roundedRect: sideFwd, cornerRadius: 2), with: .color(.white.opacity(0.24)))
            ctx.fill(Path(roundedRect: sideBack, cornerRadius: 2), with: .color(.white.opacity(0.24)))
        }
    }

    private func drawGestureMotion(in ctx: inout GraphicsContext, rect: CGRect, phase: Double) {
        switch trigger {
        case .trackpadTap(let f):
            let pts = fingerCluster(count: f, in: rect, spreadScale: 1.0)
            drawTapAnimation(in: &ctx, points: pts, phase: phase, isPhysicalClick: false)

        case .magicMouseTap(let f):
            let pts = fingerCluster(count: f, in: rect, spreadScale: 0.72, yBias: -0.10)
            drawTapAnimation(in: &ctx, points: pts, phase: phase, isPhysicalClick: false)

        case .magicMouseMiddleTap:
            let pt = CGPoint(x: rect.midX, y: rect.minY + rect.height * 0.34)
            drawTapAnimation(in: &ctx, points: [pt], phase: phase, isPhysicalClick: false)

        case .trackpadClick(let f):
            let pts = fingerCluster(count: f, in: rect, spreadScale: 1.0)
            drawTapAnimation(in: &ctx, points: pts, phase: phase, isPhysicalClick: true)

        case .magicMouseClick(let f):
            let pts = fingerCluster(count: f, in: rect, spreadScale: 0.72, yBias: -0.10)
            drawTapAnimation(in: &ctx, points: pts, phase: phase, isPhysicalClick: true)

        case .magicMouseMiddleClick:
            let pt = CGPoint(x: rect.midX, y: rect.minY + rect.height * 0.34)
            drawTapAnimation(in: &ctx, points: [pt], phase: phase, isPhysicalClick: true)

        case .trackpadTipTap(let resting, let side):
            drawTipTapAnimation(in: &ctx, rect: rect, restingCount: resting, side: side, phase: phase)

        case .magicMouseTipTap(let side):
            drawTipTapAnimation(in: &ctx, rect: rect, restingCount: 1, side: side, phase: phase)

        case .trackpadSwipe(let f, let dir):
            drawSwipeAnimation(in: &ctx, rect: rect, count: f, direction: dir, phase: phase)

        case .magicMouseSwipe(let dir):
            drawSwipeAnimation(in: &ctx, rect: rect, count: 2, direction: dir, phase: phase)

        case .magicMouseThreeFingerSwipe(let dir):
            drawSwipeAnimation(in: &ctx, rect: rect, count: 3, direction: dir, phase: phase)

        case .trackpadPinch(let f, let dir):
            drawPinchAnimation(in: &ctx, rect: rect, count: f, direction: dir, phase: phase)

        case .trackpadRotate(let f, let dir):
            drawRotateAnimation(in: &ctx, rect: rect, count: f, direction: dir, phase: phase)

        case .trackpadHold(let f):
            let pts = fingerCluster(count: f, in: rect, spreadScale: 1.0)
            drawHoldAnimation(in: &ctx, rect: rect, points: pts, phase: phase)

        case .trackpadCornerClick(let corner):
            drawCornerAnimation(in: &ctx, rect: rect, corner: corner, fingers: 1, isPhysicalClick: true, phase: phase)

        case .trackpadCornerTap(let corner, let fingers):
            drawCornerAnimation(in: &ctx, rect: rect, corner: corner, fingers: fingers, isPhysicalClick: false, phase: phase)

        case .mouseButton(let btn):
            drawMouseButtonAnimation(in: &ctx, rect: rect, button: btn, phase: phase)

        case .modifierClick:
            drawModifierClickAnimation(in: &ctx, rect: rect, phase: phase)
        }
    }

    // MARK: - Individual Choreographies

    private func drawTapAnimation(
        in ctx: inout GraphicsContext,
        points: [CGPoint],
        phase: Double,
        isPhysicalClick: Bool
    ) {
        // Touch down around 0.16..0.48 (tap) or 0.14..0.60 (physical click)
        let downStart = 0.14
        let downEnd = isPhysicalClick ? 0.58 : 0.44
        let rippleStart = isPhysicalClick ? 0.22 : 0.18
        let rippleEnd = isPhysicalClick ? 0.78 : 0.68

        let fingerAlpha: Double
        let fingerScale: CGFloat
        if phase < downStart {
            let u = smoothstep(phase / downStart)
            fingerAlpha = 0.15 + 0.55 * u
            fingerScale = CGFloat(1.18 - 0.18 * u)
        } else if phase <= downEnd {
            fingerAlpha = 1.0
            fingerScale = isPhysicalClick ? 0.90 : 0.96
        } else if phase <= downEnd + 0.16 {
            let u = smoothstep((phase - downEnd) / 0.16)
            fingerAlpha = 1.0 - 0.85 * u
            fingerScale = CGFloat(1.0 + 0.16 * u)
        } else {
            fingerAlpha = 0.15
            fingerScale = 1.16
        }

        for pt in points {
            if phase >= rippleStart && phase <= rippleEnd {
                let ru = (phase - rippleStart) / (rippleEnd - rippleStart)
                let radius = CGFloat(5.5 + ru * (isPhysicalClick ? 15.0 : 12.0))
                let ring = Path(ellipseIn: CGRect(x: pt.x - radius, y: pt.y - radius, width: radius * 2, height: radius * 2))
                ctx.stroke(ring, with: .color(Color.cyan.opacity((1.0 - ru) * 0.85)), lineWidth: isPhysicalClick ? 1.8 : 1.3)
                if isPhysicalClick && ru > 0.18 {
                    let r2 = CGFloat(4.0 + (ru - 0.18) * 12.0)
                    let ring2 = Path(ellipseIn: CGRect(x: pt.x - r2, y: pt.y - r2, width: r2 * 2, height: r2 * 2))
                    ctx.stroke(ring2, with: .color(Color.accentColor.opacity((1.0 - ru) * 0.70)), lineWidth: 1.2)
                }
            }
            drawFingerDot(in: &ctx, at: pt, radius: 5.2 * fingerScale, color: isPhysicalClick ? Color.accentColor : .cyan, opacity: fingerAlpha)
        }
    }

    private func drawTipTapAnimation(
        in ctx: inout GraphicsContext,
        rect: CGRect,
        restingCount: Int,
        side: TipTapSide,
        phase: Double
    ) {
        let shiftX: CGFloat = (side == .right) ? -rect.width * 0.11 : rect.width * 0.11
        let restingSpacing: CGFloat = min(13.0, rect.width * 0.16)
        let startX = rect.midX + shiftX - restingSpacing * CGFloat(restingCount - 1) / 2
        let baseY = rect.midY + 3

        // 1. Anchored resting finger(s) stay steadily glowing green/mint with anchor rings
        for i in 0..<restingCount {
            let rx = startX + CGFloat(i) * restingSpacing
            let ry = baseY - (restingCount >= 2 && i == restingCount / 2 ? 3.0 : 0.0)
            let pt = CGPoint(x: rx, y: ry)
            let halo = Path(ellipseIn: CGRect(x: pt.x - 8, y: pt.y - 8, width: 16, height: 16))
            ctx.stroke(halo, with: .color(Color.green.opacity(0.45)), lineWidth: 1.0)
            drawFingerDot(in: &ctx, at: pt, radius: 4.8, color: .green, opacity: 0.95)
        }

        // 2. Tapping finger on left or right taps briskly twice in the cycle
        let tapOffset: CGFloat = (restingSpacing * CGFloat(restingCount) / 2) + max(12.0, rect.width * 0.15)
        let tapX = rect.midX + shiftX + (side == .right ? tapOffset : -tapOffset)
        let tapPt = CGPoint(x: min(max(tapX, rect.minX + 12), rect.maxX - 12), y: baseY + 1)

        // Sub-cycle tap around 0.22..0.68
        let tapDown = phase >= 0.22 && phase <= 0.44
        let tapAlpha: Double = tapDown ? 1.0 : (phase < 0.22 ? 0.30 : (phase <= 0.58 ? 0.30 : 0.20))
        if phase >= 0.24 && phase <= 0.72 {
            let ru = (phase - 0.24) / 0.48
            let rad = CGFloat(5.0 + ru * 11.5)
            let ring = Path(ellipseIn: CGRect(x: tapPt.x - rad, y: tapPt.y - rad, width: rad * 2, height: rad * 2))
            ctx.stroke(ring, with: .color(Color.cyan.opacity((1.0 - ru) * 0.9)), lineWidth: 1.5)
        }
        drawFingerDot(in: &ctx, at: tapPt, radius: tapDown ? 4.8 : 5.4, color: .cyan, opacity: tapAlpha)
    }

    private func drawSwipeAnimation(
        in ctx: inout GraphicsContext,
        rect: CGRect,
        count: Int,
        direction: SwipeDirection,
        phase: Double
    ) {
        let dxTotal: CGFloat
        let dyTotal: CGFloat
        let travelX = rect.width * 0.38
        let travelY = rect.height * 0.38
        switch direction {
        case .left:  dxTotal = -travelX; dyTotal = 0
        case .right: dxTotal = travelX;  dyTotal = 0
        case .up:    dxTotal = 0;        dyTotal = -travelY
        case .down:  dxTotal = 0;        dyTotal = travelY
        }

        let startOffset = CGPoint(x: -dxTotal * 0.52, y: -dyTotal * 0.52)
        let moveU: Double
        let alpha: Double
        if phase < 0.14 {
            moveU = 0
            alpha = smoothstep(phase / 0.14)
        } else if phase <= 0.70 {
            moveU = smoothstep((phase - 0.14) / 0.56)
            alpha = 1.0
        } else if phase <= 0.86 {
            moveU = 1.0
            alpha = 1.0 - smoothstep((phase - 0.70) / 0.16)
        } else {
            moveU = 1.0
            alpha = 0.0
        }

        let basePts = fingerCluster(count: count, in: rect, spreadScale: trigger.deviceKind == .magicMouse ? 0.62 : 0.78)
        for pt in basePts {
            let p0 = CGPoint(x: pt.x + startOffset.x, y: pt.y + startOffset.y)
            let cur = CGPoint(x: p0.x + dxTotal * CGFloat(moveU), y: p0.y + dyTotal * CGFloat(moveU))
            if moveU > 0.04 && alpha > 0.05 {
                var trail = Path()
                trail.move(to: p0)
                trail.addLine(to: cur)
                ctx.stroke(
                    trail,
                    with: .linearGradient(
                        Gradient(colors: [Color.cyan.opacity(0.0), Color.cyan.opacity(0.55 * alpha)]),
                        startPoint: p0,
                        endPoint: cur
                    ),
                    style: StrokeStyle(lineWidth: 4.5, lineCap: .round)
                )
            }
            if alpha > 0.02 {
                drawFingerDot(in: &ctx, at: cur, radius: 4.6, color: .cyan, opacity: alpha)
            }
        }
    }

    private func drawPinchAnimation(
        in ctx: inout GraphicsContext,
        rect: CGRect,
        count: Int,
        direction: PinchDirection,
        phase: Double
    ) {
        let u: Double
        let alpha: Double
        if phase < 0.14 {
            u = 0
            alpha = smoothstep(phase / 0.14)
        } else if phase <= 0.70 {
            u = smoothstep((phase - 0.14) / 0.56)
            alpha = 1.0
        } else if phase <= 0.86 {
            u = 1.0
            alpha = 1.0 - smoothstep((phase - 0.70) / 0.16)
        } else {
            u = 1.0
            alpha = 0.0
        }

        let outerR = min(rect.width, rect.height) * 0.34
        let innerR = min(rect.width, rect.height) * 0.11
        let startR = (direction == .in) ? outerR : innerR
        let endR = (direction == .in) ? innerR : outerR
        let curR = startR + (endR - startR) * CGFloat(u)
        let center = CGPoint(x: rect.midX, y: rect.midY + 2)

        if alpha > 0.05 {
            let guide = Path(ellipseIn: CGRect(x: center.x - curR, y: center.y - curR, width: curR * 2, height: curR * 2))
            ctx.stroke(
                guide,
                with: .color(Color.cyan.opacity(0.28 * alpha)),
                style: StrokeStyle(lineWidth: 1.0, dash: [3, 2.5])
            )
        }

        let angles = radialFingerAngles(count: count)
        for angle in angles {
            let p0 = CGPoint(x: center.x + cos(angle) * startR, y: center.y + sin(angle) * startR)
            let cur = CGPoint(x: center.x + cos(angle) * curR, y: center.y + sin(angle) * curR)
            if u > 0.04 && alpha > 0.05 {
                var trail = Path()
                trail.move(to: p0)
                trail.addLine(to: cur)
                ctx.stroke(
                    trail,
                    with: .color(Color.cyan.opacity(0.40 * alpha)),
                    style: StrokeStyle(lineWidth: 3.0, lineCap: .round)
                )
            }
            if alpha > 0.02 {
                drawFingerDot(in: &ctx, at: cur, radius: 4.5, color: .cyan, opacity: alpha)
            }
        }
    }

    private func drawRotateAnimation(
        in ctx: inout GraphicsContext,
        rect: CGRect,
        count: Int,
        direction: RotateDirection,
        phase: Double
    ) {
        let u: Double
        let alpha: Double
        if phase < 0.14 {
            u = 0
            alpha = smoothstep(phase / 0.14)
        } else if phase <= 0.72 {
            u = smoothstep((phase - 0.14) / 0.58)
            alpha = 1.0
        } else if phase <= 0.88 {
            u = 1.0
            alpha = 1.0 - smoothstep((phase - 0.72) / 0.16)
        } else {
            u = 1.0
            alpha = 0.0
        }

        let center = CGPoint(x: rect.midX, y: rect.midY + 2)
        let r = min(rect.width, rect.height) * 0.28
        // SwiftUI Canvas y grows downward, so positive angle = clockwise on screen!
        let sweep: CGFloat = (direction == .clockwise ? 1.0 : -1.0) * (.pi * 0.36)
        let deltaAngle = sweep * CGFloat(u)

        let angles = radialFingerAngles(count: count)
        for baseAngle in angles {
            if u > 0.04 && alpha > 0.05 {
                var arc = Path()
                arc.addArc(
                    center: center,
                    radius: r,
                    startAngle: .radians(Double(baseAngle)),
                    endAngle: .radians(Double(baseAngle + deltaAngle)),
                    clockwise: direction == .counterClockwise
                )
                ctx.stroke(
                    arc,
                    with: .color(Color.cyan.opacity(0.45 * alpha)),
                    style: StrokeStyle(lineWidth: 3.0, lineCap: .round)
                )
            }
            let a = baseAngle + deltaAngle
            let pt = CGPoint(x: center.x + cos(a) * r, y: center.y + sin(a) * r)
            if alpha > 0.02 {
                drawFingerDot(in: &ctx, at: pt, radius: 4.6, color: .cyan, opacity: alpha)
            }
        }
    }

    private func drawHoldAnimation(
        in ctx: inout GraphicsContext,
        rect: CGRect,
        points: [CGPoint],
        phase: Double
    ) {
        let alpha: Double
        let progress: Double
        let completed: Bool
        if phase < 0.12 {
            alpha = smoothstep(phase / 0.12)
            progress = 0
            completed = false
        } else if phase <= 0.72 {
            alpha = 1.0
            progress = (phase - 0.12) / 0.60
            completed = false
        } else if phase <= 0.88 {
            alpha = 1.0
            progress = 1.0
            completed = true
        } else {
            alpha = 1.0 - smoothstep((phase - 0.88) / 0.12)
            progress = 1.0
            completed = true
        }

        let center = CGPoint(x: rect.midX, y: rect.midY + 2)
        let ringR = min(rect.width, rect.height) * 0.36

        if progress > 0.01 && alpha > 0.05 {
            var track = Path()
            track.addArc(center: center, radius: ringR, startAngle: .degrees(0), endAngle: .degrees(360), clockwise: false)
            ctx.stroke(track, with: .color(.white.opacity(0.10 * alpha)), lineWidth: 2.2)

            var arc = Path()
            arc.addArc(
                center: center,
                radius: ringR,
                startAngle: .degrees(-90),
                endAngle: .degrees(-90 + 360.0 * progress),
                clockwise: false
            )
            ctx.stroke(
                arc,
                with: .color((completed ? Color.green : Color.cyan).opacity(0.90 * alpha)),
                style: StrokeStyle(lineWidth: 2.4, lineCap: .round)
            )
        }

        for pt in points where alpha > 0.02 {
            drawFingerDot(in: &ctx, at: pt, radius: 4.5, color: completed ? .green : .cyan, opacity: alpha)
        }
    }

    private func drawCornerAnimation(
        in ctx: inout GraphicsContext,
        rect: CGRect,
        corner: CornerRegion,
        fingers: Int,
        isPhysicalClick: Bool,
        phase: Double
    ) {
        let cw = rect.width * 0.34
        let ch = rect.height * 0.38
        let cRect: CGRect
        switch corner {
        case .topLeft:     cRect = CGRect(x: rect.minX + 4, y: rect.minY + 4, width: cw, height: ch)
        case .topRight:    cRect = CGRect(x: rect.maxX - cw - 4, y: rect.minY + 4, width: cw, height: ch)
        case .bottomLeft:  cRect = CGRect(x: rect.minX + 4, y: rect.maxY - ch - 4, width: cw, height: ch)
        case .bottomRight: cRect = CGRect(x: rect.maxX - cw - 4, y: rect.maxY - ch - 4, width: cw, height: ch)
        }

        let box = Path(roundedRect: cRect, cornerRadius: 6)
        ctx.fill(box, with: .color(Color.accentColor.opacity(0.24)))
        ctx.stroke(box, with: .color(Color.accentColor.opacity(0.75)), lineWidth: 1.1)

        let pts: [CGPoint]
        if fingers == 3 {
            pts = [
                CGPoint(x: cRect.midX - 7, y: cRect.midY + 2),
                CGPoint(x: cRect.midX, y: cRect.midY - 3),
                CGPoint(x: cRect.midX + 7, y: cRect.midY + 2)
            ]
        } else {
            pts = [CGPoint(x: cRect.midX, y: cRect.midY)]
        }
        drawTapAnimation(in: &ctx, points: pts, phase: phase, isPhysicalClick: isPhysicalClick)
    }

    private func drawMouseButtonAnimation(
        in ctx: inout GraphicsContext,
        rect: CGRect,
        button: Int,
        phase: Double
    ) {
        let pressed = phase >= 0.20 && phase <= 0.56
        let targetRect: CGRect
        switch button {
        case 3: // Middle wheel
            targetRect = CGRect(x: rect.midX - 4, y: rect.minY + 8, width: 8, height: 16)
        case 4: // Side Back (lower left)
            targetRect = CGRect(x: rect.minX - 3, y: rect.minY + rect.height * 0.57, width: 6, height: 13)
        default: // Button 5: Side Forward (upper left)
            targetRect = CGRect(x: rect.minX - 3, y: rect.minY + rect.height * 0.41, width: 6, height: 13)
        }

        let shape = Path(roundedRect: targetRect, cornerRadius: 3)
        ctx.fill(shape, with: .color(pressed ? Color.cyan : Color.accentColor.opacity(0.65)))

        if phase >= 0.22 && phase <= 0.78 {
            let ru = (phase - 0.22) / 0.56
            let rad = CGFloat(5.0 + ru * 11.0)
            let pt = CGPoint(x: targetRect.midX, y: targetRect.midY)
            let ring = Path(ellipseIn: CGRect(x: pt.x - rad, y: pt.y - rad, width: rad * 2, height: rad * 2))
            ctx.stroke(ring, with: .color(Color.cyan.opacity((1.0 - ru) * 0.90)), lineWidth: 1.5)
        }
    }

    private func drawModifierClickAnimation(
        in ctx: inout GraphicsContext,
        rect: CGRect,
        phase: Double
    ) {
        let pressed = phase >= 0.22 && phase <= 0.56
        let leftBtnRect = CGRect(x: rect.minX + 3, y: rect.minY + 3, width: rect.width / 2 - 4, height: rect.height * 0.34)
        let leftShape = Path(roundedRect: leftBtnRect, cornerRadius: 8)
        ctx.fill(leftShape, with: .color(Color.accentColor.opacity(pressed ? 0.55 : 0.20)))
        let pt = CGPoint(x: leftBtnRect.midX, y: leftBtnRect.midY + 2)
        drawTapAnimation(in: &ctx, points: [pt], phase: phase, isPhysicalClick: true)
    }

    // MARK: - Ergonomic Geometry Helpers

    private func fingerCluster(
        count: Int,
        in rect: CGRect,
        spreadScale: CGFloat,
        yBias: CGFloat = 0.02
    ) -> [CGPoint] {
        let cx = rect.midX
        let cy = rect.midY + rect.height * yBias
        let step = min(14.5, rect.width * 0.16) * spreadScale

        switch count {
        case 1:
            return [CGPoint(x: cx, y: cy)]
        case 2:
            return [
                CGPoint(x: cx - step * 0.58, y: cy + 1),
                CGPoint(x: cx + step * 0.58, y: cy - 1)
            ]
        case 3:
            return [
                CGPoint(x: cx - step, y: cy + 2),
                CGPoint(x: cx, y: cy - 3.5),
                CGPoint(x: cx + step, y: cy + 2)
            ]
        case 4:
            return [
                CGPoint(x: cx - step * 1.45, y: cy + 3),
                CGPoint(x: cx - step * 0.48, y: cy - 3),
                CGPoint(x: cx + step * 0.48, y: cy - 3),
                CGPoint(x: cx + step * 1.45, y: cy + 3)
            ]
        default: // 5 fingers with realistic lower-left thumb!
            return [
                CGPoint(x: cx - step * 1.75, y: cy + 10),
                CGPoint(x: cx - step * 0.90, y: cy - 2),
                CGPoint(x: cx, y: cy - 6),
                CGPoint(x: cx + step * 0.90, y: cy - 2),
                CGPoint(x: cx + step * 1.65, y: cy + 4)
            ]
        }
    }

    private func radialFingerAngles(count: Int) -> [CGFloat] {
        switch count {
        case 2:
            return [.pi * 0.78, -.pi * 0.22]
        case 3:
            return [.pi * 0.78, -.pi * 0.48, .pi * 0.08]
        case 4:
            return [.pi * 0.80, -.pi * 0.65, -.pi * 0.28, .pi * 0.12]
        default:
            return [.pi * 0.82, -.pi * 0.78, -.pi * 0.46, -.pi * 0.14, .pi * 0.18]
        }
    }

    private func drawFingerDot(
        in ctx: inout GraphicsContext,
        at pt: CGPoint,
        radius: CGFloat,
        color: Color,
        opacity: Double
    ) {
        let haloR = radius * 1.55
        let halo = Path(ellipseIn: CGRect(x: pt.x - haloR, y: pt.y - haloR, width: haloR * 2, height: haloR * 2))
        ctx.fill(halo, with: .color(color.opacity(0.26 * opacity)))

        let body = Path(ellipseIn: CGRect(x: pt.x - radius, y: pt.y - radius, width: radius * 2, height: radius * 2))
        ctx.fill(body, with: .color(color.opacity(0.88 * opacity)))
        ctx.stroke(body, with: .color(.white.opacity(0.75 * opacity)), lineWidth: 1.0)

        let coreR = radius * 0.36
        let core = Path(ellipseIn: CGRect(x: pt.x - coreR, y: pt.y - coreR, width: coreR * 2, height: coreR * 2))
        ctx.fill(core, with: .color(.white.opacity(0.90 * opacity)))
    }

    private func smoothstep(_ x: Double) -> Double {
        let c = min(max(x, 0.0), 1.0)
        return c * c * (3.0 - 2.0 * c)
    }
}
