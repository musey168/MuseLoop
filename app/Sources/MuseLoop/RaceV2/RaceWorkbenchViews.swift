import Foundation
import SwiftUI
import AppKit
import MuseLoopKit

// MARK: - 小组件

/// 状态点：颜色 + 形状 + 文字三通道里的「点」那一路。
struct RaceStatusDot: View {
    let state: RaceRowState
    let theme: RaceTheme
    var size: CGFloat = 8

    private var color: Color {
        switch state {
        case .pinned: return theme.accent
        case .needsYou: return theme.needsYou
        case .review: return theme.review
        case .running: return theme.running
        case .failed: return theme.failure
        case .done: return theme.idle
        case .idle: return theme.idle
        }
    }

    var body: some View {
        Circle()
            .fill(color)
            .frame(width: size, height: size)
            .overlay(Circle().strokeBorder(color.opacity(0.45), lineWidth: 1))
    }
}

/// 状态胶囊：圆点 + 文案（docs/DESIGN.md 第 6.3 节）。
struct RaceStateBadge: View {
    let state: RaceRowState
    let theme: RaceTheme
    var trailingText: String?

    private var color: Color {
        switch state {
        case .pinned: return theme.accent
        case .needsYou: return theme.needsYou
        case .review: return theme.review
        case .running: return theme.running
        case .failed: return theme.failure
        case .done: return theme.idle
        case .idle: return theme.idle
        }
    }

    var body: some View {
        HStack(spacing: 6) {
            RaceStatusDot(state: state, theme: theme, size: 6)
            Text(state.label)
                .font(RaceTheme.TypeScale.caption)
                .foregroundColor(color)
            if let trailingText {
                Text(trailingText)
                    .font(RaceTheme.TypeScale.monoSm)
                    .foregroundColor(color.opacity(0.85))
            }
        }
        .padding(.horizontal, RaceTheme.Space.s2)
        .padding(.vertical, 3)
        .background(Color.clear)
        .clipShape(RoundedRectangle(cornerRadius: RaceTheme.Radius.badge, style: .continuous))
    }
}

/// 空态：图标 + 一句话 + 下一步说明。
struct RaceEmptyState: View {
    let symbol: String
    let title: String
    let detail: String
    let theme: RaceTheme
    /// 有品牌图就画品牌图，没有才退回 SF Symbol。
    var brandImage: NSImage? = nil
    /// 空态是可点的：给一个下一步动作（补充规则 5.5.7）。
    var actionTitle: String? = nil
    var action: (() -> Void)? = nil

    var body: some View {
        VStack(spacing: RaceTheme.Space.s3) {
            if let brandImage {
                Image(nsImage: brandImage)
                    .resizable()
                    .aspectRatio(contentMode: .fit)
                    .frame(height: 96)
                    .accessibilityHidden(true)
            } else {
                Image(systemName: symbol)
                    .font(.system(size: 22, weight: .regular))
                    .foregroundColor(theme.mutedForeground)
            }
            Text(title)
                .font(RaceTheme.TypeScale.title)
                .foregroundColor(theme.foreground)
            Text(detail)
                .font(RaceTheme.TypeScale.bodySm)
                .foregroundColor(theme.mutedForeground)
                .multilineTextAlignment(.center)
                .frame(maxWidth: 320)
            if let actionTitle, let action {
                RaceToolButton(symbol: "arrow.clockwise", title: actionTitle, theme: theme, style: .outline)
                    .onTapGesture(perform: action)
            }
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, RaceTheme.Space.s8)
    }
}

/// 工具栏按钮：次按钮（1px 边框 + 圆角 10 + 高 28）。
struct RaceToolButton: View {
    /// 三种样式：一屏只允许一个 primary（补充规则 5.5.1），其余走 outline / ghost。
    enum Style {
        /// 唯一的主操作：主题强调色底。
        case primary
        /// 中性：1px 发丝线 + 内嵌底。
        case outline
        /// 中性：透明底，只有文字与图标。
        case ghost
    }

    let symbol: String
    let title: String
    let theme: RaceTheme
    var style: Style = .outline

    var body: some View {
        HStack(spacing: RaceTheme.Space.s1 + 2) {
            Image(systemName: symbol)
                .font(.system(size: 12, weight: .semibold))
            Text(title)
                .font(RaceTheme.TypeScale.button)
        }
        .padding(.horizontal, RaceTheme.Space.s3)
        .frame(height: 28)
        .foregroundColor(foreground)
        .background(background)
        .overlay(
            RoundedRectangle(cornerRadius: RaceTheme.Radius.control, style: .continuous)
                .strokeBorder(style == .outline ? theme.border : Color.clear, lineWidth: 1)
        )
        .clipShape(RoundedRectangle(cornerRadius: RaceTheme.Radius.control, style: .continuous))
    }

    private var foreground: Color {
        switch style {
        case .primary: return theme.primaryForeground
        case .outline, .ghost: return theme.foreground
        }
    }

    private var background: Color {
        switch style {
        case .primary: return theme.primary
        case .outline: return theme.element
        case .ghost: return Color.clear
        }
    }
}


