import Foundation
import MuseLoopKit

/// 票 #44 的检查：CAO terminal 与 herdr-core terminal 的映射。
///
/// 一条 terminal 只显示一条记录；映射错位要能被用例抓住；状态以 CAO 为准。
/// 真实数据那几条连真实的 cao-server 与真实的 hc，不做 mock；
/// 跑不了真实依赖的用例显式 skip。
enum TerminalMapChecks {
    static func run(_ runner: CheckRunner) {
        runner.check("一个 terminal 只出一条记录") {
            try checkOneRowPerTerminal()
        }
        runner.check("映射错位会被用例抓住") {
            try checkMisalignmentCaught()
        }
        runner.check("状态以 CAO 为准") {
            try checkStatusFromCAO()
        }

        // 真实依赖在不在场：不在场就把依赖它的用例显式跳过。
        var serverDown: String? = nil
        do {
            _ = try CAOClient.fromEnvironment().health()
        } catch {
            serverDown = "cao-server 连不上：" + String(describing: error)
        }
        var hcDown: String? = nil
        if HCTransport.locateBinary() == nil {
            hcDown = "PATH 上找不到 hc，也找不到 herdr-core"
        }

        if let serverDown {
            runner.skip("真实 CAO terminal 与 hc terminal 按标签一一对应", serverDown)
            runner.skip("真实列表里同一个 terminal 不出现两条记录", serverDown)
            runner.skip("真实 terminal 的状态以 CAO 为准", serverDown)
            return
        }
        if let hcDown {
            runner.skip("真实 CAO terminal 与 hc terminal 按标签一一对应", hcDown)
            runner.skip("真实列表里同一个 terminal 不出现两条记录", hcDown)
            runner.skip("真实 terminal 的状态以 CAO 为准", hcDown)
            return
        }

        runner.check("真实 CAO terminal 与 hc terminal 按标签一一对应") {
            try checkLiveMapping()
        }
        runner.check("真实列表里同一个 terminal 不出现两条记录") {
            try checkLiveOneRowPerTerminal()
        }
        runner.check("真实 terminal 的状态以 CAO 为准") {
            try checkLiveStatusFromCAO()
        }
    }

    // MARK: - 验收标准对应检查（构造数据，不连外部依赖）

    /// 验收标准 1：一个 terminal 只出一条记录。
    ///
    /// CAO 的 terminal 与 hc 的 terminal 是同一个实体：CAO 有几条，映射结果就几条；
    /// CAO 返回重复（同一个 terminal 标识出现两次）时也只出一条，并把重复记成问题。
    private static func checkOneRowPerTerminal() throws {
        let caoTerminals = [
            caoTerminal("aaaaaaaa", session: "s1", window: "w1", status: .processing),
            caoTerminal("bbbbbbbb", session: "s1", window: "w2", status: .idle)
        ]
        let hcTerminals = [
            hcTerminal("t17", identifier: "aaaaaaaa", session: "s1", window: "w1", agentState: "working"),
            hcTerminal("t18", identifier: "bbbbbbbb", session: "s1", window: "w2", agentState: "idle")
        ]
        let result = TerminalMap.build(caoTerminals: caoTerminals, hcTerminals: hcTerminals)

        try requireEqual(result.terminals.count, 2, "映射出来的记录条数")
        try requireEqual(result.anomalies.count, 0, "正常映射不该有异常")
        try requireEqual(result.terminals[0].caoTerminalID, "aaaaaaaa", "第一条记录的 terminal 标识")
        try requireEqual(result.terminals[0].hcAddress ?? "", "t17", "第一条记录对上的 hc 地址")
        try requireEqual(result.terminals[1].hcAddress ?? "", "t18", "第二条记录对上的 hc 地址")

        // 同一个 hc 地址不能被两条记录认领。
        let addresses = result.terminals.compactMap { $0.hcAddress }
        try requireEqual(Set(addresses).count, addresses.count, "hc 地址唯一性")

        // CAO 返回重复时，只出一条，并报出重复。
        let duplicated = TerminalMap.build(
            caoTerminals: caoTerminals + [caoTerminal("aaaaaaaa", session: "s1", window: "w1", status: .processing)],
            hcTerminals: hcTerminals
        )
        try requireEqual(duplicated.terminals.count, 2, "CAO 返回重复时的记录条数")
        try require(
            duplicated.anomalies.contains { $0.kind == .duplicateCAORecord },
            "CAO 返回重复时没有报出重复问题"
        )
        print("      · 2 个 CAO terminal 映射成 2 条记录；CAO 返回重复时仍然只出 2 条，并报出重复")
    }

