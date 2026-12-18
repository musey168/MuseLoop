import SwiftUI
import MuseLoopKit

/// CAO session 与 terminal 列表：首页直接能看到谁在干什么。
///
/// 结构照 CAO Web UI 2.5.5 的首页列表：session 一层，terminal 一层，
/// 每个 terminal 带自己的原生状态。空态与错误态都是明确的一态。
struct SessionListView: View {
    @ObservedObject var model: SessionListModel
    /// 点开一个 terminal 时调用（点开就是看它的实时画面）。
    var onOpenTerminal: ((CAOTerminalSummary) -> Void)?
    /// 最近打开过的 CAO session（App 状态里的），界面上标出来。
    var recentSessionName: String?
    /// 点某个 session 时调用（记成最近会话）。
    var onSelectSession: ((String) -> Void)?
    // 票 #18 的新建 session：模型用 @StateObject 持有，父视图重画不丢已选内容。
    @StateObject private var newSessionModel = NewSessionModel()
    @State private var isCreatingSession = false
    // 票 #19 的「给 conductor 发任务」。
    @StateObject private var taskDeliveryModel = TaskDeliveryModel()
    @State private var isSendingTask = false
    // 票 #20 的收件箱：看某个 terminal 的 inbox（worker 的回执在这里）。
    @State private var inboxTarget: InboxTarget?
    // B8：删除 session 的二次确认（会连 terminal 一起没了，要先看清后果）。
    @State private var deleteTarget: CAOSessionSummary?
    // B8：改单个 agent 的描述。
    @State private var descriptionTarget: CAOTerminalSummary?
    private let palette: BrandPalette