/// 滚动容器：真窗口里是 ScrollView，离屏渲染时用纯 VStack
/// （ImageRenderer 不给可滚动视口，ScrollView 内容会整块消失）。
struct RaceScroll<Content: View>: View {
    let scrolls: Bool
    let content: Content

    init(scrolls: Bool = true, @ViewBuilder content: () -> Content) {
        self.scrolls = scrolls
        self.content = content()
    }

    var body: some View {
        if scrolls {
            // minHeight 0：不让滚动内容把窗口的最小高度撑大（窗口会跟着内容长到屏幕外）。
            ScrollView { content }
                .frame(minHeight: 0)
                .layoutPriority(1)
        } else {
            // 离屏渲染：ScrollView 不给视口，内容会整块消失。
            // 这里用 GeometryReader 拿到确定高度，超出的部分按真窗口那样裁掉。
            GeometryReader { proxy in
                content
                    .frame(width: proxy.size.width, height: proxy.size.height, alignment: .top)
                    .clipped()
            }
        }
    }
}

// MARK: - 侧栏

/// 侧栏选中项。
enum RaceSidebarSelection: Equatable {
    case item(RaceSidebarView.Item)
    case session(String)
}

/// 侧栏：分区 + 最多两级（分区 → 条目；会话分区下面是 session 名）。
struct RaceSidebarView: View {
    @ObservedObject var model: RaceWorkbenchModel
    let theme: RaceTheme
    @Binding var selection: RaceSidebarSelection
    var scrolls: Bool = true

    /// 侧栏分区。
    enum Section: String, CaseIterable {
        case workbench = "工作台"
        case sessions = "会话"
        case inbox = "收件箱"
        case workflows = "workflow"
        case memory = "记忆"
        case assets = "资产"
        case settings = "设置"
    }

    /// 侧栏条目。
    enum Item: String, CaseIterable {
        case attention = "需要你处理"
        case overview = "运行总览"
        case inbox = "收件箱"
        case runs = "运行"
        case plans = "计划"
        case memory = "记忆图谱"
        case profiles = "Profile"
        case plugins = "插件"
        case flows = "Flow"
        case settings = "设置"
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: RaceTheme.Space.s2) {
                Image(systemName: "circle.hexagongrid.fill")
                    .font(.system(size: 16))
                    .foregroundColor(theme.accent)
                Text("MuseLoop")
                    .font(RaceTheme.TypeScale.title)
                    .foregroundColor(theme.foreground)
                Spacer(minLength: 0)
            }
            .padding(.horizontal, RaceTheme.Space.s4)
            .padding(.top, RaceTheme.Space.s4)
            .padding(.bottom, RaceTheme.Space.s3)

            RaceScroll(scrolls: scrolls) {
                VStack(alignment: .leading, spacing: RaceTheme.Space.s4) {
                    section("工作台", items: [(Item.attention, model.attentionCount), (Item.overview, 0)])
                    section("会话", items: [(Item.inbox, 0)], children: model.sessions.map { ($0.name, 0) })
                    section("workflow", items: [(Item.runs, 0), (Item.plans, 0)])
                    section("记忆", items: [(Item.memory, 0)])
                    section("资产", items: [(Item.profiles, 0), (Item.plugins, 0), (Item.flows, 0)])
                    section("设置", items: [(Item.settings, 0)])
                }
                .padding(.horizontal, RaceTheme.Space.s2)
                .padding(.bottom, RaceTheme.Space.s4)
            }

