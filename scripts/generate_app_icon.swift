#!/usr/bin/env swift
import AppKit
import CoreGraphics
import Foundation

let outputIcnsPath = CommandLine.arguments.count > 1 ? CommandLine.arguments[1] : "AppIcon.icns"

func drawIcon(size: Int) -> Data? {
    let s = CGFloat(size)
    guard let rep = NSBitmapImageRep(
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
    ) else { return nil }

    NSGraphicsContext.saveGraphicsState()
    guard let nsCtx = NSGraphicsContext(bitmapImageRep: rep) else { return nil }
    NSGraphicsContext.current = nsCtx
    let ctx = nsCtx.cgContext

    ctx.setAllowsAntialiasing(true)
    ctx.setShouldAntialias(true)

    // macOS Squircle inset (~9.8% margin matching Apple Human Interface Guidelines)
    let pad = s * 0.095
    let cardRect = CGRect(x: pad, y: pad, width: s - pad * 2, height: s - pad * 2)
    let corner = cardRect.width * 0.225
    let bgPath = NSBezierPath(roundedRect: cardRect, xRadius: corner, yRadius: corner)

    // Soft outer shadow
    ctx.saveGState()
    ctx.setShadow(
        offset: CGSize(width: 0, height: -s * 0.018),
        blur: s * 0.04,
        color: NSColor(calibratedWhite: 0, alpha: 0.28).cgColor
    )
    NSColor.black.setFill()
    bgPath.fill()
    ctx.restoreGState()

    // Clip to squircle and fill gradient (Bilibili Coral Pink -> Violet -> Sky Blue)
    ctx.saveGState()
    bgPath.addClip()
    let colorSpace = CGColorSpaceCreateDeviceRGB()
    let colors = [
        NSColor(calibratedRed: 0.99, green: 0.42, blue: 0.61, alpha: 1.0).cgColor,
        NSColor(calibratedRed: 0.54, green: 0.44, blue: 0.95, alpha: 1.0).cgColor,
        NSColor(calibratedRed: 0.13, green: 0.70, blue: 0.92, alpha: 1.0).cgColor,
    ] as CFArray
    let locations: [CGFloat] = [0.0, 0.52, 1.0]
    if let gradient = CGGradient(colorsSpace: colorSpace, colors: colors, locations: locations) {
        ctx.drawLinearGradient(
            gradient,
            start: CGPoint(x: cardRect.minX, y: cardRect.maxY),
            end: CGPoint(x: cardRect.maxX, y: cardRect.minY),
            options: []
        )
    }

    // Subtle glossy top highlight arc
    let glossRect = CGRect(
        x: cardRect.minX - s * 0.1,
        y: cardRect.midY + s * 0.04,
        width: cardRect.width + s * 0.2,
        height: cardRect.height * 0.75
    )
    let glossPath = NSBezierPath(ovalIn: glossRect)
    NSColor(calibratedWhite: 1.0, alpha: 0.12).setFill()
    glossPath.fill()
    ctx.restoreGState()

    // Crisp inner rim highlight
    NSColor(calibratedWhite: 1.0, alpha: 0.26).setStroke()
    bgPath.lineWidth = max(1.0, s * 0.008)
    bgPath.stroke()

    // Stylized TV frame + antennas in white
    ctx.saveGState()
    ctx.setShadow(
        offset: CGSize(width: 0, height: -s * 0.012),
        blur: s * 0.025,
        color: NSColor(calibratedWhite: 0, alpha: 0.22).cgColor
    )

    let tvWidth = s * 0.50
    let tvHeight = s * 0.38
    let tvRect = CGRect(
        x: (s - tvWidth) / 2.0,
        y: (s - tvHeight) / 2.0 - s * 0.03,
        width: tvWidth,
        height: tvHeight
    )

    // Twin antennas
    let antennaStroke = max(2.0, s * 0.036)
    ctx.setStrokeColor(NSColor.white.cgColor)
    ctx.setLineWidth(antennaStroke)
    ctx.setLineCap(.round)

    let topY = tvRect.maxY - s * 0.008
    ctx.move(to: CGPoint(x: s * 0.43, y: topY))
    ctx.addLine(to: CGPoint(x: s * 0.35, y: topY + s * 0.085))
    ctx.strokePath()

    ctx.move(to: CGPoint(x: s * 0.57, y: topY))
    ctx.addLine(to: CGPoint(x: s * 0.65, y: topY + s * 0.085))
    ctx.strokePath()

    // TV Body shell
    let tvCorner = tvWidth * 0.18
    let tvOuter = NSBezierPath(roundedRect: tvRect, xRadius: tvCorner, yRadius: tvCorner)
    NSColor.white.setFill()
    tvOuter.fill()
    ctx.restoreGState()

    // Inner dark glass screen cutout
    let screenInset = s * 0.045
    let screenRect = tvRect.insetBy(dx: screenInset, dy: screenInset)
    let screenPath = NSBezierPath(roundedRect: screenRect, xRadius: tvCorner * 0.62, yRadius: tvCorner * 0.62)
    NSColor(calibratedRed: 0.12, green: 0.13, blue: 0.22, alpha: 0.92).setFill()
    screenPath.fill()

    // Vibrant download arrow inside the TV screen
    let cx = screenRect.midX
    let cy = screenRect.midY
    let arrowColor = NSColor(calibratedRed: 0.99, green: 0.46, blue: 0.64, alpha: 1.0)
    ctx.setStrokeColor(arrowColor.cgColor)
    ctx.setFillColor(arrowColor.cgColor)
    ctx.setLineWidth(max(2.0, s * 0.040))
    ctx.setLineCap(.round)
    ctx.setLineJoin(.round)

    // Arrow shaft + chevron
    let topShaftY = cy + screenRect.height * 0.24
    let botTipY = cy - screenRect.height * 0.14
    let wingX = screenRect.width * 0.16
    let wingY = cy + screenRect.height * 0.03

    ctx.move(to: CGPoint(x: cx, y: topShaftY))
    ctx.addLine(to: CGPoint(x: cx, y: botTipY))
    ctx.strokePath()

    ctx.move(to: CGPoint(x: cx - wingX, y: wingY))
    ctx.addLine(to: CGPoint(x: cx, y: botTipY))
    ctx.addLine(to: CGPoint(x: cx + wingX, y: wingY))
    ctx.strokePath()

    // Small base tray line under arrow
    let trayY = cy - screenRect.height * 0.28
    let trayHalfW = screenRect.width * 0.20
    ctx.setStrokeColor(NSColor(calibratedRed: 0.20, green: 0.76, blue: 0.96, alpha: 1.0).cgColor)
    ctx.setLineWidth(max(1.5, s * 0.028))
    ctx.move(to: CGPoint(x: cx - trayHalfW, y: trayY))
    ctx.addLine(to: CGPoint(x: cx + trayHalfW, y: trayY))
    ctx.strokePath()

    NSGraphicsContext.restoreGraphicsState()
    return rep.representation(using: .png, properties: [:])
}

