import Foundation
import SwiftUI
import AppKit
import MuseLoopKit

/// 票 #15 的无界面自检：分屏工作区。
///
/// 跑的是界面上真正那条路：
/// - 真的建两个 CAO session（自己的夹具，用完删掉，不碰别人的 terminal）；
/// - 真的连上两个终端 WebSocket，收真字节；
/// - 真的把两个 terminal 放进同一屏（画面宿主真的画出了东西）；
/// - 真的切布局（2 格 → 1 格 → 2 格），看回滚内容还在不在；
/// - 真的改画面尺寸，看服务端的终端尺寸有没有跟着变。
///
/// 人眼看界面做不了（worker 终端接不到窗口服务），
/// 所以这里用「App 进程真跑 + 离屏渲染 + 真链路」作等价证据。
enum SplitWorkspaceSelfCheck {
    /// 自检结果：JSON 文本 + 是否成功。
    struct Summary {
        let json: String
        let succeeded: Bool
    }

    /// 跑一遍分屏工作区。
    @MainActor
    static func run() -> Summary {
        trace("开始：建两个自己的 session")
        let client = CAOClient.fromEnvironment()
        // 1. 两个自己的 session（夹具自己建自己删，名字带进程号）。
        let catalog = CAOAgentCatalogClient(client: client)
        let creator = CAOSessionCreator(client: client)
        let pid = String(ProcessInfo.processInfo.processIdentifier)
        var created: [CAOCreatedSession] = []
        do {
            let profiles = try catalog.fetchProfiles()
            guard let profile = profiles.first(where: { $0.loadable }) ?? profiles.first else {
                return failure("服务端一个 profile 都没有")
            }
            for suffix in ["a", "b"] {
                let session = try creator.create(
                    CAOSessionCreateRequest(
                        agentProfile: profile.name,
                        provider: "codex",
                        sessionName: "museloop-split-" + pid + "-" + suffix
                    )
                )
                created.append(session)
            }
        } catch {
            cleanup(client: client, sessions: created)
            return failure("建不出自己的 session：" + describe(error))
        }
        defer { cleanup(client: client, sessions: created) }

        // 2. 把两个 terminal 放进工作区：一个占当前格，一个分屏开。
        let model = SplitWorkspaceModel()
        let summaries = created.map { session in
            CAOTerminalSummary(
                id: session.terminalID,
                sessionName: session.sessionName,
                provider: session.provider,
                agentProfile: session.agentProfile
            )
        }
        model.updateTerminals(summaries)
        guard summaries.count == 2 else {
            return failure("没建出两个 terminal")
        }
        model.open(summaries[0], split: false)
        model.open(summaries[1], split: true)

        trace("session 建好了，开始摆格子")
        // 3. 等两个都连上并且收到真字节。
        let connected = waitUntil(seconds: 60) {
            summaries.allSatisfy { summary in
                guard let session = model.session(for: summary.id) else { return false }
                return session.output.totalBytes > 0
            }
        }
        // 把字节喂进画面（界面刷新时就是这么做的）。
        //
        // 画面要先量出尺寸才有内容可画（SwiftTerm 的第一次布局在下一轮消息循环里），
        // 所以这里等它量好再喂字节。
        for summary in summaries {
            let host = model.host(for: summary.id)
            let sized = waitUntil(seconds: 15) {
                host.sync()
                let size = host.screenSize
                return size.cols >= 8 && size.rows >= 3
            }
            if !sized { host.sync() }
        }
        // 等两块画面都把收到的字节画出来。
        _ = waitUntil(seconds: 15) {
            for summary in summaries {
                model.host(for: summary.id).sync()
            }
            let first = model.host(for: summaries[0].id).visibleText().joined(separator: "\n")
            let second = model.host(for: summaries[1].id).visibleText().joined(separator: "\n")
            return !first.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
                && !second.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
        }
        let hosts = summaries.map { model.host(for: $0.id) }
        let firstText = hosts[0].visibleText().joined(separator: "\n")
        let secondText = hosts[1].visibleText().joined(separator: "\n")
        let firstHasContent = firstText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty == false
        let secondHasContent = secondText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty == false

        trace("等两个 terminal 连上并收到字节")
        // 4. 两个 terminal 同屏：把整页离屏渲染成位图，左右两半都要画上东西。
        let renderBeforeSwitch = renderWorkspace(model: model)

        trace("离屏渲染两格画面")
        // 5. 切布局：2 格 → 1 格 → 2 格，看画面里的历史内容还在不在。
        let contentBeforeSwitch = hosts.map { $0.retainedText().joined(separator: "\n") }
        model.setPaneCount(.one)
        model.setPaneCount(.two)
        for summary in summaries {
            model.host(for: summary.id).sync()
        }
        let contentAfterSwitch = hosts.map { $0.retainedText().joined(separator: "\n") }
        // 两格画面都还有内容，而且还是原来那块画面（宿主没换）。
        let contentKept = contentAfterSwitch.allSatisfy {
            !$0.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
        }
        let sameHost = zip(summaries, hosts).allSatisfy { summary, host in
            model.host(for: summary.id) === host
        }

        // 5b. 滚动回滚的探针：喂固定的一批行，把屏幕滚出历史来，
        // 切布局（摘下来再挂回去）以后历史行必须一行不少。
        let probe = TerminalHostPool().host(for: "museloop-split-probe")
        var probeRemaining: [UInt8] = []
        for line in 0..<200 {
            probeRemaining.append(contentsOf: Array(("MUSELOOP_SCROLLBACK_LINE_" + String(line) + "\r\n").utf8))
        }
        probe.pendingBytes = {
            let out = probeRemaining
            probeRemaining = []
            return out
        }
        let probeContainer = TerminalHostContainerView()
        probeContainer.frame = NSRect(x: 0, y: 0, width: 640, height: 400)
        probe.attach(to: probeContainer)
        _ = waitUntil(seconds: 15) {
            probeContainer.layoutSubtreeIfNeeded()
            probe.sync()
            let size = probe.screenSize
            return size.cols >= 8 && size.rows >= 3
        }
        probe.sync()
        let probeHistoryBefore = probe.historyText()
        probe.detach()
        let probeContainerAfter = TerminalHostContainerView()
        probeContainerAfter.frame = NSRect(x: 0, y: 0, width: 640, height: 400)
        probe.attach(to: probeContainerAfter)
        probe.sync()
        let probeHistoryAfter = probe.historyText()
        let probeKept = probeHistoryBefore.count >= 100
            && Array(probeHistoryAfter.prefix(probeHistoryBefore.count)) == probeHistoryBefore

        // 6. 被缩掉的那一格重新打开：画面宿主还留着，历史内容也还在。
        model.open(summaries[0], split: true)
        for summary in summaries {
            model.host(for: summary.id).sync()
        }
        let reopenedText = hosts[0].visibleText().joined(separator: "\n")
        let reopenedKept = !reopenedText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
        let renderAfterReopen = renderWorkspace(model: model)

        trace("改画面尺寸并等服务端同步")
        // 7. 改画面尺寸：看服务端的终端尺寸有没有跟着变。
        //
        // 用一块独立的画面（不参与 SwiftUI 布局，避免别处的重排干扰）：
        // 画面尺寸变了 → 走界面上那条路（尺寸帧）→ 服务端的终端尺寸跟着变。
        _ = waitUntil(seconds: 30) {
            guard let session = model.session(for: summaries[0].id) else { return false }
            if case .streaming = session.state { return true }
            return false
        }
        let sizeHost = TerminalHostPool().host(for: summaries[0].id + "-size")
        let sizeSession = model.session(for: summaries[0].id)
        sizeHost.onSizeChange = { rows, cols in
            sizeSession?.sendResize(rows: rows, cols: cols)
        }
        let container = TerminalHostContainerView()
        container.frame = NSRect(x: 0, y: 0, width: 640, height: 400)
        sizeHost.attach(to: container)
        container.layoutSubtreeIfNeeded()
        _ = waitUntil(seconds: 15) {
            container.layoutSubtreeIfNeeded()
            sizeHost.sync()
            let size = sizeHost.screenSize
            return size.cols >= 8 && size.rows >= 3
        }
        let sizeAfterAttach = sizeHost.screenSize
        // 再改一次格子大小（模拟布局变化）。
        container.frame = NSRect(x: 0, y: 0, width: 900, height: 520)
        container.layoutSubtreeIfNeeded()
        sizeHost.sync()
        let sizeAfterResize = sizeHost.screenSize
        // 等服务端把尺寸改完。
        var lastServerSize: (cols: Int, rows: Int)?
        let synced = waitUntil(seconds: 30) {
            guard let size = serverSize(terminalID: summaries[0].id) else { return false }
            lastServerSize = size
            return size.cols == sizeAfterResize.cols && size.rows == sizeAfterResize.rows
        }
        let serverSizeAfterResize = synced ? lastServerSize : nil

        let payload: [String: Any] = [
            "sessions": created.map { $0.sessionName },
            "terminals": summaries.map { $0.id },
            "connected": connected,
            "paneCount": model.layout.count.rawValue,
            "visibleTerminals": model.visibleTerminalIDs,
            "firstPaneHasContent": firstHasContent,
            "secondPaneHasContent": secondHasContent,
            "firstPaneTextSample": String(firstText.prefix(160)),
            "secondPaneTextSample": String(secondText.prefix(160)),
            "contentKeptAfterLayoutSwitch": contentKept,
            "sameHostAfterLayoutSwitch": sameHost,
            "contentCharsBeforeSwitch": contentBeforeSwitch.map { $0.count },
            "contentCharsAfterSwitch": contentAfterSwitch.map { $0.count },
            "scrollbackProbeRowsBefore": probeHistoryBefore.count,
            "scrollbackProbeRowsAfter": probeHistoryAfter.count,
            "scrollbackKeptAfterLayoutSwitch": probeKept,
            "sentSize": model.session(for: summaries[0].id)?.sentSize.map { ["rows": $0.rows, "cols": $0.cols] } as Any,
            "reopenedTerminalStillHasContent": reopenedKept,
            "screenSizeAfterAttach": ["cols": sizeAfterAttach.cols, "rows": sizeAfterAttach.rows],
            "screenSizeAfterResize": ["cols": sizeAfterResize.cols, "rows": sizeAfterResize.rows],
            "serverSizeAfterResize": serverSizeAfterResize.map { ["cols": $0.cols, "rows": $0.rows] } as Any,
            "renderedBeforeLayoutSwitch": renderBeforeSwitch,
            "renderedAfterReopen": renderAfterReopen
        ]
        let ok = connected
            && firstHasContent
            && secondHasContent
            && contentKept
            && sameHost
            && probeKept
            && sizeAfterResize.cols != sizeAfterAttach.cols
            && serverSizeAfterResize != nil
            && (renderBeforeSwitch["paintedLeft"] as? Int ?? 0) > 1000
            && (renderBeforeSwitch["paintedRight"] as? Int ?? 0) > 1000
            && reopenedKept
        return Summary(json: jsonText(payload), succeeded: ok)
    }

