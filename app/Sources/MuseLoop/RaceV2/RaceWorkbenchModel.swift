import Foundation
import Combine
import SwiftUI
import MuseLoopKit

/// 行状态：赛马固定状态词表的六态 + 置顶。
///
/// 颜色只来自调色板的语义色相（RaceTheme），文字永远带（颜色不是唯一线索）。
public enum RaceRowState: String, CaseIterable, Equatable, Sendable {
    /// 置顶。
    case pinned
    /// 等你处理。
    case needsYou
    /// 待你看。
    case review
    /// 运行中。
    case running
    /// 失败。
    case failed
    /// 已完成。
    case done
    /// 空闲。
    case idle

    /// 界面上看得见的文案（颜色之外的第二通道）。
    public var label: String {
        switch self {
        case .pinned: return "置顶"
        case .needsYou: return "等你"
        case .review: return "待你看"
        case .running: return "运行中"
        case .failed: return "失败"
        case .done: return "已完成"
        case .idle: return "空闲"
        }
    }

    /// 状态点用的 SF Symbol（形状通道）。
    public var symbol: String {
        switch self {
        case .pinned: return "pin.fill"
        case .needsYou: return "hand.raised.fill"
        case .review: return "envelope.badge.fill"
        case .running: return "circle.dotted"
        case .failed: return "xmark.circle.fill"
        case .done: return "checkmark.circle.fill"
        case .idle: return "circle.dashed"
        }
    }

    /// 这个状态是不是「需要用户处理」。
    public var needsAttention: Bool {
        self == .needsYou || self == .review || self == .failed
    }
}

/// 列表里的一行：状态点 + 名字/profile + 活动摘要 + 已运行时长 + 是否在等你。
public struct RaceWorkItem: Identifiable, Equatable, Sendable {
    /// CAO terminal 标识。
    public let id: String
    /// 行状态。
    public let state: RaceRowState
    /// profile 名（谁在动）。
    public let profile: String
    /// provider 名。
    public let provider: String
    /// 人给的说明（在做什么）。
    public let summary: String
    /// 最后活动时间。
    public let lastActive: Date?
    /// 未读回执条数（>0 表示有一堆东西等用户看）。
    public let pendingInbox: Int
    /// 最早一条未读回执的时间（用来算「等了你多久」）。
    public let waitingSince: Date?
    /// 是否被置顶。
    public let pinned: Bool
    /// 所属 session 名。
    public let sessionName: String
    /// 工作目录。
    public let workingDirectory: String?
}

/// 工作台的数据源：全部来自真实 cao-server。
///
/// 没有 mock：读不到就渲染空态并把说明写在图注里。
@MainActor
public final class RaceWorkbenchModel: ObservableObject {
    /// 会话与 terminal 列表（真实 cao-server）。
    private let sessionModel: SessionListModel
    /// 收件箱（真实 cao-server）。
    private let inboxClient: CAOInboxClient
    /// HTTP 客户端（真实 cao-server）。
    private let client: CAOClient

    /// 建一个数据源。client 可以指向别的 cao-server（例如渲染空态时指向一个
    /// 没人监听的端口，那时界面显示的就是它自己的空态与报错，不是假数据）。
    public init(client: CAOClient = CAOClient.fromEnvironment()) {
        self.client = client
        self.inboxClient = CAOInboxClient(client: client)
        self.sessionModel = SessionListModel(
            listClient: CAOSessionListClient(client: client),
            mapClient: nil,
            inboxClient: CAOInboxClient(client: client)
        )
    }

    /// 读到的 terminal。
    @Published public private(set) var terminals: [CAOTerminalSummary] = []
    /// 读到的 session。
    @Published public private(set) var sessions: [CAOSessionSummary] = []
    /// 读取失败的说明（人话）。
    @Published public private(set) var errorMessage: String?
    /// 正在读。
    @Published public private(set) var isLoading = false
    /// 选中的 terminal。
    @Published public var selectedTerminalID: String?
    /// 选中 terminal 的收件箱消息（真实）。
    @Published public private(set) var inboxMessages: [CAOInboxMessage] = []
    /// 收件箱读取失败说明。
    @Published public private(set) var inboxErrorMessage: String?
    /// 每个 terminal 最早一条未读回执的落库时间（真实 inbox 数据）。
    /// 「等了你多久」用它算。
    @Published public private(set) var pendingSince: [String: Date] = [:]
    /// 计划的作用域与时效（真实 run 的步骤数）。
    @Published public private(set) var planScope: String?
    /// 最近一次 workflow 运行的计划（真实），没有就空态。
    @Published public private(set) var planSummary: String?
    /// 计划读取失败说明。
    @Published public private(set) var planErrorMessage: String?

