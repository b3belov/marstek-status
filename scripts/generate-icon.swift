import AppKit
import CoreGraphics
import Foundation

struct IconSpec {
    let name: String
    let pixels: Int
}

func srgb(_ rgb: Int, alpha: CGFloat = 1.0) -> CGColor {
    let r = CGFloat((rgb >> 16) & 0xFF) / 255.0
    let g = CGFloat((rgb >> 8) & 0xFF) / 255.0
    let b = CGFloat(rgb & 0xFF) / 255.0
    return CGColor(colorSpace: CGColorSpace(name: CGColorSpace.sRGB)!, components: [r, g, b, alpha])!
}

/// Canonical macOS Big Sur / Sonoma / Sequoia continuous-corner squircle.
func makeAppleSquirclePath(in rect: CGRect) -> CGPath {
    let x = rect.minX
    let y = rect.minY
    let w = rect.width
    let h = rect.height
    let r = min(w, h) * 0.225
    let ext = r * 1.528665
    let c1 = r * 1.088493
    let c2 = r * 0.868407
    let c3 = r * 0.631494
    let c4 = r * 0.372824
    let c5 = r * 0.169060
    let c6 = r * 0.074911

    let p = CGMutablePath()
    p.move(to: CGPoint(x: x + ext, y: y + h))
    p.addLine(to: CGPoint(x: x + w - ext, y: y + h))
    p.addCurve(to: CGPoint(x: x + w - c3, y: y + h - c6),
               control1: CGPoint(x: x + w - c1, y: y + h),
               control2: CGPoint(x: x + w - c2, y: y + h))
    p.addCurve(to: CGPoint(x: x + w - c6, y: y + h - c3),
               control1: CGPoint(x: x + w - c4, y: y + h - c5),
               control2: CGPoint(x: x + w - c5, y: y + h - c4))
    p.addCurve(to: CGPoint(x: x + w, y: y + h - ext),
               control1: CGPoint(x: x + w, y: y + h - c2),
               control2: CGPoint(x: x + w, y: y + h - c1))

    p.addLine(to: CGPoint(x: x + w, y: y + ext))
    p.addCurve(to: CGPoint(x: x + w - c6, y: y + c3),
               control1: CGPoint(x: x + w, y: y + c1),
               control2: CGPoint(x: x + w, y: y + c2))
    p.addCurve(to: CGPoint(x: x + w - c3, y: y + c6),
               control1: CGPoint(x: x + w - c5, y: y + c4),
               control2: CGPoint(x: x + w - c4, y: y + c5))
    p.addCurve(to: CGPoint(x: x + w - ext, y: y),
               control1: CGPoint(x: x + w - c2, y: y),
               control2: CGPoint(x: x + w - c1, y: y))

    p.addLine(to: CGPoint(x: x + ext, y: y))
    p.addCurve(to: CGPoint(x: x + c3, y: y + c6),
               control1: CGPoint(x: x + c1, y: y),
               control2: CGPoint(x: x + c2, y: y))
    p.addCurve(to: CGPoint(x: x + c6, y: y + c3),
               control1: CGPoint(x: x + c4, y: y + c5),
               control2: CGPoint(x: x + c5, y: y + c4))
    p.addCurve(to: CGPoint(x: x, y: y + ext),
               control1: CGPoint(x: x, y: y + c2),
               control2: CGPoint(x: x, y: y + c1))

    p.addLine(to: CGPoint(x: x, y: y + h - ext))
    p.addCurve(to: CGPoint(x: x + c6, y: y + h - c3),
               control1: CGPoint(x: x, y: y + h - c1),
               control2: CGPoint(x: x, y: y + h - c2))
    p.addCurve(to: CGPoint(x: x + c3, y: y + h - c6),
               control1: CGPoint(x: x + c5, y: y + h - c4),
               control2: CGPoint(x: x + c4, y: y + h - c5))
    p.addCurve(to: CGPoint(x: x + ext, y: y + h),
               control1: CGPoint(x: x + c2, y: y + h),
               control2: CGPoint(x: x + c1, y: y + h))
    p.closeSubpath()
    return p
}

func roundedRect(_ x: CGFloat, _ y: CGFloat, _ w: CGFloat, _ h: CGFloat, _ radius: CGFloat) -> CGPath {
    CGPath(roundedRect: CGRect(x: x, y: y, width: w, height: h),
           cornerWidth: radius, cornerHeight: radius, transform: nil)
}

