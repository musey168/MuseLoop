// 生成 DMG 窗口背景图（白底 + 弧形箭头 + drag to Applications 文案）。
// 用法：swiftc scripts/make-dmg-background.swift -o <out> && <out> <png路径> [宽] [高] [像素倍率]
// 刻意不依赖 SwiftPM（SwiftPM 插件在本机会死锁），只用 AppKit 手绘。

import AppKit
import Foundation

struct Brand {
    static let blue = NSColor(hex: 0x3659DD)
    static let ink = NSColor(hex: 0x202338)
    static let muted = NSColor(hex: 0x74798D)
    static let canvas = NSColor(hex: 0xF7F8FC)
}

extension NSColor {
    convenience init(hex: UInt32) {
        self.init(
            srgbRed: CGFloat((hex >> 16) & 0xFF) / 255.0,
            green: CGFloat((hex >> 8) & 0xFF) / 255.0,
            blue: CGFloat(hex & 0xFF) / 255.0,
            alpha: 1.0
        )
    }
}

func drawBackground(size: NSSize, scale: Int) -> NSBitmapImageRep {
    let pixelWidth = Int(size.width) * scale
    let pixelHeight = Int(size.height) * scale
    guard let rep = NSBitmapImageRep(
        bitmapDataPlanes: nil,
        pixelsWide: pixelWidth,
        pixelsHigh: pixelHeight,
        bitsPerSample: 8,
        samplesPerPixel: 4,
        hasAlpha: true,
        isPlanar: false,
        colorSpaceName: .deviceRGB,
        bytesPerRow: 0,
        bitsPerPixel: 0
    ) else {
        fatalError("cannot create bitmap")
    }
    rep.size = size

    NSGraphicsContext.saveGraphicsState()
    NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: rep)
    NSGraphicsContext.current!.imageInterpolation = .high

    // 背景：白底
    NSColor.white.setFill()
    NSRect(origin: .zero, size: size).fill()

    let midY = size.height * 0.5

    // 弧形箭头：从左侧 App 图标位置指向右侧 Applications
    let start = NSPoint(x: size.width * 0.36, y: midY + size.height * 0.05)
    let end = NSPoint(x: size.width * 0.585, y: midY + size.height * 0.05)
    let arrow = NSBezierPath()
    arrow.move(to: start)
    arrow.curve(
        to: end,
        controlPoint1: NSPoint(x: size.width * 0.44, y: midY + size.height * 0.19),
        controlPoint2: NSPoint(x: size.width * 0.53, y: midY - size.height * 0.09)
    )
    arrow.lineWidth = 7
    arrow.lineCapStyle = .round
    Brand.blue.setStroke()
    arrow.stroke()

    // 箭头头部
    let head = NSBezierPath()
    let headSize: CGFloat = 30
    head.move(to: NSPoint(x: end.x + headSize * 0.45, y: end.y))
    head.line(to: NSPoint(x: end.x - headSize * 0.45, y: end.y + headSize * 0.50))
    head.line(to: NSPoint(x: end.x - headSize * 0.45, y: end.y - headSize * 0.50))
    head.close()
    Brand.blue.setFill()
    head.fill()

    // 文案
    let caption = "drag to Applications" as NSString
    let attributes: [NSAttributedString.Key: Any] = [
        .font: NSFont.systemFont(ofSize: 20, weight: .medium),
        .foregroundColor: Brand.ink,
    ]
    let textSize = caption.size(withAttributes: attributes)
    caption.draw(
        at: NSPoint(
            x: (size.width - textSize.width) / 2,
            y: midY - size.height * 0.22
        ),
        withAttributes: attributes
    )

    NSGraphicsContext.restoreGraphicsState()
    return rep
}

let args = CommandLine.arguments
guard args.count >= 2 else {
    FileHandle.standardError.write(
        Data("usage: make-dmg-background <out.png> [width] [height] [scale]\n".utf8)
    )
    exit(2)
}
let outputPath = args[1]
let width = args.count > 2 ? Double(args[2])! : 660
let height = args.count > 3 ? Double(args[3])! : 400
let scale = args.count > 4 ? Int(args[4])! : 2

let rep = drawBackground(size: NSSize(width: width, height: height), scale: scale)
guard let data = rep.representation(using: .png, properties: [:]) else {
    fatalError("cannot encode png")
}
try data.write(to: URL(fileURLWithPath: outputPath))
print("wrote \(outputPath) (\(rep.pixelsWide)x\(rep.pixelsHigh))")
