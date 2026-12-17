import Foundation

/// 重开 App 时取回某个 terminal 的画面。
///
/// 数据源按优先级排：
/// 1. herdr-core 的 terminal.read —— 真正的屏幕内容（终端此刻的样子）；
/// 2. CAO 的 /terminals/{id}/output —— 服务端抽出来的文字记录（兜底）。
///
/// 两条路都要真的连上去：连不上就说连不上，不返回假内容。
public struct TerminalSnapshotRestorer {
    /// 取回的画面。
    public struct Snapshot: Equatable, Sendable {
        /// 画面文本。
        public let text: String
        /// 来源标记：hc-screen / cao-transcript / none。
        public let source: String
        /// 出错时的说明（两条路都没成时才有）。
        public let failure: String?

        public init(text: String, source: String, failure: String? = nil) {
            self.text = text
            self.source = source
            self.failure = failure
        }

        /// 有没有取到内容。
        public var isEmpty: Bool {
            text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
        }
    }

    /// 最多保留多少行历史：屏幕回看带的是历史，太长会拖慢界面。
    public static let maxLines = 200

    /// 终端映射的数据源（CAO 的 terminal 标识 → hc 地址）。
    private let mapClient: TerminalMapClient
    /// herdr-core 客户端（读屏幕）。
    private let hcClient: HCClient
    /// CAO 文字记录客户端（兜底）。
    private let transcriptClient: CAOTerminalTranscriptClient

    public init(
        mapClient: TerminalMapClient = TerminalMapClient(),
        hcClient: HCClient = HCClient.fromEnvironment(),
        transcriptClient: CAOTerminalTranscriptClient = CAOTerminalTranscriptClient()
    ) {
        self.mapClient = mapClient
        self.hcClient = hcClient
        self.transcriptClient = transcriptClient
    }

    /// 取回画面。两条路都失败时返回空快照，并带上失败原因。
    public func restore(terminalID: String) -> Snapshot {
        var hcFailure: String?
        do {
            let map = try mapClient.fetchMap()
            guard let entry = map.terminals.first(where: { $0.caoTerminalID == terminalID }) else {
                throw OperationError(
                    location: "找 terminal " + terminalID + " 的 hc 地址",
                    usage: "终端映射里应当有这条 terminal",
                    nextStep: "刷新界面上的终端列表",
                    cause: "映射结果里没有这条 terminal"
                )
            }
            guard let address = entry.hcAddress else {
                throw OperationError(
                    location: "找 terminal " + terminalID + " 的 hc 地址",
                    usage: "这条 terminal 应当对上一个 hc 地址",
                    nextStep: "刷新界面上的终端列表，看映射问题提示",
                    cause: "这条 terminal 没有对上 hc 地址"
                )
            }
            let read = try hcClient.terminalRead(address)
            let text = Self.trim(read.text)
            if text.isEmpty {
                hcFailure = "hc 的屏幕是空的"
            } else {
                return Snapshot(text: text, source: "hc-screen")
            }
        } catch {
            hcFailure = Self.describe(error)
        }

        // 兜底：CAO 服务端的文字记录。
        do {
            let text = Self.trim(try transcriptClient.fetch(terminalID: terminalID))
            if text.isEmpty {
                return Snapshot(text: "", source: "none", failure: hcFailure ?? "两条路都没取到内容")
            }
            return Snapshot(text: text, source: "cao-transcript", failure: hcFailure)
        } catch {
            return Snapshot(text: "", source: "none", failure: hcFailure ?? Self.describe(error))
        }
    }

    /// 只保留最后若干行。
    public static func trim(_ text: String, maxLines: Int = TerminalSnapshotRestorer.maxLines) -> String {
        guard !text.isEmpty else { return "" }
        let lines = text.split(separator: "\n", omittingEmptySubsequences: false)
        guard lines.count > maxLines else { return text }
        return lines.suffix(maxLines).joined(separator: "\n")
    }

    /// 把错误翻成人话。
    private static func describe(_ error: Error) -> String {
        if let operationError = error as? OperationError { return operationError.description }
        if let caoError = error as? CAOError { return caoError.description }
        return String(describing: error)
    }
}
