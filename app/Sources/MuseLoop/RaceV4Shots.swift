import Foundation
import SwiftUI
import AppKit
import MuseLoopKit

/// 赛马 v4 的离屏截图入口。
///
/// 数据全部连本机 cao-server（`/health`、`/sessions`、每个 session 的 terminal、
/// 每个 terminal 的输出）。读不到就是读不到，图注里写清楚，不 mock。
@MainActor
enum RaceV4Shots {
    /// 渲染结果摘要。
    struct Summary {
        let json: String
        let succeeded: Bool
    }

    /// 一张图。
    struct Shot {
        let fileName: String
        let title: String
        let dataNote: String
        let isEmptyState: Bool
        let width: CGFloat
        let height: CGFloat
        let view: AnyView
    }

    // MARK: - 入口

    static func run(outputDirectory: URL) -> Summary {
        let fm = FileManager.default
        do {
            try fm.createDirectory(at: outputDirectory, withIntermediateDirectories: true)
        } catch {
            return Summary(json: "{\"error\": \"建不了输出目录\"}", succeeded: false)
        }

        let shots = buildShots()
        var rendered: [[String: Any]] = []
        var failures: [[String: Any]] = []

        for shot in shots {
            let url = outputDirectory.appendingPathComponent(shot.fileName + ".png")
            do {
                let size = try render(shot.view, width: shot.width, height: shot.height, to: url)
                rendered.append([
                    "file": shot.fileName + ".png",
                    "title": shot.title,
                    "data": shot.dataNote,
                    "emptyState": shot.isEmptyState,
                    "pixels": "\(size.width)x\(size.height)",
                    "bytes": size.bytes
                ])
                print("渲染 " + shot.fileName + ".png — " + shot.title + " — \(size.width)x\(size.height)")
            } catch {
                failures.append(["file": shot.fileName + ".png", "error": String(describing: error)])
                print("渲染失败 " + shot.fileName + ".png：" + String(describing: error))
            }
        }

        let index = indexMarkdown(shots: shots, rendered: rendered, failures: failures)
        try? index.write(to: outputDirectory.appendingPathComponent("index.md"), atomically: true, encoding: .utf8)

        let payload: [String: Any] = [
            "outputDirectory": outputDirectory.path,
            "renderedCount": rendered.count,
            "failedCount": failures.count,
            "screens": rendered,
            "failures": failures
        ]
        return Summary(json: jsonText(payload), succeeded: failures.isEmpty && !rendered.isEmpty)
    }

    // MARK: - 渲染

    private static func render(_ view: AnyView, width: CGFloat, height: CGFloat, to url: URL) throws -> (width: Int, height: Int, bytes: Int) {
        let renderer = ImageRenderer(content: view.frame(width: width, height: height))
        renderer.scale = 2
        guard let image = renderer.nsImage,
              let tiff = image.tiffRepresentation,
              let bitmap = NSBitmapImageRep(data: tiff) else {
            throw NSError(domain: "race", code: 1)
        }
        guard let png = bitmap.representation(using: .png, properties: [:]) else {
            throw NSError(domain: "race", code: 2)
        }
        try png.write(to: url)
        return (bitmap.pixelsWide, bitmap.pixelsHigh, png.count)
    }

    // MARK: - 数据

    /// 真数据：cao-server 的健康、会话与 terminal。
    private struct RealData {
        var sessionName: String = "—"
        var serverLine: String = "cao-server 连不上"
        var workers: [RaceWorker] = []
        var errorNote: String = ""
        /// 真 plan（待审批时才有）。
        var plan: CAOWorkflowPlan?
    }

    /// 找一个真的、还没批的 plan（脚本层运行才有 plan）。
    private static func pendingPlan(client: CAOClient) -> CAOWorkflowPlan? {
        guard let rows = try? client.get("/workflows/runs").jsonArray else { return nil }
        let approval = CAOPlanApprovalClient(client: client)
        for row in rows {
            guard let runID = row["run_id"] as? String,
                  (row["tier"] as? String) == "script" else { continue }
            guard let plan = try? approval.fetchPlan(runID: runID) else { continue }
            if plan.planID != nil, plan.approved != true { return plan }
        }
        return nil
    }