    /// 状态条与侧栏底部显示的服务器地址（真实 baseURL，不是写死的）。
    public var serverLabel: String {
        let url = client.baseURL
        if let host = url.host {
            if let port = url.port {
                return host + ":" + String(port)
            }
            return host
        }
        return url.absoluteString
    }

    /// 界面上显示的行（terminal 一行）。
    public var items: [RaceWorkItem] {
        terminals.map { terminal in
            RaceWorkItem(
                id: terminal.id,
                state: Self.state(of: terminal),
                profile: terminal.agentProfile.isEmpty ? "未指定 profile" : terminal.agentProfile,
                provider: terminal.provider,
                summary: terminal.description?.isEmpty == false
                    ? terminal.description!
                    : (terminal.model.map { "provider " + $0 } ?? "没有说明"),
                lastActive: Self.parseDate(terminal.lastActive),
                pendingInbox: terminal.pendingInboxCount,
                waitingSince: pendingSince[terminal.id],
                pinned: false,
                sessionName: terminal.sessionName,
                workingDirectory: terminal.workingDirectory
            )
        }
    }

    /// 需要用户处理的条数（等你 + 待你看 + 失败）。
    public var attentionCount: Int {
        items.filter { $0.state.needsAttention }.count
    }

    /// 分组：置顶 → 等你处理 → 待你看 → 失败 → 运行中 → 已完成 → 空闲。
    public var groups: [(title: String, items: [RaceWorkItem])] {
        let order: [RaceRowState] = [.pinned, .needsYou, .review, .failed, .running, .done, .idle]
        let titles: [RaceRowState: String] = [
            .pinned: "置顶",
            .needsYou: "等你处理",
            .review: "待你看",
            .failed: "失败",
            .running: "运行中",
            .done: "已完成",
            .idle: "空闲"
        ]
        return order.compactMap { state in
            let rows = items.filter { $0.state == state }
            guard !rows.isEmpty else { return nil }
            return (titles[state] ?? state.rawValue, rows)
        }
    }

    /// 读一次真实数据（同步版：离屏渲染与自检用，占着主线程转 RunLoop 等结果）。
    public func refresh() {
        isLoading = true
        sessionModel.refresh()
        var waited = 0
        while sessionModel.snapshot == nil && sessionModel.errorMessage == nil && waited < 40 {
            RunLoop.current.run(until: Date().addingTimeInterval(0.1))
            waited += 1
        }
        applySnapshot()
    }

    /// 读一次真实数据（异步版：真窗口里用）。
    ///
    /// 真窗口里不能用同步版：同步版占着主线程转 RunLoop，而 SessionListModel 内部
    /// 用的是 Swift 并发的 Task，主 actor 被占住时它起不来，于是永远等不到快照。
    /// 这里改成让出主 actor 的轮询。
    public func refreshAsync() async {
        isLoading = true
        sessionModel.refresh()
        var waited = 0
        while sessionModel.snapshot == nil && sessionModel.errorMessage == nil && waited < 60 {
            try? await Task.sleep(nanoseconds: 100_000_000)
            waited += 1
        }
        applySnapshot()
    }

