import Foundation
import SwiftUI
import AppKit
import MuseLoopKit

/// 票 #26 的渲染自检：把关系图这一页真的渲染成位图，证明图真的画出来了。
///
/// 做法：用 SwiftUI 的 ImageRenderer 把 MemoryGraphView 离屏渲染成 PNG，
/// 然后读回像素，数一数有多少个「非背景色」像素点。
/// 界面上人眼看不了的时候，这就是等价的渲染证据。
enum MemoryGraphRenderSelfCheck {
    /// 自检结果：JSON 文本 + 是否成功。
    struct Summary {
        let json: String
        let succeeded: Bool
    }

    /// 渲染一页关系图（真数据、真布局、真绘制）。
    @MainActor
    static func run() -> Summary {
        let model = MemoryGraphModel()
        let entries: [CAOMemorySummary]
        do {
            entries = try CAOMemoryListClient().listMemories(limit: 100)
        } catch {
            return Summary(json: jsonText(["error": describe(error)]), succeeded: false)
        }
        model.reload(entries: entries)
        let deadline = Date().addingTimeInterval(30)
        while Date() < deadline, model.isLoading {
            RunLoop.current.run(until: Date().addingTimeInterval(0.2))
        }
        guard model.errorMessage == nil, !model.nodes.isEmpty else {
            return Summary(
                json: jsonText(["error": model.errorMessage ?? "没有读到记忆，图是空的"]),
                succeeded: false
            )
        }

        let view = MemoryGraphView(model: model)
            .frame(width: 900, height: 560)
        let renderer = ImageRenderer(content: view)
        renderer.scale = 1
        guard let image = renderer.nsImage,
              let tiff = image.tiffRepresentation,
              let bitmap = NSBitmapImageRep(data: tiff) else {
            return Summary(json: jsonText(["error": "渲染不出位图"]), succeeded: false)
        }
        let png = bitmap.representation(using: .png, properties: [:])
        let path = FileManager.default.temporaryDirectory
            .appendingPathComponent("museloop-memory-graph-" + String(ProcessInfo.processInfo.processIdentifier) + ".png")
        try? png?.write(to: path)

        // 数「不是背景色」的像素：背景是画布色（#F7F8FC），节点与边是别的颜色。
        let palette = (try? BrandPalette.loadFromBundledResources()) ?? BrandPalette(hexes: [:])
        let background = palette.hex(for: .canvas)
        let backgroundRGB = Self.rgb(of: background)
        var painted = 0
        var distinctColors = Set<UInt32>()
        for y in 0..<bitmap.pixelsHigh {
            for x in 0..<bitmap.pixelsWide {
                guard let color = bitmap.colorAt(x: x, y: y) else { continue }
                let rgb = color.usingColorSpace(.sRGB) ?? color
                let r = Int(rgb.redComponent * 255)
                let g = Int(rgb.greenComponent * 255)
                let b = Int(rgb.blueComponent * 255)
                let key = UInt32(r << 16 | g << 8 | b)
                distinctColors.insert(key)
                // 与背景色的差距超阈值，就是画上了东西（节点、边、标签、边框）。
                let distance = abs(r - backgroundRGB.0) + abs(g - backgroundRGB.1) + abs(b - backgroundRGB.2)
                if distance > 24 {
                    painted += 1
                }
            }
        }
        let payload: [String: Any] = [
            "nodeCount": model.nodes.count,
            "edgeCount": model.edges.count,
            "pixelWidth": bitmap.pixelsWide,
            "pixelHeight": bitmap.pixelsHigh,
            "paintedPixels": painted,
            "distinctColors": distinctColors.count,
            "pngBytes": png?.count ?? 0,
            "pngPath": path.path
        ]
        // 夹具自己建自己删：位图只是算像素用的中间产物，跑完不留文件。
        try? FileManager.default.removeItem(at: path)
        // 有节点就一定要画上东西（否则图是空白的）。
        guard painted > 0, distinctColors.count > 1 else {
            return Summary(json: jsonText(payload), succeeded: false)
        }

        // 再渲一次整个 memory 面板（关系图那一页）：证明页签切换后图真的在页面上。
        let panelModel = MemoryPanelModel()
        panelModel.refresh()
        let panelDeadline = Date().addingTimeInterval(30)
        while Date() < panelDeadline, panelModel.isLoading {
            RunLoop.current.run(until: Date().addingTimeInterval(0.2))
        }
        let panelGraph = MemoryGraphModel()
        panelGraph.reload(entries: panelModel.displayedEntries)
        let panelGraphDeadline = Date().addingTimeInterval(30)
        while Date() < panelGraphDeadline, panelGraph.isLoading {
            RunLoop.current.run(until: Date().addingTimeInterval(0.2))
        }
        let panelView = MemoryPanelView(
            model: panelModel,
            initialViewMode: .graph,
            graphModel: panelGraph
        )
        .frame(width: 1000, height: 620)
        let panelRenderer = ImageRenderer(content: panelView)
        panelRenderer.scale = 1
        var panelPayload: [String: Any] = [:]
        var panelOK = false
        if let panelImage = panelRenderer.nsImage,
           let panelTiff = panelImage.tiffRepresentation,
           let panelBitmap = NSBitmapImageRep(data: panelTiff) {
            var panelPainted = 0
            for y in 0..<panelBitmap.pixelsHigh {
                for x in 0..<panelBitmap.pixelsWide {
                    guard let color = panelBitmap.colorAt(x: x, y: y) else { continue }
                    let rgb = color.usingColorSpace(.sRGB) ?? color
                    let r = Int(rgb.redComponent * 255)
                    let g = Int(rgb.greenComponent * 255)
                    let b = Int(rgb.blueComponent * 255)
                    let distance = abs(r - backgroundRGB.0) + abs(g - backgroundRGB.1) + abs(b - backgroundRGB.2)
                    if distance > 24 { panelPainted += 1 }
                }
            }
            panelPayload = [
                "panelNodeCount": panelGraph.nodes.count,
                "panelEdgeCount": panelGraph.edges.count,
                "panelPaintedPixels": panelPainted,
                "panelPixelWidth": panelBitmap.pixelsWide,
                "panelPixelHeight": panelBitmap.pixelsHigh
            ]
            panelOK = panelPainted > 0 && !panelGraph.nodes.isEmpty
        } else {
            panelPayload = ["panelError": "渲染不出面板位图"]
        }

        var merged = payload
        for (key, value) in panelPayload {
            merged[key] = value
        }
        merged["panelRendered"] = panelOK
        return Summary(json: jsonText(merged), succeeded: panelOK)
    }

    /// 把错误翻成人话。
    private static func rgb(of hex: String) -> (Int, Int, Int) {
        let cleaned = hex.hasPrefix("#") ? String(hex.dropFirst()) : hex
        var value: UInt64 = 0
        Scanner(string: cleaned).scanHexInt64(&value)
        return (
            Int((value >> 16) & 0xFF),
            Int((value >> 8) & 0xFF),
            Int(value & 0xFF)
        )
    }

    /// 把错误翻成人话。
    private static func describe(_ error: Error) -> String {
        if let caoError = error as? CAOError { return caoError.description }
        if let operationError = error as? OperationError { return operationError.description }
        return String(describing: error)
    }

    /// JSON 序列化。
    private static func jsonText(_ payload: [String: Any]) -> String {
        guard let data = try? JSONSerialization.data(withJSONObject: payload, options: [.prettyPrinted, .sortedKeys]),
              let text = String(data: data, encoding: .utf8) else {
            return "{}"
        }
        return text
    }
}