    /// 验收标准 2：映射错位能被用例抓住。
    ///
    /// 逐一构造几种错位形态，每种都必须被抓出来（报成异常，不静默认领）：
    /// 1. 两个 CAO terminal 的标签被换位（session / 窗口对不上）；
    /// 2. 终端名指向另一个 terminal（标签与名字互相矛盾）；
    /// 3. hc 里两个 terminal 都标着同一个 CAO terminal 标识；
    /// 4. CAO 有这条 terminal，hc 里没有；
    /// 5. hc 有 terminal，CAO 里没有记录。
    private static func checkMisalignmentCaught() throws {
        // 形态 1：标签换位。CAO 说 aaaaaaaa 在 s1/w1，hc 却把它标在 s2/w2。
        let swapped = TerminalMap.build(
            caoTerminals: [
                caoTerminal("aaaaaaaa", session: "s1", window: "w1"),
                caoTerminal("bbbbbbbb", session: "s1", window: "w2")
            ],
            hcTerminals: [
                hcTerminal("t17", identifier: "aaaaaaaa", session: "s2", window: "w2", agentState: "idle"),
                hcTerminal("t18", identifier: "bbbbbbbb", session: "s1", window: "w1", agentState: "idle")
            ]
        )
        try require(
            swapped.anomalies.contains { $0.kind == .labelMismatch },
            "标签换位没被抓出来：" + swapped.anomalies.map { $0.message }.joined(separator: "；")
        )
        try requireEqual(swapped.mappedTerminals.count, 0, "标签换位时不该认领任何 hc 地址")

        // 形态 2：终端名指向另一个 terminal。
        let renamed = TerminalMap.build(
            caoTerminals: [caoTerminal("aaaaaaaa", session: "s1", window: "w1")],
            hcTerminals: [
                hcTerminal("t17", identifier: "aaaaaaaa", session: "s1", window: "w1", agentState: "idle", name: "cao-bbbbbbbb")
            ]
        )
        try require(
            renamed.anomalies.contains { $0.kind == .labelMismatch },
            "终端名错位没被抓出来：" + renamed.anomalies.map { $0.message }.joined(separator: "；")
        )

        // 形态 3：两个 hc terminal 都标着同一个 CAO terminal 标识。
        let conflict = TerminalMap.build(
            caoTerminals: [caoTerminal("aaaaaaaa", session: "s1", window: "w1")],
            hcTerminals: [
                hcTerminal("t17", identifier: "aaaaaaaa", session: "s1", window: "w1", agentState: "idle"),
                hcTerminal("t18", identifier: "aaaaaaaa", session: "s1", window: "w1", agentState: "idle")
            ]
        )
        try require(
            conflict.anomalies.contains { $0.kind == .conflictingHCTerminal },
            "重复认领没被抓出来：" + conflict.anomalies.map { $0.message }.joined(separator: "；")
        )
        try requireEqual(conflict.mappedTerminals.count, 0, "重复认领时不该认领任何 hc 地址")

        // 形态 4：CAO 有、hc 里没有。
        let missing = TerminalMap.build(
            caoTerminals: [caoTerminal("aaaaaaaa", session: "s1", window: "w1", status: .processing)],
            hcTerminals: []
        )
        try require(
            missing.anomalies.contains { $0.kind == .missingHCTerminal },
            "hc 里少一个 terminal 没被抓出来"
        )

        // 形态 5：hc 有、CAO 里没有记录（还活着的才算问题）。
        let orphan = TerminalMap.build(
            caoTerminals: [],
            hcTerminals: [hcTerminal("t17", identifier: "aaaaaaaa", session: "s1", window: "w1", agentState: "working")],
            scopeSessions: ["s1"]
        )
        try require(
            orphan.anomalies.contains { $0.kind == .orphanHCTerminal },
            "hc 里多出来的 terminal 没被抓出来"
        )

        // 反向确认：正常映射不会被误报。
        let healthy = TerminalMap.build(
            caoTerminals: [caoTerminal("aaaaaaaa", session: "s1", window: "w1")],
            hcTerminals: [hcTerminal("t17", identifier: "aaaaaaaa", session: "s1", window: "w1", agentState: "idle")]
        )
        try require(healthy.anomalies.isEmpty, "正常映射被误报了：" + healthy.anomalies.map { $0.message }.joined(separator: "；"))

        print("      · 5 种错位形态（换位、改名、重复认领、少一条、多一条）都被抓出来，正常映射不误报")
    }

