import Foundation

/// CAO 与 herdr-core 之间的标签约定。
///
/// CAO 建 terminal 时把这些标签写进 herdr-core（见 CAO 的 herdr-app 后端
/// `_run_terminal`）：
///
/// - `cao.managed=1`：这个 terminal 由某个 cao-server 拥有；
/// - `cao.terminal_id`：CAO 的 terminal 标识（8 位十六进制）；
/// - `cao.session` / `cao.window`：CAO 的 session 名与窗口名。
///
/// 对应关系由标签建立，**不是**由 id 相等建立：CAO 的 terminal id 与 hc 的
/// address（形如 `t17`）是两套 id，CAO 那边不存 address，每次都用标签反查。
public enum HCTerminalLabels {
    /// 「这个 terminal 由 cao-server 拥有」的标记。
    public static let managed = "cao.managed"
    /// 标记的取值。
    public static let managedValue = "1"
    /// CAO 的 terminal 标识。
    public static let terminalID = "cao.terminal_id"
    /// CAO 的 session 名。
    public static let session = "cao.session"
    /// CAO 的窗口名。
    public static let window = "cao.window"
    /// CAO 建端时用的终端名前缀（终端名 = 前缀 + terminal 标识）。
    public static let terminalNamePrefix = "cao-"
}

/// 映射里的一条 terminal 记录：一个 terminal 只出现一条。
///
/// 这条记录以 CAO 的 terminal 标识为身份：CAO 的 terminal 与 herdr-core 的
/// terminal 是同一个实体，界面只显示一条。原生状态以 CAO 为准（它本身就来自
/// herdr-core 的原生状态）；hc 的状态词只作为诊断信息留着，不做状态来源。
public struct MappedTerminal: Equatable, Sendable, Identifiable {
    /// CAO 的 terminal 标识（8 位十六进制）。
    public let caoTerminalID: String
    /// 所属 CAO session 名。
    public let sessionName: String
    /// CAO 的窗口名。
    public let windowName: String?
    /// profile 名。
    public let agentProfile: String
    /// provider 名。
    public let provider: String
    /// 人给的说明。
    public let description: String?
    /// 原生状态：以 CAO 为准。
    public let status: CAOTerminalStatus
    /// herdr-core 的地址（`t17` 这种）；没对上时是 nil。
    public let hcAddress: String?
    /// herdr-core 里程序自己说的状态词（working / idle / done…）：只做诊断展示。
    public let hcState: String?

    /// 记录的身份：CAO 的 terminal 标识。
    public var id: String { caoTerminalID }

    /// 有没有对上 hc 的 terminal。
    public var isMapped: Bool { hcAddress != nil }

    public init(
        caoTerminalID: String,
        sessionName: String,
        windowName: String? = nil,
        agentProfile: String,
        provider: String,
        description: String? = nil,
        status: CAOTerminalStatus = .unknown,
        hcAddress: String? = nil,
        hcState: String? = nil
    ) {
        self.caoTerminalID = caoTerminalID
        self.sessionName = sessionName
        self.windowName = windowName
        self.agentProfile = agentProfile
        self.provider = provider
        self.description = description
        self.status = status
        self.hcAddress = hcAddress
        self.hcState = hcState
    }
}

/// 映射里冒出来的问题类型。映射错位在这里露出来，不静默吞掉。
public enum TerminalMapAnomalyKind: String, Sendable {
    /// CAO 里同一个 terminal 标识出现了多次。
    case duplicateCAORecord = "duplicate_cao_record"
    /// CAO 有这条 terminal，hc 里却找不到。
    case missingHCTerminal = "missing_hc_terminal"
    /// hc 里有多个 terminal 都标着同一个 CAO terminal 标识。
    case conflictingHCTerminal = "conflicting_hc_terminal"
    /// hc 里有 terminal，CAO 里却没有对应记录。
    case orphanHCTerminal = "orphan_hc_terminal"
    /// 对上了，但标签之间互相矛盾（session / 窗口 / 终端名对不上）。
    case labelMismatch = "label_mismatch"
}

/// 一条映射问题：说清哪里对不上。
public struct TerminalMapAnomaly: Equatable, Sendable {
    /// 问题类型。
    public let kind: TerminalMapAnomalyKind
    /// 人话说明。
    public let message: String
    /// 涉及的 CAO terminal 标识（如果有）。
    public let caoTerminalID: String?
    /// 涉及的 hc 地址（如果有）。
    public let hcAddress: String?

    public init(
        kind: TerminalMapAnomalyKind,
        message: String,
        caoTerminalID: String? = nil,
        hcAddress: String? = nil
    ) {
        self.kind = kind
        self.message = message
        self.caoTerminalID = caoTerminalID
        self.hcAddress = hcAddress
    }
}

/// 一次映射的结果：一组 terminal 记录 + 一组映射问题。
public struct TerminalMapResult: Equatable, Sendable {
    /// 每个 terminal 一条记录，按 CAO 的顺序。
    public let terminals: [MappedTerminal]
    /// 映射过程中发现的问题。
    public let anomalies: [TerminalMapAnomaly]

