import SwiftUI
import MuseLoopKit

/// 收件箱面板（票 #20）：看某个 terminal 的 inbox，worker 的回执都在这里。
///
/// 结构照 CAO Web UI 2.5.5 的 `components/InboxPanel.tsx`：
/// 标题、状态过滤、消息列表、手动发送框。
/// 与复刻基准的两点差别：
/// - 多一个「未读」过滤，并给每条消息标出未读/已读（CAO 后端没有这个字段，见 AppState 的说明）；
/// - 消息正文不截断：回执里改了哪些文件、怎么自测的，要能整段看完。
struct InboxView: View {
    /// 数据源。
    @ObservedObject var model: InboxModel
    /// 关掉这个界面时调用。
    var onClose: (() -> Void)?
    private let palette: BrandPalette

    init(model: InboxModel, onClose: (() -> Void)? = nil, palette: BrandPalette? = nil) {
        self.model = model
        self.onClose = onClose
        self.palette = palette ?? (try? BrandPalette.loadFromBundledResources()) ?? BrandPalette(hexes: [:])
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            header
            filters
            messageList
            sendArea
        }
        .padding(12)
        .frame(width: 620, height: 560)
        .background(palette.color(for: .canvas))
        .onAppear {
            model.load()
            model.startAutoRefresh()
        }
        .onDisappear {
            model.stopAutoRefresh()
        }
    }

    private var header: some View {
        HStack(spacing: 8) {
            Text(L10n.s("Inbox"))
                .font(.system(size: 13, weight: .semibold))
                .foregroundColor(palette.color(for: .ink))
            Text("terminal " + String(model.terminalID.prefix(8)))
                .font(.system(size: 11, design: .monospaced))
                .foregroundColor(palette.color(for: .muted))
            if model.unreadCount > 0 {
                Text(L10n.s("Unread ") + String(model.unreadCount))
                    .font(.system(size: 11, weight: .semibold))
                    .foregroundColor(palette.color(for: .brandBlue))
            }
            Spacer()
            Button(L10n.s("Close")) {
                onClose?()
            }
            .font(.system(size: 12))
        }
    }

    /// 过滤条：全部、未读、待投递、已送达、失败。
    private var filters: some View {
        HStack(spacing: 6) {
            ForEach(InboxModel.Filter.allCases) { filter in
                Button {
                    model.filter = filter
                } label: {
                    Text(filter.title)
                        .font(.system(size: 11, weight: .semibold))
                        .foregroundColor(model.filter == filter ? palette.color(for: .white) : palette.color(for: .muted))
                        .padding(.horizontal, 10)
                        .padding(.vertical, 4)
                        .background(
                            model.filter == filter
                                ? palette.color(for: .brandBlue)
                                : palette.color(for: .white)
                        )
                        .cornerRadius(10)
                }
                .buttonStyle(.plain)
            }
            Spacer()
            if model.unreadCount > 0 {
                Button(L10n.s("Mark all as read")) {
                    model.markAllRead()
                }
                .font(.system(size: 11))
            }
        }
    }

    /// 消息列表：正文整段显示，不截断。
    private var messageList: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 8) {
                if model.isLoading && model.messages.isEmpty {
                    Text(L10n.s("Reading the inbox…"))
                        .font(.system(size: 12))
                        .foregroundColor(palette.color(for: .muted))
                } else if let message = model.errorMessage {
                    Text(L10n.s("Cannot read the inbox: ") + message)
                        .font(.system(size: 12, weight: .semibold))
                        .foregroundColor(palette.color(for: .ink))
                        .fixedSize(horizontal: false, vertical: true)
                    Button(L10n.s("Retry")) {
                        model.load()
                    }
                    .font(.system(size: 12))
                } else if model.visibleMessages.isEmpty {
                    Text(emptyText)
                        .font(.system(size: 12))
                        .foregroundColor(palette.color(for: .muted))
                        .fixedSize(horizontal: false, vertical: true)
                } else {
                    ForEach(model.visibleMessages) { message in
                        messageRow(message)
                    }
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .frame(maxHeight: .infinity)
    }

    /// 空态的话术。
    private var emptyText: String {
        switch model.filter {
        case .all:
            return L10n.s("No message yet. The worker's receipts arrive here through the inbox.")
        case .unread:
            return L10n.s("There is no unread message.")
        case .pending:
            return L10n.s("There is no pending message.")
        case .delivered:
            return L10n.s("There is no delivered message.")
        case .failed:
            return L10n.s("There is no failed delivery.")
        }
    }

    /// 一条消息。
    private func messageRow(_ message: CAOInboxMessage) -> some View {
        let isRead = model.isRead(message)
        return VStack(alignment: .leading, spacing: 3) {
            HStack(spacing: 6) {
                Text(model.terminalID == message.receiverID ? message.senderID : message.receiverID)
                    .font(.system(size: 10, design: .monospaced))
                    .foregroundColor(palette.color(for: .muted))
                Text(message.status.displayName)
                    .font(.system(size: 10, weight: .semibold))
                    .foregroundColor(statusColor(message.status))
                Text(isRead ? L10n.s("Read") : L10n.s("Unread"))
                    .font(.system(size: 10, weight: .semibold))
                    .foregroundColor(isRead ? palette.color(for: .muted) : palette.color(for: .brandBlue))
                Spacer()
                if let date = message.createdAt {
                    Text(Self.relativeText(date))
                        .font(.system(size: 10))
                        .foregroundColor(palette.color(for: .muted))
                }
            }
            // 回执正文整段显示：改了哪些文件、怎么自测的都要能看完。
            Text(message.message)
                .font(.system(size: 12))
                .foregroundColor(palette.color(for: .ink))
                .textSelection(.enabled)
                .fixedSize(horizontal: false, vertical: true)
        }
        .padding(8)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(palette.color(for: .white))
        .cornerRadius(6)
        .overlay(
            RoundedRectangle(cornerRadius: 6)
                .stroke(
                    isRead ? palette.color(for: .muted).opacity(0.2) : palette.color(for: .brandBlue).opacity(0.6),
                    lineWidth: isRead ? 1 : 2
                )
        )
        .contentShape(Rectangle())
        .onTapGesture {
            // 点开一条消息就算读过了。
            model.markRead(message)
        }
    }

    /// 投递状态的颜色。
    private func statusColor(_ status: CAOInboxStatus) -> Color {
        switch status {
        case .pending: return palette.color(for: .muted)
        case .delivered: return palette.color(for: .brandBlue)
        case .failed: return palette.color(for: .ink)
        }
    }

    /// 手动发一条消息给这个 terminal。
    private var sendArea: some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack(spacing: 6) {
                TextField(L10n.s("Write a message…"), text: $model.sendText)
                    .textFieldStyle(.roundedBorder)
                    .font(.system(size: 12))
                    .onSubmit { model.send() }
                Button(model.isSending ? L10n.s("Sending…") : L10n.s("Send")) {
                    model.send()
                }
                .font(.system(size: 12, weight: .semibold))
                .disabled(!model.canSend)
            }
            if let result = model.sendResult, result.success {
                Text(L10n.s("Sent (") + result.delivery + L10n.s(") #2"))
                    .font(.system(size: 11))
                    .foregroundColor(palette.color(for: .muted))
            }
            if let message = model.sendErrorMessage {
                Text(L10n.s("Send failed: ") + message)
                    .font(.system(size: 11))
                    .foregroundColor(palette.color(for: .ink))
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
    }

    /// 相对时间：按系统区域走 RelativeDateTimeFormatter（几秒前 / 几分钟前 …）。
    static func relativeText(_ date: Date, now: Date = Date()) -> String {
        let formatter = RelativeDateTimeFormatter()
        formatter.unitsStyle = .full
        return formatter.localizedString(for: date, relativeTo: now)
    }
}

/// 收件箱面板的宿主：把数据源放在 @StateObject 里，父视图重画时不会丢状态。
struct InboxSheet: View {
    /// 数据源。
    @StateObject private var model: InboxModel
    /// 关掉面板时调用。
    let onClose: () -> Void

    init(terminalID: String, onClose: @escaping () -> Void) {
        _model = StateObject(wrappedValue: InboxModel(terminalID: terminalID))
        self.onClose = onClose
    }

    var body: some View {
        InboxView(model: model, onClose: onClose)
    }
}

/// 收件箱的目标 terminal（给 sheet(item:) 用）。
struct InboxTarget: Identifiable {
    /// CAO 的 terminal 标识。
    let id: String
}
