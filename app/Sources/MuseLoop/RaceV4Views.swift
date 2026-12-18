import SwiftUI

/// 赛马 v4：一个 worker（= CAO 的 terminal，一个「环境」）的真实数据。
/// 全部来自本机 cao-server，没有 mock。
struct RaceWorker: Identifiable, Equatable {
    /// CAO 的 terminal id。
    let id: String
    /// agent profile（`code_supervisor` / `developer` …）。
    let profile: String
    /// provider（`codex` …）。
    let provider: String
    /// 任务摘要（CAO 的 description）。
    let task: String
    /// 用的模型。
    let model: String
    /// CAO 原始状态（`processing` / `waiting_user_answer` …）。
    let rawStatus: String
    /// 派生出来的六态。
    let state: RaceState
    /// 是不是失败（失败不是分组，是单独一态）。
    let isFailed: Bool
    /// 最后活动时间（真的来自 CAO）。
    let lastActive: Date?
    /// 未读回执数（真的来自 CAO；行尾的「产物标记」）。
    let pending: Int
    /// 终端输出的最后若干行（真的读自 CAO 的 /terminals/{id}/output）。
    let output: [String]
}

/// 工作区的分屏方式。
enum RaceSplit: String {
    case single = "单格"
    case vertical = "左右分屏"
    case horizontal = "上下分屏"
}

/// v4 的外壳：左＝环境轨，中＝多终端工作区，底部＝环境状态条。
///
/// 三级交互（lead-2）：列表（环境轨一行给全状态）→ peek（浮层看最近输出并直接回一句）
/// → attach（接管成完整终端画面）。
struct RaceV4Shell: View {
    let theme: RaceTheme
    /// 所有 worker（真实数据）。空数组＝空态。
    let workers: [RaceWorker]
    /// 当前会话名（CAO session，真实来自 cao-server）。
    let sessionName: String
    /// 底部状态条的环境信息（真实：cao-server 版本、herdr 状态）。
    let serverLine: String
    /// 焦点 worker 的下标（attach 的那一格）。
    let focus: Int
    /// 分屏方式。
    let split: RaceSplit
    /// 是否显示 ⌘K 命令面板。
    let paletteVisible: Bool
    /// peek 的那一个 worker（不离开列表就能看它最近输出）。
    var peekIndex: Int?
    /// 侧轨宽度。
    var railWidth: CGFloat = 268

    init(
        theme: RaceTheme,
        workers: [RaceWorker],
        sessionName: String,
        serverLine: String,
        focus: Int = 0,
        split: RaceSplit = .single,
        paletteVisible: Bool = false,
        peekIndex: Int? = nil,
        railWidth: CGFloat = 268
    ) {
        self.theme = theme
        self.workers = workers
        self.sessionName = sessionName
        self.serverLine = serverLine
        self.focus = focus
        self.split = split
        self.paletteVisible = paletteVisible
        self.peekIndex = peekIndex
        self.railWidth = railWidth
    }

    var body: some View {
        ZStack(alignment: .top) {
            VStack(spacing: 0) {
                topBar
                Divider().overlay(theme.border)
                HStack(spacing: 0) {
                    rail
                    Divider().overlay(theme.border)
                    workspace
                }
                Divider().overlay(theme.border)
                statusBar
            }
            .background(theme.bg)

            if paletteVisible {
                commandPalette
            }
        }
    }

    // MARK: - 顶部工具栏