            // 底部只放环境与资源（不放关键操作）。
            VStack(alignment: .leading, spacing: RaceTheme.Space.s1) {
                HStack(spacing: 6) {
                    Circle().fill(model.errorMessage == nil ? theme.review : theme.failure).frame(width: 6, height: 6)
                    Text("cao-server " + model.serverLabel)
                        .font(RaceTheme.TypeScale.monoSm)
                        .foregroundColor(theme.mutedForeground)
                }
                Text(model.errorMessage == nil
                     ? "session " + String(model.sessions.count) + " · terminal " + String(model.terminals.count)
                     : "连不上 cao-server")
                    .font(RaceTheme.TypeScale.caption)
                    .foregroundColor(model.errorMessage == nil ? theme.passive : theme.failure)
            }
            .padding(.horizontal, RaceTheme.Space.s4)
            .padding(.vertical, RaceTheme.Space.s3)
            .overlay(alignment: .top) {
                Rectangle().fill(theme.border).frame(height: 1)
            }
        }
        .frame(maxHeight: .infinity, alignment: .top)
        .background(theme.sidebar)
    }

    /// 一个分区：分区标题 + 条目；条目可带二级（session 名）。
    private func section(
        _ title: String,
        items: [(Item, Int)],
        children: [(String, Int)] = []
    ) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(title.uppercased())
                .font(RaceTheme.TypeScale.micro)
                .foregroundColor(theme.passive)
                .padding(.horizontal, RaceTheme.Space.s2)
                .padding(.bottom, RaceTheme.Space.s1)
            ForEach(items, id: \.0) { item in
                row(title: item.0.rawValue, badge: item.1, isSelected: selection == .item(item.0))
            }
            ForEach(children, id: \.0) { child in
                HStack(spacing: RaceTheme.Space.s2) {
                    Rectangle()
                        .fill(theme.border)
                        .frame(width: 1, height: 14)
                    Text(child.0)
                        .font(RaceTheme.TypeScale.bodySm)
                        .foregroundColor(theme.mutedForeground)
                    Spacer(minLength: 0)
                }
                .padding(.leading, RaceTheme.Space.s4)
                .frame(height: 26)
            }
        }
    }

    private func row(title: String, badge: Int, isSelected: Bool) -> some View {
        HStack(spacing: RaceTheme.Space.s2) {
            Image(systemName: symbol(for: title))
                .font(.system(size: 12))
                .foregroundColor(isSelected ? theme.accent : theme.mutedForeground)
                .frame(width: 16)
            Text(title)
                .font(RaceTheme.TypeScale.body)
                .foregroundColor(isSelected ? theme.foreground : theme.mutedForeground)
            Spacer(minLength: 0)
            if badge > 0 {
                Text(String(badge))
                    .font(RaceTheme.TypeScale.caption)
                    .foregroundColor(isSelected ? theme.primaryForeground : theme.foreground)
                    .padding(.horizontal, 6)
                    .frame(height: 18)
                    .background(isSelected ? theme.primary : theme.element)
                    .clipShape(Capsule())
            }
        }
        .padding(.horizontal, RaceTheme.Space.s2)
        .frame(height: 28)
        .background(isSelected ? theme.element : Color.clear)
        .clipShape(RoundedRectangle(cornerRadius: RaceTheme.Radius.control, style: .continuous))
    }

    private func symbol(for title: String) -> String {
        switch title {
        case Item.attention.rawValue: return "hand.raised.square.fill"
        case Item.overview.rawValue: return "chart.bar.xaxis"
        case Item.inbox.rawValue: return "tray.full.fill"
        case Item.runs.rawValue: return "play.square.stack.fill"
        case Item.plans.rawValue: return "checklist"
        case Item.memory.rawValue: return "circle.hexagongrid.fill"
        case Item.profiles.rawValue: return "person.crop.rectangle.stack.fill"
        case Item.plugins.rawValue: return "puzzlepiece.extension.fill"
        case Item.flows.rawValue: return "arrow.triangle.branch"
        default: return "gearshape.fill"
        }
    }
}

// MARK: - 首屏：需要你处理

/// 首屏：第一块是「需要你处理」，下面按置顶 → 等你处理 → 待你看 → 运行中 → 已完成分组。
struct RaceAttentionView: View {
    @ObservedObject var model: RaceWorkbenchModel
    let theme: RaceTheme
    var scrolls: Bool = true
    /// 外壳已经提供标题与工具条时传 false，避免重复。
    var showsToolbar: Bool = true

    var body: some View {
        VStack(spacing: 0) {
            if showsToolbar {
                toolbar
                Divider().overlay(theme.border)
            }
            RaceScroll(scrolls: scrolls) {
                VStack(alignment: .leading, spacing: RaceTheme.Space.s5) {
                    attentionBlock
                    if model.terminals.isEmpty {
                        RaceEmptyState(
                            symbol: model.errorMessage == nil ? "tray" : "exclamationmark.triangle",
                            title: model.errorMessage == nil ? "现在没有会话" : "连不上 cao-server",
                            detail: model.errorMessage.map {
                                "App 读不到 " + model.serverLabel + " 上的会话，所以这里是空的。确认 cao-server 起来了再重试。\n\n" + $0
                            } ?? "cao-server 上还没有 session。等 agent 跑起来，这里会自己出现。",
                            theme: theme,
                            brandImage: model.errorMessage == nil ? BrandArt.mascot() : nil,
                            actionTitle: "重试连接",
                            action: { Task { await model.refreshAsync() } }
                        )
                    } else {
                        ForEach(model.groups, id: \.title) { group in
                            groupSection(group.title, group.items)
                        }
                    }
                }
                .padding(.horizontal, RaceTheme.Space.s6)
                .padding(.top, RaceTheme.Space.s5)
                .padding(.bottom, RaceTheme.Space.s8)
                .frame(maxWidth: .infinity, alignment: .leading)
                .frame(maxHeight: .infinity, alignment: .top)
            }
            bottomBar
        }
        .background(theme.background)
    }

    /// 工具栏：标题（≤15 字符）+ 搜索 + 3 个主操作。
    private var toolbar: some View {
        HStack(spacing: RaceTheme.Space.s3) {
            VStack(alignment: .leading, spacing: 1) {
                Text("需要你处理")
                    .font(RaceTheme.TypeScale.title)
                    .foregroundColor(theme.foreground)
                Text(attentionSentence)
                    .font(RaceTheme.TypeScale.caption)
                    .foregroundColor(theme.mutedForeground)
            }
            Spacer(minLength: RaceTheme.Space.s4)
            HStack(spacing: RaceTheme.Space.s2) {
                Image(systemName: "magnifyingglass")
                    .font(.system(size: 11))
                    .foregroundColor(theme.mutedForeground)
                Text("搜索会话")
                    .font(RaceTheme.TypeScale.bodySm)
                    .foregroundColor(theme.passive)
            }
            .padding(.horizontal, RaceTheme.Space.s3)
            .frame(height: 28)
            .background(theme.element)
            .overlay(
                RoundedRectangle(cornerRadius: RaceTheme.Radius.control, style: .continuous)
                    .strokeBorder(theme.border, lineWidth: 1)
            )
            .clipShape(RoundedRectangle(cornerRadius: RaceTheme.Radius.control, style: .continuous))
            RaceToolButton(symbol: "plus", title: "新建会话", theme: theme, style: .primary)
            RaceToolButton(symbol: "tray.and.arrow.down", title: "收回执", theme: theme, style: .outline)
            RaceToolButton(symbol: "arrow.clockwise", title: "刷新", theme: theme, style: .ghost)
        }
        .padding(.horizontal, RaceTheme.Space.s6)
        .frame(height: 52)
    }

