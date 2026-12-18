import AppKit
import SwiftUI

/// 离屏渲染工具。
///
/// 固定尺寸渲染成位图，用来检查「组件在固定尺寸下非空、关键元素存在」。
public enum DesignRenderer {
    /// 渲染一张图。返回 nil 表示渲染失败。
    public static func render(_ view: some View, size: CGSize, scale: CGFloat = 1) -> NSImage? {
        // ImageRenderer 是主线程隔离的，调用方（检查与截图入口）都在主线程。
        MainActor.assumeIsolated {
            let renderer = ImageRenderer(content: view.frame(width: size.width, height: size.height))
            renderer.scale = scale
            return renderer.nsImage
        }
    }

    /// 渲染成 PNG 数据。
    public static func pngData(_ view: some View, size: CGSize, scale: CGFloat = 1) -> Data? {
        guard let image = render(view, size: size, scale: scale),
              let tiff = image.tiffRepresentation,
              let bitmap = NSBitmapImageRep(data: tiff),
              let png = bitmap.representation(using: .png, properties: [:]) else {
            return nil
        }
        return png
    }

    /// 把图片转成可逐像素读数的位图。
    public static func bitmap(_ image: NSImage) -> NSBitmapImageRep? {
        let width = Int(image.size.width.rounded())
        let height = Int(image.size.height.rounded())
        guard width > 0, height > 0 else { return nil }
        guard let rep = NSBitmapImageRep(
            bitmapDataPlanes: nil,
            pixelsWide: width,
            pixelsHigh: height,
            bitsPerSample: 8,
            samplesPerPixel: 4,
            hasAlpha: true,
            isPlanar: false,
            colorSpaceName: .deviceRGB,
            bytesPerRow: 0,
            bitsPerPixel: 0
        ) else { return nil }
        rep.size = image.size
        NSGraphicsContext.saveGraphicsState()
        NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: rep)
        image.draw(in: NSRect(origin: .zero, size: image.size))
        NSGraphicsContext.restoreGraphicsState()
        return rep
    }

    /// 一张图的颜色统计。
    public struct PixelSummary {
        /// 不透明像素数。
        public let opaquePixelCount: Int
        /// 量化后的不同颜色数（每通道 5 位）。
        public let distinctColorCount: Int
        /// 最常见的量化颜色。
        public let dominantColorHex: String
        /// 最常见颜色占比。
        public let dominantRatio: Double
        /// 逐像素数据（RGBA）。
        public let pixelData: [UInt8]?

        /// 图里有没有接近这个颜色的像素。
        public func contains(colorHex: String, tolerance: Double = 0.06) -> Bool {
            let target = ThemeColor.parse(colorHex)
            guard let data = pixelData else { return false }
            var offset = 0
            while offset + 3 < data.count {
                let alpha = Double(data[offset + 3]) / 255
                if alpha >= 0.5 {
                    let dr = Double(data[offset]) / 255 - target.r
                    let dg = Double(data[offset + 1]) / 255 - target.g
                    let db = Double(data[offset + 2]) / 255 - target.b
                    let distance = (dr * dr + dg * dg + db * db).squareRoot()
                    if distance <= tolerance { return true }
                }
                offset += 4
            }
            return false
        }
    }

    /// 统计一张图的颜色。
    public static func summarize(_ image: NSImage) -> PixelSummary? {
        guard let rep = bitmap(image), let data = rep.bitmapData else { return nil }
        let bytes = Array(UnsafeBufferPointer(start: data, count: rep.bytesPerRow * rep.pixelsHigh))
        var opaque = 0
        var counts: [Int: Int] = [:]
        var dominantKey = 0
        var dominantCount = 0
        var offset = 0
        while offset + 3 < bytes.count {
            let alpha = bytes[offset + 3]
            if alpha >= 128 {
                opaque += 1
                let red = Int(bytes[offset]) >> 3
                let green = Int(bytes[offset + 1]) >> 3
                let blue = Int(bytes[offset + 2]) >> 3
                let key = (red << 10) | (green << 5) | blue
                let count = (counts[key] ?? 0) + 1
                counts[key] = count
                if count > dominantCount {
                    dominantCount = count
                    dominantKey = key
                }
            }
            offset += 4
        }
        let r = Double((dominantKey >> 10) & 0x1F) * 255 / 31
        let g = Double((dominantKey >> 5) & 0x1F) * 255 / 31
        let b = Double(dominantKey & 0x1F) * 255 / 31
        let dominantHex = ThemeColor.toHex(r / 255, g / 255, b / 255)
        return PixelSummary(
            opaquePixelCount: opaque,
            distinctColorCount: counts.count,
            dominantColorHex: dominantHex,
            dominantRatio: opaque > 0 ? Double(dominantCount) / Double(opaque) : 0,
            pixelData: bytes
        )
    }
}
