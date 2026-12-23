import Cocoa

// Generates Murmur's crisp obsidian + radiant coral waveform macOS app icon (.iconset PNGs).
let outputDir = CommandLine.arguments.count > 1 ? CommandLine.arguments[1] : "/tmp/Murmur.iconset"
try FileManager.default.createDirectory(atPath: outputDir, withIntermediateDirectories: true)

func renderIcon(pixelSize: Int) -> NSBitmapImageRep {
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

    NSGraphicsContext.saveGraphicsState()
    NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: rep)
    let ctx = NSGraphicsContext.current!.cgContext

    let s = CGFloat(pixelSize)
    let inset = s * 0.08
    let iconRect = CGRect(x: inset, y: inset, width: s - inset * 2, height: s - inset * 2)
    let cornerRadius = iconRect.width * 0.225

    // Clip to macOS squircle-ish rounded rect
    let bgPath = CGPath(roundedRect: iconRect, cornerWidth: cornerRadius, cornerHeight: cornerRadius, transform: nil)
    ctx.saveGState()
    ctx.addPath(bgPath)
    ctx.clip()

    // Deep obsidian linear gradient background
    let colorsSpace = CGColorSpaceCreateDeviceRGB()
    let bgGradient = CGGradient(
        colorsSpace: colorsSpace,
        colors: [
            CGColor(red: 0.11, green: 0.115, blue: 0.145, alpha: 1.0),
            CGColor(red: 0.045, green: 0.048, blue: 0.062, alpha: 1.0)
        ] as CFArray,
        locations: [0.0, 1.0]
    )!
    ctx.drawLinearGradient(
        bgGradient,
        start: CGPoint(x: s / 2, y: iconRect.maxY),
        end: CGPoint(x: s / 2, y: iconRect.minY),
        options: []
    )

    // Subtle warm radial glow behind the waveform
    let glowGradient = CGGradient(
        colorsSpace: colorsSpace,
        colors: [
            CGColor(red: 1.0, green: 0.38, blue: 0.24, alpha: 0.38),
            CGColor(red: 1.0, green: 0.38, blue: 0.24, alpha: 0.0)
        ] as CFArray,
        locations: [0.0, 1.0]
    )!
    ctx.drawRadialGradient(
        glowGradient,
        startCenter: CGPoint(x: s * 0.5, y: s * 0.5),
        startRadius: 0,
        endCenter: CGPoint(x: s * 0.5, y: s * 0.5),
        endRadius: iconRect.width * 0.45,
        options: []
    )

    // 5 luminous waveform capsule bars
    let barHeights: [CGFloat] = [0.22, 0.42, 0.56, 0.38, 0.20]
    let barWidth = iconRect.width * 0.082
    let spacing = iconRect.width * 0.062
    let totalW = CGFloat(barHeights.count) * barWidth + CGFloat(barHeights.count - 1) * spacing
    let startX = (s - totalW) / 2.0

    let barGradient = CGGradient(
        colorsSpace: colorsSpace,
        colors: [
            CGColor(red: 1.0, green: 0.34, blue: 0.22, alpha: 1.0),
            CGColor(red: 1.0, green: 0.66, blue: 0.34, alpha: 1.0)
        ] as CFArray,
        locations: [0.0, 1.0]
    )!

    for (idx, frac) in barHeights.enumerated() {
        let h = iconRect.height * frac
        let x = startX + CGFloat(idx) * (barWidth + spacing)
        let y = (s - h) / 2.0
        let barRect = CGRect(x: x, y: y, width: barWidth, height: h)
        let pill = CGPath(roundedRect: barRect, cornerWidth: barWidth / 2, cornerHeight: barWidth / 2, transform: nil)
        ctx.saveGState()
        ctx.addPath(pill)
        ctx.clip()
        ctx.drawLinearGradient(
            barGradient,
            start: CGPoint(x: barRect.midX, y: barRect.minY),
            end: CGPoint(x: barRect.midX, y: barRect.maxY),
            options: []
        )
        ctx.restoreGState()
    }

    ctx.restoreGState()

    // Crisp hairline specular border
    ctx.addPath(bgPath)
    ctx.setStrokeColor(CGColor(red: 1, green: 1, blue: 1, alpha: 0.16))
    ctx.setLineWidth(max(1.0, s * 0.012))
    ctx.strokePath()

    NSGraphicsContext.restoreGraphicsState()
    return rep
}

let sizes: [(String, Int)] = [
    ("icon_16x16.png", 16),
    ("icon_16x16@2x.png", 32),
    ("icon_32x32.png", 32),
    ("icon_32x32@2x.png", 64),
    ("icon_128x128.png", 128),
    ("icon_128x128@2x.png", 256),
    ("icon_256x256.png", 256),
    ("icon_256x256@2x.png", 512),
    ("icon_512x512.png", 512),
    ("icon_512x512@2x.png", 1024)
]

for (name, px) in sizes {
    let rep = renderIcon(pixelSize: px)
    let data = rep.representation(using: .png, properties: [:])!
    try data.write(to: URL(fileURLWithPath: "\(outputDir)/\(name)"))
}
print("Generated Murmur iconset at \(outputDir)")