    // MARK: - 离屏渲染

    /// 把分屏工作区离屏渲染成位图，数左右两半各画了多少像素。
    ///
    /// 左半与右半都画上了东西，就说明两个 terminal 真的在同一屏上。
    private static func renderWorkspace(model: SplitWorkspaceModel) -> [String: Any] {
        let hosting = NSHostingView(rootView: SplitWorkspaceView(model: model))
        hosting.frame = NSRect(x: 0, y: 0, width: 1200, height: 700)
        hosting.layoutSubtreeIfNeeded()
        guard let rep = hosting.bitmapImageRepForCachingDisplay(in: hosting.bounds) else {
            return ["error": "渲染不出位图"]
        }
        hosting.cacheDisplay(in: hosting.bounds, to: rep)
        var left = 0
        var right = 0
        let width = rep.pixelsWide
        let height = rep.pixelsHigh
        for y in 0..<height {
            for x in 0..<width {
                guard let color = rep.colorAt(x: x, y: y) else { continue }
                let rgb = color.usingColorSpace(.sRGB) ?? color
                // 终端画面是深色底（0x0d1117），界面底色是浅色。
                let dark = rgb.redComponent < 0.3 && rgb.greenComponent < 0.3 && rgb.blueComponent < 0.3
                if !dark { continue }
                if x < width / 2 { left += 1 } else { right += 1 }
            }
        }
        return [
            "pixelWidth": width,
            "pixelHeight": height,
            "paintedLeft": left,
            "paintedRight": right
        ]
    }

