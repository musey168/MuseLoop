import SwiftUI

/// 赛马 v4：一个 worker 的真实数据。
/// 全部来自本机 cao-server（session 列表 + terminal 输出），没有 mock。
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
    /// 未读回执数（真的来自 CAO）。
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

/// v4 的外壳：左＝会话轨，中＝多终端工作区，底部＝环境状态条。
///
/// 取舍：
/// - 主画面让给终端，别的功能全塞进 ⌘K 命令面板，所以 CAO 那些面板默认看不见；
/// - 左侧只有一条会话轨，一行给全「谁在动、在做什么、多久没动、要不要你」；
/// - 顶部只留标题、分屏与最大化三组控件，其余低频动作不进工具栏。
struct RaceV4Shell: View {
    let theme: RaceTheme
    /// 所有 worker（真实数据）。空数组＝空态。
    let workers: [RaceWorker]
    /// 当前 session 名（真实来自 cao-server）。
    let sessionName: String
    /// 底部状态条的环境信息（真实：cao-server 版本、herdr 状态）。
    let serverLine: String
    /// 焦点 worker 的下标。
    let focus: Int
    /// 分屏方式。
    let split: RaceSplit
    /// 是否显示 ⌘K 命令面板。
    let paletteVisible: Bool
    /// 窄窗口时侧轨收窄。
    var railWidth: CGFloat = 268

    init(
        theme: RaceTheme,
        workers: [RaceWorker],
        sessionName: String,
        serverLine: String,
        focus: Int = 0,
        split: RaceSplit = .single,
        paletteVisible: Bool = false,
        railWidth: CGFloat = 268
    ) {
        self.theme = theme
        self.workers = workers
        self.sessionName = sessionName
        self.serverLine = serverLine
        self.focus = focus
        self.split = split
        self.paletteVisible = paletteVisible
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

    /// 工具栏只放三类东西：标题、导航控件、操作项（HIG 约束）。
    private var topBar: some View {
        HStack(spacing: RaceTheme.Space.s2) {
            Image(systemName: "terminal")
                .font(.system(size: 13, weight: .semibold))
                .foregroundColor(theme.accent)
            Text("终端工作区")
                .font(.system(size: 13, weight: .semibold))
                .foregroundColor(theme.text)
            Text(sessionName)
                .font(.system(size: 12, design: .monospaced))
                .foregroundColor(theme.muted)

            Spacer()

            // 分屏与最大化：低频但必须一眼可得的三个控件。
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
            .background(RoundedRectangle(cornerRadius: RaceTheme.Radius.md).fill(theme.element))
            .overlay(RoundedRectangle(cornerRadius: RaceTheme.Radius.md).stroke(theme.border, lineWidth: 1))
        }
        .padding(.horizontal, RaceTheme.Space.s3)
        .frame(height: 44)
        .background(theme.panel)
    }

    /// 工具栏上的一个小图标按钮（28px 控件高）。
    private func toolbarButton(_ symbol: String, active: Bool, help: String) -> some View {
        Image(systemName: symbol)
            .font(.system(size: 12, weight: .medium))
            .foregroundColor(active ? theme.accent : theme.muted)
            .frame(width: RaceTheme.Size.control, height: RaceTheme.Size.control)
            .background(
                RoundedRectangle(cornerRadius: RaceTheme.Radius.md)
                    .fill(active ? theme.element : Color.clear)
            )
            .overlay(
                RoundedRectangle(cornerRadius: RaceTheme.Radius.md)
                    .stroke(active ? theme.accent.opacity(0.5) : theme.border, lineWidth: 1)
            )
            .help(help)
    }

    // MARK: - 左侧会话轨

    /// 会话轨：一行回答「谁在动、在做什么、多久没动、有没有在等我」。
    private var rail: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: RaceTheme.Space.s2) {
                Text("会话")
                    .font(.system(size: 11, weight: .semibold))
                    .foregroundColor(theme.muted)
                    .tracking(0.2)
                Text(String(workers.count))
                    .font(.system(size: 11, weight: .medium, design: .monospaced))
                    .foregroundColor(theme.muted)
                Spacer()
                // 只给「需要你处理」的计数（等你 + 待你看），其余不挂徽章。
                let attention = workers.filter { $0.state == .needsYou || $0.state == .toReview }.count
                if attention > 0 {
                    Text("需你 " + String(attention))
                        .font(.system(size: 11, weight: .semibold))
                        .foregroundColor(theme.blue)
                }
            }
            .padding(.horizontal, RaceTheme.Space.s3)
            .padding(.vertical, RaceTheme.Space.s2)