    public init(terminals: [MappedTerminal], anomalies: [TerminalMapAnomaly]) {
        self.terminals = terminals
        self.anomalies = anomalies
    }

    /// 没有映射问题。
    public var isConsistent: Bool { anomalies.isEmpty }

    /// 已经对上 hc 的 terminal。
    public var mappedTerminals: [MappedTerminal] { terminals.filter { $0.isMapped } }

    /// 某个 CAO session 名下的 terminal。
    public func terminals(inSession name: String) -> [MappedTerminal] {
        terminals.filter { $0.sessionName == name }
    }
}

/// 把 CAO 的 terminal 与 herdr-core 的 terminal 对上号。
///
/// 规则：
/// - 身份用 CAO 的 terminal 标识，hc 的 address 靠 `cao.terminal_id` 标签反查；
/// - 同一个 CAO terminal 标识只出一条记录（CAO 返回重复也只出一条，并记下问题）；
/// - 同一个 hc 地址只会被认领一次（标签互相矛盾时不认领，记下问题）；
/// - 状态以 CAO 为准，hc 的状态词只做诊断展示。
public enum TerminalMap {
    /// 做一次映射。
    ///
    /// - Parameters:
    ///   - caoTerminals: CAO 的 terminal 列表（状态与身份都以此为准）。
    ///   - hcTerminals: herdr-core 的 terminal 列表。
    ///   - scopeSessions: 属于本 CAO 的 session 名；缺省用 CAO terminal 出现过的 session。
    ///     别的 cao-server 管的 terminal 不在范围内，不算问题。
    public static func build(
        caoTerminals: [CAOTerminalSummary],
        hcTerminals: [HCTerminal],
        scopeSessions: Set<String>? = nil
    ) -> TerminalMapResult {
        var anomalies: [TerminalMapAnomaly] = []
        var entries: [MappedTerminal] = []

        let scope = scopeSessions ?? Set(caoTerminals.map { $0.sessionName })

        // hc 侧索引：只认本范围内、且被 cao-server 标记过拥有的 terminal。
        var byCAOIdentifier: [String: [HCTerminal]] = [:]
        var scopeTerminals: [HCTerminal] = []
        for terminal in hcTerminals {
            guard terminal.labels[HCTerminalLabels.managed] == HCTerminalLabels.managedValue else { continue }
            guard let session = terminal.labels[HCTerminalLabels.session], scope.contains(session) else { continue }
            scopeTerminals.append(terminal)
            guard let caoID = terminal.labels[HCTerminalLabels.terminalID], !caoID.isEmpty else { continue }
            byCAOIdentifier[caoID, default: []].append(terminal)
        }

        var seenIdentifiers: Set<String> = []
        for cao in caoTerminals {
            // 同一个 terminal 标识只出一条记录。
            if seenIdentifiers.contains(cao.id) {
                anomalies.append(TerminalMapAnomaly(
                    kind: .duplicateCAORecord,
                    message: "CAO 里 terminal " + cao.id + " 出现了多次，界面只保留一条",
                    caoTerminalID: cao.id
                ))
                continue
            }
            seenIdentifiers.insert(cao.id)

            let candidates = byCAOIdentifier[cao.id] ?? []
            var address: String?
            var hcState: String?

            if candidates.isEmpty {
                // 已结束的 terminal 从 hc 里消失是正常的，不算问题。
                if cao.status != .completed && cao.status != .error {
                    anomalies.append(TerminalMapAnomaly(
                        kind: .missingHCTerminal,
                        message: "CAO 的 terminal " + cao.id + " 在 hc 里找不到对应的 terminal",
                        caoTerminalID: cao.id
                    ))
                }
            } else if candidates.count > 1 {
                let addresses = candidates.map { $0.address }.sorted().joined(separator: ",")
                anomalies.append(TerminalMapAnomaly(
                    kind: .conflictingHCTerminal,
                    message: "hc 里有 " + String(candidates.count) + " 个 terminal 都标着 CAO 的 terminal "
                        + cao.id + "（" + addresses + "），没有认领任何一条",
                    caoTerminalID: cao.id,
                    hcAddress: addresses
                ))
            } else {
                let hc = candidates[0]
                let problems = consistencyProblems(cao: cao, hc: hc)
                if problems.isEmpty {
                    address = hc.address
                    hcState = hc.agentState
                } else {
                    anomalies.append(TerminalMapAnomaly(
                        kind: .labelMismatch,
                        message: "CAO 的 terminal " + cao.id + " 与 hc 的 " + hc.address
                            + " 对不上：" + problems.joined(separator: "；"),
                        caoTerminalID: cao.id,
                        hcAddress: hc.address
                    ))
                }
            }

            entries.append(MappedTerminal(
                caoTerminalID: cao.id,
                sessionName: cao.sessionName,
                windowName: cao.windowName,
                agentProfile: cao.agentProfile,
                provider: cao.provider,
                description: cao.description,
                status: cao.status,
                hcAddress: address,
                hcState: hcState
            ))
        }

        // hc 里有、CAO 里没有的 terminal：只对还活着的报，结束的不算问题。
        for terminal in scopeTerminals {
            let caoID = terminal.labels[HCTerminalLabels.terminalID] ?? ""
            if caoID.isEmpty {
                if isLive(terminal) {
                    anomalies.append(TerminalMapAnomaly(
                        kind: .orphanHCTerminal,
                        message: "hc 的 terminal " + terminal.address + " 没有 cao.terminal_id 标签，认不出它属于哪个 terminal",
                        hcAddress: terminal.address
                    ))
                }
                continue
            }
            if !seenIdentifiers.contains(caoID), isLive(terminal) {
                anomalies.append(TerminalMapAnomaly(
                    kind: .orphanHCTerminal,
                    message: "hc 的 terminal " + terminal.address + " 标着 CAO 的 terminal " + caoID
                        + "，但 CAO 里没有这条记录",
                    caoTerminalID: caoID,
                    hcAddress: terminal.address
                ))
            }
        }

        return TerminalMapResult(terminals: entries, anomalies: anomalies)
    }

