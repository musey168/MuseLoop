import Foundation
import Darwin
import MuseLoopKit

/// 票 #51（静默失败专项）的第 2、4、5、6 条。
///
/// 2. 非法 UTF-8 的终端输入：以前只写一行日志，界面上一点提示都没有，
///    用户不知道自己的字被换成了 U+FFFD。现在必须有人话 + 下一步。
/// 4. 终端映射的范围：以前把「CAO 已删 session 但 hc 终端还活着」直接丢掉，
///    这种终端不会出现在 anomalies 里，等于没人知道它还在跑。
/// 5. CAOTransport.send 的结果变量是跨线程读写的裸 var，靠 semaphore 顺序凑合可见性。
/// 6. deliveredFrames 在「帧只是排队」时也 +1，账目对不上。
///
/// 约定：真链路，不 mock。
/// - 第 2、4 条用真实的协议形状做夹具（转换器与映射都是纯函数）；
/// - 第 5 条真的起一个「只接不回」的本地 TCP 端口，并发打它；
/// - 第 6 条真的建一条连不上的终端连接，看排队中的帧有没有被算成「送出去了」。
enum SilentFailure51bChecks {
    static func run(_ runner: CheckRunner) {
        runner.check("非法 UTF-8 的输入必须有人话提示和下一步") {
            try checkLossyInputHasNotice()
        }
        runner.check("CAO 已删 session 但 hc 终端还活着必须报成孤儿") {
            try checkDeletedSessionTerminalIsOrphan()
        }
        runner.check("HTTP 出口的并发请求结果必须可靠，不能跨线程竞争") {
            try checkTransportConcurrentOutcome()
        }
        runner.check("排队中的帧不算送出去了") {
            try checkQueuedFrameIsNotCountedAsDelivered()
        }
    }

    // MARK: - 第 2 条：非法 UTF-8 的输入要有提示

    /// 裸 0xFF 字节不是合法 UTF-8：送出去时会被替换成 U+FFFD。
    /// 这件事以前只写日志，用户完全不知道自己的字被换了。
    private static func checkLossyInputHasNotice() throws {
        // 非法 UTF-8：一个裸的 0xFF。
        let lossy = TerminalInputCodec.text(fromBytes: [0xFF])
        try require(
            !lossy.lossless,
            "裸 0xFF 字节被判定成无损了（它不是合法 UTF-8）"
        )
        let notice = TerminalInputNotice.notice(for: lossy)
        try require(notice != nil, "非法 UTF-8 的输入没有生成任何提示（用户不会知道字被换了）")
        let text = notice ?? ""
        try require(
            text.contains("无法原样送达"),
            "提示里没说明发生了什么，实际写的是：" + text
        )
        try require(
            text.contains("下一步"),
            "提示里没有下一步，用户不知道该怎么办，实际写的是：" + text
        )
        try require(
            text.contains("UTF-8"),
            "下一步没说清要改用什么输入，实际写的是：" + text
        )

        // 反向确认：正常的 UTF-8 输入不该弹提示（否则提示就成了噪音）。
        let fine = TerminalInputCodec.text(fromBytes: Array("中文 ok".utf8))
        try require(fine.lossless, "中文输入被判定成有损")
        try require(
            TerminalInputNotice.notice(for: fine) == nil,
            "正常输入也弹了提示（提示成了噪音）"
        )
        print("      · 裸 0xFF 被判定成有损并给出提示：" + text)
    }

    // MARK: - 第 4 条：CAO 已删 session，hc 终端还活着

