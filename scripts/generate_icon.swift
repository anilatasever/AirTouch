#!/usr/bin/env swift
import AppKit
import CoreGraphics
import Foundation

func makeSquirclePath(in rect: CGRect, radius: CGFloat) -> CGPath {
    CGPath(roundedRect: rect, cornerWidth: radius, cornerHeight: radius, transform: nil)
}

func renderIcon(pixelSize: Int) -> NSBitmapImageRep {
    let s = CGFloat(pixelSize)
    let rep = NSBitmapImageRep(
        bitmapDataPlanes: nil,
        pixelsWide: pixelSize,
        pixelsHigh: pixelSize,
        bitsPerSample: 8,
        samplesPerPixel: 4,
        hasAlpha: true,
        isPlanar: false,
        colorSpaceName: .deviceRGB,
        bytesPerRow: 0,
        bitsPerPixel: 0
    )!
    rep.size = NSSize(width: s, height: s)

    NSGraphicsContext.saveGraphicsState()
    let nsCtx = NSGraphicsContext(bitmapImageRep: rep)!
    NSGraphicsContext.current = nsCtx
    let ctx = nsCtx.cgContext
    ctx.interpolationQuality = .high
    ctx.setAllowsAntialiasing(true)
    ctx.setShouldAntialias(true)

    let cs = CGColorSpaceCreateDeviceRGB()

    // macOS HIG standard ~9.5% inset so icon visually aligns with Finder / System Settings
    let inset = s * 0.095
    let cardRect = CGRect(x: inset, y: inset, width: s - inset * 2, height: s - inset * 2)
    let cornerRadius = cardRect.width * 0.225
    let cardPath = makeSquirclePath(in: cardRect, radius: cornerRadius)

    // Soft ambient drop shadow
    ctx.saveGState()
    ctx.setShadow(
        offset: CGSize(width: 0, height: -s * 0.018),
        blur: s * 0.040,
        color: CGColor(colorSpace: cs, components: [0.0, 0.0, 0.0, 0.42])
    )
    ctx.addPath(cardPath)
    ctx.setFillColor(CGColor(colorSpace: cs, components: [0.06, 0.08, 0.13, 1.0])!)
    ctx.fillPath()
    ctx.restoreGState()

    // Clipped icon body
    ctx.saveGState()
    ctx.addPath(cardPath)
    ctx.clip()

    // Deep Space-Black to Midnight-Sapphire anodized metallic gradient
    let bgColors = [
        CGColor(colorSpace: cs, components: [0.14, 0.19, 0.30, 1.0])!,
        CGColor(colorSpace: cs, components: [0.07, 0.10, 0.19, 1.0])!,
        CGColor(colorSpace: cs, components: [0.04, 0.05, 0.11, 1.0])!
    ] as CFArray
    let bgGrad = CGGradient(colorsSpace: cs, colors: bgColors, locations: [0.0, 0.52, 1.0])!
    ctx.drawLinearGradient(
        bgGrad,
        start: CGPoint(x: cardRect.midX, y: cardRect.maxY),
        end: CGPoint(x: cardRect.midX, y: cardRect.minY),
        options: [.drawsBeforeStartLocation, .drawsAfterEndLocation]
    )

    // Ambient luminous cyan-indigo radial glow centered behind gesture constellation
    let glowCenter = CGPoint(x: cardRect.midX, y: cardRect.midY + cardRect.height * 0.03)
    let glowColors = [
        CGColor(colorSpace: cs, components: [0.18, 0.72, 1.00, 0.36])!,
        CGColor(colorSpace: cs, components: [0.24, 0.46, 0.98, 0.14])!,
        CGColor(colorSpace: cs, components: [0.10, 0.18, 0.38, 0.00])!
    ] as CFArray
    let glowGrad = CGGradient(colorsSpace: cs, colors: glowColors, locations: [0.0, 0.48, 1.0])!
    ctx.drawRadialGradient(
        glowGrad,
        startCenter: glowCenter,
        startRadius: 0,
        endCenter: glowCenter,
        endRadius: cardRect.width * 0.56,
        options: [.drawsBeforeStartLocation, .drawsAfterEndLocation]
    )

    // Recessed inner glass trackpad bezel (wide trackpad aspect ratio)
    let padInsetX = cardRect.width * 0.095
    let padInsetY = cardRect.height * 0.145
    let padRect = CGRect(
        x: cardRect.minX + padInsetX,
        y: cardRect.minY + padInsetY,
        width: cardRect.width - padInsetX * 2,
        height: cardRect.height - padInsetY * 2
    )
    let padRadius = padRect.width * 0.13
    let padPath = makeSquirclePath(in: padRect, radius: padRadius)

    ctx.saveGState()
    ctx.addPath(padPath)
    ctx.setFillColor(CGColor(colorSpace: cs, components: [1.0, 1.0, 1.0, 0.05])!)
    ctx.fillPath()
    ctx.addPath(padPath)
    ctx.setStrokeColor(CGColor(colorSpace: cs, components: [0.60, 0.84, 1.0, 0.28])!)
    ctx.setLineWidth(max(1.0, s * 0.009))
    ctx.strokePath()
    ctx.restoreGState()

    // Concentric subtle touch ripple waves
    let ringCenter = CGPoint(x: padRect.midX, y: padRect.midY)
    for (radiusMul, alpha) in [(0.35, 0.16), (0.24, 0.28)] as [(CGFloat, CGFloat)] {
        let r = padRect.width * radiusMul
        let ringRect = CGRect(x: ringCenter.x - r, y: ringCenter.y - r, width: r * 2, height: r * 2)
        ctx.setStrokeColor(CGColor(colorSpace: cs, components: [0.36, 0.84, 1.0, alpha])!)
        ctx.setLineWidth(max(1.0, s * 0.0075))
        ctx.strokeEllipse(in: ringRect)
    }

    // Three-finger multitouch constellation (sleek natural arc like an actual 3-finger hand gesture)
    let touchPoints: [(x: CGFloat, y: CGFloat, radius: CGFloat, accent: [CGFloat])] = [
        (padRect.minX + padRect.width * 0.26, padRect.minY + padRect.height * 0.44, padRect.width * 0.105, [0.18, 0.78, 1.00]),
        (padRect.minX + padRect.width * 0.50, padRect.minY + padRect.height * 0.63, padRect.width * 0.122, [0.32, 0.88, 1.00]),
        (padRect.minX + padRect.width * 0.74, padRect.minY + padRect.height * 0.44, padRect.width * 0.105, [0.46, 0.62, 1.00])
    ]

    // Luminous gesture arc connecting the three touch points
    let arcPath = CGMutablePath()
    arcPath.move(to: CGPoint(x: touchPoints[0].x, y: touchPoints[0].y))
    arcPath.addQuadCurve(
        to: CGPoint(x: touchPoints[2].x, y: touchPoints[2].y),
        control: CGPoint(x: touchPoints[1].x, y: touchPoints[1].y + padRect.height * 0.19)
    )
    ctx.saveGState()
    ctx.addPath(arcPath)
    ctx.setStrokeColor(CGColor(colorSpace: cs, components: [0.45, 0.86, 1.0, 0.40])!)
    ctx.setLineWidth(max(1.2, s * 0.013))
    ctx.setLineCap(.round)
    ctx.strokePath()
    ctx.restoreGState()

    // Draw each luminous fingertip contact node (outer halo + smooth specular glass orb + crisp rim)
    for pt in touchPoints {
        let center = CGPoint(x: pt.x, y: pt.y)

        let haloColors = [
            CGColor(colorSpace: cs, components: [pt.accent[0], pt.accent[1], pt.accent[2], 0.58])!,
            CGColor(colorSpace: cs, components: [pt.accent[0], pt.accent[1], pt.accent[2], 0.00])!
        ] as CFArray
        let haloGrad = CGGradient(colorsSpace: cs, colors: haloColors, locations: [0.0, 1.0])!
        ctx.drawRadialGradient(
            haloGrad,
            startCenter: center,
            startRadius: 0,
            endCenter: center,
            endRadius: pt.radius * 1.95,
            options: [.drawsBeforeStartLocation, .drawsAfterEndLocation]
        )

        let orbRect = CGRect(x: center.x - pt.radius, y: center.y - pt.radius, width: pt.radius * 2, height: pt.radius * 2)
        ctx.saveGState()
        ctx.addEllipse(in: orbRect)
        ctx.clip()
        let orbColors = [
            CGColor(colorSpace: cs, components: [0.96, 0.99, 1.00, 1.0])!,
            CGColor(colorSpace: cs, components: [pt.accent[0], pt.accent[1], pt.accent[2], 1.0])!,
            CGColor(colorSpace: cs, components: [pt.accent[0] * 0.45, pt.accent[1] * 0.55, pt.accent[2] * 0.90, 1.0])!
        ] as CFArray
        let orbGrad = CGGradient(colorsSpace: cs, colors: orbColors, locations: [0.0, 0.50, 1.0])!
        ctx.drawRadialGradient(
            orbGrad,
            startCenter: CGPoint(x: center.x - pt.radius * 0.28, y: center.y + pt.radius * 0.30),
            startRadius: 0,
            endCenter: center,
            endRadius: pt.radius * 1.15,
            options: [.drawsBeforeStartLocation, .drawsAfterEndLocation]
        )
        ctx.restoreGState()

        ctx.setStrokeColor(CGColor(colorSpace: cs, components: [1.0, 1.0, 1.0, 0.72])!)
        ctx.setLineWidth(max(0.8, s * 0.006))
        ctx.strokeEllipse(in: orbRect)
    }

    // Subtle top glass specular reflection across upper squircle
    let glossRect = CGRect(
        x: cardRect.minX,
        y: cardRect.minY + cardRect.height * 0.56,
        width: cardRect.width,
        height: cardRect.height * 0.44
    )
    let glossColors = [
        CGColor(colorSpace: cs, components: [1.0, 1.0, 1.0, 0.12])!,
        CGColor(colorSpace: cs, components: [1.0, 1.0, 1.0, 0.00])!
    ] as CFArray
    let glossGrad = CGGradient(colorsSpace: cs, colors: glossColors, locations: [0.0, 1.0])!
    ctx.drawLinearGradient(
        glossGrad,
        start: CGPoint(x: glossRect.midX, y: glossRect.maxY),
        end: CGPoint(x: glossRect.midX, y: glossRect.minY),
        options: []
    )

    ctx.restoreGState()

    // Crisp outer glass bezel stroke
    ctx.addPath(cardPath)
    ctx.setStrokeColor(CGColor(colorSpace: cs, components: [0.78, 0.90, 1.0, 0.30])!)
    ctx.setLineWidth(max(1.0, s * 0.008))
    ctx.strokePath()

    NSGraphicsContext.restoreGraphicsState()
    return rep
}