    /// 首屏第一块：需要你处理。
    private var attentionBlock: some View {
        VStack(alignment: .leading, spacing: RaceTheme.Space.s3) {
            HStack(alignment: .top, spacing: RaceTheme.Space.s4) {
                VStack(alignment: .leading, spacing: RaceTheme.Space.s1) {
                    Text("需要你处理")
                        .font(RaceTheme.TypeScale.titleLg)
                        .foregroundColor(theme.foreground)
                    Text(attentionSentence)
                        .font(RaceTheme.TypeScale.body)
                        .foregroundColor(theme.mutedForeground)
                }
                Spacer(minLength: RaceTheme.Space.s4)
                HStack(spacing: RaceTheme.Space.s5) {
                    counter(title: "等你", value: count(.needsYou), color: theme.needsYou)
                    counter(title: "待你看", value: count(.review), color: theme.review)
                    counter(title: "运行中", value: count(.running), color: theme.running)
                }
            }
            if model.attentionCount == 0 && model.errorMessage == nil {
                HStack(spacing: RaceTheme.Space.s2) {
                    Image(systemName: "checkmark.circle.fill")
                        .foregroundColor(theme.review)
                    Text("没有等你处理的事，agent 还在自己跑。")
                        .font(RaceTheme.TypeScale.bodySm)
                        .foregroundColor(theme.mutedForeground)
                }
                .padding(.top, RaceTheme.Space.s1)
            }
        }
        .padding(RaceTheme.Space.s4)
        .background(theme.card)
        .overlay(
            RoundedRectangle(cornerRadius: RaceTheme.Radius.card, style: .continuous)
                .strokeBorder(theme.border, lineWidth: 1)
        )
        .clipShape(RoundedRectangle(cornerRadius: RaceTheme.Radius.card, style: .continuous))
    }

    private func counter(title: String, value: Int, color: Color) -> some View {
        VStack(alignment: .trailing, spacing: 0) {
            Text(String(value))
                .font(.system(size: 22, weight: .semibold))
                .foregroundColor(theme.foreground)
            Text(title)
                .font(RaceTheme.TypeScale.caption)
                .foregroundColor(theme.mutedForeground)
        }
        .frame(minWidth: 56, alignment: .trailing)
    }

    /// 一个分组。
    private func groupSection(_ title: String, _ rows: [RaceWorkItem]) -> some View {
        VStack(alignment: .leading, spacing: RaceTheme.Space.s2) {
            HStack(spacing: RaceTheme.Space.s2) {
                Text(title)
                    .font(RaceTheme.TypeScale.micro)
                    .foregroundColor(theme.passive)
                Text(String(rows.count))
                    .font(RaceTheme.TypeScale.micro)
                    .foregroundColor(theme.passive)
                Spacer(minLength: 0)
            }
            VStack(spacing: 0) {
                ForEach(Array(rows.enumerated()), id: \.element.id) { index, item in
                    workRow(item)
                    if index < rows.count - 1 {
                        Rectangle().fill(theme.border).frame(height: 1)
                    }
                }
            }
            .background(theme.card)
            .overlay(
                RoundedRectangle(cornerRadius: RaceTheme.Radius.card, style: .continuous)
                    .strokeBorder(theme.border, lineWidth: 1)
            )
            .clipShape(RoundedRectangle(cornerRadius: RaceTheme.Radius.card, style: .continuous))
        }
    }

    /// 「等了你多久」：从最早一条未读回执算起（真实 inbox 落库时间）。
    private func stateSuffix(_ item: RaceWorkItem) -> String? {
        guard item.state == .needsYou || item.state == .review else { return nil }
        guard let since = item.waitingSince else { return nil }
        let seconds = Int(Date().timeIntervalSince(since))
        if seconds < 60 { return "不到 1m" }
        if seconds < 3600 { return String(seconds / 60) + "m" }
        if seconds < 86400 { return String(seconds / 3600) + "h" }
        return String(seconds / 86400) + "d"
    }

    /// 行尾产物标记：只挂真能确知的产物（本机只有未读回执这一种）。
    private func artifactMark(_ item: RaceWorkItem) -> some View {
        HStack(spacing: RaceTheme.Space.s1) {
            Image(systemName: "doc.text")
                .font(.system(size: 10))
            Text(String(item.pendingInbox))
                .font(RaceTheme.TypeScale.monoSm)
        }
        .foregroundColor(theme.mutedForeground)
        .padding(.horizontal, RaceTheme.Space.s2)
        .padding(.vertical, 3)
        .background(theme.element)
        .clipShape(RoundedRectangle(cornerRadius: RaceTheme.Radius.badge, style: .continuous))
    }

