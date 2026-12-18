
import Foundation
import SwiftUI
import MuseLoopKit

/// v1「侧栏工作台」的数据模型。
///
/// 数据全部来自真实的 cao-server 与真实 hc：
/// - CAOSessionListClient：session 与 terminal 列表（含原生状态）；
/// - CAOOutputReader：terminal 最近一次输出（终端画面在离屏渲染里画不出来，
///   这里用真实输出文本代替画面）；
/// - CAOInboxClient：terminal 的回执（worker 交回来的东西）；
/// - CAOHealthProbe：cao-server 与各组件的健康状态。
/// 人话工具（不在主 actor 上，后台线程也能用）。
enum WorkbenchText {
    // MARK: - 人话

    /// 一行活动摘要：优先用终端自己说的最后一句。
    static func activityText(output: String, terminal: CAOTerminalSummary) -> String {
        let line = output
            .split(separator: "\n")
            .map { $0.trimmingCharacters(in: .whitespaces) }
            .last(where: { !$0.isEmpty }) ?? ""
        var clean = line
            .replacingOccurrences(of: "› Ask Codex to do anything", with: "")
            .trimmingCharacters(in: .whitespaces)
        // 「Working (6m 35s)」这类前缀删掉：时长单独一列，摘要不重复。
        if let range = clean.range(of: "Working [(][^)]*[)]", options: [.regularExpression]) {
            clean.removeSubrange(range)
            clean = clean.trimmingCharacters(in: CharacterSet(charactersIn: " ·•\t"))
        }
        if clean.isEmpty {
            switch terminal.status {
            case .idle: return "没事找你"
            case .stopped: return "这轮结束，后台命令还在跑"
            case .unknown: return "状态未知"
            default:
                // 终端只会说「Working (x)」的时候，用它自己报的目录与 provider 说明在干什么。
                let dir = terminal.workingDirectory?.split(separator: "/").last.map(String.init) ?? "?"
                return "在 " + dir + " 目录用 " + terminal.provider + " 干活"
            }
        }
        return String(clean.prefix(60))
    }

    /// 已运行时长：终端自己的计时最准（「Working (6m 35s)」）。
    static func elapsedText(output: String, terminal: CAOTerminalSummary) -> String {
        // 终端自己会说「Working (20m 27s • esc to interrupt)」，那是它自己的计时。
        let pattern = "Working [(]([0-9]+h )?([0-9]+m )?([0-9]+s)"
        guard let regex = try? NSRegularExpression(pattern: pattern) else { return "—" }
        let range = NSRange(output.startIndex..<output.endIndex, in: output)
        if let match = regex.firstMatch(in: output, range: range) {
            var parts: [String] = []
            for index in 1..<match.numberOfRanges {
                if let r = Range(match.range(at: index), in: output) {
                    parts.append(String(output[r]))
                }
            }
            return parts.joined().trimmingCharacters(in: .whitespaces)
        }
        if let last = terminal.lastActive {
            return "最后活动 " + WorkbenchText.relative(last)
        }
        return "—"
    }

    /// 等了你多久。
    static func waitingText(since: Date) -> String {
        let seconds = max(0, Date().timeIntervalSince(since))
        if seconds < 60 { return "等你 \(Int(seconds))s" }
        if seconds < 3600 { return "等你 \(Int(seconds / 60))m" }
        let hours = Int(seconds / 3600)
        let minutes = Int(seconds.truncatingRemainder(dividingBy: 3600) / 60)
        return "等你 \(hours)h \(minutes)m"
    }

    /// 相对时间（ISO-8601 → 「3 分钟前」）。
    static func relative(_ iso: String) -> String {
        let formatter = ISO8601DateFormatter()
        formatter.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        var date = formatter.date(from: iso)
        if date == nil {
            formatter.formatOptions = [.withInternetDateTime]
            date = formatter.date(from: iso)
        }
        guard let date else { return iso }
        let seconds = max(0, Date().timeIntervalSince(date))
        if seconds < 60 { return "\(Int(seconds)) 秒前" }
        if seconds < 3600 { return "\(Int(seconds / 60)) 分钟前" }
        if seconds < 86400 { return "\(Int(seconds / 3600)) 小时前" }
        return "\(Int(seconds / 86400)) 天前"
    }

    /// 时间戳（回执用）。
    static func stamp(_ date: Date) -> String {
        let formatter = DateFormatter()
        formatter.dateFormat = "HH:mm:ss"
        return formatter.string(from: date)
    }

    static func describe(_ error: Error) -> String {
        if let cao = error as? CAOError { return cao.description }
        if let operation = error as? OperationError { return operation.description }
        return String(describing: error)
    }
}