    /// 对上了的 terminal 之间的标签有没有互相矛盾。
    ///
    /// 三条独立的信号：session 名、窗口名、终端名。
    /// 任意一条对不上就是映射错位，必须报出来，不能静默认领。
    private static func consistencyProblems(cao: CAOTerminalSummary, hc: HCTerminal) -> [String] {
        var problems: [String] = []
        if let hcSession = hc.labels[HCTerminalLabels.session], hcSession != cao.sessionName {
            problems.append("hc 记的 session 是 " + hcSession + "，CAO 记的是 " + cao.sessionName)
        }
        if let caoWindow = cao.windowName, !caoWindow.isEmpty,
           let hcWindow = hc.labels[HCTerminalLabels.window], hcWindow != caoWindow {
            problems.append("hc 记的窗口是 " + hcWindow + "，CAO 记的是 " + caoWindow)
        }
        if let namedIdentifier = caoIdentifier(fromTerminalName: hc.name), namedIdentifier != cao.id {
            problems.append("hc 里的终端名 " + hc.name + " 指的是另一个 terminal " + namedIdentifier)
        }
        return problems
    }

    /// 从 hc 的终端名里取出 CAO 的 terminal 标识。
    ///
    /// CAO 建端时把终端命名为「cao-」+ terminal 标识（见 CAO 的 herdr-app 后端
    /// `_run_terminal`）。名字不合这个形状就当没有这个信号，不猜。
    private static func caoIdentifier(fromTerminalName name: String) -> String? {
        guard name.hasPrefix(HCTerminalLabels.terminalNamePrefix) else { return nil }
        let suffix = String(name.dropFirst(HCTerminalLabels.terminalNamePrefix.count))
        guard suffix.count == 8 else { return nil }
        guard suffix.allSatisfy({ $0.isHexDigit && !$0.isUppercase }) else { return nil }
        return suffix
    }

    /// 这个 hc terminal 还活着吗。
    ///
    /// hc 的 `state` 是 terminal 本身的存活性（live / finished）；
    /// 程序自己说的状态词在 `status.state`（working / idle / done / blocked / error）。
    /// 判存活用前者，状态词只做诊断。
    private static func isLive(_ terminal: HCTerminal) -> Bool {
        if !terminal.state.isEmpty {
            return terminal.state.lowercased() == "live"
        }
        guard let agentState = terminal.agentState?.lowercased() else { return false }
        return agentState != "done" && agentState != "error"
    }
}

/// 真实数据源：CAO 的列表 + hc 的列表，合成一份映射。
///
/// CAO 侧走 HTTP（票 #9 的 CAOClient），hc 侧走 hc connect 子进程（票 #43 的
/// HCClient）。两边都是真实依赖，不做 mock。
public struct TerminalMapClient {
    /// CAO 的列表客户端。
    public let listClient: CAOSessionListClient
    /// herdr-core 客户端。
    public let hcClient: HCClient

    public init(
        listClient: CAOSessionListClient = CAOSessionListClient(),
        hcClient: HCClient = HCClient.fromEnvironment()
    ) {
        self.listClient = listClient
        self.hcClient = hcClient
    }

    /// 读一次真实映射：CAO 的 terminal 列表 + hc 的 terminal 列表。
    public func fetchMap() throws -> TerminalMapResult {
        let snapshot = try listClient.fetchSnapshot()
        let hcTerminals = try hcClient.terminalList(all: true)
        return TerminalMap.build(
            caoTerminals: snapshot.terminals,
            hcTerminals: hcTerminals,
            scopeSessions: Set(snapshot.sessions.map { $0.name })
        )
    }
}

// 里面只有一个不可变的 TerminalMapClient 引用；HCClient 自己的调用有锁，跨线程用是安全的。
extension TerminalMapClient: @unchecked Sendable {}
