import CoreGraphics
import Foundation
import ImageIO

guard CommandLine.arguments.count == 2 else {
    fputs("usage: check-ui-snapshot-regression.swift <snapshot.png>\n", stderr)
    exit(2)
}

let imageURL = URL(fileURLWithPath: CommandLine.arguments[1])
guard let source = CGImageSourceCreateWithURL(imageURL as CFURL, nil),
      let image = CGImageSourceCreateImageAtIndex(source, 0, nil) else {
    throw CheckError("Could not read snapshot image at \(imageURL.path).")
}

let bitmap = try Bitmap(image: image)
try expect(bitmap.width >= 1_800 && bitmap.height >= 1_100, "Snapshot is unexpectedly small: \(bitmap.width)x\(bitmap.height).")

let global = bitmap.metrics(
    xRange: 0..<bitmap.width,
    yRange: 0..<bitmap.height,
    stride: 8
)
try expect(global.averageLuminance > 0.78, "Snapshot is too dark; this usually means a black/blank capture or regressed colors.")
try expect(global.darkPixelRatio < 0.015, "Snapshot has too many near-black pixels; possible black capture regression.")

let chrome = bitmap.metrics(
    xRange: 0..<bitmap.width,
    yRange: 0..<min(bitmap.height, max(80, bitmap.height / 8)),
    stride: 6
)
try expect(chrome.averageLuminance > 0.82, "Header/chrome area should remain light.")

let accentRatio = bitmap.accentPixelRatio(stride: 5)
try expect(accentRatio > 0.0008, "Snapshot should contain visible accent actions and selection states.")
try expect(accentRatio < 0.08, "Accent color is dominating the UI; layout may have regressed into a warning/dirty state.")

let sidebarSeparator = bitmap.strongestVerticalEdge(
    xRange: Int(Double(bitmap.width) * 0.14)..<Int(Double(bitmap.width) * 0.26),
    yRange: Int(Double(bitmap.height) * 0.09)..<Int(Double(bitmap.height) * 0.95),
    stride: 8
)
try expect(sidebarSeparator.score > 0.018, "Could not detect the sidebar/main vertical separator.")

let historySeparator = bitmap.strongestVerticalEdge(
    xRange: Int(Double(bitmap.width) * 0.68)..<Int(Double(bitmap.width) * 0.86),
    yRange: Int(Double(bitmap.height) * 0.09)..<Int(Double(bitmap.height) * 0.95),
    stride: 8
)
try expect(historySeparator.score > 0.012, "Could not detect the main/history vertical separator.")

let selectedSidebarBand = bitmap.metrics(
    xRange: 0..<Int(Double(bitmap.width) * 0.20),
    yRange: Int(Double(bitmap.height) * 0.42)..<Int(Double(bitmap.height) * 0.60),
    stride: 6
)
try expect(selectedSidebarBand.averageSaturation > 0.015, "Sidebar selection/accent state appears missing or washed out.")

print("UI snapshot regression checks passed.")

struct Bitmap {
    let width: Int
    let height: Int
    private let bytes: [UInt8]
    private let bytesPerRow: Int

    init(image: CGImage) throws {
        width = image.width
        height = image.height
        bytesPerRow = width * 4
        var buffer = [UInt8](repeating: 0, count: height * bytesPerRow)

        guard let context = CGContext(
            data: &buffer,
            width: width,
            height: height,
            bitsPerComponent: 8,
            bytesPerRow: bytesPerRow,
            space: CGColorSpaceCreateDeviceRGB(),
            bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
        ) else {
            throw CheckError("Could not create bitmap context.")
        }

        context.draw(image, in: CGRect(x: 0, y: 0, width: width, height: height))
        bytes = buffer
    }

    func pixel(x: Int, y: Int) -> Pixel {
        let clampedX = min(max(x, 0), width - 1)
        let clampedY = min(max(y, 0), height - 1)
        let offset = clampedY * bytesPerRow + clampedX * 4
        return Pixel(
            r: Double(bytes[offset]) / 255,
            g: Double(bytes[offset + 1]) / 255,
            b: Double(bytes[offset + 2]) / 255,
            a: Double(bytes[offset + 3]) / 255
        )
    }

    func metrics(xRange: Range<Int>, yRange: Range<Int>, stride: Int) -> Metrics {
        var luminanceTotal = 0.0
        var saturationTotal = 0.0
        var darkCount = 0
        var count = 0

        for y in Swift.stride(from: max(0, yRange.lowerBound), to: min(height, yRange.upperBound), by: stride) {
            for x in Swift.stride(from: max(0, xRange.lowerBound), to: min(width, xRange.upperBound), by: stride) {
                let p = pixel(x: x, y: y)
                let luminance = p.luminance
                luminanceTotal += luminance
                saturationTotal += p.saturation
                if luminance < 0.08 {
                    darkCount += 1
                }
                count += 1
            }
        }

        guard count > 0 else {
            return Metrics(averageLuminance: 0, averageSaturation: 0, darkPixelRatio: 1)
        }

        return Metrics(
            averageLuminance: luminanceTotal / Double(count),
            averageSaturation: saturationTotal / Double(count),
            darkPixelRatio: Double(darkCount) / Double(count)
        )
    }

    func accentPixelRatio(stride: Int) -> Double {
        var accentCount = 0
        var count = 0

        for y in Swift.stride(from: 0, to: height, by: stride) {
            for x in Swift.stride(from: 0, to: width, by: stride) {
                let p = pixel(x: x, y: y)
                if p.r > 0.55 && p.r > p.g * 1.45 && p.g > p.b * 1.4 && p.saturation > 0.25 {
                    accentCount += 1
                }
                count += 1
            }
        }

        return count == 0 ? 0 : Double(accentCount) / Double(count)
    }

    func strongestVerticalEdge(xRange: Range<Int>, yRange: Range<Int>, stride: Int) -> (x: Int, score: Double) {
        var best = (x: xRange.lowerBound, score: 0.0)

        for x in max(2, xRange.lowerBound)..<min(width - 2, xRange.upperBound) {
            var total = 0.0
            var count = 0

            for y in Swift.stride(from: max(0, yRange.lowerBound), to: min(height, yRange.upperBound), by: stride) {
                let left = pixel(x: x - 2, y: y).luminance
                let right = pixel(x: x + 2, y: y).luminance
                total += abs(left - right)
                count += 1
            }

            if count > 0 {
                let score = total / Double(count)
                if score > best.score {
                    best = (x, score)
                }
            }
        }

        return best
    }
}

struct Pixel {
    let r: Double
    let g: Double
    let b: Double
    let a: Double

    var luminance: Double {
        0.2126 * r + 0.7152 * g + 0.0722 * b
    }

    var saturation: Double {
        let maxChannel = max(r, g, b)
        let minChannel = min(r, g, b)
        guard maxChannel > 0 else {
            return 0
        }
        return (maxChannel - minChannel) / maxChannel
    }
}

struct Metrics {
    let averageLuminance: Double
    let averageSaturation: Double
    let darkPixelRatio: Double
}

struct CheckError: Error, CustomStringConvertible {
    let description: String

    init(_ description: String) {
        self.description = description
    }
}

func expect(_ condition: Bool, _ message: String) throws {
    if !condition {
        throw CheckError(message)
    }
}
