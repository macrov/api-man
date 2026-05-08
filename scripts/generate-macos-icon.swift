#!/usr/bin/env swift

import AppKit
import Foundation

let fileManager = FileManager.default
let rootURL = URL(fileURLWithPath: fileManager.currentDirectoryPath, isDirectory: true)
let supportURL = rootURL.appendingPathComponent("macos/ApiMan/Support", isDirectory: true)
let iconsetURL = supportURL.appendingPathComponent("AppIcon.iconset", isDirectory: true)
let iconURL = supportURL.appendingPathComponent("AppIcon.icns")

try? fileManager.removeItem(at: iconsetURL)
try fileManager.createDirectory(at: iconsetURL, withIntermediateDirectories: true)

struct IconImage {
    let points: Int
    let scale: Int

    var pixels: Int {
        points * scale
    }

    var filename: String {
        scale == 1 ? "icon_\(points)x\(points).png" : "icon_\(points)x\(points)@\(scale)x.png"
    }
}

let images = [
    IconImage(points: 16, scale: 1),
    IconImage(points: 16, scale: 2),
    IconImage(points: 32, scale: 1),
    IconImage(points: 32, scale: 2),
    IconImage(points: 128, scale: 1),
    IconImage(points: 128, scale: 2),
    IconImage(points: 256, scale: 1),
    IconImage(points: 256, scale: 2),
    IconImage(points: 512, scale: 1),
    IconImage(points: 512, scale: 2)
]

func color(_ hex: UInt32, alpha: CGFloat = 1) -> NSColor {
    let red = CGFloat((hex >> 16) & 0xff) / 255
    let green = CGFloat((hex >> 8) & 0xff) / 255
    let blue = CGFloat(hex & 0xff) / 255
    return NSColor(calibratedRed: red, green: green, blue: blue, alpha: alpha)
}

func scaled(_ value: CGFloat, to canvasSize: CGFloat) -> CGFloat {
    value * canvasSize / 1024
}