func drawLinearGradient(
    _ ctx: CGContext,
    in path: CGPath,
    colors: [CGColor],
    locations: [CGFloat],
    start: CGPoint,
    end: CGPoint
) {
    let cs = CGColorSpace(name: CGColorSpace.sRGB)!
    guard let gradient = CGGradient(colorsSpace: cs, colors: colors as CFArray, locations: locations) else { return }
    ctx.saveGState()
    ctx.addPath(path)
    ctx.clip()
    ctx.drawLinearGradient(gradient, start: start, end: end, options: [.drawsBeforeStartLocation, .drawsAfterEndLocation])
    ctx.restoreGState()
}

func renderIcon(pixels: Int) -> Data {
    let cs = CGColorSpace(name: CGColorSpace.sRGB)!
    guard let ctx = CGContext(
        data: nil,
        width: pixels,
        height: pixels,
        bitsPerComponent: 8,
        bytesPerRow: 0,
        space: cs,
        bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
    ) else {
        fatalError("Failed to create CGContext")
    }

    ctx.setAllowsAntialiasing(true)
    ctx.setShouldAntialias(true)
    ctx.interpolationQuality = .high

    let scale = CGFloat(pixels) / 1024.0
    ctx.scaleBy(x: scale, y: scale)

    // Canonical Apple HIG macOS icon tile: 824x824 centered in 1024x1024.
    let tileRect = CGRect(x: 100, y: 100, width: 824, height: 824)
    let tilePath = makeAppleSquirclePath(in: tileRect)

    // 1. Soft macOS Dock drop shadow beneath the tile.
    ctx.saveGState()
    ctx.setShadow(
        offset: CGSize(width: 0, height: -12 * scale),
        blur: 22 * scale,
        color: srgb(0x000000, alpha: 0.18)
    )
    ctx.addPath(tilePath)
    ctx.setFillColor(srgb(0xFFFFFF))
    ctx.fillPath()
    ctx.restoreGState()

    // 2. Clean white macOS tile with subtle top-lit depth.
    ctx.saveGState()
    ctx.addPath(tilePath)
    ctx.clip()
    if let bgGrad = CGGradient(
        colorsSpace: cs,
        colors: [srgb(0xFFFFFF), srgb(0xFAFAFC), srgb(0xF1F1F5)] as CFArray,
        locations: [0.0, 0.55, 1.0]
    ) {
        ctx.drawLinearGradient(
            bgGrad,
            start: CGPoint(x: 512, y: tileRect.maxY),
            end: CGPoint(x: 512, y: tileRect.minY),
            options: []
        )
    }

    // Subtle bright inner rim along the squircle edge.
    ctx.addPath(tilePath)
    ctx.setStrokeColor(srgb(0xFFFFFF, alpha: 0.92))
    ctx.setLineWidth(8)
    ctx.strokePath()
    ctx.restoreGState()

    // Hairline outer stroke so the white tile stays crisp on light backgrounds.
    ctx.saveGState()
    ctx.addPath(tilePath)
    ctx.setStrokeColor(srgb(0x000000, alpha: 0.08))
    ctx.setLineWidth(max(3.5, 1.0 / scale))
    ctx.strokePath()
    ctx.restoreGState()

    // 3. Sculpted Space-Gray battery capsule with glowing sky-blue energy cells.
    let bodyPath = roundedRect(200, 336, 566, 352, 86)
    let capPath = roundedRect(784, 444, 48, 136, 24)

    // Soft elevation drop shadow on the white tile.
    ctx.saveGState()
    ctx.addPath(tilePath)
    ctx.clip()
    ctx.setShadow(
        offset: CGSize(width: 0, height: -16 * scale),
        blur: 26 * scale,
        color: srgb(0x0F172A, alpha: 0.26)
    )
    ctx.addPath(bodyPath)
    ctx.setFillColor(srgb(0x32363F))
    ctx.fillPath()
    ctx.addPath(capPath)
    ctx.setFillColor(srgb(0x2F333C))
    ctx.fillPath()
    ctx.restoreGState()

    // Battery terminal cap.
    drawLinearGradient(
        ctx,
        in: capPath,
        colors: [srgb(0x5E6470), srgb(0x2F333C)],
        locations: [0.0, 1.0],
        start: CGPoint(x: 808, y: 580),
        end: CGPoint(x: 808, y: 444)
    )

    // Outer anodized graphite casing.
    drawLinearGradient(
        ctx,
        in: bodyPath,
        colors: [srgb(0x50555F), srgb(0x32363F), srgb(0x1D2026)],
        locations: [0.0, 0.5, 1.0],
        start: CGPoint(x: 483, y: 688),
        end: CGPoint(x: 483, y: 336)
    )
    ctx.saveGState()
    ctx.addPath(bodyPath)
    ctx.clip()
    ctx.addPath(bodyPath)
    ctx.setStrokeColor(srgb(0xFFFFFF, alpha: 0.32))
    ctx.setLineWidth(7)
    ctx.strokePath()
    ctx.restoreGState()

    // Inner recessed dark slate cavity.
    let cavityPath = roundedRect(236, 372, 494, 280, 56)
    drawLinearGradient(
        ctx,
        in: cavityPath,
        colors: [srgb(0x131720), srgb(0x1B2332)],
        locations: [0.0, 1.0],
        start: CGPoint(x: 483, y: 652),
        end: CGPoint(x: 483, y: 372)
    )

    // Four vertical energy cells (three luminous sky-blue charged, one standby).
    let cellWidth: CGFloat = 96
    let cellGap: CGFloat = 18
    let startX: CGFloat = 262
    for index in 0..<4 {
        let x = startX + CGFloat(index) * (cellWidth + cellGap)
        let cellPath = roundedRect(x, 398, cellWidth, 228, 30)
        if index < 3 {
            ctx.saveGState()
            ctx.setShadow(
                offset: .zero,
                blur: 16 * scale,
                color: srgb(0x38BDF8, alpha: 0.45)
            )
            ctx.addPath(cellPath)
            ctx.setFillColor(srgb(0x38BDF8))
            ctx.fillPath()
            ctx.restoreGState()

            drawLinearGradient(
                ctx,
                in: cellPath,
                colors: [srgb(0x7DD3FC), srgb(0x38BDF8), srgb(0x0284C7)],
                locations: [0.0, 0.52, 1.0],
                start: CGPoint(x: x, y: 626),
                end: CGPoint(x: x + cellWidth, y: 398)
            )

            ctx.saveGState()
            ctx.addPath(cellPath)
            ctx.clip()
            ctx.addPath(cellPath)
            ctx.setStrokeColor(srgb(0xFFFFFF, alpha: 0.32))
            ctx.setLineWidth(4)
            ctx.strokePath()
            ctx.restoreGState()
        } else {
            ctx.addPath(cellPath)
            ctx.setFillColor(srgb(0xFFFFFF, alpha: 0.14))
            ctx.fillPath()
        }
    }

    // Subtle glass top highlight over the battery cavity.
    ctx.saveGState()
    ctx.addPath(cavityPath)
    ctx.clip()
    if let gloss = CGGradient(
        colorsSpace: cs,
        colors: [srgb(0xFFFFFF, alpha: 0.18), srgb(0xFFFFFF, alpha: 0.0)] as CFArray,
        locations: [0.0, 1.0]
    ) {
        ctx.drawLinearGradient(
            gloss,
            start: CGPoint(x: 483, y: 652),
            end: CGPoint(x: 483, y: 550),
            options: []
        )
    }
    ctx.restoreGState()

    guard let cgImage = ctx.makeImage() else {
        fatalError("Failed to make CGImage")
    }
    let rep = NSBitmapImageRep(cgImage: cgImage)
    rep.size = NSSize(width: pixels, height: pixels)
    guard let png = rep.representation(using: .png, properties: [:]) else {
        fatalError("Failed to encode PNG")
    }
    return png
}