    /// CAO 把 session 删了，hc 里的 terminal 还活着：这种终端以前被 scope 过滤
    /// 直接丢掉，谁都不知道它还在跑。现在必须报成孤儿。
    ///
    /// 但「是我们的 terminal」这件事要先确认：同一个 herdr-core 上别的 cao-server
    /// 建的 terminal 也带 cao.managed=1，认错了就是误报。
    private static func checkDeletedSessionTerminalIsOrphan() throws {
        // 形态一：本 CAO 的 terminal（cao.home 一致）挂在已经删掉的 session 下 → 孤儿。
        let orphan = TerminalMap.build(
            caoTerminals: [caoTerminal("aaaaaaaa", session: "s1", window: "w1")],
            hcTerminals: [
                hcTerminal("t17", identifier: "aaaaaaaa", session: "s1", window: "w1", agentState: "idle", home: "home-ours"),
                hcTerminal("t99", identifier: "bbbbbbbb", session: "s-gone", window: "w9", agentState: "working", home: "home-ours")
            ],
            scopeSessions: ["s1"]
        )
        let orphans = orphan.anomalies.filter { $0.kind == .orphanHCTerminal }
        try require(
            !orphans.isEmpty,
            "CAO 已经删掉的 session 底下还活着的 hc terminal 没有被报成孤儿"
        )
        try require(
            orphans.contains { $0.hcAddress == "t99" },
            "报出来的孤儿不是 t99：" + orphans.map { $0.message }.joined(separator: "；")
        )
        try require(
            orphans.contains { $0.message.contains("s-gone") },
            "孤儿提示里没写清是哪个 session 没的：" + orphans.map { $0.message }.joined(separator: "；")
        )

        // 形态二：本 CAO 拿不到自己的 cao.home（没有在范围内的 terminal）时，
        // 别的 cao-server 的 terminal 不能被当成我们的孤儿 → 归类成来源不明。
        let ownerUnknown = TerminalMap.build(
            caoTerminals: [],
            hcTerminals: [
                hcTerminal("t97", identifier: "dddddddd", session: "s-other", window: "w7", agentState: "working", home: "home-other")
            ],
            scopeSessions: ["s1"]
        )
        try require(
            ownerUnknown.anomalies.filter { $0.kind == .orphanHCTerminal }.isEmpty,
            "本 CAO 认不出自己的 cao.home 时，别的 cao-server 的 terminal 被误报成孤儿了："
                + ownerUnknown.anomalies.map { $0.message }.joined(separator: "；")
        )
        let unknownOrigins = ownerUnknown.anomalies.filter { $0.kind == .unknownOriginHCTerminal }
        try require(
            unknownOrigins.contains { $0.hcAddress == "t97" },
            "归属不明的 terminal 没被标成来源不明：" + ownerUnknown.anomalies.map { $0.message }.joined(separator: "；")
        )

        // 形态三：ourHome 已知，但这个 terminal 的 cao.home 不同 → 确定是别的 cao-server 的。
        let otherServer = TerminalMap.build(
            caoTerminals: [caoTerminal("aaaaaaaa", session: "s1", window: "w1")],
            hcTerminals: [
                hcTerminal("t17", identifier: "aaaaaaaa", session: "s1", window: "w1", agentState: "idle", home: "home-ours"),
                hcTerminal("t97", identifier: "dddddddd", session: "s-other", window: "w7", agentState: "working", home: "home-other")
            ],
            scopeSessions: ["s1"]
        )
        try require(
            otherServer.anomalies.filter { $0.kind == .orphanHCTerminal }.isEmpty,
            "另一个 cao-server 的 terminal 被当成我们的孤儿了："
                + otherServer.anomalies.map { $0.message }.joined(separator: "；")
        )

        // 形态四：没有 cao.session 标签 → 归类成来源不明，不能说「session 被删了」。
        let noSessionLabel = TerminalMap.build(
            caoTerminals: [caoTerminal("aaaaaaaa", session: "s1", window: "w1")],
            hcTerminals: [
                hcTerminal("t17", identifier: "aaaaaaaa", session: "s1", window: "w1", agentState: "idle", home: "home-ours"),
                hcTerminal("t96", identifier: "eeeeeeee", session: nil, window: "w6", agentState: "working", home: "home-ours")
            ],
            scopeSessions: ["s1"]
        )
        try require(
            noSessionLabel.anomalies.filter { $0.kind == .orphanHCTerminal }.isEmpty,
            "没有 cao.session 标签的 terminal 被报成孤儿了："
                + noSessionLabel.anomalies.map { $0.message }.joined(separator: "；")
        )
        let noSessionUnknown = noSessionLabel.anomalies.filter { $0.kind == .unknownOriginHCTerminal }
        try require(
            noSessionUnknown.contains { $0.hcAddress == "t96" },
            "没有 cao.session 标签的 terminal 没被归类成来源不明："
                + noSessionLabel.anomalies.map { $0.message }.joined(separator: "；")
        )
        try require(
            !noSessionUnknown.contains { $0.message.contains("session 被删了") },
            "没有 cao.session 标签的 terminal 被说成「session 被删了」："
                + noSessionUnknown.map { $0.message }.joined(separator: "；")
        )

        // 形态五：已经结束（不活着）的 terminal 不算问题。
        let finished = TerminalMap.build(
            caoTerminals: [],
            hcTerminals: [
                hcTerminal("t98", identifier: "cccccccc", session: "s-gone", window: "w8", agentState: "done", live: false)
            ],
            scopeSessions: ["s1"]
        )
        try require(
            finished.anomalies.filter { $0.kind == .orphanHCTerminal }.isEmpty,
            "已经结束的 terminal 被报成孤儿了（这种不算问题）"
        )

        print("      · session 被删的自家 terminal 报成孤儿；归属不明与别家 cao-server 的不算孤儿")
    }