    private static func loadRealData() -> RealData {
        var data = RealData()
        let client = CAOClient.fromEnvironment()

        // 健康与服务端版本（真的发请求）。
        if let health = try? client.health() {
            let herdr = health.components["herdr"] ?? "未知"
            data.serverLine = "cao-server " + health.version + " · herdr " + herdr + " · " + health.terminalBackend
        } else {
            data.serverLine = "cao-server 连不上（127.0.0.1:9889）"
            data.errorNote = "健康检查失败"
        }

        // 会话与 terminal。
        let snapshot: CAOSessionListSnapshot
        do {
            snapshot = try CAOSessionListClient(client: client).fetchSnapshot()
        } catch {
            data.errorNote = String(describing: error)
            return data
        }
        data.sessionName = snapshot.sessions.first?.name ?? "（无 session）"

        // 待审批的 plan（真的去问 cao-server；没有就没有，不 mock）。
        data.plan = RaceV4Shots.pendingPlan(client: client)

        let reader = CAOOutputReader(client: client)
        for terminal in snapshot.terminals {
            // 每个 terminal 的真实输出（读不到就空，不编）。
            var lines: [String] = []
            if let payload = try? reader.fetchOutput(terminalID: terminal.id, mode: .full) {
                let rendered = PlainTextTerminalRenderer.render(Array(payload.output.utf8))
                lines = rendered.lines.filter { !$0.trimmingCharacters(in: .whitespaces).isEmpty }
                if lines.count > 40 {
                    lines = Array(lines.suffix(40))
                }
            }
            data.workers.append(RaceWorker(
                id: terminal.id,
                profile: terminal.agentProfile,
                provider: terminal.provider,
                task: terminal.description ?? "",
                model: terminal.model ?? "",
                rawStatus: terminal.status.rawValue,
                state: state(of: terminal),
                isFailed: terminal.status == .error,
                lastActive: parseDate(terminal.lastActive),
                pending: terminal.pendingInboxCount,
                output: lines
            ))
        }
        return data
    }

    /// CAO 状态 → 固定六态（DIRECTIONS 的词表）。
    private static func state(of terminal: CAOTerminalSummary) -> RaceState {
        switch terminal.status {
        case .waitingUserAnswer: return .needsYou
        case .processing: return .running
        case .completed: return terminal.pendingInboxCount > 0 ? .toReview : .idle
        case .error: return .idle
        case .idle, .stopped, .unknown: return .idle
        }
    }

    /// ISO8601（带小数秒）解析。
    private static func parseDate(_ raw: String?) -> Date? {
        guard let raw, !raw.isEmpty else { return nil }
        let formatter = ISO8601DateFormatter()
        formatter.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        if let date = formatter.date(from: raw) { return date }
        formatter.formatOptions = [.withInternetDateTime]
        return formatter.date(from: raw)
    }

    // MARK: - 画面清单

    private static func buildShots() -> [Shot] {
        let data = loadRealData()
        let dark = RaceTheme(appearance: .dark)
        let light = RaceTheme(appearance: .light)
        var shots: [Shot] = []

        let note = "真实数据（连本机 cao-server：session " + data.sessionName + "，terminal "
            + String(data.workers.count) + " 个）"

        // 1. 默认态：深色、单格、焦点第一个 worker。
        shots.append(Shot(
            fileName: "01-default-dark",
            title: "默认态：终端工作区（深色，单格）",
            dataNote: note,
            isEmptyState: data.workers.isEmpty,
            width: 1440,
            height: 900,
            view: AnyView(RaceV4Shell(
                theme: dark,
                workers: data.workers,
                sessionName: data.sessionName,
                serverLine: data.serverLine,
                focus: 0,
                split: .single
            ))
        ))

        // 2. 有数据态：左右分屏，两格都是真的 worker。
        shots.append(Shot(
            fileName: "02-data-split-dark",
            title: "有数据态：左右分屏（两格都是真实 terminal）",
            dataNote: note,
            isEmptyState: data.workers.count < 2,
            width: 1440,
            height: 900,
            view: AnyView(RaceV4Shell(
                theme: dark,
                workers: data.workers,
                sessionName: data.sessionName,
                serverLine: data.serverLine,
                focus: 1,
                split: .vertical
            ))
        ))

        // 3. 有数据态：上下分屏 + 焦点在另一个 worker。
        shots.append(Shot(
            fileName: "03-data-split-horizontal-dark",
            title: "有数据态：上下分屏（焦点在第二个 worker）",
            dataNote: note,
            isEmptyState: data.workers.count < 2,
            width: 1440,
            height: 900,
            view: AnyView(RaceV4Shell(
                theme: dark,
                workers: data.workers,
                sessionName: data.sessionName,
                serverLine: data.serverLine,
                focus: 1,
                split: .horizontal
            ))
        ))

        // 4. 空态：一个 worker 都没有时的样子。
        shots.append(Shot(
            fileName: "04-empty-state-dark",
            title: "空态：没有 worker 的工作区",
            dataNote: "空态（真数据里本机此刻有 " + String(data.workers.count) + " 个 terminal，这张图把 worker 列表置空，界面显示的是它自己的空态）",
            isEmptyState: true,
            width: 1440,
            height: 900,
            view: AnyView(RaceV4Shell(
                theme: dark,
                workers: [],
                sessionName: data.sessionName,
                serverLine: data.serverLine,
                focus: 0,
                split: .single
            ))
        ))

        // 5. 窄窗口 1100×760。
        shots.append(Shot(
            fileName: "05-narrow-1100x760-dark",
            title: "窄窗口 1100×760（深色，单格）",
            dataNote: note,
            isEmptyState: data.workers.isEmpty,
            width: 1100,
            height: 760,
            view: AnyView(RaceV4Shell(
                theme: dark,
                workers: data.workers,
                sessionName: data.sessionName,
                serverLine: data.serverLine,
                focus: 0,
                split: .single,
                railWidth: 232
            ))
        ))

        // 6. 浅色主题。
        shots.append(Shot(
            fileName: "06-default-light",
            title: "浅色主题：终端工作区（Orchestrate light）",
            dataNote: note,
            isEmptyState: data.workers.isEmpty,
            width: 1440,
            height: 900,
            view: AnyView(RaceV4Shell(
                theme: light,
                workers: data.workers,
                sessionName: data.sessionName,
                serverLine: data.serverLine,
                focus: 0,
                split: .single
            ))
        ))

        // 7. ⌘K 命令面板（深色）。
        shots.append(Shot(
            fileName: "07-command-palette-dark",
            title: "⌘K 命令面板（深色）",
            dataNote: note,
            isEmptyState: false,
            width: 1440,
            height: 900,
            view: AnyView(RaceV4Shell(
                theme: dark,
                workers: data.workers,
                sessionName: data.sessionName,
                serverLine: data.serverLine,
                focus: 0,
                split: .single,
                paletteVisible: true
            ))
        ))

        // 8. 浅色 + 分屏。
        shots.append(Shot(
            fileName: "08-split-light",
            title: "浅色主题：左右分屏",
            dataNote: note,
            isEmptyState: data.workers.count < 2,
            width: 1440,
            height: 900,
            view: AnyView(RaceV4Shell(
                theme: light,
                workers: data.workers,
                sessionName: data.sessionName,
                serverLine: data.serverLine,
                focus: 0,
                split: .vertical
            ))
        ))

        // 9. peek：不离开列表就能看这个环境最近输出、并直接回一句。
        shots.append(Shot(
            fileName: "09-peek-dark",
            title: "peek：看一个环境最近在说什么并回一句（不离开列表）",
            dataNote: note,
            isEmptyState: data.workers.isEmpty,
            width: 1440,
            height: 900,
            view: AnyView(RaceV4Shell(
                theme: dark,
                workers: data.workers,
                sessionName: data.sessionName,
                serverLine: data.serverLine,
                focus: 0,
                split: .single,
                peekIndex: data.workers.isEmpty ? nil : 1
            ))
        ))

        // 10. 审批卡：只在真的有未批 plan 时出图（没有就不 mock）。
        if let plan = data.plan {
            shots.append(Shot(
                fileName: "10-approval-card-dark",
                title: "审批卡：允许 / 拒绝 / 以后都允许这条（真 plan）",
                dataNote: "真实数据（连本机 cao-server 的待审批 plan：" + plan.runID + "）",
                isEmptyState: false,
                width: 1440,
                height: 900,
                view: AnyView(ZStack {
                    RaceV4Shell(
                        theme: dark,
                        workers: data.workers,
                        sessionName: data.sessionName,
                        serverLine: data.serverLine,
                        focus: 0,
                        split: .single
                    )
                    Color.black.opacity(0.45).ignoresSafeArea()
                    RaceApprovalCard(plan: plan, theme: dark)
                })
            ))
        }

        return shots
    }

