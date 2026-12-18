import Foundation
import SwiftUI
import AppKit
import MuseLoopKit

/// 离屏渲染的小工具：把一个视图渲染成位图，数一数画上了多少个像素。
///
/// 界面上人眼看不了的时候，这就是「真的画出来了」的证据。
enum OffscreenRender {
    /// 渲染一个视图，数出不透明像素的个数（画上了东西才算数）。
    @MainActor
    static func paintedPixels<V: View>(
        _ view: V,
        width: CGFloat = 520,
        height: CGFloat = 260
    ) -> Int {
        let renderer = ImageRenderer(content: view.frame(width: width, height: height))
        renderer.scale = 1
        guard let image = renderer.nsImage,
              let tiff = image.tiffRepresentation,
              let bitmap = NSBitmapImageRep(data: tiff) else { return 0 }
        var painted = 0
        for y in 0..<bitmap.pixelsHigh {
            for x in 0..<bitmap.pixelsWide {
                guard let color = bitmap.colorAt(x: x, y: y) else { continue }
                if color.alphaComponent > 0.01 { painted += 1 }
            }
        }
        return painted
    }
}

/// 状态三通道的自检（票 #52 B6）。
///
/// 证明三件事：
/// 1. 三个界面用的同一个组件，三通道都在（图标、文案、朗读短语）；
/// 2. 组件真的画出来了（离屏渲染数像素）；
/// 3. 去掉颜色后语义不丢：纯文本形态也画得出来，朗读短语里带着文案。
enum StateCueSelfCheck {
    /// 自检结果：JSON 文本 + 是否成功。
    struct Summary {
        let json: String
        let succeeded: Bool
    }

    /// 跑一遍三通道自检。
    @MainActor
    static func run() -> Summary {
        let palette = (try? BrandPalette.loadFromBundledResources()) ?? BrandPalette(hexes: [:])
        // 三个界面各取一个真实状态：会话列表的 terminal、workflow 列表的运行、运行详情的步骤。
        let terminal = StateCueFactory.terminal(.processing)
        let run = StateCueFactory.run(
            CAOWorkflowRun(
                runID: "run-selfcheck",
                workflowName: "selfcheck",
                state: "running",
                tier: "yaml",
                startedAt: ""
            )
        )
        let step = StateCueFactory.step(
            CAOWorkflowStepDetail(id: "step-selfcheck", state: "failed", attempts: 1)
        )
        let rows = [
            ("会话列表 · terminal", terminal),
            ("workflow 列表 · 运行", run),
            ("运行详情 · 步骤", step)
        ]
        var payload: [[String: Any]] = []
        var ok = true
        for (name, cue) in rows {
            let iconPixels = OffscreenRender.paintedPixels(
                StateCueView(cue: cue, palette: palette),
                width: 240,
                height: 40
            )
            let glyphPixels = OffscreenRender.paintedPixels(
                StateCueView(cue: cue, palette: palette, style: .glyph),
                width: 240,
                height: 40
            )
            let threeChannels = !cue.icon.isEmpty && !cue.label.isEmpty && !cue.accessibilityPhrase.isEmpty
            let phraseCarriesLabel = cue.accessibilityPhrase.contains(cue.label)
            let painted = iconPixels > 0 && glyphPixels > 0
            if !threeChannels || !phraseCarriesLabel || !painted { ok = false }
            payload.append([
                "surface": name,
                "icon": cue.icon,
                "label": cue.label,
                "accessibilityPhrase": cue.accessibilityPhrase,
                "glyph": cue.glyph,
                "iconPixels": iconPixels,
                "glyphPixels": glyphPixels,
                "threeChannels": threeChannels,
                "phraseCarriesLabel": phraseCarriesLabel
            ])
        }
        let summary = Summary(
            json: jsonText([
                "rows": payload,
                "allPassed": ok,
                "component": "StateCueView",
                "model": "StateCueFactory"
            ]),
            succeeded: ok
        )
        return summary
    }

    /// JSON 序列化。
    private static func jsonText(_ payload: [String: Any]) -> String {
        guard let data = try? JSONSerialization.data(withJSONObject: payload, options: [.prettyPrinted, .sortedKeys]),
              let text = String(data: data, encoding: .utf8) else { return "{}" }
        return text
    }
}