    /// 一行的解剖：状态点 + 名字/profile + 活动摘要 + 已运行时长 + 是否在等你。
    private func workRow(_ item: RaceWorkItem) -> some View {
        let isSelected = model.selectedTerminalID == item.id
        return HStack(spacing: RaceTheme.Space.s3) {
            RaceStatusDot(state: item.state, theme: theme)
            VStack(alignment: .leading, spacing: 2) {
                HStack(spacing: RaceTheme.Space.s2) {
                    Text(item.profile)
                        .font(RaceTheme.TypeScale.body)
                        .foregroundColor(theme.foreground)
                    Text(item.id)
                        .font(RaceTheme.TypeScale.monoSm)
                        .foregroundColor(theme.passive)
                }
                Text(item.summary)
                    .font(RaceTheme.TypeScale.caption)
                    .foregroundColor(theme.mutedForeground)
                    .lineLimit(1)
            }
            Spacer(minLength: RaceTheme.Space.s3)
            VStack(alignment: .trailing, spacing: RaceTheme.Space.s1) {
                Text(duration(item))
                    .font(RaceTheme.TypeScale.caption)
                    .foregroundColor(theme.mutedForeground)
                HStack(spacing: RaceTheme.Space.s2) {
                    RaceStateBadge(state: item.state, theme: theme, trailingText: stateSuffix(item))
                    if item.pendingInbox > 0 {
                        artifactMark(item)
                    }
                }
            }
        }
        .padding(.horizontal, RaceTheme.Space.s3)
        .padding(.vertical, RaceTheme.Space.s2)
        .frame(minHeight: 52)
        .background(isSelected ? theme.element : Color.clear)
        .contentShape(Rectangle())
    }

    /// 底部状态条：只放环境与资源信息。
    private var bottomBar: some View {
        HStack(spacing: RaceTheme.Space.s4) {
            Text("cao-server · " + model.serverLabel)
            Text(theme.themeID + " · " + (theme.mode == .dark ? "dark" : "light"))
            Spacer(minLength: 0)
            Text("terminal " + String(model.terminals.count) + " · 需要处理 " + String(model.attentionCount))
        }
        .font(RaceTheme.TypeScale.caption)
        .foregroundColor(theme.mutedForeground)
        .padding(.horizontal, RaceTheme.Space.s6)
        .frame(height: 28)
        .overlay(alignment: .top) {
            Rectangle().fill(theme.border).frame(height: 1)
        }
    }

    // MARK: - 派生

    private var attentionSentence: String {
        if model.terminals.isEmpty {
            return model.errorMessage == nil ? "还没有会话。" : "读不到 cao-server。"
        }
        let needsYou = count(.needsYou)
        let review = count(.review)
        let running = count(.running)
        if model.attentionCount == 0 {
            return "现在没有要你处理的事，" + String(running) + " 个 agent 还在跑。"
        }
        var parts: [String] = []
        if needsYou > 0 { parts.append(String(needsYou) + " 个在等你回答") }
        if review > 0 { parts.append(String(review) + " 个等你验收") }
        if running > 0 { parts.append(String(running) + " 个还在跑") }
        return parts.joined(separator: "，") + "。"
    }

    private func count(_ state: RaceRowState) -> Int {
        model.items.filter { $0.state == state }.count
    }

    private func duration(_ item: RaceWorkItem) -> String {
        guard let last = item.lastActive else { return "—" }
        let seconds = Int(Date().timeIntervalSince(last))
        if seconds < 60 { return "刚刚" }
        if seconds < 3600 { return String(seconds / 60) + " 分钟前" }
        if seconds < 86400 { return String(seconds / 3600) + " 小时前" }
        return String(seconds / 86400) + " 天前"
    }
}

// MARK: - 右侧检视器

/// 右侧检视器：终端 / 回执 / 审批 三页。
struct RaceInspectorView: View {
    @ObservedObject var model: RaceWorkbenchModel
    let theme: RaceTheme
    @Binding var tab: RaceInspectorTab
    var scrolls: Bool = true
    /// peek 里「回一句」的输入框内容。
    @State private var draft: String = ""

    enum RaceInspectorTab: String, CaseIterable {
        case overview = "概览"
        case receipt = "回执"
        case approval = "审批"
    }

    private var selected: CAOTerminalSummary? {
        model.terminals.first { $0.id == model.selectedTerminalID }
    }

