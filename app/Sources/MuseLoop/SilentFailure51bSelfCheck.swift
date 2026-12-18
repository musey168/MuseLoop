import Foundation
import MuseLoopKit

/// 票 #51（静默失败专项）第 2、4、5、6 条的 App 自检：无界面跑一遍。
///
/// 做什么：
/// 1. 第 2 条：往终端模型里送一段非法 UTF-8 的字节，看界面数据源有没有把
///    「字节没原样送到」摆出来（含下一步）；正常输入不该弹提示。
/// 2. 第 4 条：构造「CAO 已删 session、hc 终端还活着」，看它有没有被报成孤儿。
/// 3. 第 5 条：并发打一个连不上的端口，看每一次都拿到带原因与下一步的错。
/// 4. 第 6 条：连不上的终端连接里排队的帧，不许被算成「已送出」。
///
/// 不 mock：映射与终端连接都走真的代码路径；端口用真的本地端口（没人听）。
@MainActor
enum SilentFailure51bSelfCheck {
    /// 自检结果：JSON 文本 + 是否成功。
    struct Summary {
        let json: String
        let succeeded: Bool
    }

    /// 跑一遍。
    static func run() -> Summary {
        var payload: [String: Any] = [:]
        var succeeded = true

        // 1. 第 2 条：非法 UTF-8 的输入，界面上必须有提示。
        let client = CAOClient(baseURL: URL(string: "http://127.0.0.1:9")!, timeout: 1)
        let coordinator = TerminalStreamCoordinator(terminalID: "00000000", client: client)
        let model = TerminalDetailModel(terminalID: "00000000", coordinator: coordinator)
        model.sendInput(bytes: [0xFF])
        let notice = model.inputNotice
        payload["lossyNotice"] = notice ?? ""
        if let notice {
            payload["lossyHasNextStep"] = notice.contains("下一步")
            if !notice.contains("下一步") {
                succeeded = false
                payload["lossyError"] = "提示里没有下一步：" + notice
            }
        } else {
            succeeded = false
            payload["lossyError"] = "非法 UTF-8 的输入没有在界面上产生任何提示"
        }
        // 下一次正常输入：上一条「字节没原样送到」的提示要撤掉（提示只对最近一次有效）。
        model.sendInput(bytes: Array("中文".utf8))
        payload["noticeClearedAfterGoodInput"] = model.inputNotice == nil
        if model.inputNotice != nil {
            succeeded = false
            payload["noticeClearError"] = "下一次正常输入之后，旧的提示还挂着"
        }
        // 干净的数据源上，正常输入一开始就不该有提示。
        let cleanCoordinator = TerminalStreamCoordinator(terminalID: "00000001", client: client)
        let cleanModel = TerminalDetailModel(terminalID: "00000001", coordinator: cleanCoordinator)
        cleanModel.sendInput(bytes: Array("中文".utf8))
        payload["cleanInputNotice"] = cleanModel.inputNotice ?? ""
        if cleanModel.inputNotice != nil {
            succeeded = false
            payload["cleanInputError"] = "正常输入也弹了提示（提示成了噪音）"
        }
        cleanCoordinator.stop()
        coordinator.stop()

        // 2. 第 4 条：CAO 已删 session，hc 终端还活着 → 孤儿。
        // （要带 cao.home：认得出是本 CAO 的 terminal 才算孤儿。）
        let mapping = TerminalMap.build(
            caoTerminals: [
                caoTerminal("aaaaaaaa", session: "s1", window: "w1")
            ],
            hcTerminals: [
                hcTerminal("t17", identifier: "aaaaaaaa", session: "s1", window: "w1", agentState: "idle", home: "home-ours"),
                hcTerminal("t99", identifier: "bbbbbbbb", session: "s-gone", window: "w9", agentState: "working", home: "home-ours")
            ],
            scopeSessions: ["s1"]
        )
        let orphans = mapping.anomalies.filter { $0.kind == .orphanHCTerminal }
        payload["orphanCount"] = orphans.count
        payload["orphanMessages"] = orphans.map { $0.message }
        if orphans.isEmpty {
            succeeded = false
            payload["orphanError"] = "CAO 已删 session 底下还活着的 hc terminal 没有被报成孤儿"
        }

        // 本 CAO 认不出自己的 cao.home 时，别把别的 cao-server 的 terminal 当成孤儿。
        let foreign = TerminalMap.build(
            caoTerminals: [],
            hcTerminals: [
                hcTerminal("t97", identifier: "dddddddd", session: "s-other", window: "w7", agentState: "working", home: "home-other")
            ],
            scopeSessions: ["s1"]
        )
        let foreignOrphans = foreign.anomalies.filter { $0.kind == .orphanHCTerminal }
        payload["foreignOrphanCount"] = foreignOrphans.count
        payload["unknownOriginCount"] = foreign.anomalies.filter { $0.kind == .unknownOriginHCTerminal }.count
        if !foreignOrphans.isEmpty {
            succeeded = false
            payload["foreignOrphanError"] = "别的 cao-server 的 terminal 被误报成孤儿了："
                + foreignOrphans.map { $0.message }.joined(separator: "；")
        }

        // 3. 第 5 条：并发请求的结果必须可靠。
        let request = URLRequest(url: URL(string: "http://127.0.0.1:9/health")!)
        let collector = CauseCollector()
        let group = DispatchGroup()
        for _ in 0..<8 {
            DispatchQueue.global().async {
                group.enter()
                defer { group.leave() }
                do {
                    _ = try CAOTransport.send(
                        request,
                        timeout: 1,
                        usage: "自检：并发打一个没人听的端口",
                        nextStep: "确认 cao-server 起来了再试"
                    )
                    collector.appendSuccess()
                } catch let error as OperationError {
                    collector.appendCause(error.cause)
                } catch {
                    collector.appendCause(String(describing: error))
                }
            }
        }
        group.wait()
        let failures = collector.successCount()
        let causes = collector.causes()
        payload["concurrentFailures"] = failures
        payload["concurrentCauses"] = causes
        if failures != 0 {
            succeeded = false
            payload["concurrentError"] = "有 " + String(failures) + " 个并发请求没报错（不该发生）"
        }
        if causes.count != 8 {
            succeeded = false
            payload["concurrentCountError"] = "并发请求回来的结果条数不对：" + String(causes.count)
        }

        // 4. 第 6 条：排队中的帧不算送出去了。
        // 会话还没开始（也就没有握手完成）：这一帧只能排队。
        let session = TerminalStreamSession(
            request: URLRequest(url: URL(string: "ws://127.0.0.1:9/terminals/00000000")!)
        )
        let outcome = session.send(frame: "排队里的输入")
        payload["queuedOutcome"] = String(describing: outcome)
        payload["pendingFrameCount"] = session.pendingFrameCount
        if outcome != .queued {
            succeeded = false
            payload["queuedError"] = "握手没完成时帧的结果不对：" + String(describing: outcome)
        }
        let coordinator2 = TerminalStreamCoordinator(terminalID: "00000000", client: client)
        coordinator2.sendInput(text: "排队里的输入")
        payload["deliveredFrameCount"] = coordinator2.deliveredFrameCount
        payload["queuedFrameCount"] = coordinator2.queuedFrameCount
        if coordinator2.deliveredFrameCount != 0 {
            succeeded = false
            payload["deliveredError"] = "排队中的帧被算成了「已送出」：" + String(coordinator2.deliveredFrameCount)
        }
        coordinator2.stop()
        session.close()

        payload["passed"] = succeeded
        return Summary(json: Self.jsonText(payload), succeeded: succeeded)
    }

