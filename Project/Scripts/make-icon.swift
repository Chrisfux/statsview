import AppKit
import CoreGraphics
import Foundation

guard CommandLine.arguments.count == 2 else {
    FileHandle.standardError.write(Data("Usage: make-icon.swift <output.png>\n".utf8))
    exit(1)
}

let outputPath = CommandLine.arguments[1]
let size = 1024
let colorSpace = CGColorSpaceCreateDeviceRGB()

guard let context = CGContext(
    data: nil,
    width: size,
    height: size,
    bitsPerComponent: 8,
    bytesPerRow: 0,
    space: colorSpace,
    bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
) else {
    exit(1)
}

context.setAllowsAntialiasing(true)
context.setShouldAntialias(true)

let bounds = CGRect(x: 40, y: 40, width: 944, height: 944)
let background = CGPath(
    roundedRect: bounds,
    cornerWidth: 210,
    cornerHeight: 210,
    transform: nil
)

context.saveGState()
context.addPath(background)
context.clip()

// Cool indigo → violet → cyan gradient.
let baseGradient = CGGradient(
    colorsSpace: colorSpace,
    colors: [
        CGColor(red: 0.20, green: 0.24, blue: 0.98, alpha: 1.00),
        CGColor(red: 0.49, green: 0.15, blue: 0.93, alpha: 1.00),
        CGColor(red: 0.00, green: 0.78, blue: 0.86, alpha: 1.00)
    ] as CFArray,
    locations: [0.00, 0.54, 1.00]
)!
context.drawLinearGradient(
    baseGradient,
    start: CGPoint(x: 110, y: 980),
    end: CGPoint(x: 940, y: 70),
    options: []
)

let violetGlow = CGGradient(
    colorsSpace: colorSpace,
    colors: [
        CGColor(red: 0.72, green: 0.60, blue: 1.00, alpha: 0.48),
        CGColor(red: 0.72, green: 0.60, blue: 1.00, alpha: 0.00)
    ] as CFArray,
    locations: [0, 1]
)!
context.drawRadialGradient(
    violetGlow,
    startCenter: CGPoint(x: 250, y: 810),
    startRadius: 0,
    endCenter: CGPoint(x: 250, y: 810),
    endRadius: 560,
    options: []
)

let cyanGlow = CGGradient(
    colorsSpace: colorSpace,
    colors: [
        CGColor(red: 0.32, green: 1.00, blue: 0.94, alpha: 0.34),
        CGColor(red: 0.32, green: 1.00, blue: 0.94, alpha: 0.00)
    ] as CFArray,
    locations: [0, 1]
)!
context.drawRadialGradient(
    cyanGlow,
    startCenter: CGPoint(x: 840, y: 230),
    startRadius: 0,
    endCenter: CGPoint(x: 840, y: 230),
    endRadius: 500,
    options: []
)

let vignette = CGGradient(
    colorsSpace: colorSpace,
    colors: [
        CGColor(red: 0.05, green: 0.03, blue: 0.22, alpha: 0.00),
        CGColor(red: 0.05, green: 0.03, blue: 0.22, alpha: 0.22)
    ] as CFArray,
    locations: [0, 1]
)!
context.drawLinearGradient(
    vignette,
    start: CGPoint(x: 0, y: 620),
    end: CGPoint(x: 0, y: 40),
    options: []
)

// Soft light behind the bars.
let barGlow = CGGradient(
    colorsSpace: colorSpace,
    colors: [
        CGColor(red: 1, green: 1, blue: 1, alpha: 0.20),
        CGColor(red: 1, green: 1, blue: 1, alpha: 0.00)
    ] as CFArray,
    locations: [0, 1]
)!
context.drawRadialGradient(
    barGlow,
    startCenter: CGPoint(x: 512, y: 470),
    startRadius: 0,
    endCenter: CGPoint(x: 512, y: 470),
    endRadius: 380,
    options: []
)

context.restoreGState()

// Three minimalist bars.
let barWidth: CGFloat = 136
let barGap: CGFloat = 58
let barBottom: CGFloat = 200
let barHeights: [CGFloat] = [320, 480, 640]
let barOpacities: [CGFloat] = [0.78, 0.88, 0.98]
let totalWidth = barWidth * CGFloat(barHeights.count)
    + barGap * CGFloat(barHeights.count - 1)
let startX = (CGFloat(size) - totalWidth) / 2

context.saveGState()
context.addPath(background)
context.clip()

for (index, height) in barHeights.enumerated() {
    let rect = CGRect(
        x: startX + CGFloat(index) * (barWidth + barGap),
        y: barBottom,
        width: barWidth,
        height: height
    )
    let bar = CGPath(
        roundedRect: rect,
        cornerWidth: barWidth / 2,
        cornerHeight: barWidth / 2,
        transform: nil
    )

    context.saveGState()
    context.setShadow(
        offset: CGSize(width: 0, height: -14),
        blur: 34,
        color: CGColor(red: 0.02, green: 0.02, blue: 0.18, alpha: 0.30)
    )
    context.addPath(bar)
    context.setFillColor(
        CGColor(red: 1, green: 1, blue: 1, alpha: barOpacities[index])
    )
    context.fillPath()
    context.restoreGState()
}

context.restoreGState()

// Subtle inner edge for a polished glass finish.
context.saveGState()
context.addPath(background)
context.setStrokeColor(CGColor(red: 1, green: 1, blue: 1, alpha: 0.14))
context.setLineWidth(3)
context.strokePath()
context.restoreGState()

guard let image = context.makeImage() else {
    exit(1)
}

let representation = NSBitmapImageRep(cgImage: image)
guard let data = representation.representation(using: .png, properties: [:]) else {
    exit(1)
}

try data.write(to: URL(fileURLWithPath: outputPath))
