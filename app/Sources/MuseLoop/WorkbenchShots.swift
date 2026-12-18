import Foundation
import SwiftUI
import AppKit
import MuseLoopKit

/// v1「侧栏工作台」的离屏渲染入口。
///
/// 与 ScreenShots 的区别：界面是 v1 的新外壳（侧栏 + 工具栏 + 检视器），
/// 渲染走 NSHostingView + 离屏 NSWindow 的快照
/// （SwiftUI 的 ScrollView 在 ImageRenderer 下只画出一层壳，列表内容画不出来）。
///
/// 数据全部连本机真实 cao-server；连不上就渲染空态/错误态并在图注写清。
@MainActor
enum WorkbenchShots {
    struct Summary {
        let json: String
        let succeeded: Bool
    }

    struct Shot {
        let fileName: String
        let title: String
        let dataNote: String
        let isEmptyState: Bool
        let width: CGFloat
        let height: CGFloat
        let isDark: Bool
        /// 初始选中的行。
        let selectedRowID: String?
        /// 检视器模式。
        let inspectorMode: WorkbenchShell.InspectorMode
    }

    static func run(outputDirectory: URL) -> Summary {
        let fm = FileManager.default
        do {
            try fm.createDirectory(at: outputDirectory, withIntermediateDirectories: true)
        } catch {
            return Summary(json: jsonText(["error": "建不了输出目录：" + describe(error)]), succeeded: false)
        }

        // —— 真数据：连本机 cao-server ——
        let model = WorkbenchModel()
        model.refresh()
        waitUntil { !model.isLoading }
        let realRows = model.rows
        let firstID = realRows.first?.id
        let note = "真实数据（连本机 cao-server：session 1 个、terminal "
            + String(realRows.count) + " 个、待处理 " + String(model.needsYouCount + model.toReviewCount) + " 个）"
        if let firstID {
            model.loadReceipts(for: firstID)
            waitUntil { !model.receipts.isEmpty }
        }

        let theme = WorkbenchThemeCatalog.default
        let dark = WorkbenchTokens(palette: theme.dark, isDark: true)
        let light = WorkbenchTokens(palette: theme.light, isDark: false)

        // 空态用的模型：它不连服务器，行列表是空的（不造任何假数据）。
        let emptyModel = WorkbenchModel()

        var shots: [Shot] = [
            Shot(
                fileName: "01-default-dark",
                title: "v1 侧栏工作台 · 默认态（暗色，peek 预览）",
                dataNote: note,
                isEmptyState: false,
                width: 1440, height: 900, isDark: true,
                selectedRowID: firstID,
                inspectorMode: .peek
            ),
            Shot(
                fileName: "02-attach-terminal",
                title: "v1 侧栏工作台 · attach（接管成完整终端画面）",
                dataNote: note,
                isEmptyState: false,
                width: 1440, height: 900, isDark: true,
                selectedRowID: firstID,
                inspectorMode: .attach
            ),
            Shot(
                fileName: "03-empty-state",
                title: "v1 侧栏工作台 · 空态（暗色）",
                dataNote: "空态（这个模型没有连服务器：列表为空，界面显示结构化空态）",
                isEmptyState: true,
                width: 1440, height: 900, isDark: true,
                selectedRowID: nil,
                inspectorMode: .peek
            ),
            Shot(
                fileName: "04-narrow-1100x760",
                title: "v1 侧栏工作台 · 窄窗口 1100×760（检视器自动收起）",
                dataNote: note,
                isEmptyState: false,
                width: 1100, height: 760, isDark: true,
                selectedRowID: firstID,
                inspectorMode: .peek
            ),
            Shot(
                fileName: "05-light-theme",
                title: "v1 侧栏工作台 · 浅色主题（Orchestrate light）",
                dataNote: note,
                isEmptyState: false,
                width: 1440, height: 900, isDark: false,
                selectedRowID: firstID,
                inspectorMode: .peek
            ),
            Shot(
                fileName: "06-light-empty",
                title: "v1 侧栏工作台 · 浅色主题空态",
                dataNote: "空态（这个模型没有连服务器：列表为空）",
                isEmptyState: true,
                width: 1440, height: 900, isDark: false,
                selectedRowID: nil,
                inspectorMode: .peek
            )
        ]

        var rendered: [[String: Any]] = []
        var failures: [[String: Any]] = []

        for shot in shots {
            let url = outputDirectory.appendingPathComponent(shot.fileName + ".png")
            let tokens = shot.isDark ? dark : light
            let modelForShot = shot.isEmptyState ? emptyModel : model
            let shell = WorkbenchShell(
                model: modelForShot,
                tokens: tokens,
                selectedRowID: shot.selectedRowID,
                inspectorMode: shot.inspectorMode,
                isInspectorShown: true
            )
            do {
                let size = try render(shell, size: CGSize(width: shot.width, height: shot.height), url: url)
                rendered.append([
                    "file": shot.fileName + ".png",
                    "title": shot.title,
                    "data": shot.dataNote,
                    "emptyState": shot.isEmptyState,
                    "pixels": "\(size.width)x\(size.height)",
                    "bytes": size.bytes
                ])
                print("渲染 " + shot.fileName + ".png — " + shot.title + " — \(size.width)x\(size.height) 像素，\(size.bytes) 字节")
            } catch {
                failures.append(["file": shot.fileName + ".png", "error": describe(error)])
                print("渲染失败 " + shot.fileName + ".png：" + describe(error))
            }
        }

        let indexURL = outputDirectory.appendingPathComponent("index.md")
        try? indexMarkdown(shots: shots, rendered: rendered).write(to: indexURL, atomically: true, encoding: .utf8)

        print("截图目录：" + outputDirectory.path)
        let payload: [String: Any] = [
            "outputDirectory": outputDirectory.path,
            "renderedCount": rendered.count,
            "failedCount": failures.count,
            "screens": rendered,
            "failures": failures
        ]
        return Summary(json: jsonText(payload), succeeded: failures.isEmpty && !rendered.isEmpty)
    }