    init(
        model: SessionListModel,
        onOpenTerminal: ((CAOTerminalSummary) -> Void)? = nil,
        recentSessionName: String? = nil,
        onSelectSession: ((String) -> Void)? = nil,
        palette: BrandPalette? = nil
    ) {
        self.model = model
        self.onOpenTerminal = onOpenTerminal
        self.recentSessionName = recentSessionName
        self.onSelectSession = onSelectSession
        self.palette = palette ?? (try? BrandPalette.loadFromBundledResources()) ?? BrandPalette(hexes: [:])
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            header
            actionNote
            content
        }
        .padding(12)
        .background(palette.color(for: .canvas))
        // 新建入口接在票 #10 的列表上：建完刷新同一份列表，不另起一套。
        .sheet(isPresented: $isCreatingSession) {
            // 用 @StateObject 持有的模型：父视图重画时不会把已选内容冲掉。
            NewSessionView(model: newSessionModel) { _ in
                model.refresh()
            }
        }
        .sheet(item: $inboxTarget) { target in
            InboxSheet(terminalID: target.id) {
                // 关掉收件箱：未读角标要马上跟上（用户在面板里点过消息）。
                inboxTarget = nil
                model.refreshInboxUnread(force: true)
            }
        }
        .sheet(item: $deleteTarget) { session in
            SessionDeleteSheet(
                plan: SessionDeletePlan(
                    sessionName: session.name,
                    terminals: model.displayTerminals(inSession: session.name).map { $0.caoTerminal }
                ),
                isDeleting: model.deletingSessionName == session.name,
                errorMessage: model.actionErrorMessage,
                onConfirm: {
                    model.deleteSession(name: session.name)
                },
                onCancel: {
                    // 关掉确认框：删没删成，看 model.actionMessage / actionErrorMessage。
                    deleteTarget = nil
                },
                palette: palette
            )
        }
        .sheet(item: $descriptionTarget) { terminal in
            SessionAgentDescriptionSheet(
                terminal: terminal,
                errorMessage: model.descriptionErrorMessage,
                onSave: { text in
                    model.updateDescription(terminalID: terminal.id, description: text)
                    descriptionTarget = nil
                },
                onCancel: {
                    descriptionTarget = nil
                },
                palette: palette
            )
        }
        // 删成功了就把确认框关掉；删失败时留在框里，让原因看得见。
        .onChange(of: model.deletingSessionName) { newValue in
            guard newValue == nil,
                  deleteTarget != nil,
                  model.actionErrorMessage == nil,
                  model.actionMessage != nil else { return }
            deleteTarget = nil
        }
        .sheet(isPresented: $isSendingTask) {
            TaskDeliveryView(model: taskDeliveryModel) {
                // 关掉这个界面。
                isSendingTask = false
            }
            .onDisappear {
                // 送完或关掉都刷新列表：conductor 派出来的 worker 要能在列表里看到。
                model.refresh()
            }
        }
    }

    private var header: some View {
        HStack(spacing: 8) {
            Text(L10n.s("CAO session and terminal"))
                .font(.system(size: 13, weight: .semibold))
                .foregroundColor(palette.color(for: .ink))
            if let lastUpdated = model.lastUpdated {
                Text(L10n.s("Updated  #2") + Self.timeText(lastUpdated))
                    .font(.system(size: 11))
                    .foregroundColor(palette.color(for: .muted))
            }
            Spacer()
            Button(L10n.s("Send a task to the conductor")) {
                // 打开前清掉上一次的结果，别把上次的提示当成这次的。
                taskDeliveryModel.reset()
                isSendingTask = true
            }
            .font(.system(size: 12))
            Button(L10n.s("New session")) {
                isCreatingSession = true
            }
            .font(.system(size: 12))
            Button(L10n.s("Refresh")) {
                model.refresh()
            }
            .font(.system(size: 12))
            .disabled(model.isLoading)
        }
    }

    /// 动作的结果说明：删完、删失败、改完描述都要看得见（不许静默）。
    @ViewBuilder
    private var actionNote: some View {
        if let message = model.actionMessage, !message.isEmpty {
            Text(message)
                .font(.system(size: 11))
                .foregroundColor(palette.color(for: .ink))
                .fixedSize(horizontal: false, vertical: true)
        } else if let message = model.actionErrorMessage, !message.isEmpty {
            Text(message)
                .font(.system(size: 11, weight: .semibold))
                .foregroundColor(palette.color(for: .ink))
                .fixedSize(horizontal: false, vertical: true)
        }
    }

    @ViewBuilder
    private var content: some View {
        switch model.state {
        case .idle:
            Text(L10n.s("List not loaded yet"))
                .font(.system(size: 12))
                .foregroundColor(palette.color(for: .muted))
        case .loading:
            Text(L10n.s("Reading CAO's sessions and terminals…"))
                .font(.system(size: 12))
                .foregroundColor(palette.color(for: .muted))
        case .empty:
            VStack(alignment: .leading, spacing: 4) {
                Text(L10n.s("No CAO session yet"))
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundColor(palette.color(for: .ink))
                Text(L10n.s("The cao-server is up but has no session at all. Create a session, then press Refresh."))
                    .font(.system(size: 12))
                    .foregroundColor(palette.color(for: .muted))
            }
        case .failed(let message):
            VStack(alignment: .leading, spacing: 4) {
                Text(L10n.s("Cannot read CAO's session list"))
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundColor(palette.color(for: .ink))
                Text(message)
                    .font(.system(size: 11))
                    .foregroundColor(palette.color(for: .muted))
                    .fixedSize(horizontal: false, vertical: true)
                Button(L10n.s("Retry")) {
                    model.refresh()
                }
                .font(.system(size: 12))
            }
        case .loaded(let snapshot):
            VStack(alignment: .leading, spacing: 10) {
                ForEach(snapshot.sessions) { session in
                    sessionSection(session: session, snapshot: snapshot)
                }
                anomalyNote
            }
        }
    }

    private func sessionSection(session: CAOSessionSummary, snapshot: CAOSessionListSnapshot) -> some View {
        // 一个 terminal 一行：行来自映射结果（身份是 CAO 的 terminal 标识）。
        let terminals = model.displayTerminals(inSession: session.name)
        return VStack(alignment: .leading, spacing: 4) {
            HStack(spacing: 6) {
                if let onSelectSession {
                    Button {
                        onSelectSession(session.name)
                    } label: {
                        Text(session.name)
                            .font(.system(size: 12, weight: .semibold, design: .monospaced))
                            .foregroundColor(palette.color(for: .ink))
                    }
                    .buttonStyle(.plain)
                } else {
                    Text(session.name)
                        .font(.system(size: 12, weight: .semibold, design: .monospaced))
                        .foregroundColor(palette.color(for: .ink))
                }
                // session 自己的状态也走三通道（票 #52 B6）：CAO 给什么就显示什么，不猜。
                StateCueView(cue: StateCueFactory.session(session.status), palette: palette)
                Text(String(terminals.count) + L10n.s(" terminals"))
                    .font(.system(size: 11))
                    .foregroundColor(palette.color(for: .muted))
                // 最近打开过的 session 标出来：重开 App 时一眼看得到。
                if recentSessionName == session.name {
                    Text(L10n.s("Recent"))
                        .font(.system(size: 10, weight: .semibold))
                        .foregroundColor(palette.color(for: .brandBlue))
                }
                Spacer()
                // B8：删除 session。点了先弹确认框，不直接删。
                Button(model.deletingSessionName == session.name ? L10n.s("Deleting…") : L10n.s("Delete session")) {
                    deleteTarget = session
                }
                .font(.system(size: 11))
                .disabled(model.deletingSessionName != nil)
            }
            if terminals.isEmpty {
                Text(L10n.s("There is no terminal under this session yet"))
                    .font(.system(size: 11))
                    .foregroundColor(palette.color(for: .muted))
            } else {
                ForEach(terminals) { terminal in
                    terminalRow(terminal)
                }
            }
        }
    }

    @ViewBuilder
    private func terminalRow(_ terminal: MappedTerminal) -> some View {
        HStack(spacing: 6) {
            if let onOpenTerminal {
                Button {
                    onOpenTerminal(terminal.caoTerminal)
                } label: {
                    terminalRowContent(terminal)
                }
                .buttonStyle(.plain)
            } else {
                terminalRowContent(terminal)
            }
            Spacer()
            // B8：改这个 agent 实例的描述（不是 profile 的职责说明）。
            Button(L10n.s("Change description")) {
                descriptionTarget = terminal.caoTerminal
            }
            .font(.system(size: 11))
            inboxButton(terminal)
        }
    }

    /// 收件箱入口：带未读数角标（票 #20）。
    private func inboxButton(_ terminal: MappedTerminal) -> some View {
        let badge = (model.inboxUnread[terminal.caoTerminalID] ?? .count(0)).badgeText
        return Button {
            inboxTarget = InboxTarget(id: terminal.caoTerminalID)
        } label: {
            HStack(spacing: 4) {
                Text(L10n.s("Inbox"))
                    .font(.system(size: 11))
                if !badge.isEmpty {
                    Text(badge)
                        .font(.system(size: 10, weight: .semibold))
                        .foregroundColor(palette.color(for: .white))
                        .padding(.horizontal, 5)
                        .padding(.vertical, 1)
                        .background(palette.color(for: .brandBlue))
                        .cornerRadius(8)
                }
            }
        }
        .buttonStyle(.plain)
        .foregroundColor(palette.color(for: .muted))
    }

    private func terminalRowContent(_ terminal: MappedTerminal) -> some View {
        HStack(spacing: 6) {
            Text(terminal.agentProfile)
                .font(.system(size: 12, weight: terminal.status.isActive ? .semibold : .regular))
                .foregroundColor(palette.color(for: .ink))
            Text(String(terminal.caoTerminalID.prefix(8)))
                .font(.system(size: 11, design: .monospaced))
                .foregroundColor(palette.color(for: .muted))
            // 对上的 hc 地址：同一个 terminal 只有一个地址，界面上不重复出现。
            Text(terminal.hcAddress ?? L10n.s("Not matched with hc"))
                .font(.system(size: 11, design: .monospaced))
                .foregroundColor(palette.color(for: .muted))
            // 状态三通道（票 #52 B6）：图标 + 文案 + 朗读短语，共用组件。
            StateCueView(cue: StateCueFactory.terminal(terminal.status), palette: palette)
            Text(terminal.provider)
                .font(.system(size: 11))
                .foregroundColor(palette.color(for: .muted))
            if let description = terminal.description, !description.isEmpty {
                Text(description)
                    .font(.system(size: 11))
                    .foregroundColor(palette.color(for: .muted))
                    .lineLimit(1)
            }
        }
    }

    /// 映射问题的提示：有才显示，说清哪里对不上。
    @ViewBuilder
    private var anomalyNote: some View {
        let anomalies = model.mapAnomalies
        if !anomalies.isEmpty {
            VStack(alignment: .leading, spacing: 2) {
                Text(L10n.s(" has ") + String(anomalies.count) + L10n.s(" terminal mappings do not match"))
                    .font(.system(size: 11, weight: .semibold))
                    .foregroundColor(palette.color(for: .ink))
                ForEach(Array(anomalies.prefix(3).enumerated()), id: \.offset) { _, anomaly in
                    Text(anomaly.message)
                        .font(.system(size: 11))
                        .foregroundColor(palette.color(for: .muted))
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
        } else if let message = model.mapErrorMessage {
            Text(message)
                .font(.system(size: 11))
                .foregroundColor(palette.color(for: .muted))
                .fixedSize(horizontal: false, vertical: true)
        }
    }

    /// 时间只显示到分秒，够看出「刚刚还在动」。
    static func timeText(_ date: Date) -> String {
        // 时间按系统区域格式化，不写死 HH:mm:ss。
        date.formatted(date: .omitted, time: .standard)
    }
}