let args = Array(CommandLine.arguments.dropFirst())
guard !args.isEmpty else {
    fputs("Usage:\n  generate-icon.swift <output-iconset-dir>\n  generate-icon.swift --png <output-png-path> [pixels]\n", stderr)
    exit(1)
}

if args[0] == "--png" {
    guard args.count >= 2 else {
        fputs("Missing output PNG path.\n", stderr)
        exit(1)
    }
    let outputURL = URL(fileURLWithPath: args[1])
    let pixels = args.count >= 3 ? (Int(args[2]) ?? 256) : 256
    try FileManager.default.createDirectory(at: outputURL.deletingLastPathComponent(), withIntermediateDirectories: true)
    try renderIcon(pixels: pixels).write(to: outputURL)
} else {
    let outDir = URL(fileURLWithPath: args[0], isDirectory: true)
    try FileManager.default.createDirectory(at: outDir, withIntermediateDirectories: true)
    let specs: [IconSpec] = [
        IconSpec(name: "icon_16x16.png", pixels: 16),
        IconSpec(name: "icon_16x16@2x.png", pixels: 32),
        IconSpec(name: "icon_32x32.png", pixels: 32),
        IconSpec(name: "icon_32x32@2x.png", pixels: 64),
        IconSpec(name: "icon_128x128.png", pixels: 128),
        IconSpec(name: "icon_128x128@2x.png", pixels: 256),
        IconSpec(name: "icon_256x256.png", pixels: 256),
        IconSpec(name: "icon_256x256@2x.png", pixels: 512),
        IconSpec(name: "icon_512x512.png", pixels: 512),
        IconSpec(name: "icon_512x512@2x.png", pixels: 1024)
    ]
    for spec in specs {
        try renderIcon(pixels: spec.pixels).write(to: outDir.appendingPathComponent(spec.name))
    }
}