    /// 工具栏只放三类东西：标题、导航控件、操作项。
    /// 一屏只允许一个彩色主操作——这里没有主操作，只有中性控件。
    private var topBar: some View {
        HStack(spacing: RaceTheme.Space.s2) {
            Image(systemName: "terminal")
                .font(.system(size: 13, weight: .semibold))
                .foregroundColor(theme.muted)
            Text("终端工作区")
                .font(.system(size: 13, weight: .semibold))
                .foregroundColor(theme.text)
            Text(sessionName)
                .font(.system(size: 12, design: .monospaced))
                .foregroundColor(theme.muted)

            Spacer()

            // 分屏与最大化：中性控件，不抢主操作。
            HStack(spacing: RaceTheme.Space.s1) {
                toolbarButton("rectangle.split.2x1", active: split == .vertical, help: "左右分屏")
                toolbarButton("rectangle.split.1x2", active: split == .horizontal, help: "上下分屏")
                toolbarButton("arrow.up.left.and.arrow.down.right", active: false, help: "最大化当前格")
            }

            Divider().frame(height: 16).overlay(theme.border)

            // 命令面板入口（⌘K）。低频功能都走它，所以必须常驻可见。
            HStack(spacing: RaceTheme.Space.s1) {
                Image(systemName: "magnifyingglass").font(.system(size: 11, weight: .medium))
                Text("⌘K").font(.system(size: 11, weight: .semibold, design: .monospaced))
            }
            .foregroundColor(theme.muted)
            .padding(.horizontal, RaceTheme.Space.s2)
            .frame(height: RaceTheme.Size.control)
            .background(RoundedRectangle(cornerRadius: RaceTheme.Radius.control).fill(theme.element))
            .overlay(RoundedRectangle(cornerRadius: RaceTheme.Radius.control).stroke(theme.border, lineWidth: 1))
        }
        .padding(.horizontal, RaceTheme.Space.s3)
        .frame(height: 44)
        .background(theme.panel)
    }

    /// 工具栏上的一个小图标按钮（28px 控件高，6px 圆角）。
    private func toolbarButton(_ symbol: String, active: Bool, help: String) -> some View {
        Image(systemName: symbol)
            .font(.system(size: 12, weight: .medium))
            .foregroundColor(active ? theme.text : theme.muted)
            .frame(width: RaceTheme.Size.control, height: RaceTheme.Size.control)
            .background(
                RoundedRectangle(cornerRadius: RaceTheme.Radius.control)
                    .fill(active ? theme.element : Color.clear)
            )
            .overlay(
                RoundedRectangle(cornerRadius: RaceTheme.Radius.control)
                    .stroke(theme.border, lineWidth: 1)
            )
            .help(help)
    }

    // MARK: - 左侧环境轨（列表层）

