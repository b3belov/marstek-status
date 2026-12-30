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

/// Centered lightning bolt path in 1024x1024 space with smooth macOS-style rounded vertices.
func makeBoltPath() -> CGPath {
    // 180-degree rotationally symmetric around (512, 512) for true optical centering.
    let vertices: [(point: CGPoint, radius: CGFloat)] = [
        (CGPoint(x: 578, y: 856), 15), // Top tip
        (CGPoint(x: 522, y: 560), 17), // Upper-right inner notch
        (CGPoint(x: 742, y: 560), 26), // Right elbow
        (CGPoint(x: 446, y: 168), 15), // Bottom tip
        (CGPoint(x: 502, y: 464), 17), // Lower-left inner notch
        (CGPoint(x: 282, y: 464), 26)  // Left elbow
    ]

    let count = vertices.count
    let path = CGMutablePath()
    let last = vertices[count - 1].point
    let first = vertices[0].point
    path.move(to: CGPoint(x: (last.x + first.x) / 2, y: (last.y + first.y) / 2))

    for i in 0..<count {
        let current = vertices[i]
        let next = vertices[(i + 1) % count]
        path.addArc(tangent1End: current.point, tangent2End: next.point, radius: current.radius)
    }
    path.closeSubpath()
    return path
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
        offset: CGSize(width: 0, height: -13 * scale),
        blur: 24 * scale,
        color: srgb(0x000000, alpha: 0.20)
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
        colors: [srgb(0xFFFFFF), srgb(0xFCFCFD), srgb(0xF1F3F5)] as CFArray,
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

    // 3. Centered vibrant macOS green zap with soft tinted shadow and bevel depth.
    let boltPath = makeBoltPath()

    // Soft green-tinted shadow on the white tile.
    ctx.saveGState()
    ctx.addPath(tilePath)
    ctx.clip()
    ctx.setShadow(
        offset: CGSize(width: 0, height: -15 * scale),
        blur: 24 * scale,
        color: srgb(0x0A7A3A, alpha: 0.25)
    )
    ctx.addPath(boltPath)
    ctx.setFillColor(srgb(0x1EC855))
    ctx.fillPath()
    ctx.restoreGState()

    // Rich vertical-diagonal green gradient fill.
    ctx.saveGState()
    ctx.addPath(boltPath)
    ctx.clip()
    if let boltGrad = CGGradient(
        colorsSpace: cs,
        colors: [srgb(0x36DC64), srgb(0x22C555), srgb(0x0E9C48)] as CFArray,
        locations: [0.0, 0.50, 1.0]
    ) {
        ctx.drawLinearGradient(
            boltGrad,
            start: CGPoint(x: 410, y: 820),
            end: CGPoint(x: 615, y: 200),
            options: [.drawsBeforeStartLocation, .drawsAfterEndLocation]
        )
    }

    // Subtle top specular sheen for tactile macOS finish.
    if let sheen = CGGradient(
        colorsSpace: cs,
        colors: [srgb(0xFFFFFF, alpha: 0.14), srgb(0xFFFFFF, alpha: 0.0)] as CFArray,
        locations: [0.0, 1.0]
    ) {
        ctx.drawLinearGradient(
            sheen,
            start: CGPoint(x: 512, y: 820),
            end: CGPoint(x: 512, y: 520),
            options: []
        )
    }

    // Delicate inner highlight edge clipped inside the bolt.
    ctx.addPath(boltPath)
    ctx.setStrokeColor(srgb(0xFFFFFF, alpha: 0.22))
    ctx.setLineWidth(5)
    ctx.strokePath()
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