    /// 验收标准 3：状态以 CAO 为准。
    ///
    /// CAO 说空闲、hc 说在干活时，状态必须显示 CAO 的空闲；hc 的状态词只做诊断信息。
    private static func checkStatusFromCAO() throws {
        let result = TerminalMap.build(
            caoTerminals: [
                caoTerminal("aaaaaaaa", session: "s1", window: "w1", status: .idle),
                caoTerminal("bbbbbbbb", session: "s1", window: "w2", status: .processing)
            ],
            hcTerminals: [
                hcTerminal("t17", identifier: "aaaaaaaa", session: "s1", window: "w1", agentState: "working"),
                hcTerminal("t18", identifier: "bbbbbbbb", session: "s1", window: "w2", agentState: "idle")
            ]
        )
        try requireEqual(result.terminals[0].status, .idle, "CAO 说空闲时的状态")
        try requireEqual(result.terminals[0].hcState ?? "", "working", "hc 的状态词只做诊断信息")
        try requireEqual(result.terminals[1].status, .processing, "CAO 说在干活时的状态")
        try requireEqual(result.terminals[1].hcState ?? "", "idle", "hc 的状态词只做诊断信息")
        print("      · 状态取 CAO 的（空闲 / 在干活），hc 的状态词只留在诊断字段里")
    }

    // MARK: - 真实数据检查

    /// 真实映射：CAO 的每个 terminal 都能按标签对上 hc 的 terminal，且标签互相一致。
    private static func checkLiveMapping() throws {
        // 标签比对要跟「造出这份映射的 hc 列表」是同一次读：
        // terminal 会在两次读之间结束，那时地址就在 hc 的列表里找不到了。
        let live = try readLiveSnapshot()
        let result = live.result
        try require(!result.terminals.isEmpty, "真实环境里没读到任何 CAO terminal")
        try require(!result.mappedTerminals.isEmpty, "真实环境里没有 terminal 对上 hc")

        // 映射错位在真实数据上不能有：标签互相矛盾的记录一律报出来。
        let mismatches = result.anomalies.filter { $0.kind == .labelMismatch }
        try require(
            mismatches.isEmpty,
            "真实数据里有映射错位：" + mismatches.map { $0.message }.joined(separator: "；")
        )

        // 每个对上的 terminal，标签里的 session 与窗口都要跟 CAO 的记录一致。
        let hcTerminals = live.hcTerminals
        var checked = 0
        for entry in result.mappedTerminals {
            guard let address = entry.hcAddress else { continue }
            guard let hc = hcTerminals.first(where: { $0.address == address }) else {
                throw CheckFailure("对上的地址 " + address + " 在 hc 的列表里找不到")
            }
            try requireEqual(hc.labels[HCTerminalLabels.terminalID] ?? "", entry.caoTerminalID, "地址 " + address + " 的 cao.terminal_id 标签")
            try requireEqual(hc.labels[HCTerminalLabels.session] ?? "", entry.sessionName, "地址 " + address + " 的 cao.session 标签")
            if let windowName = entry.windowName, !windowName.isEmpty {
                try requireEqual(hc.labels[HCTerminalLabels.window] ?? "", windowName, "地址 " + address + " 的 cao.window 标签")
            }
            checked += 1
        }
        try require(checked > 0, "一条也没核对上")
        print("      · 对上 " + String(checked) + " 个 terminal，标签的 session / 窗口与 CAO 记录逐条一致")

        // 诊断：CAO 的状态与 hc 的状态词有多少条对得上（对不上时界面仍然用 CAO 的）。
        var agree = 0
        var disagree = 0
        for entry in result.mappedTerminals {
            guard let agentState = entry.hcState, let expected = Self.expectedStatus(forAgentState: agentState) else { continue }
            if expected == entry.status { agree += 1 } else { disagree += 1 }
        }
        print("      · 状态：CAO 与 hc 的状态词一致 " + String(agree) + " 条、不一致 " + String(disagree)
            + " 条（不一致时以 CAO 为准）")
        print("      · 映射问题共 " + String(result.anomalies.count) + " 条："
            + (result.anomalies.isEmpty ? "无" : result.anomalies.map { $0.kind.rawValue }.joined(separator: ",")))

        // 真实客户端那条路也走一遍：读得到 terminal，且没有标签错位。
        let clientResult = try TerminalMapClient().fetchMap()
        try require(!clientResult.terminals.isEmpty, "真实客户端没读到任何 CAO terminal")
        let clientMismatches = clientResult.anomalies.filter { $0.kind == .labelMismatch }
        try require(
            clientMismatches.isEmpty,
            "真实客户端读到的映射里有错位：" + clientMismatches.map { $0.message }.joined(separator: "；")
        )
    }