    // MARK: - 第 5 条：HTTP 出口的并发

    /// 并发打一个「只接不回」的端口：每次请求都必须得到一个说人话的错，
    /// 不能因为结果变量跨线程竞争而少一次、错一次或者干脆卡住。
    private static func checkTransportConcurrentOutcome() throws {
        let server = try SilentTCPServer()
        defer { server.stop() }
        let request = URLRequest(url: server.url)

        let requests = 8
        let collector = ErrorCollector()
        let started = DispatchSemaphore(value: 0)
        DispatchQueue.concurrentPerform(iterations: requests) { _ in
            started.signal()
            started.wait()
            do {
                _ = try CAOTransport.send(
                    request,
                    timeout: 1,
                    usage: "并发检查：打一个只接不回的端口",
                    nextStep: "换个能回应的服务端再试"
                )
                collector.append(nil)
            } catch {
                collector.append(error)
            }
        }

        let results = collector.results()
        try requireEqual(results.count, requests, "并发请求回来的结果条数")
        for (index, error) in results.enumerated() {
            try require(error != nil, "第 " + String(index) + " 个并发请求居然成功了（服务端明明不回话）")
            let operationError = error as? OperationError
            try require(
                operationError != nil,
                "第 " + String(index) + " 个并发请求抛的不是 OperationError："
                    + String(describing: error)
            )
            let cause = operationError?.cause ?? ""
            try require(
                cause.contains("超时"),
                "第 " + String(index) + " 个并发请求的原因里没说是超时：" + cause
            )
            try require(
                !(operationError?.nextStep.isEmpty ?? true),
                "第 " + String(index) + " 个并发请求的错里没有下一步"
            )
        }
        print("      · " + String(requests) + " 个并发请求打「只接不回」的端口，每一个都拿到带原因和下一步的错")
    }

    // MARK: - 第 6 条：排队中的帧不算送出去了

    /// 帧只是排队（pendingFrames）时，deliveredFrames 不许 +1。
    ///
    /// 真建一条连不上的终端连接：握手永远完不成，帧只会排队。
    private static func checkQueuedFrameIsNotCountedAsDelivered() throws {
        // 会话还没开始（也就没有握手完成）：这一帧只能排队。
        let session = TerminalStreamSession(
            request: URLRequest(url: URL(string: "ws://127.0.0.1:9/terminals/00000000")!)
        )

        try require(!session.isOpen, "连不上的终端会话居然报「已连接」")
        let outcome = session.send(frame: "排队里的输入")
        try requireEqual(outcome, .queued, "握手没完成时这一帧的结果")
        try requireEqual(session.pendingFrameCount, 1, "排队中的帧数")

        // 连接管家这一侧：真的连一个没人听的端口，握手完不成，
        // 排队中的帧不许被算成「已送出」。
        let client = CAOClient(baseURL: URL(string: "http://127.0.0.1:9")!, timeout: 2)
        let coordinator = TerminalStreamCoordinator(terminalID: "00000000", client: client)
        coordinator.sendInput(text: "排队里的输入")
        Thread.sleep(forTimeInterval: 0.2)
        try requireEqual(
            coordinator.deliveredFrameCount,
            0,
            "排队中的帧被算成「已送出」的帧数"
        )
        try require(
            coordinator.queuedFrameCount >= 1,
            "排队中的帧没有出现在排队计数里（排队计数：" + String(coordinator.queuedFrameCount) + "）"
        )
        coordinator.stop()
        session.close()
        print("      · 握手没完成时帧只排队：排队数 " + String(coordinator.queuedFrameCount)
            + "，已送出计数 0（排队不算送出去了）")
    }

    // MARK: - 造数据的小工具