    /// 把 SessionListModel 的结果落到本模型上，并补齐「等了你多久」、收件箱与计划。
    private func applySnapshot() {
        sessions = sessionModel.snapshot?.sessions ?? []
        terminals = sessionModel.snapshot?.terminals ?? []
        errorMessage = sessionModel.errorMessage
        isLoading = false
        if selectedTerminalID == nil {
            selectedTerminalID = terminals.first?.id
        }
        // 逐个环境读它最早一条未读回执的时间：真数据，算「等了你多久」。
        var since: [String: Date] = [:]
        for terminal in terminals where terminal.pendingInboxCount > 0 {
            if let oldest = oldestPendingMessage(terminalID: terminal.id) {
                since[terminal.id] = oldest
            }
        }
        pendingSince = since
        if let id = selectedTerminalID {
            loadInbox(terminalID: id)
        }
        loadPlanSummary()
    }

    /// 这个环境最早一条未读回执的时间（真实 inbox 数据，读不到就 nil）。
    public func oldestPendingMessage(terminalID: String) -> Date? {
        guard let messages = try? inboxClient.fetchMessages(
            terminalID: terminalID,
            limit: CAOInboxClient.serverLimit,
            status: .pending,
            order: "asc"
        ) else {
            return nil
        }
        return messages.compactMap { $0.createdAt }.min()
    }

    /// 回一句（真实投递到对方的 inbox）。
    public func reply(_ text: String) {
        guard let id = selectedTerminalID else { return }
        let body = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !body.isEmpty else { return }
        do {
            _ = try inboxClient.send(message: body, toReceiverID: id)
            loadInbox(terminalID: id)
        } catch {
            planErrorMessage = (error as? CAOError)?.description ?? String(describing: error)
        }
    }

    /// 选中某个 terminal：读它的收件箱（真实）。
    public func select(_ terminalID: String) {
        selectedTerminalID = terminalID
        loadInbox(terminalID: terminalID)
    }

    /// 读收件箱。
    public func loadInbox(terminalID: String) {
        inboxErrorMessage = nil
        do {
            inboxMessages = try inboxClient.fetchMessages(terminalID: terminalID, limit: 20, order: "desc")
        } catch {
            inboxMessages = []
            inboxErrorMessage = (error as? CAOError)?.description ?? String(describing: error)
        }
    }

    /// 读最近一次 workflow 运行的计划（真实）。读不到就是空态。
    public func loadPlanSummary() {
        planErrorMessage = nil
        planSummary = nil
        planScope = nil
        do {
            let result = try client.get("/workflows/runs")
            guard let rows = result.jsonArray, let first = rows.first else { return }
            guard let runID = first["run_id"] as? String ?? first["id"] as? String else { return }
            let plan = try client.get("/workflows/runs/" + runID + "/plan")
            guard let object = plan.jsonObject else { return }
            let approved = object["approved"] as? Bool
            let planID = object["plan_id"] as? String ?? object["planId"] as? String
            let steps = (object["steps"] as? [[String: Any]])?.count ?? 0
            planScope = "作用域：运行 " + runID + " 的 " + String(steps) + " 个步骤；时效：本次运行内有效"
            planSummary = "运行 " + runID + " 的计划："
                + (approved == true ? "已批准" : "未批准")
                + (planID.map { "（plan " + $0 + "）" } ?? "")
                + (steps > 0 ? "，共 " + String(steps) + " 个步骤" : "")
        } catch {
            planErrorMessage = (error as? CAOError)?.description ?? String(describing: error)
        }
    }

    /// terminal 状态 → 赛马状态词表。
    static func state(of terminal: CAOTerminalSummary) -> RaceRowState {
        switch terminal.status {
        case .waitingUserAnswer:
            return .needsYou
        case .error:
            return .failed
        case .processing:
            // 在跑但有一堆未读回执：用户在等回执，归「待你看」。
            return terminal.pendingInboxCount > 0 ? .review : .running
        case .completed:
            return terminal.pendingInboxCount > 0 ? .review : .done
        case .idle:
            return .idle
        case .stopped:
            return .done
        case .unknown:
            return .idle
        }
    }

    /// 解析 CAO 的 ISO8601 时间。
    static func parseDate(_ raw: String?) -> Date? {
        guard let raw, !raw.isEmpty else { return nil }
        let formatter = ISO8601DateFormatter()
        formatter.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        if let date = formatter.date(from: raw) { return date }
        formatter.formatOptions = [.withInternetDateTime]
        return formatter.date(from: raw)
    }
}