@MainActor
final class WorkbenchModel: ObservableObject {
    /// 一个工作台上的行（= 一个 terminal = 一个 agent 实例）。
    struct Row: Identifiable, Equatable {
        let id: String
        /// 名字（人给的说明）。
        let name: String
        /// profile 名（等宽字）。
        let profile: String
        /// 会话名。
        let sessionName: String
        /// 原生状态。
        let status: CAOTerminalStatus
        /// 一行活动摘要。
        let activity: String
        /// 已运行时长（人话）。
        let elapsed: String
        /// 等了你多久（人话），没等就是 nil。
        let waitingFor: String?
        /// 回执条数。
        let receiptCount: Int
        /// 有没有产物标记。
        let hasArtifact: Bool
        /// 最近一次输出（真实文本）。
        let lastOutput: String
        /// 工作目录（真实路径）。
        let workingDirectory: String
        /// provider（命令行适配层名）。
        let provider: String
    }

    @Published private(set) var rows: [Row] = []
    @Published private(set) var errorMessage: String?
    @Published private(set) var isLoading = false
    @Published private(set) var healthSummary: String = ""
    @Published private(set) var healthComponents: [(String, CAOHealthComponentState)] = []
    @Published private(set) var receipts: [(String, String)] = []
    @Published private(set) var needsYouCount: Int = 0
    @Published private(set) var toReviewCount: Int = 0

    private let listClient: CAOSessionListClient
    private let outputReader: CAOOutputReader
    private let inboxClient: CAOInboxClient

    init(
        listClient: CAOSessionListClient = CAOSessionListClient(),
        outputReader: CAOOutputReader = CAOOutputReader(),
        inboxClient: CAOInboxClient = CAOInboxClient()
    ) {
        self.listClient = listClient
        self.outputReader = outputReader
        self.inboxClient = inboxClient
    }

    /// 读一遍真实数据。
    func refresh() {
        isLoading = true
        let client = listClient
        let reader = outputReader
        let inbox = inboxClient
        Task.detached(priority: .userInitiated) {
            var built: [WorkbenchModel.Row] = []
            var failure: String?
            do {
                let snapshot = try client.fetchSnapshot()
                for terminal in snapshot.terminals {
                    // 最近一次输出：真实读，拿不到就留空（不编）。
                    let output = (try? reader.fetchOutput(terminalID: terminal.id, mode: .last))?.output ?? ""
                    // 回执：真实读 inbox。
                    let messages = (try? inbox.fetchMessages(terminalID: terminal.id, limit: 20)) ?? []
                    // 待处理 = CAO 说的还没投递/没读的那几条。
                    let pending = messages.filter { $0.status != .failed }
                    let oldestPending = pending.compactMap(\.createdAt).min()
                    built.append(
                        WorkbenchModel.Row(
                            id: terminal.id,
                            name: terminal.description?.isEmpty == false
                                ? terminal.description!
                                : terminal.agentProfile,
                            profile: terminal.agentProfile,
                            sessionName: terminal.sessionName,
                            status: terminal.status,
                            activity: WorkbenchText.activityText(output: output, terminal: terminal),
                            elapsed: WorkbenchText.elapsedText(output: output, terminal: terminal),
                            // 只有它真的在等人时才写「等了你多久」。
                            waitingFor: terminal.status == .waitingUserAnswer
                                ? oldestPending.map { WorkbenchText.waitingText(since: $0) }
                                : nil,
                            receiptCount: terminal.pendingInboxCount,
                            hasArtifact: terminal.pendingInboxCount > 0,
                            lastOutput: output,
                            workingDirectory: terminal.workingDirectory ?? "",
                            provider: terminal.provider
                        )
                    )
                }
            } catch {
                failure = WorkbenchText.describe(error)
            }
            let health = CAOHealthProbe.fetch(client: CAOClient.fromEnvironment())
            let healthText: String
            var components: [(String, CAOHealthComponentState)] = []
            switch health {
            case .success(let value):
                healthText = "cao-server " + value.version + " · " + value.status
                components = CAOHealthProbe.components(of: value).map { ($0.name, $0.state) }
            case .failure(let error):
                healthText = "cao-server 不可达：" + WorkbenchText.describe(error)
            }
            await MainActor.run {
                if let failure {
                    self.errorMessage = failure
                    self.isLoading = false
                    self.healthSummary = healthText
                    self.healthComponents = components
                    return
                }
                self.rows = built
                self.errorMessage = nil
                self.isLoading = false
                self.healthSummary = healthText
                self.healthComponents = components
                self.needsYouCount = built.filter { $0.status == .waitingUserAnswer }.count
                self.toReviewCount = built.filter { $0.status == .completed }.count
            }
        }
    }

    /// 读某个 terminal 的回执（真数据）。
    func loadReceipts(for terminalID: String) {
        let inbox = inboxClient
        Task.detached(priority: .userInitiated) {
            let messages = (try? inbox.fetchMessages(terminalID: terminalID, limit: 20)) ?? []
            let items = messages.map { message -> (String, String) in
                let body = message.message
                let head = String(body.prefix(120))
                let time = message.createdAt.map { WorkbenchText.stamp($0) } ?? ""
                return (time, head)
            }
            await MainActor.run {
                self.receipts = items
            }
        }
    }

}