    /// 造一条 CAO 的 terminal 记录。
    private static func caoTerminal(
        _ id: String,
        session: String,
        window: String,
        status: CAOTerminalStatus = .idle
    ) -> CAOTerminalSummary {
        CAOTerminalSummary(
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
            status: status
        )
    }

    /// 造一个 hc 的 terminal（带 CAO 写进去的那套标签）。
    private static func hcTerminal(
        _ address: String,
        identifier: String,
        session: String?,
        window: String,
        agentState: String = "idle",
        name: String? = nil,
        live: Bool = true,
        home: String? = nil
    ) -> HCTerminal {
        var labels: [String: String] = [
            HCTerminalLabels.managed: HCTerminalLabels.managedValue,
            HCTerminalLabels.terminalID: identifier,
            HCTerminalLabels.window: window
        ]
        // session 传 nil 就是「这个 terminal 没有 cao.session 标签」。
        if let session {
            labels[HCTerminalLabels.session] = session
        }
        if let home {
            labels[HCTerminalLabels.home] = home
        }
        return HCTerminal(
            address: address,
            name: name ?? (HCTerminalLabels.terminalNamePrefix + identifier),
            state: live ? "live" : "finished",
            agentState: agentState,
            cwd: "/tmp",
            labels: labels,
            argv: [],
            pid: nil
        )
    }

    /// 并发收集结果（回调在别的线程上）。
    private final class ErrorCollector: @unchecked Sendable {
        private let lock = NSLock()
        private var collected: [Error?] = []

        func append(_ error: Error?) {
            lock.lock()
            collected.append(error)
            lock.unlock()
        }

        func results() -> [Error?] {
            lock.lock()
            defer { lock.unlock() }
            return collected
        }
    }

    /// 一个「只接不回」的本地 TCP 端口：连得上，但永远不说话。
    ///
    /// 用来复现「请求发出去了，服务端就是不回应」——最难查的那类故障。
    /// 真 socket、真并发，不是 mock。
    private final class SilentTCPServer: @unchecked Sendable {
        private let listenFD: Int32
        private let port: UInt16
        private let lock = NSLock()
        private var running = true

        init() throws {
            let fd = socket(AF_INET, SOCK_STREAM, 0)
            guard fd >= 0 else { throw CheckFailure("建 socket 失败") }
            var reuse: Int32 = 1
            setsockopt(fd, SOL_SOCKET, SO_REUSEADDR, &reuse, socklen_t(MemoryLayout<Int32>.size))
            var address = sockaddr_in()
            address.sin_family = sa_family_t(AF_INET)
            address.sin_port = 0
            address.sin_addr.s_addr = inet_addr("127.0.0.1")
            let bound = withUnsafePointer(to: &address) { pointer in
                pointer.withMemoryRebound(to: sockaddr.self, capacity: 1) { socketAddress in
                    bind(fd, socketAddress, socklen_t(MemoryLayout<sockaddr_in>.size))
                }
            }
            guard bound == 0 else {
                close(fd)
                throw CheckFailure("绑定端口失败")
            }
            guard listen(fd, 16) == 0 else {
                close(fd)
                throw CheckFailure("监听端口失败")
            }
            var actual = sockaddr_in()
            var length = socklen_t(MemoryLayout<sockaddr_in>.size)
            _ = withUnsafeMutablePointer(to: &actual) { pointer in
                pointer.withMemoryRebound(to: sockaddr.self, capacity: 1) { socketAddress in
                    getsockname(fd, socketAddress, &length)
                }
            }
            self.listenFD = fd
            self.port = UInt16(bigEndian: actual.sin_port)

            // 后台线程：接受连接，但一个字节都不回。
            Thread.detachNewThread { [weak self] in
                guard let self else { return }
                while self.isRunning {
                    let client = accept(self.listenFD, nil, nil)
                    if client < 0 { break }
                    // 故意不写也不关：连接挂着，模拟「在监听但不回响应」。
                }
            }
        }

        /// 端口地址。
        var url: URL {
            URL(string: "http://127.0.0.1:" + String(port))!
        }

        /// 关掉监听（检查结束时收尾）。
        func stop() {
            lock.lock()
            running = false
            lock.unlock()
            close(listenFD)
        }

        /// 还在跑吗。
        private var isRunning: Bool {
            lock.lock()
            defer { lock.unlock() }
            return running
        }
    }
}