    // MARK: - index.md

    private static func indexMarkdown(
        shots: [Shot],
        rendered: [[String: Any]],
        failures: [[String: Any]]
    ) -> String {
        var lines: [String] = []
        lines.append("# 赛马 v4 · 终端优先")
        lines.append("")
        lines.append("渲染：App 自检开关 `--render-screens`，SwiftUI `ImageRenderer` 离屏渲染，2 倍像素。")
        lines.append("")
        lines.append("数据来源：本机 cao-server（`/health`、`/sessions`、每个 session 的 terminal、每个 terminal 的输出）。")
        lines.append("没有 mock：读不到就渲染空态，图注里写清。")
        lines.append("")
        lines.append("| 文件 | 界面 | 数据 | 状态 |")
        lines.append("| --- | --- | --- | --- |")
        for shot in shots {
            let file = shot.fileName + ".png"
            let ok = rendered.contains { ($0["file"] as? String) == file }
            lines.append("| `" + file + "` | " + shot.title + " | " + shot.dataNote + " | "
                + (ok ? (shot.isEmptyState ? "空态" : "真实数据") : "渲染失败") + " |")
        }
        lines.append("")
        lines.append("像素与体积：")
        for row in rendered {
            lines.append("- `" + String(describing: row["file"] ?? "") + "`："
                + String(describing: row["pixels"] ?? "") + " 像素，"
                + String(describing: row["bytes"] ?? "") + " 字节")
        }
        if !failures.isEmpty {
            lines.append("")
            lines.append("渲染失败的：")
            for failure in failures {
                lines.append("- `" + String(describing: failure["file"] ?? "") + "`："
                    + String(describing: failure["error"] ?? ""))
            }
        }
        return lines.joined(separator: "\n") + "\n"
    }

    private static func jsonText(_ payload: [String: Any]) -> String {
        guard let data = try? JSONSerialization.data(withJSONObject: payload, options: [.prettyPrinted, .sortedKeys]),
              let text = String(data: data, encoding: .utf8) else {
            return "{}"
        }
        return text
    }
}