            if workers.isEmpty {
                railEmpty
            } else {
                // 离屏渲染里 ScrollView 的内容有时画不出来，这里用普通 VStack +
                // 裁剪，滚动交给真窗口（窗口里用 ScrollView 包一层）。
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

    /// 分组顺序（失败单独一态，不进分组）。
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
                .font(.system(size: 11, weight: .medium, design: .monospaced))
                .foregroundColor(theme.muted.opacity(0.7))
            Spacer()
        }
        .padding(.horizontal, RaceTheme.Space.s3)
        .padding(.top, RaceTheme.Space.s3)
        .padding(.bottom, RaceTheme.Space.s1)
    }

    /// 一行会话：状态点 + 名字 + 摘要 + 时长 + 要不要你。
    private func railRow(_ worker: RaceWorker, group: RaceState) -> some View {
        let selected = workers.indices.contains(focus) && workers[focus].id == worker.id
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
                if worker.isFailed {
                    Text(RaceState.failed)
                        .font(.system(size: 11, weight: .semibold))
                        .foregroundColor(theme.red)
                } else if worker.pending > 0 {
                    Text(String(worker.pending))
                        .font(.system(size: 11, weight: .semibold, design: .monospaced))
                        .foregroundColor(theme.bg)
                        .padding(.horizontal, 5)
                        .padding(.vertical, 1)
                        .background(Capsule().fill(theme.blue))
                }
            }
            HStack(spacing: RaceTheme.Space.s2) {
                Text(summary(worker))
                    .font(.system(size: 11))
                    .foregroundColor(theme.muted)
                    .lineLimit(1)
                Spacer(minLength: 0)
                Text(elapsed(worker))
                    .font(.system(size: 11, design: .monospaced))
                    .foregroundColor(theme.muted)
            }
        }
        .padding(.horizontal, RaceTheme.Space.s3)
        .padding(.vertical, RaceTheme.Space.s1 + 2)
        .background(selected ? theme.element : Color.clear)
        .overlay(alignment: .leading) {
            if selected {
                Rectangle().fill(theme.accent).frame(width: 2)
            }
        }
        .contentShape(Rectangle())
    }

    /// 一行的活动摘要（真数据：任务描述 + 状态词）。
    private func summary(_ worker: RaceWorker) -> String {
        let task = worker.task.isEmpty ? worker.provider : worker.task
        if worker.state == .needsYou { return "等你回答 · " + task }
        if worker.isFailed { return "出错 · " + task }
        return task
    }

    /// 时长：CAO 给的是最后活动时间，这里如实写「多久没动」。
    private func elapsed(_ worker: RaceWorker) -> String {
        guard let last = worker.lastActive else { return "—" }
        let seconds = Date().timeIntervalSince(last)
        if seconds < 60 { return "刚刚" }
        if seconds < 3600 { return String(Int(seconds / 60)) + " 分钟前" }
        if seconds < 86400 { return String(Int(seconds / 3600)) + " 小时前" }
        return String(Int(seconds / 86400)) + " 天前"
    }

    /// 轨里一个 worker 都没有时的空态。
    private var railEmpty: some View {
        VStack(alignment: .leading, spacing: RaceTheme.Space.s1) {
            Text("还没有 worker")
                .font(.system(size: 12, weight: .semibold))
                .foregroundColor(theme.text)
            Text("按 ⌘K 新建会话，或从终端里拉一个进来。")
                .font(.system(size: 11))
                .foregroundColor(theme.muted)
                .fixedSize(horizontal: false, vertical: true)
        }
        .padding(.horizontal, RaceTheme.Space.s3)
        .padding(.top, RaceTheme.Space.s3)
    }

    // MARK: - 中间工作区

    /// 工作区：上方一排状态按钮原地切换，下方是画面。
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
                    RoundedRectangle(cornerRadius: RaceTheme.Radius.md)
                        .fill(active ? theme.element : Color.clear)
                )
                .overlay(
                    RoundedRectangle(cornerRadius: RaceTheme.Radius.md)
                        .stroke(active ? theme.accent.opacity(0.55) : theme.border, lineWidth: 1)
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
                paneHeader(worker, index: index)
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
                Text("从上面那排按钮里挑一个 worker 放进来。")
                    .font(.system(size: 11))
                    .foregroundColor(theme.muted)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .background(theme.bg)
        }
    }

    /// 一格的身份条。
    private func paneHeader(_ worker: RaceWorker, index: Int) -> some View {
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
            Text(worker.isFailed ? RaceState.failed : worker.state.rawValue)
                .font(.system(size: 11, weight: .semibold))
                .foregroundColor(worker.isFailed ? theme.red : worker.state.color(theme))
            Text(elapsed(worker))
                .font(.system(size: 11, design: .monospaced))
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
                .foregroundColor(theme.accent)
            Text("给 " + worker.profile + " 发输入，回车发送")
                .font(.system(size: 12))
                .foregroundColor(theme.muted)
            Spacer()
            Text("caossh · " + worker.id.prefix(8))
                .font(.system(size: 11, design: .monospaced))
                .foregroundColor(theme.muted)
        }
        .padding(.horizontal, RaceTheme.Space.s3)
        .frame(height: 32)
        .background(theme.panel)
    }

    /// 一个 worker 都没有时的空态。
    private var workspaceEmpty: some View {
        VStack(spacing: RaceTheme.Space.s2) {
            Image(systemName: "terminal")
                .font(.system(size: 26, weight: .light))
                .foregroundColor(theme.muted)
            Text("工作区是空的")
                .font(.system(size: 14, weight: .semibold))
                .foregroundColor(theme.text)
            Text("这个 session 下现在没有 terminal。")
                .font(.system(size: 12))
                .foregroundColor(theme.muted)
            Text("按 ⌘K →「新建会话」，拉一个 worker 进来。")
                .font(.system(size: 12))
                .foregroundColor(theme.muted)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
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
                    Text("搜命令、会话、终端")
                        .font(.system(size: 13))
                        .foregroundColor(theme.muted)
                    Spacer()
                    Text("esc")
                        .font(.system(size: 11, weight: .medium, design: .monospaced))
                        .foregroundColor(theme.muted)
                        .padding(.horizontal, 5)
                        .padding(.vertical, 1)
                        .background(RoundedRectangle(cornerRadius: RaceTheme.Radius.md).fill(theme.element))
                }
                .padding(.horizontal, RaceTheme.Space.s3)
                .frame(height: 40)
                Divider().overlay(theme.border)

                VStack(alignment: .leading, spacing: 0) {
                    Text("会话")
                        .font(.system(size: 11, weight: .medium))
                        .foregroundColor(theme.muted)
                        .tracking(0.2)
                        .padding(.horizontal, RaceTheme.Space.s3)
                        .padding(.top, RaceTheme.Space.s2)
                        .padding(.bottom, RaceTheme.Space.s1)
                    ForEach(workers) { worker in
                        paletteRow(symbol: "terminal", title: "切到 " + worker.profile, detail: worker.task, badge: worker.isFailed ? RaceState.failed : worker.state.rawValue)
                    }
                    Text("功能")
                        .font(.system(size: 11, weight: .medium))
                        .foregroundColor(theme.muted)
                        .tracking(0.2)
                        .padding(.horizontal, RaceTheme.Space.s3)
                        .padding(.top, RaceTheme.Space.s3)
                        .padding(.bottom, RaceTheme.Space.s1)
                    paletteRow(symbol: "plus.rectangle.on.folder", title: "新建会话", detail: "按 profile 起一个 worker", badge: "")
                    paletteRow(symbol: "tray", title: "收件箱", detail: "回执与待处理", badge: String(totalPending))
                    paletteRow(symbol: "point.3.connected.trianglepath.dotted", title: "workflow", detail: "运行与回放", badge: "")
                    paletteRow(symbol: "brain", title: "记忆", detail: "知识与经验", badge: "")
                    paletteRow(symbol: "gearshape", title: "设置", detail: "主题、provider、环境", badge: "")
                }
                .padding(.bottom, RaceTheme.Space.s2)
            }
            .frame(width: 560)
            .background(RoundedRectangle(cornerRadius: RaceTheme.Radius.overlay).fill(theme.panel))
            .overlay(RoundedRectangle(cornerRadius: RaceTheme.Radius.overlay).stroke(theme.border, lineWidth: 1))
            .shadow(color: Color.black.opacity(0.18), radius: 12, x: 0, y: 4)
            .padding(.top, 110)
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
                    .font(.system(size: 11, weight: .medium))
                    .foregroundColor(theme.muted)
            }
        }
        .padding(.horizontal, RaceTheme.Space.s3)
        .frame(height: 28)
        .contentShape(Rectangle())
    }
}
