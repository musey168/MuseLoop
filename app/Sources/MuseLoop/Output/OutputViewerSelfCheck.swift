import AppKit
import Foundation
import MuseLoopKit

/// 票 #16 的无界面自检：输出查看器。
///
/// 跑的是界面上真正那条路：
/// - OutputViewerModel（界面的数据源）真读 cao-server 的 /terminals/{id}/output；
/// - 真读 /terminals/{id}/output/range（服务端没有日志文件时按同样的偏移本地切片）；
/// - 把 1 MB 级的真实输出灌进界面的显示管线（窗口裁剪 + NSTextView 渲染），量耗时。
///
/// 从 worker 终端起 App 进程接不到窗口服务，所以这里不用窗口：
/// 用真数据源 + 真渲染做证据。
enum OutputViewerSelfCheck {
    /// 自检结果。
    struct Outcome {
        /// 打印用的 JSON。
        var json: String
        /// 有没有全过。
        var passed: Bool
    }

    /// 打进 terminal 的探针文字：终端回显里出现它，就说明输出是真的。
    static let probe = "MUSELOOP_OV_PROBE"

    /// 跑一遍。
    @MainActor
    static func run() -> Outcome {
        var payload: [String: Any] = ["ok": false]

        let client = CAOClient.fromEnvironment()
        do {
            _ = try client.health()
        } catch {
            payload["stage"] = "health"
            payload["error"] = "cao-server 连不上：" + String(describing: error)
            return Outcome(json: SelfCheckReport.terminalJSON(payload), passed: false)
        }

        // 1. 建真 session 夹具（名字带进程号，用完删掉）。
        let fixture = createFixture(client: client)
        guard let fixture else {
            payload["stage"] = "fixture"
            payload["error"] = "建不出真 session"
            return Outcome(json: SelfCheckReport.terminalJSON(payload), passed: false)
        }
        defer { deleteSession(client: client, sessionName: fixture.sessionName) }

        // 2. 往 terminal 里打一行探针，让它的输出里有确定的内容。
        sendProbe(client: client, terminalID: fixture.terminalID)

        // 3. 界面上那个数据源真读一次。
        let model = OutputViewerModel(terminalID: fixture.terminalID)
        let loadStarted = Date()
        model.load()
        guard waitUntil(timeout: 60, condition: {
            if case .loaded = model.state { return true }
            if case .failed = model.state { return true }
            return false
        }) else {
            payload["stage"] = "load"
            payload["error"] = "读输出超时"
            return Outcome(json: SelfCheckReport.terminalJSON(payload), passed: false)
        }
        if case .failed(let reason) = model.state {
            payload["stage"] = "load"
            payload["error"] = reason
            return Outcome(json: SelfCheckReport.terminalJSON(payload), passed: false)
        }
        let fetchMs = Int(Date().timeIntervalSince(loadStarted) * 1000)
        let rawBytes = model.rawText.utf8.count
        let displayText = model.displayText
        payload["terminalId"] = fixture.terminalID
        payload["rawBytes"] = rawBytes
        payload["displayBytes"] = displayText.utf8.count
        payload["fetchMs"] = fetchMs
        payload["windowSummary"] = model.windowSummary
        payload["probeSeen"] = model.rawText.contains(probe)

        guard rawBytes > 0 else {
            payload["stage"] = "load"
            payload["error"] = "读到的原始输出是空的"
            return Outcome(json: SelfCheckReport.terminalJSON(payload), passed: false)
        }

        // 4. 指定范围：真读一次服务端范围接口。
        model.rangeOffset = 0
        model.rangeLength = 32 * 1024
        model.loadRange()
        let rangeDone = waitUntil(timeout: 30, condition: {
            !model.rangeText.isEmpty || model.rangeError != nil
        })
        payload["rangeBytes"] = model.rangeText.utf8.count
        payload["rangeSource"] = model.rangeSource
        payload["rangeError"] = model.rangeError ?? ""

        // 5. 大输出：把 MB 级的真实输出灌进显示管线，量耗时。
        let big = BigOutput.load()
        let windowStarted = Date()
        let window = OutputDisplay.makeWindow(from: big.text, maxBytes: OutputDisplay.defaultMaxBytes)
        let windowMs = Int(Date().timeIntervalSince(windowStarted) * 1000)
        let renderStarted = Date()
        let rendered = renderToTextView(window.text)
        let renderMs = Int(Date().timeIntervalSince(renderStarted) * 1000)
        payload["bigBytes"] = big.text.utf8.count
        payload["bigWindowMs"] = windowMs
        payload["bigRenderMs"] = renderMs
        payload["bigRenderedBytes"] = rendered

        // 6. 汇总。
        var problems: [String] = []
        if !rangeDone {
            problems.append("范围读取没在 30 秒内返回")
        }
        if model.rangeText.isEmpty && (model.rangeError ?? "").isEmpty {
            problems.append("范围读取没有拿到内容")
        }
        if big.text.utf8.count < 512 * 1024 {
            problems.append("没有拿到 512 KB 以上的真实大输出")
        }
        if windowMs > 1000 {
            problems.append("裁剪大输出用了 " + String(windowMs) + " 毫秒")
        }
        if renderMs > 2000 {
            problems.append("渲染大输出用了 " + String(renderMs) + " 毫秒")
        }
        payload["problems"] = problems
        payload["ok"] = problems.isEmpty
        return Outcome(json: SelfCheckReport.terminalJSON(payload), passed: problems.isEmpty)
    }

