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

let backgroundGradient = CGGradient(
    colorsSpace: colorSpace,
    colors: [
        CGColor(red: 1.00, green: 0.72, blue: 0.38, alpha: 1),
        CGColor(red: 1.00, green: 0.47, blue: 0.10, alpha: 1),
        CGColor(red: 0.82, green: 0.24, blue: 0.00, alpha: 1)
    ] as CFArray,
    locations: [0, 0.55, 1]
)!
context.drawLinearGradient(
    backgroundGradient,
    start: CGPoint(x: 0, y: 1024),
    end: CGPoint(x: 1024, y: 0),
    options: []
)

let glow = CGGradient(
    colorsSpace: colorSpace,
    colors: [
        CGColor(red: 1, green: 0.86, blue: 0.66, alpha: 0.30),
        CGColor(red: 1, green: 0.72, blue: 0.38, alpha: 0)
    ] as CFArray,
    locations: [0, 1]
)!
context.drawRadialGradient(
    glow,
    startCenter: CGPoint(x: 300, y: 780),
    startRadius: 0,
    endCenter: CGPoint(x: 300, y: 780),
    endRadius: 480,
    options: []
)

let vignette = CGGradient(
    colorsSpace: colorSpace,
    colors: [
        CGColor(red: 0.45, green: 0.10, blue: 0.00, alpha: 0),
        CGColor(red: 0.45, green: 0.10, blue: 0.00, alpha: 0.18)
    ] as CFArray,
    locations: [0, 1]
)!
context.drawLinearGradient(
    vignette,
    start: CGPoint(x: 0, y: 520),
    end: CGPoint(x: 0, y: 0),
    options: []
)

context.restoreGState()

let wave = CGMutablePath()
wave.move(to: CGPoint(x: 120, y: 360))
wave.addCurve(
    to: CGPoint(x: 512, y: 520),
    control1: CGPoint(x: 280, y: 680),
    control2: CGPoint(x: 340, y: 300)
)
wave.addCurve(
    to: CGPoint(x: 904, y: 700),
    control1: CGPoint(x: 700, y: 860),
    control2: CGPoint(x: 760, y: 420)
)

context.saveGState()
context.addPath(background)
context.clip()
context.setLineCap(.round)
context.setLineJoin(.round)

context.saveGState()
context.setShadow(
    offset: CGSize(width: 0, height: -16),
    blur: 26,
    color: CGColor(red: 0.42, green: 0.10, blue: 0.00, alpha: 0.55)
)
context.setStrokeColor(CGColor(red: 0.58, green: 0.16, blue: 0.00, alpha: 0.55))
context.setLineWidth(94)
context.addPath(wave)
context.strokePath()
context.restoreGState()

context.setStrokeColor(CGColor(red: 0.70, green: 0.21, blue: 0.00, alpha: 0.92))
context.setLineWidth(62)
context.addPath(wave)
context.strokePath()

context.saveGState()
context.setShadow(
    offset: CGSize(width: 0, height: -6),
    blur: 12,
    color: CGColor(red: 0.38, green: 0.08, blue: 0.00, alpha: 0.35)
)
context.setStrokeColor(CGColor(red: 1.00, green: 0.94, blue: 0.85, alpha: 0.97))
context.setLineWidth(27)
context.addPath(wave)
context.strokePath()
context.restoreGState()
context.restoreGState()

guard let image = context.makeImage() else {
    exit(1)
}

let representation = NSBitmapImageRep(cgImage: image)
guard let data = representation.representation(using: .png, properties: [:]) else {
    exit(1)
}

try data.write(to: URL(fileURLWithPath: outputPath))