    var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: RaceTheme.Space.s2) {
                Text("检视器")
                    .font(RaceTheme.TypeScale.title)
                    .foregroundColor(theme.foreground)
                Spacer(minLength: 0)
                if let selected {
                    Text(selected.id)
                        .font(RaceTheme.TypeScale.monoSm)
                        .foregroundColor(theme.passive)
                }
            }
            .padding(.horizontal, RaceTheme.Space.s4)
            .padding(.top, RaceTheme.Space.s4)
            .padding(.bottom, RaceTheme.Space.s3)

            HStack(spacing: 2) {
                ForEach(RaceInspectorTab.allCases, id: \.self) { item in
                    Text(item.rawValue)
                        .font(RaceTheme.TypeScale.button)
                        .foregroundColor(tab == item ? theme.primaryForeground : theme.mutedForeground)
                        .frame(maxWidth: .infinity)
                        .frame(height: 26)
                        .background(tab == item ? theme.primary : Color.clear)
                        .clipShape(RoundedRectangle(cornerRadius: RaceTheme.Radius.control, style: .continuous))
                }
            }
            .padding(RaceTheme.Space.s1)
            .background(theme.element)
            .clipShape(RoundedRectangle(cornerRadius: RaceTheme.Radius.control, style: .continuous))
            .padding(.horizontal, RaceTheme.Space.s4)
            .padding(.bottom, RaceTheme.Space.s3)

            Divider().overlay(theme.border)

            RaceScroll(scrolls: scrolls) {
                VStack(alignment: .leading, spacing: RaceTheme.Space.s4) {
                    switch tab {
                    case .overview: overviewPane
                    case .receipt: receiptPane
                    case .approval: approvalPane
                    }
                }
                .padding(RaceTheme.Space.s4)
                .frame(maxWidth: .infinity, alignment: .leading)
                .frame(maxHeight: .infinity, alignment: .top)
                .clipped()
            }

            // peek 的下半截固定在底部：不滚动也能回一句、能接管成完整终端。
            if tab == .overview {
                Divider().overlay(theme.border)
                VStack(alignment: .leading, spacing: RaceTheme.Space.s2) {
                    HStack(spacing: RaceTheme.Space.s2) {
                        if scrolls {
                            TextField("回一句…", text: $draft)
                                .textFieldStyle(.plain)
                                .font(RaceTheme.TypeScale.bodySm)
                                .foregroundColor(theme.foreground)
                                .padding(.horizontal, RaceTheme.Space.s3)
                                .frame(height: 28)
                                .background(theme.element)
                                .overlay(
                                    RoundedRectangle(cornerRadius: RaceTheme.Radius.control, style: .continuous)
                                        .strokeBorder(theme.border, lineWidth: 1)
                                )
                                .clipShape(RoundedRectangle(cornerRadius: RaceTheme.Radius.control, style: .continuous))
                        } else {
                            // 离屏渲染画不出 AppKit 输入框（会出一条黄条），这里画同尺寸的占位。
                            Text("回一句…")
                                .font(RaceTheme.TypeScale.bodySm)
                                .foregroundColor(theme.passive)
                                .padding(.horizontal, RaceTheme.Space.s3)
                                .frame(maxWidth: .infinity, alignment: .leading)
                                .frame(height: 28)
                                .background(theme.element)
                                .overlay(
                                    RoundedRectangle(cornerRadius: RaceTheme.Radius.control, style: .continuous)
                                        .strokeBorder(theme.border, lineWidth: 1)
                                )
                                .clipShape(RoundedRectangle(cornerRadius: RaceTheme.Radius.control, style: .continuous))
                        }
                        RaceToolButton(symbol: "arrow.up", title: "发送", theme: theme, style: .outline)
                            .onTapGesture {
                                model.reply(draft)
                                draft = ""
                            }
                    }
                    RaceToolButton(symbol: "rectangle.on.rectangle", title: "接管成完整终端", theme: theme, style: .outline)
                    Text("接管之后这一行会被完整终端画面占住；停止 worker 不会删掉它已产出的东西。")
                        .font(RaceTheme.TypeScale.caption)
                        .foregroundColor(theme.passive)
                }
                .padding(RaceTheme.Space.s4)
            }
        }
        .background(theme.card)
        .overlay(alignment: .leading) {
            Rectangle().fill(theme.border).frame(width: 1)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
    }

    /// peek：不离开列表就能看它最近在说什么、正在问什么，并且能直接回一句。
    private var overviewPane: some View {
        VStack(alignment: .leading, spacing: RaceTheme.Space.s3) {
            if let selected {
                let item = model.items.first { $0.id == selected.id }
                RaceStateBadge(state: item?.state ?? .idle, theme: theme, trailingText: waitingSuffix(item))
                field("环境", selected.id)
                field("会话", selected.sessionName)
                field("profile", selected.agentProfile)
                field("provider", selected.provider)
                field("最后活动", model.itemDuration(id: selected.id))
                if let dir = selected.workingDirectory {
                    VStack(alignment: .leading, spacing: RaceTheme.Space.s1) {
                        Text("工作目录")
                            .font(RaceTheme.TypeScale.caption)
                            .foregroundColor(theme.mutedForeground)
                        Text(dir)
                            .font(RaceTheme.TypeScale.monoSm)
                            .foregroundColor(theme.foreground)
                            .lineLimit(2)
                            .truncationMode(.middle)
                    }
                }
                block("正在问什么", askingText(item))
                block("最近输出", recentOutputText)
            } else {
                RaceEmptyState(
                    symbol: "sidebar.right",
                    title: "没有选中",
                    detail: "左边点一行，这里就能看它最近在说什么，并且直接回一句。",
                    theme: theme
                )
            }
        }
    }

    /// 小标题 + 正文。
    private func block(_ title: String, _ body: String) -> some View {
        VStack(alignment: .leading, spacing: RaceTheme.Space.s1) {
            Text(title)
                .font(RaceTheme.TypeScale.caption)
                .foregroundColor(theme.mutedForeground)
            Text(body)
                .font(RaceTheme.TypeScale.bodySm)
                .foregroundColor(theme.foreground)
                .lineLimit(4)
        }
    }

    /// 「等了你多久」。
    private func waitingSuffix(_ item: RaceWorkItem?) -> String? {
        guard let item else { return nil }
        guard item.state == .needsYou || item.state == .review else { return nil }
        guard let since = item.waitingSince else { return nil }
        let seconds = Int(Date().timeIntervalSince(since))
        if seconds < 60 { return "不到 1m" }
        if seconds < 3600 { return String(seconds / 60) + "m" }
        if seconds < 86400 { return String(seconds / 3600) + "h" }
        return String(seconds / 86400) + "d"
    }

    /// 它正在问什么（按真实状态与未读条数说，不猜）。
    private func askingText(_ item: RaceWorkItem?) -> String {
        guard let item else { return "没有选中环境。" }
        switch item.state {
        case .needsYou:
            return "它在等你回答。下面可以直接回一句。"
        case .review:
            return "有 " + String(item.pendingInbox) + " 条回执等你验收。"
        case .running:
            return "它在跑，没有要你回答的问题。"
        default:
            return "现在没有要你回答的问题。"
        }
    }

    /// 最近输出（真实收件箱里的最新一条）。
    private var recentOutputText: String {
        guard let first = model.inboxMessages.first else {
            return "这个环境还没有回执。"
        }
        return first.message
    }

    private var receiptPane: some View {
        VStack(alignment: .leading, spacing: RaceTheme.Space.s3) {
            if let error = model.inboxErrorMessage {
                Text("收件箱读不到：" + error)
                    .font(RaceTheme.TypeScale.caption)
                    .foregroundColor(theme.failure)
            } else if model.inboxMessages.isEmpty {
                RaceEmptyState(
                    symbol: "tray",
                    title: "没有回执",
                    detail: "这个环境的收件箱是空的。",
                    theme: theme,
                    actionTitle: "刷新回执",
                    action: { if let id = model.selectedTerminalID { model.loadInbox(terminalID: id) } }
                )
            } else {
                ForEach(model.inboxMessages.prefix(8)) { message in
                    VStack(alignment: .leading, spacing: 2) {
                        HStack(spacing: RaceTheme.Space.s2) {
                            Text(message.senderID)
                                .font(RaceTheme.TypeScale.monoSm)
                                .foregroundColor(theme.accent)
                            Text(message.status.rawValue)
                                .font(RaceTheme.TypeScale.caption)
                                .foregroundColor(theme.passive)
                        }
                        Text(message.message)
                            .font(RaceTheme.TypeScale.bodySm)
                            .foregroundColor(theme.foreground)
                            .lineLimit(3)
                    }
                    .padding(.bottom, RaceTheme.Space.s2)
                    .overlay(alignment: .bottom) {
                        Rectangle().fill(theme.border).frame(height: 1)
                    }
                }
            }
        }
    }

    private var approvalPane: some View {
        VStack(alignment: .leading, spacing: RaceTheme.Space.s3) {
            if let summary = model.planSummary {
                Text(summary)
                    .font(RaceTheme.TypeScale.bodySm)
                    .foregroundColor(theme.foreground)
                if let scope = model.planScope {
                    Text(scope)
                        .font(RaceTheme.TypeScale.caption)
                        .foregroundColor(theme.mutedForeground)
                }
                HStack(spacing: RaceTheme.Space.s2) {
                    RaceToolButton(symbol: "checkmark", title: "Yes", theme: theme, style: .outline)
                    RaceToolButton(symbol: "xmark", title: "No", theme: theme, style: .ghost)
                    RaceToolButton(symbol: "checkmark.circle", title: "以后都允许这条", theme: theme, style: .outline)
                }
                .padding(.top, RaceTheme.Space.s2)
                Text("Yes / No 只对这一次运行生效；「以后都允许这条」= 作用域本项目、时效永久。")
                    .font(RaceTheme.TypeScale.caption)
                    .foregroundColor(theme.passive)
            } else if let error = model.planErrorMessage {
                Text("读不到计划：" + error)
                    .font(RaceTheme.TypeScale.caption)
                    .foregroundColor(theme.failure)
            } else {
                RaceEmptyState(
                    symbol: "checklist",
                    title: "没有待批的计划",
                    detail: "现在没有 workflow 运行在等批准。",
                    theme: theme
                )
            }
        }
    }

    private func field(_ label: String, _ value: String) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: RaceTheme.Space.s3) {
            Text(label)
                .font(RaceTheme.TypeScale.caption)
                .foregroundColor(theme.mutedForeground)
                .frame(width: 72, alignment: .leading)
            Text(value)
                .font(RaceTheme.TypeScale.bodySm)
                .foregroundColor(theme.foreground)
            Spacer(minLength: 0)
        }
    }
}