    /// 离屏渲染：NSHostingView 挂在一个不显示的 NSWindow 上，快照窗口内容视图。
    private static func render(_ view: some View, size: CGSize, url: URL) throws -> (width: Int, height: Int, bytes: Int) {
        let hosting = NSHostingView(rootView: view.frame(width: size.width, height: size.height))
        hosting.frame = NSRect(origin: .zero, size: size)
        let window = NSWindow(
            contentRect: hosting.frame,
            styleMask: [.borderless],
            backing: .buffered,
            defer: false
        )
        window.contentView = hosting
        window.orderFront(nil)
        // 让 SwiftUI 把这一帧布局完（ScrollView 里的内容要一次布局才有）。
        RunLoop.current.run(until: Date().addingTimeInterval(1.5))
        guard let rep = hosting.bitmapImageRepForCachingDisplay(in: hosting.bounds) else {
            throw WorkbenchShotError.renderFailed
        }
        hosting.cacheDisplay(in: hosting.bounds, to: rep)
        guard let png = rep.representation(using: .png, properties: [:]) else {
            throw WorkbenchShotError.encodeFailed
        }
        try png.write(to: url)
        window.orderOut(nil)
        return (rep.pixelsWide, rep.pixelsHigh, png.count)
    }

    enum WorkbenchShotError: Error {
        case renderFailed
        case encodeFailed
    }

    private static func waitUntil(_ condition: () -> Bool, timeout: TimeInterval = 25) -> Bool {
        let deadline = Date().addingTimeInterval(timeout)
        while Date() < deadline {
            if condition() { return true }
            RunLoop.current.run(until: Date().addingTimeInterval(0.1))
        }
        return condition()
    }

    private static func describe(_ error: Error) -> String {
        if let cao = error as? CAOError { return cao.description }
        if let operation = error as? OperationError { return operation.description }
        return String(describing: error)
    }

    private static func jsonText(_ payload: [String: Any]) -> String {
        guard let data = try? JSONSerialization.data(withJSONObject: payload, options: [.prettyPrinted, .sortedKeys]),
              let text = String(data: data, encoding: .utf8) else { return "{}" }
        return text
    }

    private static func indexMarkdown(shots: [Shot], rendered: [[String: Any]]) -> String {
        var lines: [String] = []
        lines.append("# v1 侧栏工作台 · 截图索引")
        lines.append("")
        lines.append("渲染方式：NSHostingView + 离屏 NSWindow 快照（SwiftUI 的 ScrollView 在 ImageRenderer 下画不出列表内容），像素倍率 2。")
        lines.append("主题：旧 MuseLoop 的 Orchestrate（深浅两套），颜色与 token 走 docs/DESIGN.md。")
        lines.append("数据：本机真实 cao-server（127.0.0.1:9889）。")
        lines.append("")
        lines.append("| 文件 | 界面 | 数据 | 尺寸 |")
        lines.append("| --- | --- | --- | --- |")
        for shot in shots {
            let file = shot.fileName + ".png"
            let row = rendered.first { ($0["file"] as? String) == file }
            let size = (row?["pixels"] as? String) ?? "（渲染失败）"
            lines.append("| `" + file + "` | " + shot.title + " | " + shot.dataNote + " | " + size + " |")
        }
        lines.append("")
        lines.append("每张图的字节数：")
        for row in rendered {
            lines.append("- `" + String(describing: row["file"] ?? "") + "`：" + String(describing: row["bytes"] ?? "") + " 字节")
        }
        return lines.joined(separator: "\n") + "\n"
    }
}