func renderIcon(size: Int) throws -> Data {
    let canvasSize = CGFloat(size)
    guard
        let bitmap = NSBitmapImageRep(
            bitmapDataPlanes: nil,
            pixelsWide: size,
            pixelsHigh: size,
            bitsPerSample: 8,
            samplesPerPixel: 4,
            hasAlpha: true,
            isPlanar: false,
            colorSpaceName: .deviceRGB,
            bytesPerRow: 0,
            bitsPerPixel: 0
        ),
        let graphicsContext = NSGraphicsContext(bitmapImageRep: bitmap)
    else {
        throw NSError(domain: "ApiManIcon", code: 1, userInfo: [NSLocalizedDescriptionKey: "Could not allocate \(size)x\(size) bitmap."])
    }

    bitmap.size = NSSize(width: canvasSize, height: canvasSize)

    let previousContext = NSGraphicsContext.current
    NSGraphicsContext.current = graphicsContext
    defer {
        NSGraphicsContext.current = previousContext
    }

    let bounds = NSRect(x: 0, y: 0, width: canvasSize, height: canvasSize)
    NSColor.clear.setFill()
    bounds.fill()

    let inset = scaled(52, to: canvasSize)
    let baseRect = bounds.insetBy(dx: inset, dy: inset)
    let radius = scaled(220, to: canvasSize)
    let basePath = NSBezierPath(roundedRect: baseRect, xRadius: radius, yRadius: radius)
    let baseGradient = NSGradient(colors: [
        color(0x273239),
        color(0x151a21),
        color(0x0b1118)
    ])!
    baseGradient.draw(in: basePath, angle: -35)

    color(0xffffff, alpha: 0.12).setStroke()
    basePath.lineWidth = scaled(10, to: canvasSize)
    basePath.stroke()

    let caseShadow = NSShadow()
    caseShadow.shadowColor = color(0x000000, alpha: 0.28)
    caseShadow.shadowBlurRadius = scaled(18, to: canvasSize)
    caseShadow.shadowOffset = NSSize(width: 0, height: -scaled(8, to: canvasSize))
    caseShadow.set()

    let cardRadius = scaled(34, to: canvasSize)
    let cardOne = NSRect(
        x: scaled(190, to: canvasSize),
        y: scaled(262, to: canvasSize),
        width: scaled(430, to: canvasSize),
        height: scaled(112, to: canvasSize)
    )
    color(0x1f3a5f, alpha: 0.95).setFill()
    NSBezierPath(roundedRect: cardOne, xRadius: cardRadius, yRadius: cardRadius).fill()

    let cardTwo = NSRect(
        x: scaled(238, to: canvasSize),
        y: scaled(158, to: canvasSize),
        width: scaled(360, to: canvasSize),
        height: scaled(92, to: canvasSize)
    )
    color(0x162435, alpha: 0.92).setFill()
    NSBezierPath(roundedRect: cardTwo, xRadius: cardRadius, yRadius: cardRadius).fill()

    NSShadow().set()

    let badgeRect = NSRect(
        x: scaled(225, to: canvasSize),
        y: scaled(295, to: canvasSize),
        width: scaled(112, to: canvasSize),
        height: scaled(48, to: canvasSize)
    )
    let badgePath = NSBezierPath(roundedRect: badgeRect, xRadius: scaled(18, to: canvasSize), yRadius: scaled(18, to: canvasSize))
    NSGradient(colors: [color(0x18c8ff), color(0x0b7fff)])!.draw(in: badgePath, angle: 0)

    color(0xd7eefc, alpha: 0.92).setFill()
    NSBezierPath(
        roundedRect: NSRect(
            x: scaled(365, to: canvasSize),
            y: scaled(312, to: canvasSize),
            width: scaled(190, to: canvasSize),
            height: scaled(16, to: canvasSize)
        ),
        xRadius: scaled(8, to: canvasSize),
        yRadius: scaled(8, to: canvasSize)
    ).fill()

    let planeShadow = NSShadow()
    planeShadow.shadowColor = color(0x0075ff, alpha: 0.36)
    planeShadow.shadowBlurRadius = scaled(44, to: canvasSize)
    planeShadow.shadowOffset = NSSize(width: 0, height: -scaled(12, to: canvasSize))
    planeShadow.set()

    let plane = NSBezierPath()
    plane.move(to: NSPoint(x: scaled(276, to: canvasSize), y: scaled(652, to: canvasSize)))
    plane.line(to: NSPoint(x: scaled(802, to: canvasSize), y: scaled(782, to: canvasSize)))
    plane.line(to: NSPoint(x: scaled(640, to: canvasSize), y: scaled(250, to: canvasSize)))
    plane.line(to: NSPoint(x: scaled(533, to: canvasSize), y: scaled(486, to: canvasSize)))
    plane.line(to: NSPoint(x: scaled(276, to: canvasSize), y: scaled(652, to: canvasSize)))
    plane.close()
    NSGradient(colors: [color(0x20c8ff), color(0x0a84ff)])!.draw(in: plane, angle: 20)

    NSShadow().set()

    let crease = NSBezierPath()
    crease.move(to: NSPoint(x: scaled(533, to: canvasSize), y: scaled(486, to: canvasSize)))
    crease.line(to: NSPoint(x: scaled(802, to: canvasSize), y: scaled(782, to: canvasSize)))
    crease.lineWidth = scaled(22, to: canvasSize)
    color(0xe8f7ff, alpha: 0.9).setStroke()
    crease.lineCapStyle = .round
    crease.stroke()

    let tail = NSBezierPath()
    tail.move(to: NSPoint(x: scaled(533, to: canvasSize), y: scaled(486, to: canvasSize)))
    tail.line(to: NSPoint(x: scaled(640, to: canvasSize), y: scaled(250, to: canvasSize)))
    tail.lineWidth = scaled(14, to: canvasSize)
    color(0x055ec8, alpha: 0.7).setStroke()
    tail.lineCapStyle = .round
    tail.stroke()

    graphicsContext.flushGraphics()

    guard let png = bitmap.representation(using: .png, properties: [:]) else {
        throw NSError(domain: "ApiManIcon", code: 1, userInfo: [NSLocalizedDescriptionKey: "Could not encode \(size)x\(size) PNG."])
    }

    return png
}

for iconImage in images {
    let png = try renderIcon(size: iconImage.pixels)
    try png.write(to: iconsetURL.appendingPathComponent(iconImage.filename))
}

let process = Process()
process.executableURL = URL(fileURLWithPath: "/usr/bin/iconutil")
process.arguments = ["-c", "icns", "-o", iconURL.path, iconsetURL.path]
try process.run()
process.waitUntilExit()

guard process.terminationStatus == 0 else {
    throw NSError(domain: "ApiManIcon", code: Int(process.terminationStatus), userInfo: [NSLocalizedDescriptionKey: "iconutil failed."])
}

print(iconURL.path)