    /// 造一个 hc 的 terminal（带 CAO 写进去的那套标签）。
    private static func hcTerminal(
        _ address: String,
        identifier: String,
        session: String,
        window: String,
        agentState: String,
        home: String? = nil
    ) -> HCTerminal {
        var labels: [String: String] = [
            HCTerminalLabels.managed: HCTerminalLabels.managedValue,
            HCTerminalLabels.terminalID: identifier,
            HCTerminalLabels.session: session,
            HCTerminalLabels.window: window
        ]
        if let home {
            labels[HCTerminalLabels.home] = home
        }
        return HCTerminal(
            address: address,
            name: HCTerminalLabels.terminalNamePrefix + identifier,
            state: "live",
            agentState: agentState,
            cwd: "/tmp",
            labels: labels,
            argv: [],
            pid: nil
        )
    }

    /// 造一条 CAO 的 terminal 记录。
    private static func caoTerminal(
        _ id: String,
        session: String,
        window: String
    ) -> CAOTerminalSummary {
        return CAOTerminalSummary(
            id: id,
            sessionName: session,
            windowName: window,
            provider: "codex",
            agentProfile: "developer",
            description: nil,
            model: nil,
            workingDirectory: "/tmp",
            lastActive: nil,
            pendingInboxCount: 0,
            status: .idle
        )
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

/// 并发结果收集器（回调在别的线程上，所以要加锁）。
///
/// 为什么放在文件层级、不放在自检那个枚举里：那个枚举标了 @MainActor，
/// 嵌套类型会跟着继承主线程隔离，后台线程回调它就编译不过了。
private final class CauseCollector: @unchecked Sendable {
    private let lock = NSLock()
    private var successes = 0
    private var collected: [String] = []

    func appendSuccess() {
        lock.lock()
        successes += 1
        lock.unlock()
    }

    func appendCause(_ cause: String) {
        lock.lock()
        collected.append(cause)
        lock.unlock()
    }

    func successCount() -> Int {
        lock.lock()
        defer { lock.unlock() }
        return successes
    }

    func causes() -> [String] {
        lock.lock()
        defer { lock.unlock() }
        return collected
    }
}
