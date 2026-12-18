import Foundation
import SwiftUI
import AppKit
import MuseLoopKit

/// 赛马 v2（注意优先）的离屏截图入口。
///
/// 渲染的是真的界面：RaceWorkbenchShell 的侧栏 / 首屏 / 右侧检视器，
/// 数据连本机真实 cao-server（127.0.0.1:9889）。没有数据的地方渲染它自己的空态，
/// 不编数据。
@MainActor
enum RaceScreenShots {
    /// 渲染结果摘要：JSON 文本 + 是否成功。
    struct Summary {
        let json: String
        let succeeded: Bool
    }

    /// 一张截图。
    struct Shot {
        let fileName: String
        let title: String
        let dataNote: String
        let isEmptyState: Bool
        let width: CGFloat
        let height: CGFloat
        let view: AnyView
    }

    /// 渲染全部界面。
    static func run(outputDirectory: URL) -> Summary {
        let fm = FileManager.default
        do {
            try fm.createDirectory(at: outputDirectory, withIntermediateDirectories: true)
        } catch {
            return Summary(json: jsonText(["error": "建不了输出目录：" + describe(error)]), succeeded: false)
        }

        var rendered: [[String: Any]] = []
        var failures: [[String: Any]] = []

        for shot in buildShots() {
            let url = outputDirectory.appendingPathComponent(shot.fileName + ".png")
            do {
                let size = try render(shot.view, width: shot.width, height: shot.height, to: url)
                rendered.append([
                    "file": shot.fileName + ".png",
                    "title": shot.title,
                    "data": shot.dataNote,
                    "emptyState": shot.isEmptyState,
                    "pixels": String(describing: size.width) + "x" + String(describing: size.height),
                    "bytes": size.bytes
                ])
                print("渲染 " + shot.fileName + ".png — " + shot.title)
            } catch {
                failures.append(["file": shot.fileName + ".png", "error": describe(error)])
                print("渲染失败 " + shot.fileName + ".png：" + describe(error))
            }
        }

        let index = indexMarkdown(rendered: rendered, failures: failures)
        let indexURL = outputDirectory.appendingPathComponent("index.md")
        try? index.write(to: indexURL, atomically: true, encoding: .utf8)

        let payload: [String: Any] = [
            "outputDirectory": outputDirectory.path,
            "index": indexURL.path,
            "renderedCount": rendered.count,
            "failedCount": failures.count,
            "screens": rendered,
            "failures": failures
        ]
        return Summary(json: jsonText(payload), succeeded: failures.isEmpty && !rendered.isEmpty)
    }

    // MARK: - 界面清单

    private static func buildShots() -> [Shot] {
        var shots: [Shot] = []
        let dark = RaceTheme(themeID: "orchestrate", mode: .dark)
        let light = RaceTheme(themeID: "orchestrate", mode: .light)

        // 1) 默认态：首屏「需要你处理」，暗色，真数据。
        let model = RaceWorkbenchModel()
        model.refresh()
        let live = model.terminals.count
        let note = "真实数据（连本机 cao-server 127.0.0.1:9889：session "
            + String(model.sessions.count) + " 个、terminal " + String(live)
            + " 个、等你+待你看 " + String(model.attentionCount) + " 条）"
        shots.append(Shot(
            fileName: "01-attention-dark",
            title: "首屏「需要你处理」（暗色）",
            dataNote: note,
            isEmptyState: false,
            width: 1440,
            height: 900,
            view: AnyView(RaceWorkbenchShell(model: model, theme: dark, scrolls: false))
        ))

        // 2) 有数据态：右侧检视器切到「回执」，读的是同一个 terminal 的真实收件箱。
        shots.append(Shot(
            fileName: "02-receipt-inspector-dark",
            title: "首屏 + 右侧检视器「回执」页（暗色）",
            dataNote: "真实数据（回执来自 cao-server 的 /terminals/{id}/inbox/messages，共 "
                + String(model.inboxMessages.count) + " 条）",
            isEmptyState: model.inboxMessages.isEmpty,
            width: 1440,
            height: 900,
            view: AnyView(RaceWorkbenchShell(
                model: model,
                theme: dark,
                scrolls: false,
                initialInspectorTab: .receipt
            ))
        ))

        // 3) 审批页：真实 workflow 运行的计划（读不到就是它自己的空态）。
        let planNote = model.planSummary != nil
            ? "真实数据（" + model.planSummary! + "）"
            : "空态（本机没有待批的 workflow 计划）"
        shots.append(Shot(
            fileName: "03-approval-inspector-dark",
            title: "首屏 + 右侧检视器「审批」页（暗色）",
            dataNote: planNote,
            isEmptyState: model.planSummary == nil,
            width: 1440,
            height: 900,
            view: AnyView(RaceWorkbenchShell(
                model: model,
                theme: dark,
                scrolls: false,
                initialInspectorTab: .approval
            ))
        ))

        // 4) 空态：把数据源指向一个没人监听的端口，界面显示的是它自己的空态与报错。
        let emptyModel = RaceWorkbenchModel(
            client: CAOClient(
                baseURL: URL(string: "http://127.0.0.1:9")!,
                token: nil,
                timeout: 2
            )
        )
        emptyModel.refresh()
        shots.append(Shot(
            fileName: "04-empty-state",
            title: "空态：连不上 cao-server 时的首屏",
            dataNote: "空态（数据源指向 http://127.0.0.1:9，没有 cao-server 在听；"
                + "界面显示的是它自己的空态与报错，不是假数据）",
            isEmptyState: true,
            width: 1440,
            height: 900,
            view: AnyView(RaceWorkbenchShell(model: emptyModel, theme: dark, scrolls: false))
        ))

        // 5) 窄窗口 1100×760：检视器自动收起。
        shots.append(Shot(
            fileName: "05-narrow-1100x760",
            title: "窄窗口 1100×760（检视器收起）",
            dataNote: note,
            isEmptyState: false,
            width: 1100,
            height: 760,
            view: AnyView(RaceWorkbenchShell(model: model, theme: dark, showsInspector: false, scrolls: false))
        ))

        // 6) 浅色主题。
        shots.append(Shot(
            fileName: "06-attention-light",
            title: "首屏「需要你处理」（浅色）",
            dataNote: note,
            isEmptyState: false,
            width: 1440,
            height: 900,
            view: AnyView(RaceWorkbenchShell(model: model, theme: light, scrolls: false))
        ))

        return shots
    }

