import AppKit
import CoreGraphics
import Foundation

// Generates a crisp native macOS AppIcon.icns directly (no iconutil DPI issues)
let outputIcns = CommandLine.arguments.count > 1 ? CommandLine.arguments[1] : "build/PulseBar.app/Contents/Resources/AppIcon.icns"

func renderPNG(size: Int) -> Data? {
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

    let margin = s * 0.08
    let rect = CGRect(x: margin, y: margin, width: s - margin * 2, height: s - margin * 2)
    let radius = rect.width * 0.225
    let path = CGPath(roundedRect: rect, cornerWidth: radius, cornerHeight: radius, transform: nil)

    ctx.saveGState()
    ctx.addPath(path)
    ctx.clip()

    let colors = [
        CGColor(red: 0.07, green: 0.11, blue: 0.25, alpha: 1.0),
        CGColor(red: 0.10, green: 0.38, blue: 0.85, alpha: 1.0),
        CGColor(red: 0.06, green: 0.78, blue: 0.88, alpha: 1.0)
    ] as CFArray
    if let grad = CGGradient(colorsSpace: colorSpace, colors: colors, locations: [0.0, 0.55, 1.0]) {
        ctx.drawLinearGradient(
            grad,
            start: CGPoint(x: rect.minX, y: rect.minY),
            end: CGPoint(x: rect.maxX, y: rect.maxY),
            options: []
        )
    }

    let glowColors = [
        CGColor(red: 1, green: 1, blue: 1, alpha: 0.25),
        CGColor(red: 1, green: 1, blue: 1, alpha: 0.0)
    ] as CFArray
    if let glow = CGGradient(colorsSpace: colorSpace, colors: glowColors, locations: [0.0, 1.0]) {
        ctx.drawRadialGradient(
            glow,
            startCenter: CGPoint(x: s * 0.5, y: s * 0.85),
            startRadius: 0,
            endCenter: CGPoint(x: s * 0.5, y: s * 0.85),
            endRadius: s * 0.55,
            options: []
        )
    }
    ctx.restoreGState()

    ctx.saveGState()
    ctx.addPath(path)
    ctx.setStrokeColor(CGColor(red: 1, green: 1, blue: 1, alpha: 0.22))
    ctx.setLineWidth(max(1, s * 0.015))
    ctx.strokePath()
    ctx.restoreGState()

    ctx.saveGState()
    let wave = CGMutablePath()
    wave.move(to: CGPoint(x: s * 0.19, y: s * 0.50))
    wave.addLine(to: CGPoint(x: s * 0.34, y: s * 0.50))
    wave.addLine(to: CGPoint(x: s * 0.42, y: s * 0.30))
    wave.addLine(to: CGPoint(x: s * 0.52, y: s * 0.74))
    wave.addLine(to: CGPoint(x: s * 0.61, y: s * 0.39))
    wave.addLine(to: CGPoint(x: s * 0.68, y: s * 0.50))
    wave.addLine(to: CGPoint(x: s * 0.81, y: s * 0.50))

    ctx.setShadow(
        offset: CGSize(width: 0, height: -s * 0.015),
        blur: s * 0.06,
        color: CGColor(red: 0, green: 0.08, blue: 0.25, alpha: 0.5)
    )
    ctx.addPath(wave)
    ctx.setStrokeColor(CGColor(red: 1, green: 1, blue: 1, alpha: 0.98))
    ctx.setLineWidth(max(2, s * 0.075))
    ctx.setLineCap(.round)
    ctx.setLineJoin(.round)
    ctx.strokePath()
    ctx.restoreGState()

    guard let cgImage = ctx.makeImage() else { return nil }
    let rep = NSBitmapImageRep(cgImage: cgImage)
    return rep.representation(using: .png, properties: [:])
}

func appendUInt32BE(_ data: inout Data, _ value: UInt32) {
    var be = value.bigEndian
    withUnsafeBytes(of: &be) { data.append(contentsOf: $0) }
}

let entries: [(String, Int)] = [
    ("icp4", 16),
    ("ic11", 32),
    ("icp5", 32),
    ("ic12", 64),
    ("ic07", 128),
    ("ic13", 256),
    ("ic08", 256),
    ("ic14", 512),
    ("ic09", 512),
    ("ic10", 1024)
]

var body = Data()
for (ostype, px) in entries {
    guard let png = renderPNG(size: px) else { continue }
    body.append(contentsOf: ostype.utf8)
    appendUInt32BE(&body, UInt32(png.count + 8))
    body.append(png)
}

var icns = Data()
icns.append(contentsOf: "icns".utf8)
appendUInt32BE(&icns, UInt32(body.count + 8))
icns.append(body)

let outURL = URL(fileURLWithPath: outputIcns)
try FileManager.default.createDirectory(at: outURL.deletingLastPathComponent(), withIntermediateDirectories: true)
try icns.write(to: outURL)
print("Generated \(outputIcns) (\(icns.count) bytes)")