func appendUInt32BE(_ value: UInt32, to data: inout Data) {
    var be = value.bigEndian
    withUnsafeBytes(of: &be) { data.append(contentsOf: $0) }
}

func writeICNS(chunks: [(fourCC: String, png: Data)], to url: URL) throws {
    var body = Data()
    for chunk in chunks {
        let codeBytes = Array(chunk.fourCC.utf8)
        precondition(codeBytes.count == 4)
        body.append(contentsOf: codeBytes)
        appendUInt32BE(UInt32(8 + chunk.png.count), to: &body)
        body.append(chunk.png)
    }
    var fileData = Data()
    fileData.append(contentsOf: Array("icns".utf8))
    appendUInt32BE(UInt32(8 + body.count), to: &fileData)
    fileData.append(body)
    try fileData.write(to: url, options: .atomic)
}

let args = CommandLine.arguments
guard args.count >= 2 else {
    fputs("Usage: generate_icon.swift <output-icns-path> [preview-png-path]\n", stderr)
    exit(2)
}

let outputICNS = URL(fileURLWithPath: args[1])
let previewPNG: URL? = args.count >= 3 ? URL(fileURLWithPath: args[2]) : nil

// Standard modern macOS PNG-backed ICNS icon types (1x & Retina 2x)
let icnsEntries: [(fourCC: String, px: Int)] = [
    ("icp4", 16),   // 16x16
    ("ic11", 32),   // 16x16@2x
    ("icp5", 32),   // 32x32
    ("ic12", 64),   // 32x32@2x
    ("ic07", 128),  // 128x128
    ("ic13", 256),  // 128x128@2x
    ("ic08", 256),  // 256x256
    ("ic14", 512),  // 256x256@2x
    ("ic09", 512),  // 512x512
    ("ic10", 1024)  // 512x512@2x
]

var renderedBySize: [Int: Data] = [:]
for px in Set(icnsEntries.map(\.px)).sorted() {
    let rep = renderIcon(pixelSize: px)
    guard let png = rep.representation(using: .png, properties: [:]) else {
        fputs("Failed encoding \(px)px PNG\n", stderr)
        exit(1)
    }
    renderedBySize[px] = png
    if px == 512, let previewPNG {
        try png.write(to: previewPNG, options: .atomic)
    }
}

let chunks = icnsEntries.map { (fourCC: $0.fourCC, png: renderedBySize[$0.px]!) }
try writeICNS(chunks: chunks, to: outputICNS)
print("Generated \(outputICNS.path) (\(chunks.count) representations)")