extension RaceWorkbenchModel {
    /// 某行最后活动距今多久（检视器里显示）。
    func itemDuration(id: String) -> String {
        guard let item = items.first(where: { $0.id == id }), let last = item.lastActive else { return "—" }
        let seconds = Int(Date().timeIntervalSince(last))
        if seconds < 60 { return "刚刚" }
        if seconds < 3600 { return String(seconds / 60) + " 分钟前" }
        if seconds < 86400 { return String(seconds / 3600) + " 小时前" }
        return String(seconds / 86400) + " 天前"
    }
}

// MARK: - 外壳

/// 三栏工作台：侧栏 + 内容 + 右侧检视器。
///
/// 离屏渲染用这个（NavigationSplitView 依赖 NSSplitViewController，离屏渲染不出来），
/// 真窗口用 RaceNavigationShell（同一个 NavigationSplitView）。
struct RaceWorkbenchShell: View {
    @ObservedObject var model: RaceWorkbenchModel
    let theme: RaceTheme
    var showsInspector: Bool = true
    /// 离屏渲染时传 false（ScrollView 画不出内容），真窗口传 true。
    var scrolls: Bool = true

    @State private var selection: RaceSidebarSelection = .item(.attention)
    @State private var inspectorTab: RaceInspectorView.RaceInspectorTab = .overview

