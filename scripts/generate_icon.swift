import AppKit
import CoreGraphics
import Foundation

guard CommandLine.arguments.count >= 2 else {
    fputs("Usage: swift generate_icon.swift <iconset_dir>\n", stderr)
    exit(1)
}

let outputDir = URL(fileURLWithPath: CommandLine.arguments[1], isDirectory: true)

func renderIcon(size: Int) -> CGImage? {
    let s = CGFloat(size)
    let colorSpace = CGColorSpaceCreateDeviceRGB()
    guard let ctx = CGContext(
        data: nil,
        width: size,
        height: size,
        bitsPerComponent: 8,
        bytesPerRow: 0,
        space: colorSpace,
        bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
    ) else { return nil }

    ctx.setAllowsAntialiasing(true)
    ctx.setShouldAntialias(true)

    // Rounded squircle background
    let inset = s * 0.06
    let bgRect = CGRect(x: inset, y: inset, width: s - inset * 2, height: s - inset * 2)
    let bgPath = CGPath(roundedRect: bgRect, cornerWidth: s * 0.22, cornerHeight: s * 0.22, transform: nil)
    ctx.saveGState()
    ctx.addPath(bgPath)
    ctx.clip()

    let colors = [
        CGColor(red: 0.11, green: 0.15, blue: 0.24, alpha: 1.0),
        CGColor(red: 0.06, green: 0.09, blue: 0.16, alpha: 1.0)
    ] as CFArray
    if let grad = CGGradient(colorsSpace: colorSpace, colors: colors, locations: [0, 1]) {
        ctx.drawLinearGradient(
            grad,
            start: CGPoint(x: 0, y: s),
            end: CGPoint(x: s, y: 0),
            options: []
        )
    }
    ctx.restoreGState()

    // Subtle 4:3 frame outline representing standardized window capture
    let frameW = s * 0.62
    let frameH = frameW * 0.75
    let frameRect = CGRect(
        x: (s - frameW) / 2,
        y: (s - frameH) / 2,
        width: frameW,
        height: frameH
    )
    let framePath = CGPath(roundedRect: frameRect, cornerWidth: s * 0.055, cornerHeight: s * 0.055, transform: nil)
    ctx.setFillColor(CGColor(red: 0.98, green: 0.99, blue: 1.0, alpha: 0.12))
    ctx.addPath(framePath)
    ctx.fillPath()

    ctx.setStrokeColor(CGColor(red: 0.94, green: 0.96, blue: 1.0, alpha: 0.92))
    ctx.setLineWidth(max(1.5, s * 0.03))
    ctx.addPath(framePath)
    ctx.strokePath()

    // Top bar dots inside the 4:3 window
    let dotY = frameRect.maxY - s * 0.07
    let dotR = max(1.0, s * 0.018)
    let dotColors: [CGColor] = [
        CGColor(red: 0.94, green: 0.27, blue: 0.27, alpha: 1.0),
        CGColor(red: 0.96, green: 0.62, blue: 0.04, alpha: 1.0),
        CGColor(red: 0.13, green: 0.77, blue: 0.37, alpha: 1.0)
    ]
    for (idx, c) in dotColors.enumerated() {
        let cx = frameRect.minX + s * 0.08 + CGFloat(idx) * (dotR * 3.1)
        ctx.setFillColor(c)
        ctx.fillEllipse(in: CGRect(x: cx - dotR, y: dotY - dotR, width: dotR * 2, height: dotR * 2))
    }

    // Target-circle cursor motif (带圆心的红圈) in bottom-right area
    let cursorCenter = CGPoint(x: frameRect.maxX - frameW * 0.28, y: frameRect.minY + frameH * 0.34)
    let ringR = s * 0.135
    let ringRect = CGRect(x: cursorCenter.x - ringR, y: cursorCenter.y - ringR, width: ringR * 2, height: ringR * 2)
    ctx.setFillColor(CGColor(red: 0.94, green: 0.27, blue: 0.27, alpha: 0.22))
    ctx.fillEllipse(in: ringRect)
    ctx.setStrokeColor(CGColor(red: 0.94, green: 0.27, blue: 0.27, alpha: 1.0))
    ctx.setLineWidth(max(1.5, s * 0.032))
    ctx.strokeEllipse(in: ringRect)

    let innerR = s * 0.036
    ctx.setFillColor(CGColor(red: 0.94, green: 0.27, blue: 0.27, alpha: 1.0))
    ctx.fillEllipse(in: CGRect(x: cursorCenter.x - innerR, y: cursorCenter.y - innerR, width: innerR * 2, height: innerR * 2))

    return ctx.makeImage()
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

for (filename, px) in sizes {
    guard let img = renderIcon(size: px) else { continue }
    let rep = NSBitmapImageRep(cgImage: img)
    guard let png = rep.representation(using: .png, properties: [:]) else { continue }
    try png.write(to: outputDir.appendingPathComponent(filename))
}