    // MARK: - 辅助

    /// 进度写到 stderr：自检跑的时候能看出卡在哪一步。
    private static func trace(_ message: String) {
        FileHandle.standardError.write(Data(("[" + message + "]\n").utf8))
    }

    /// 反复跑条件，直到成立或超时（主线程上泵事件循环，让连接与界面能继续跑）。
    @MainActor
    private static func waitUntil(seconds: Double, _ condition: () -> Bool) -> Bool {
        let deadline = Date().addingTimeInterval(seconds)
        while Date() < deadline {
            if condition() { return true }
            RunLoop.current.run(until: Date().addingTimeInterval(0.2))
        }
        return condition()
    }

    /// 读服务端（真 herdr-core）上这个 terminal 的尺寸。
    private static func serverSize(terminalID: String) -> (cols: Int, rows: Int)? {
        let client = HCClient.fromEnvironment()
        defer { client.close() }
        guard let terminals = try? client.terminalList() else { return nil }
        guard let terminal = terminals.first(where: { $0.labels["cao.terminal_id"] == terminalID }),
              let cols = terminal.cols,
              let rows = terminal.rows else {
            return nil
        }
        return (cols, rows)
    }

    /// 建完用完的 session 要删掉，不给别人的 CAO 留垃圾。
    private static func cleanup(client: CAOClient, sessions: [CAOCreatedSession]) {
        for session in sessions where !session.sessionName.isEmpty {
            _ = try? client.request(method: "DELETE", path: "/sessions/" + session.sessionName)
        }
    }

    /// 把错误翻成人话。
    private static func describe(_ error: Error) -> String {
        if let caoError = error as? CAOError { return caoError.description }
        if let operationError = error as? OperationError { return operationError.description }
        return String(describing: error)
    }

    /// 失败结果。
    private static func failure(_ message: String) -> Summary {
        Summary(json: jsonText(["error": message]), succeeded: false)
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