    /// 真实列表里同一个 terminal 不出现两条记录。
    private static func checkLiveOneRowPerTerminal() throws {
        // 条数比对必须用同一份 CAO 数据：真实环境里别的 session 在跑、在结束，
        // 两次读 CAO 会拿到不同的列表，拿两个时刻的世界互相比没有意义。
        let live = try readLiveSnapshot()
        let rawIdentifiers = Set(live.caoTerminals.map { $0.id })
        let identifiers = live.result.terminals.map { $0.caoTerminalID }
        try requireEqual(Set(identifiers).count, identifiers.count, "映射结果的 terminal 标识唯一性")
        let addresses = live.result.terminals.compactMap { $0.hcAddress }
        try requireEqual(Set(addresses).count, addresses.count, "映射结果的 hc 地址唯一性")
        try requireEqual(identifiers.count, rawIdentifiers.count, "映射记录条数与 CAO 的唯一 terminal 数")

        // 真实客户端那条路也走一遍：条目不重复、hc 地址不重复。
        let result = try TerminalMapClient().fetchMap()
        let liveIdentifiers = result.terminals.map { $0.caoTerminalID }
        try requireEqual(Set(liveIdentifiers).count, liveIdentifiers.count, "映射结果的 terminal 标识唯一性")
        let liveAddresses = result.terminals.compactMap { $0.hcAddress }
        try requireEqual(Set(liveAddresses).count, liveAddresses.count, "映射结果的 hc 地址唯一性")

        print("      · CAO 原始 " + String(rawIdentifiers.count) + " 个唯一 terminal，映射后 "
            + String(identifiers.count) + " 条记录，hc 地址 " + String(Set(addresses).count) + " 个，无重复")
    }

    /// 真实 terminal 的状态以 CAO 为准。
    private static func checkLiveStatusFromCAO() throws {
        // 状态比对同样用同一份数据：CAO 的列表在读的过程中会变（session 中途结束、
        // 新的 terminal 冒出来），拿两次读的结果互相比，比的是两个时刻。
        let live = try readLiveSnapshot()
        var compared = 0
        for terminal in live.caoTerminals {
            guard let entry = live.result.terminals.first(where: { $0.caoTerminalID == terminal.id }) else {
                throw CheckFailure("映射结果里少了 terminal " + terminal.id)
            }
            try requireEqual(entry.status, terminal.status, "terminal " + terminal.id + " 的状态")
            compared += 1
        }
        try require(compared > 0, "一条状态都没比对上")
        print("      · 逐条比对了 " + String(compared) + " 个 terminal 的状态，与 CAO 原文一致")
    }

    /// 一次读齐的真实数据：CAO 快照 + hc 列表 + 由这两份数据构造出的映射。
    ///
    /// 「映射结果 vs CAO 原始」的比对必须用同一份数据：真实环境里别的 session
    /// 在跑、在结束，CAO 的列表两次读会不一样（有的 session 读的时候刚好没了）。
    /// CAOSessionListClient 自己就会跳过读的过程中消失的 session，所以这一份快照
    /// 永远是完整的。
    private static func readLiveSnapshot() throws -> (
        caoTerminals: [CAOTerminalSummary],
        hcTerminals: [HCTerminal],
        result: TerminalMapResult
    ) {
        let client = CAOClient.fromEnvironment()
        let snapshot = try CAOSessionListClient(client: client).fetchSnapshot()
        let hcTerminals = try HCClient.fromEnvironment().terminalList(all: true)
        let result = TerminalMap.build(
            caoTerminals: snapshot.terminals,
            hcTerminals: hcTerminals,
            scopeSessions: Set(snapshot.sessions.map { $0.name })
        )
        return (snapshot.terminals, hcTerminals, result)
    }

    /// CAO 的状态映射表（见 CAO 的 herdr-app 后端 HC_STATUS_TO_TERMINAL_STATUS）。
    private static func expectedStatus(forAgentState agentState: String) -> CAOTerminalStatus? {
        switch agentState.lowercased() {
        case "working": return .processing
        case "blocked": return .waitingUserAnswer
        case "done": return .completed
        case "idle": return .idle
        default: return nil
        }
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
    ///
    /// - Parameter agentState: 程序自己说的状态词（working / idle / done…）。
    ///   hc 的 `state` 是 terminal 本身的存活性（live / finished），两者不是一回事。
    private static func hcTerminal(
        _ address: String,
        identifier: String,
        session: String,
        window: String,
        agentState: String = "idle",
        name: String? = nil,
        live: Bool = true
    ) -> HCTerminal {
        HCTerminal(
            address: address,
            name: name ?? (HCTerminalLabels.terminalNamePrefix + identifier),
            state: live ? "live" : "finished",
            agentState: agentState,
            cwd: "/tmp",
            labels: [
                HCTerminalLabels.managed: HCTerminalLabels.managedValue,
                HCTerminalLabels.terminalID: identifier,
                HCTerminalLabels.session: session,
                HCTerminalLabels.window: window
            ],
            argv: [],
            pid: nil
        )
    }
}