    /// 环境轨：一行回答「谁在动、在做什么、等了你多久、有没有产物」。
    /// 命名三分：这里列的是「环境」（terminal + 工作目录），不是「会话」。
    private var rail: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: RaceTheme.Space.s2) {
                Text("环境")
                    .font(.system(size: 11, weight: .semibold))
                    .foregroundColor(theme.muted)
                    .tracking(0.2)
                Text(String(workers.count))
                    .font(.system(size: 11, weight: .medium))
                    .foregroundColor(theme.muted)
                Spacer()
                // 只给「需要你处理」的计数（等你 + 待你看），其余不挂徽章。
                let attention = workers.filter { $0.state == .needsYou || $0.state == .toReview }.count
                if attention > 0 {
                    badge("需你 " + String(attention), color: theme.blue)
                }
            }
            .padding(.horizontal, RaceTheme.Space.s3)
            .padding(.vertical, RaceTheme.Space.s2)

            if workers.isEmpty {
                railEmpty
            } else {
                // 离屏渲染里 ScrollView 的内容有时画不出来，这里用普通 VStack + 裁剪。
                groups
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .clipped()
            }
            Spacer(minLength: 0)
        }
        .frame(width: railWidth)
        .background(theme.sidebar)
    }

    /// 分组顺序：置顶 → 等你处理 → 待你看 → 运行中 → 已完成/空闲。
    private var groups: some View {
        VStack(alignment: .leading, spacing: 0) {
            ForEach(groupOrder, id: \.self) { group in
                let members = members(of: group)
                if !members.isEmpty {
                    groupHeader(group, count: members.count)
                    ForEach(members) { worker in
                        railRow(worker, group: group)
                    }
                }
            }
        }
        .padding(.bottom, RaceTheme.Space.s3)
    }

    private var groupOrder: [RaceState] {
        [.pinned, .needsYou, .toReview, .running, .background, .idle]
    }

    /// 一组里的成员。「已完成/空闲」这一组同时装 toReview 与 idle。
    private func members(of group: RaceState) -> [RaceWorker] {
        switch group {
        case .idle:
            return workers.filter { $0.state == .idle || $0.state == .toReview }
        default:
            return workers.filter { $0.state == group }
        }
    }

    private func groupHeader(_ group: RaceState, count: Int) -> some View {
        HStack(spacing: RaceTheme.Space.s1) {
            Text(group.rawValue.uppercased())
                .font(.system(size: 11, weight: .medium))
                .foregroundColor(theme.muted)
                .tracking(0.2)
            Text(String(count))
                .font(.system(size: 11, weight: .medium))
                .foregroundColor(theme.muted.opacity(0.7))
            Spacer()
        }
        .padding(.horizontal, RaceTheme.Space.s3)
        .padding(.top, RaceTheme.Space.s3)
        .padding(.bottom, RaceTheme.Space.s1)
    }

    /// 一行：状态点 + profile + 摘要 + 等了你多久 + 产物标记。
    private func railRow(_ worker: RaceWorker, group: RaceState) -> some View {
        let selected = workers.indices.contains(focus) && workers[focus].id == worker.id
        let peeked = peekIndex.map { workers.indices.contains($0) && workers[$0].id == worker.id } ?? false
        return VStack(alignment: .leading, spacing: 2) {
            HStack(spacing: RaceTheme.Space.s2) {
                Circle()
                    .fill(worker.isFailed ? RaceState.failedColor(theme) : group.color(theme))
                    .frame(width: 8, height: 8)
                Text(worker.profile)
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundColor(theme.text)
                    .lineLimit(1)
                Spacer(minLength: 0)
                // 产物标记：只有真有的产物才挂（这里是真回执数）。
                if worker.pending > 0 {
                    badge("回执 " + String(worker.pending), color: theme.muted)
                }
            }
            HStack(spacing: RaceTheme.Space.s2) {
                Text(summary(worker))
                    .font(.system(size: 11))
                    .foregroundColor(theme.muted)
                    .lineLimit(1)
                Spacer(minLength: 0)
                // 等了你多久：在等你的时候直说等了多久。
                Text(waitLabel(worker))
                    .font(.system(size: 11, weight: worker.state == .needsYou ? .semibold : .regular))
                    .foregroundColor(worker.state == .needsYou ? theme.blue : theme.muted)
            }
        }
        .padding(.horizontal, RaceTheme.Space.s3)
        .padding(.vertical, RaceTheme.Space.s1 + 2)
        .background(selected || peeked ? theme.element : Color.clear)
        .overlay(alignment: .leading) {
            if selected {
                Rectangle().fill(theme.accent).frame(width: 2)
            }
        }
        .contentShape(Rectangle())
    }

    /// 徽章：透明底 + 次级文字 + 4px 圆角 + 12px 字；颜色只表示语义。
    private func badge(_ text: String, color: Color) -> some View {
        HStack(spacing: 3) {
            Circle().fill(color).frame(width: 5, height: 5)
            Text(text)
                .font(.system(size: 12))
                .foregroundColor(theme.muted)
        }
        .padding(.horizontal, RaceTheme.Space.s1 + 1)
        .padding(.vertical, 1)
        .background(RoundedRectangle(cornerRadius: RaceTheme.Radius.badge).fill(Color.clear))
        .overlay(RoundedRectangle(cornerRadius: RaceTheme.Radius.badge).stroke(theme.border, lineWidth: 1))
    }

    /// 一行的活动摘要（真数据：任务描述 + 状态词）。
    private func summary(_ worker: RaceWorker) -> String {
        let task = worker.task.isEmpty ? worker.provider : worker.task
        if worker.state == .needsYou { return "等你回答 · " + task }
        if worker.isFailed { return "出错 · " + task }
        return task
    }

    /// 「等了你多久」：在等你的时候直说等了多久；否则说多久没动。
    private func waitLabel(_ worker: RaceWorker) -> String {
        guard let last = worker.lastActive else { return "—" }
        let seconds = max(0, Date().timeIntervalSince(last))
        let text: String
        if seconds < 60 { text = "不到 1m" }
        else if seconds < 3600 { text = String(Int(seconds / 60)) + "m" }
        else { text = String(Int(seconds / 3600)) + "h" }
        if worker.state == .needsYou { return "等你 " + text }
        return text + " 前"
    }

    /// 轨里一个 worker 都没有时的空态。
    private var railEmpty: some View {
        VStack(alignment: .leading, spacing: RaceTheme.Space.s1) {
            Text("没有环境")
                .font(.system(size: 12, weight: .semibold))
                .foregroundColor(theme.text)
            Text("这个会话下还没有终端。按 ⌘K →「新建会话」拉一个进来。")
                .font(.system(size: 11))
                .foregroundColor(theme.muted)
                .fixedSize(horizontal: false, vertical: true)
        }
        .padding(.horizontal, RaceTheme.Space.s3)
        .padding(.top, RaceTheme.Space.s3)
    }

    // MARK: - 中间工作区

    /// 工作区：上方一排状态按钮原地切换（attach 目标），下方是画面。
    private var workspace: some View {
        VStack(spacing: 0) {
            if workers.isEmpty {
                workspaceEmpty
            } else {
                switcherRow
                Divider().overlay(theme.border)
                panes
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(theme.bg)
        .overlay(alignment: .trailing) {
            if let index = peekIndex, workers.indices.contains(index) {
                peekPanel(workers[index])
            }
        }
    }

    /// 原地切换的一排按钮（每格一个）。
    private var switcherRow: some View {
        HStack(spacing: RaceTheme.Space.s2) {
            ForEach(Array(workers.enumerated()), id: \.element.id) { index, worker in
                let active = index == focus
                HStack(spacing: RaceTheme.Space.s1 + 2) {
                    Circle()
                        .fill(worker.isFailed ? RaceState.failedColor(theme) : worker.state.color(theme))
                        .frame(width: 7, height: 7)
                    Text(worker.profile)
                        .font(.system(size: 12, weight: active ? .semibold : .regular))
                        .foregroundColor(active ? theme.text : theme.muted)
                    Text(String(worker.id.prefix(4)))
                        .font(.system(size: 11, design: .monospaced))
                        .foregroundColor(theme.muted)
                }
                .padding(.horizontal, RaceTheme.Space.s2)
                .frame(height: RaceTheme.Size.control)
                .background(
                    RoundedRectangle(cornerRadius: RaceTheme.Radius.control)
                        .fill(active ? theme.element : Color.clear)
                )
                .overlay(
                    RoundedRectangle(cornerRadius: RaceTheme.Radius.control)
                        .stroke(theme.border, lineWidth: 1)
                )
            }
            Spacer()
            Text(split.rawValue + " · 第 " + String(focus + 1) + " 格")
                .font(.system(size: 11))
                .foregroundColor(theme.muted)
        }
        .padding(.horizontal, RaceTheme.Space.s3)
        .padding(.vertical, RaceTheme.Space.s2)
        .background(theme.panel)
    }

    /// 画面区：单格 / 左右 / 上下。
    @ViewBuilder
    private var panes: some View {
        switch split {
        case .single:
            HStack(spacing: 0) { pane(0) }
        case .vertical:
            HStack(spacing: 0) {
                pane(0)
                Divider().overlay(theme.border)
                pane(1)
            }
        case .horizontal:
            VStack(spacing: 0) {
                pane(0)
                Divider().overlay(theme.border)
                pane(1)
            }
        }
    }

    /// 一格：身份条 + 终端画面 + 输入条。
    @ViewBuilder
    private func pane(_ index: Int) -> some View {
        if workers.indices.contains(index) {
            let worker = workers[index]
            VStack(alignment: .leading, spacing: 0) {
                paneHeader(worker)
                Divider().overlay(theme.border)
                terminalBody(worker)
                Divider().overlay(theme.border)
                inputBar(worker)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        } else {
            VStack(spacing: RaceTheme.Space.s2) {
                Image(systemName: "rectangle.split.2x1")
                    .font(.system(size: 18, weight: .light))
                    .foregroundColor(theme.muted)
                Text("第 " + String(index + 1) + " 格是空的")
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundColor(theme.text)
                Text("从上面那排按钮里挑一个环境放进来。")
                    .font(.system(size: 11))
                    .foregroundColor(theme.muted)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .background(theme.bg)
        }
    }

    /// 一格的身份条：状态徽章 + ID + 模型 + 操作。
    private func paneHeader(_ worker: RaceWorker) -> some View {
        HStack(spacing: RaceTheme.Space.s2) {
            Circle()
                .fill(worker.isFailed ? RaceState.failedColor(theme) : worker.state.color(theme))
                .frame(width: 8, height: 8)
            Text(worker.profile)
                .font(.system(size: 12, weight: .semibold))
                .foregroundColor(theme.text)
            Text(String(worker.id.prefix(8)))
                .font(.system(size: 11, design: .monospaced))
                .foregroundColor(theme.muted)
            badge(worker.isFailed ? RaceState.failed : worker.state.rawValue,
                  color: worker.isFailed ? theme.red : worker.state.color(theme))
            Text(waitLabel(worker))
                .font(.system(size: 12))
                .foregroundColor(theme.muted)
            Spacer()
            if !worker.model.isEmpty {
                Text(worker.model)
                    .font(.system(size: 11))
                    .foregroundColor(theme.muted)
            }
            paneButton("rectangle.split.2x1", help: "左右分屏")
            paneButton("rectangle.split.1x2", help: "上下分屏")
            paneButton("arrow.up.left.and.arrow.down.right", help: "最大化当前格")
        }
        .padding(.horizontal, RaceTheme.Space.s3)
        .frame(height: 32)
        .background(theme.panel)
    }

    private func paneButton(_ symbol: String, help: String) -> some View {
        Image(systemName: symbol)
            .font(.system(size: 11, weight: .medium))
            .foregroundColor(theme.muted)
            .frame(width: 24, height: 22)
            .help(help)
    }

    /// 终端画面：真读回来的输出（不是占位，也不是假数据）。
    private func terminalBody(_ worker: RaceWorker) -> some View {
        VStack(alignment: .leading, spacing: 1) {
            if worker.output.isEmpty {
                Text("这个 terminal 还没有输出。")
                    .font(.system(size: 12))
                    .foregroundColor(theme.muted)
                    .padding(.top, RaceTheme.Space.s3)
            } else {
                ForEach(Array(worker.output.enumerated()), id: \.offset) { _, line in
                    Text(line.isEmpty ? " " : line)
                        .font(.system(size: 11.5, design: .monospaced))
                        .foregroundColor(theme.text.opacity(0.92))
                        .lineLimit(1)
                        .truncationMode(.tail)
                }
            }
            Spacer(minLength: 0)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .padding(.horizontal, RaceTheme.Space.s3)
        .padding(.vertical, RaceTheme.Space.s2)
        .background(theme.bg)
    }

    /// 输入条（真界面元素；截图里不发输入）。
    private func inputBar(_ worker: RaceWorker) -> some View {
        HStack(spacing: RaceTheme.Space.s2) {
            Image(systemName: "chevron.right")
                .font(.system(size: 11, weight: .semibold, design: .monospaced))
                .foregroundColor(theme.muted)
            Text("给 " + worker.profile + " 发输入，回车发送")
                .font(.system(size: 12))
                .foregroundColor(theme.muted)
            Spacer()
            Text("caossh " + worker.id.prefix(8))
                .font(.system(size: 11, design: .monospaced))
                .foregroundColor(theme.muted)
        }
        .padding(.horizontal, RaceTheme.Space.s3)
        .frame(height: 32)
        .background(theme.panel)
    }

    /// 空态：结构化组件（标题 + 一句说明 + 一个可点的下一步）。
    private var workspaceEmpty: some View {
        VStack(spacing: RaceTheme.Space.s2) {
            Image(systemName: "terminal")
                .font(.system(size: 26, weight: .light))
                .foregroundColor(theme.muted)
            Text("工作区是空的")
                .font(.system(size: 14, weight: .semibold))
                .foregroundColor(theme.text)
            Text("这个会话下现在没有终端，worker 跑起来就会出现在这里。")
                .font(.system(size: 12))
                .foregroundColor(theme.muted)
            // 一屏里唯一那个彩色主操作。
            Button(action: {}) {
                Text("新建会话")
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundColor(theme.bg)
                    .padding(.horizontal, RaceTheme.Space.s4)
                    .frame(height: RaceTheme.Size.form)
                    .background(RoundedRectangle(cornerRadius: RaceTheme.Radius.control).fill(theme.accent))
            }
            .buttonStyle(.plain)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    // MARK: - peek（不离开列表就能看最近输出并回一句）

    /// peek 浮层：看这个环境最近在说什么，并能直接回一句。
    /// 层次靠表面亮度台阶 + 发丝线，不用阴影。
    private func peekPanel(_ worker: RaceWorker) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: RaceTheme.Space.s2) {
                Circle()
                    .fill(worker.isFailed ? RaceState.failedColor(theme) : worker.state.color(theme))
                    .frame(width: 8, height: 8)
                Text(worker.profile)
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundColor(theme.text)
                Text(String(worker.id.prefix(8)))
                    .font(.system(size: 11, design: .monospaced))
                    .foregroundColor(theme.muted)
                Spacer()
                Image(systemName: "xmark")
                    .font(.system(size: 11, weight: .medium))
                    .foregroundColor(theme.muted)
                    .frame(width: 20, height: 20)
            }
            .padding(.horizontal, RaceTheme.Space.s4)
            .frame(height: 40)
            Divider().overlay(theme.border)

            VStack(alignment: .leading, spacing: RaceTheme.Space.s2) {
                Text("它现在")
                    .font(.system(size: 11, weight: .medium))
                    .foregroundColor(theme.muted)
                    .tracking(0.2)
                Text(peekSummary(worker))
                    .font(.system(size: 12))
                    .foregroundColor(theme.text)
                    .fixedSize(horizontal: false, vertical: true)
            }
            .padding(.horizontal, RaceTheme.Space.s4)
            .padding(.top, RaceTheme.Space.s3)

            Divider().overlay(theme.border)
                .padding(.top, RaceTheme.Space.s3)

            VStack(alignment: .leading, spacing: RaceTheme.Space.s1) {
                Text("最近输出")
                    .font(.system(size: 11, weight: .medium))
                    .foregroundColor(theme.muted)
                    .tracking(0.2)
                    .padding(.bottom, RaceTheme.Space.s1)
                ForEach(Array(worker.output.suffix(14).enumerated()), id: \.offset) { _, line in
                    Text(line.isEmpty ? " " : line)
                        .font(.system(size: 11.5, design: .monospaced))
                        .foregroundColor(theme.text.opacity(0.9))
                        .lineLimit(1)
                        .truncationMode(.tail)
                }
            }
            .padding(.horizontal, RaceTheme.Space.s4)
            .padding(.top, RaceTheme.Space.s3)

            Spacer(minLength: 0)

            // 能直接回一句，不用来回切终端。
            VStack(alignment: .leading, spacing: RaceTheme.Space.s2) {
                HStack(spacing: RaceTheme.Space.s2) {
                    Text("回一句…")
                        .font(.system(size: 12))
                        .foregroundColor(theme.muted)
                    Spacer()
                    Text("发送")
                        .font(.system(size: 12, weight: .semibold))
                        .foregroundColor(theme.text)
                        .padding(.horizontal, RaceTheme.Space.s3)
                        .frame(height: RaceTheme.Size.control)
                        .background(RoundedRectangle(cornerRadius: RaceTheme.Radius.control).fill(theme.element))
                        .overlay(RoundedRectangle(cornerRadius: RaceTheme.Radius.control).stroke(theme.border, lineWidth: 1))
                }
                .padding(.horizontal, RaceTheme.Space.s3)
                .frame(height: RaceTheme.Size.form)
                .background(RoundedRectangle(cornerRadius: RaceTheme.Radius.control).fill(theme.element))
                .overlay(RoundedRectangle(cornerRadius: RaceTheme.Radius.control).stroke(theme.border, lineWidth: 1))

                HStack(spacing: RaceTheme.Space.s2) {
                    // attach：确实要看全终端时才接管。
                    Text("接管为完整终端")
                        .font(.system(size: 12, weight: .semibold))
                        .foregroundColor(theme.bg)
                        .padding(.horizontal, RaceTheme.Space.s3)
                        .frame(height: RaceTheme.Size.control)
                        .background(RoundedRectangle(cornerRadius: RaceTheme.Radius.control).fill(theme.accent))
                    Text("停止这个环境")
                        .font(.system(size: 12))
                        .foregroundColor(theme.muted)
                        .padding(.horizontal, RaceTheme.Space.s3)
                        .frame(height: RaceTheme.Size.control)
                        .background(RoundedRectangle(cornerRadius: RaceTheme.Radius.control).fill(Color.clear))
                        .overlay(RoundedRectangle(cornerRadius: RaceTheme.Radius.control).stroke(theme.border, lineWidth: 1))
                        .help("停止不是删除：已经产出的东西仍然保留")
                    Spacer()
                }
            }
            .padding(RaceTheme.Space.s4)
        }
        .frame(width: 420)
        // 浮层从切换条下面开始，别盖住那排按钮。
        .padding(.top, 44)
        .background(theme.popover)
        .overlay(Rectangle().stroke(theme.border, lineWidth: 1))
    }

    /// peek 里的一句人话：它在等什么 / 在干什么。
    private func peekSummary(_ worker: RaceWorker) -> String {
        if worker.state == .needsYou {
            return "在等你回答，已经等了你 " + waitLabel(worker).replacingOccurrences(of: "等你 ", with: "") + "。回一句它就继续。"
        }
        if worker.isFailed {
            return "出错了，还没被看过。点「接管为完整终端」看完整输出。"
        }
        if worker.task.isEmpty {
            return "在干活，最近一次活动在 " + waitLabel(worker) + " 前。"
        }
        return "在干「" + worker.task + "」，最近一次活动在 " + waitLabel(worker) + " 前。"
    }

    // MARK: - 底部状态条（只放环境与资源）

    private var statusBar: some View {
        HStack(spacing: RaceTheme.Space.s3) {
            Text(serverLine)
                .font(.system(size: 11, design: .monospaced))
                .foregroundColor(theme.muted)
            Spacer()
            Text(theme.themeName + " · " + (theme.appearance == .dark ? "深色" : "浅色"))
                .font(.system(size: 11))
                .foregroundColor(theme.muted)
        }
        .padding(.horizontal, RaceTheme.Space.s3)
        .frame(height: 26)
        .background(theme.panel)
    }

    // MARK: - ⌘K 命令面板

    /// 命令面板：把 CAO 的那些面板收进来（这是这个方向最大的取舍）。
    private var commandPalette: some View {
        ZStack {
            theme.bg.opacity(0.55).ignoresSafeArea()
            VStack(alignment: .leading, spacing: 0) {
                HStack(spacing: RaceTheme.Space.s2) {
                    Image(systemName: "magnifyingglass")
                        .font(.system(size: 12, weight: .medium))
                        .foregroundColor(theme.muted)
                    Text("搜命令、环境、会话")
                        .font(.system(size: 13))
                        .foregroundColor(theme.muted)
                    Spacer()
                    Text("esc")
                        .font(.system(size: 11, weight: .medium, design: .monospaced))
                        .foregroundColor(theme.muted)
                        .padding(.horizontal, 5)
                        .padding(.vertical, 1)
                        .background(RoundedRectangle(cornerRadius: RaceTheme.Radius.badge).fill(theme.element))
                }
                .padding(.horizontal, RaceTheme.Space.s3)
                .frame(height: 40)
                Divider().overlay(theme.border)

                VStack(alignment: .leading, spacing: 0) {
                    Text("环境")
                        .font(.system(size: 11, weight: .medium))
                        .foregroundColor(theme.muted)
                        .tracking(0.2)
                        .padding(.horizontal, RaceTheme.Space.s3)
                        .padding(.top, RaceTheme.Space.s2)
                        .padding(.bottom, RaceTheme.Space.s1)
                    ForEach(workers) { worker in
                        paletteRow(symbol: "terminal", title: "查看 " + worker.profile, detail: worker.task,
                                   badge: worker.isFailed ? RaceState.failed : worker.state.rawValue)
                    }
                    Text("功能")
                        .font(.system(size: 11, weight: .medium))
                        .foregroundColor(theme.muted)
                        .tracking(0.2)
                        .padding(.horizontal, RaceTheme.Space.s3)
                        .padding(.top, RaceTheme.Space.s3)
                        .padding(.bottom, RaceTheme.Space.s1)
                    paletteRow(symbol: "tray", title: "收件箱", detail: "回执与待处理", badge: String(totalPending))
                    paletteRow(symbol: "point.3.connected.trianglepath.dotted", title: "workflow", detail: "运行与回放", badge: "")
                    paletteRow(symbol: "brain", title: "记忆", detail: "知识与经验", badge: "")
                    paletteRow(symbol: "gearshape", title: "设置", detail: "主题、provider、环境", badge: "")
                }
                .padding(.bottom, RaceTheme.Space.s2)

                Divider().overlay(theme.border)
                // 一屏里唯一那个彩色主操作。
                HStack {
                    Spacer()
                    Text("新建会话")
                        .font(.system(size: 13, weight: .semibold))
                        .foregroundColor(theme.bg)
                        .padding(.horizontal, RaceTheme.Space.s4)
                        .frame(height: RaceTheme.Size.form)
                        .background(RoundedRectangle(cornerRadius: RaceTheme.Radius.control).fill(theme.accent))
                }
                .padding(.horizontal, RaceTheme.Space.s3)
                .padding(.vertical, RaceTheme.Space.s3)
            }
            .frame(width: 560)
            .background(RoundedRectangle(cornerRadius: RaceTheme.Radius.card).fill(theme.popover))
            .overlay(RoundedRectangle(cornerRadius: RaceTheme.Radius.card).stroke(theme.border, lineWidth: 1))
            .padding(.top, 100)
        }
    }

    private var totalPending: Int {
        workers.reduce(0) { $0 + $1.pending }
    }

    private func paletteRow(symbol: String, title: String, detail: String, badge: String) -> some View {
        HStack(spacing: RaceTheme.Space.s2) {
            Image(systemName: symbol)
                .font(.system(size: 12))
                .foregroundColor(theme.muted)
                .frame(width: 18)
            Text(title)
                .font(.system(size: 13))
                .foregroundColor(theme.text)
            Text(detail)
                .font(.system(size: 11))
                .foregroundColor(theme.muted)
                .lineLimit(1)
            Spacer()
            if !badge.isEmpty {
                Text(badge)
                    .font(.system(size: 12))
                    .foregroundColor(theme.muted)
            }
        }
        .padding(.horizontal, RaceTheme.Space.s3)
        .frame(height: 28)
        .contentShape(Rectangle())
    }
}