    public init(
        model: RaceWorkbenchModel,
        theme: RaceTheme,
        showsInspector: Bool = true,
        scrolls: Bool = true,
        initialInspectorTab: RaceInspectorView.RaceInspectorTab = .overview
    ) {
        self.model = model
        self.theme = theme
        self.showsInspector = showsInspector
        self.scrolls = scrolls
        _inspectorTab = State(initialValue: initialInspectorTab)
    }

    public var body: some View {
        HStack(alignment: .top, spacing: 0) {
            RaceSidebarView(model: model, theme: theme, selection: $selection, scrolls: scrolls)
                .frame(width: 216)
                .frame(maxHeight: .infinity, alignment: .top)
                .clipped()
            Rectangle().fill(theme.border).frame(width: 1)
            RaceAttentionView(model: model, theme: theme, scrolls: scrolls)
                .frame(maxWidth: .infinity)
                .frame(maxHeight: .infinity, alignment: .top)
                .clipped()
            if showsInspector {
                Rectangle().fill(theme.border).frame(width: 1)
                RaceInspectorView(model: model, theme: theme, tab: $inspectorTab, scrolls: scrolls)
                    .frame(width: 320)
                    .frame(maxHeight: .infinity, alignment: .top)
                    .clipped()
            }
        }
        .background(theme.background)
        .environment(\.colorScheme, theme.mode == .dark ? .dark : .light)
    }
}

/// 真窗口用的外壳：Apple 侧栏工作台（NavigationSplitView，最多两级）。
struct RaceNavigationShell: View {
    @ObservedObject var model: RaceWorkbenchModel
    let theme: RaceTheme
    @State private var selection: RaceSidebarSelection = .item(.attention)
    @State private var inspectorTab: RaceInspectorView.RaceInspectorTab = .overview

    public init(model: RaceWorkbenchModel, theme: RaceTheme) {
        self.model = model
        self.theme = theme
    }

    public var body: some View {
        NavigationSplitView {
            RaceSidebarView(model: model, theme: theme, selection: $selection)
                .navigationSplitViewColumnWidth(min: 200, ideal: 216, max: 260)
        } content: {
            RaceAttentionView(model: model, theme: theme)
        } detail: {
            RaceInspectorView(model: model, theme: theme, tab: $inspectorTab)
                .navigationSplitViewColumnWidth(min: 280, ideal: 320, max: 380)
        }
        .environment(\.colorScheme, theme.mode == .dark ? .dark : .light)
    }
}

/// 真窗口的根视图：赛马 v2 的外壳（Apple 侧栏工作台）。
struct RaceRootView: View {
    @StateObject private var model = RaceWorkbenchModel()
    @State private var theme: RaceTheme = {
        // 验收时可以用 MUSELOOP_APPEARANCE=dark|light 固定外观；不设就跟随系统。
        let forced = ProcessInfo.processInfo.environment["MUSELOOP_APPEARANCE"]
        let system = NSApp.effectiveAppearance.bestMatch(from: [.aqua, .darkAqua]) == .darkAqua
        let mode: RaceThemeMode = forced == "dark" ? .dark : (forced == "light" ? .light : (system ? .dark : .light))
        return RaceTheme(themeID: "orchestrate", mode: mode)
    }()

    public init() {}

    public var body: some View {
        RaceFiveTabShell(model: model, theme: theme)
            .onAppear {
                // 只改 colorScheme 的话标题栏仍是浅色、深色下顶栏选中项会白底白字（B 版实测）。
                NSApp.appearance = NSAppearance(named: theme.mode == .dark ? .darkAqua : .aqua)
            }
            .task {
                // 控制台要看实时状态：启动先读一次，之后每 5 秒自动重读。
                // 手动「刷新」按钮仍然在工具栏里。
                while !Task.isCancelled {
                    await model.refreshAsync()
                    try? await Task.sleep(nanoseconds: 5_000_000_000)
                }
            }
    }
}