let fm = FileManager.default
let tempIconset = URL(fileURLWithPath: NSTemporaryDirectory())
    .appendingPathComponent("BiliDownloader_\(UUID().uuidString).iconset", isDirectory: true)
try fm.createDirectory(at: tempIconset, withIntermediateDirectories: true)

let specs: [(String, Int)] = [
    ("icon_16x16.png", 16),
    ("icon_16x16@2x.png", 32),
    ("icon_32x32.png", 32),
    ("icon_32x32@2x.png", 64),
    ("icon_128x128.png", 128),
    ("icon_128x128@2x.png", 256),
    ("icon_256x256.png", 256),
    ("icon_256x256@2x.png", 512),
    ("icon_512x512.png", 512),
    ("icon_512x512@2x.png", 1024),
]

for (filename, px) in specs {
    guard let png = drawIcon(size: px) else {
        fputs("Failed to draw icon size \(px)\n", stderr)
        exit(1)
    }
    try png.write(to: tempIconset.appendingPathComponent(filename))
}

let outURL = URL(fileURLWithPath: outputIcnsPath)
try? fm.createDirectory(at: outURL.deletingLastPathComponent(), withIntermediateDirectories: true)

let proc = Process()
proc.executableURL = URL(fileURLWithPath: "/usr/bin/iconutil")
proc.arguments = ["-c", "icns", tempIconset.path, "-o", outURL.path]
try proc.run()
proc.waitUntilExit()
try? fm.removeItem(at: tempIconset)

if proc.terminationStatus != 0 {
    fputs("iconutil failed with status \(proc.terminationStatus)\n", stderr)
    exit(proc.terminationStatus)
}
print("Generated AppIcon at \(outURL.path)")