    // MARK: - 渲染

    private static func render(
        _ view: AnyView,
        width: CGFloat,
        height: CGFloat,
        to url: URL
    ) throws -> (width: Int, height: Int, bytes: Int) {
        // 内容比窗口高时（窄窗口）按真窗口那样：顶部对齐、下面被裁掉。
        let renderer = ImageRenderer(content: view.frame(width: width, height: height, alignment: .top).clipped())
        renderer.scale = 2
        guard let image = renderer.nsImage,
              let tiff = image.tiffRepresentation,
              let bitmap = NSBitmapImageRep(data: tiff) else {
            throw ScreenShotError.renderFailed
        }
        guard let png = bitmap.representation(using: .png, properties: [:]) else {
            throw ScreenShotError.encodeFailed
        }
        try png.write(to: url)
        return (bitmap.pixelsWide, bitmap.pixelsHigh, png.count)
    }

    // MARK: - index.md

    private static func indexMarkdown(rendered: [[String: Any]], failures: [[String: Any]]) -> String {
        var lines: [String] = []
        lines.append("# 赛马 v2（注意优先）截图")
        lines.append("")
        lines.append("渲染方式：App 自检开关 --render-screens，SwiftUI ImageRenderer 离屏渲染，2 倍像素。")
        lines.append("数据来源：本机真实 cao-server（127.0.0.1:9889）。空态那一张把数据源指向")
        lines.append("http://127.0.0.1:9（没有服务在听），界面显示的是它自己的空态与报错。")
        lines.append("")
        lines.append("| 文件 | 界面 | 数据 | 状态 | 像素 |")
        lines.append("| --- | --- | --- | --- | --- |")
        for row in rendered {
            let empty = (row["emptyState"] as? Bool) == true
            lines.append("| " + String(describing: row["file"] ?? "")
                + " | " + String(describing: row["title"] ?? "")
                + " | " + String(describing: row["data"] ?? "")
                + " | " + (empty ? "空态" : "真实数据")
                + " | " + String(describing: row["pixels"] ?? "") + " |")
        }
        if !failures.isEmpty {
            lines.append("")
            lines.append("渲染失败的：")
            for failure in failures {
                lines.append("- " + String(describing: failure["file"] ?? "") + "："
                    + String(describing: failure["error"] ?? ""))
            }
        }
        lines.append("")
        lines.append("已知限制：终端实时画面是 AppKit 视图，离屏渲染出不来（检视器里写了这句话）。")
        return lines.joined(separator: "\n") + "\n"
    }

    // MARK: - 小工具

    enum ScreenShotError: Error {
        case renderFailed
        case encodeFailed
    }

    private static func describe(_ error: Error) -> String {
        if let cao = error as? CAOError { return cao.description }
        return String(describing: error)
    }

    private static func jsonText(_ payload: [String: Any]) -> String {
        guard let data = try? JSONSerialization.data(withJSONObject: payload, options: [.prettyPrinted, .sortedKeys]),
              let text = String(data: data, encoding: .utf8) else {
            return "{}"
        }
        return text
    }
}