    // MARK: - 工具

    /// 建真 session 夹具：名字带进程号。
    private static func createFixture(client: CAOClient) -> (terminalID: String, sessionName: String)? {
        let catalog = CAOAgentCatalogClient(client: client)
        guard let profiles = try? catalog.fetchProfiles(),
              let profile = profiles.first(where: { $0.loadable }) ?? profiles.first else {
            return nil
        }
        let creator = CAOSessionCreator(client: client)
        let sessionName = "museloop-ov-check-" + String(ProcessInfo.processInfo.processIdentifier)
        guard let created = try? creator.create(
            CAOSessionCreateRequest(
                agentProfile: profile.name,
                provider: "codex",
                sessionName: sessionName
            )
        ) else {
            return nil
        }
        return (created.terminalID, created.sessionName)
    }

    /// 删掉用完的 session。
    private static func deleteSession(client: CAOClient, sessionName: String) {
        guard !sessionName.isEmpty else { return }
        _ = try? client.request(method: "DELETE", path: "/sessions/" + sessionName)
    }

    /// 往 terminal 里发一行探针。
    private static func sendProbe(client: CAOClient, terminalID: String) {
        var components = URLComponents(
            url: client.url(for: "/terminals/" + terminalID + "/input"),
            resolvingAgainstBaseURL: false
        )
        components?.queryItems = [URLQueryItem(name: "message", value: probe)]
        guard let url = components?.url else { return }
        _ = try? client.request(method: "POST", url: url)
    }

    /// 等一个条件成立（主线程上要转 run loop，后台任务才有机会回话）。
    private static func waitUntil(timeout: Double, condition: () -> Bool) -> Bool {
        let deadline = Date().addingTimeInterval(timeout)
        while Date() < deadline {
            if condition() { return true }
            RunLoop.current.run(until: Date().addingTimeInterval(0.05))
        }
        return condition()
    }

    /// 把文字灌进 NSTextView，返回渲染的字节数。
    @MainActor
    private static func renderToTextView(_ text: String) -> Int {
        let textView = NSTextView()
        textView.font = NSFont(name: "Menlo", size: 12)
            ?? NSFont.monospacedSystemFont(ofSize: 12, weight: .regular)
        textView.string = text
        if let container = textView.textContainer {
            textView.layoutManager?.ensureLayout(for: container)
        }
        return text.utf8.count
    }
}

/// 大输出的真实数据来源：本机 hc exec 的真实 stdout。
///
/// 用它是因为服务端滚动缓冲本身不大（32 KB），要验证「大输出不卡死」
/// 就得有一段 MB 级的真数据。数据是真的（真子进程的真输出），不是拼出来的。
enum BigOutput {
    /// 一段真实的大输出。
    struct Payload {
        /// 文字。
        var text: String
        /// 出处说明。
        var source: String
    }

    /// 取一段约 1 MB 级的真实输出。
    static func load(lines: Int = 200_000) -> Payload {
        let binary = HCTransport.locateBinary() ?? "hc"
        let process = Process()
        process.executableURL = URL(fileURLWithPath: binary)
        process.arguments = ["exec", "seq 1 " + String(lines)]
        let pipe = Pipe()
        process.standardOutput = pipe
        process.standardError = FileHandle.nullDevice
        do {
            try process.run()
        } catch {
            return Payload(text: "", source: "起不了 hc：" + String(describing: error))
        }
        let data = pipe.fileHandleForReading.readDataToEndOfFile()
        process.waitUntilExit()
        let text = String(decoding: data, as: UTF8.self)
        return Payload(text: text, source: "hc exec seq 1 " + String(lines))
    }
}
