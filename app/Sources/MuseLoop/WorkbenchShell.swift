
import Foundation
import SwiftUI
import MuseLoopKit

/// v1「侧栏工作台」外壳。
///
/// 结构：
/// - 左侧栏：最多两级（工作台 / 会话 / 收件箱 / workflow / 记忆 / 资产 / 设置）；
/// - 工具栏：标题（≤15 字符）+ 搜索 + 2–4 个主操作；
/// - 内容区：列表（首屏 = 运行总览）；
/// - 右侧检视器：peek（最近输出 + 回执 + 审批）与 attach（完整终端输出），可折叠、窄窗口自动收起。
///
/// 交互三级：列表 → peek（右侧看，不离开列表）→ attach（接管成完整画面）。
struct WorkbenchShell: View {
    @ObservedObject var model: WorkbenchModel
    let tokens: WorkbenchTokens

    /// 侧栏的一级分区。
    enum Section: String, CaseIterable, Identifiable {
        case overview, sessions, inbox, workflows, memory, assets, settings
        var id: String { rawValue }
        var title: String {
            switch self {
            case .overview: return "工作台"
            case .sessions: return "会话"
            case .inbox: return "收件箱"
            case .workflows: return "workflow"
            case .memory: return "记忆"
            case .assets: return "资产"
            case .settings: return "设置"
            }
        }
        /// 二级（只有资产这一层有子项）。
        var children: [String] {
            switch self {
            case .assets: return ["profile", "插件", "flow"]
            default: return []
            }
        }
        var icon: String {
            switch self {
            case .overview: return "square.grid.2x2"
            case .sessions: return "bubble.left.and.bubble.right"
            case .inbox: return "tray"
            case .workflows: return "arrow.triangle.branch"
            case .memory: return "brain"
            case .assets: return "cube"
            case .settings: return "gearshape"
            }
        }
    }

    @State var section: Section = .overview
    @State var selectedRowID: String?
    @State var inspectorMode: InspectorMode = .peek
    @State var isInspectorShown = true
    @State var searchText = ""
    @State var peekTab: PeekTab = .output

    /// 初始状态（截图与真窗口共用同一套视图，这里只是把初值传进来）。
    init(
        model: WorkbenchModel,
        tokens: WorkbenchTokens,
        section: Section = .overview,
        selectedRowID: String? = nil,
        inspectorMode: InspectorMode = .peek,
        isInspectorShown: Bool = true
    ) {
        self.model = model
        self.tokens = tokens
        self._section = State(initialValue: section)
        self._selectedRowID = State(initialValue: selectedRowID)
        self._inspectorMode = State(initialValue: inspectorMode)
        self._isInspectorShown = State(initialValue: isInspectorShown)
    }

    enum InspectorMode: String { case peek, attach }
    enum PeekTab: String, CaseIterable, Identifiable {
        case output, receipt, approval
        var id: String { rawValue }
        var title: String {
            switch self {
            case .output: return "输出"
            case .receipt: return "回执"
            case .approval: return "审批"
            }
        }
    }

    /// 窄窗口（< 1200）自动收起检视器。宽度直接传进来，判定才准。
    private func isNarrow(width: CGFloat) -> Bool { width < 1200 }

    var body: some View {
        GeometryReader { geo in
            HStack(spacing: 0) {
                sidebar
                Divider().overlay(tokens.border)
                main(width: geo.size.width)
            }
            .background(tokens.canvas)
        }
    }

    // MARK: - 侧栏

    private var sidebar: some View {
        VStack(alignment: .leading, spacing: 0) {
            // 品牌行
            HStack(spacing: WorkbenchSpace.s2) {
                Image(systemName: "dinosaur.fill")
                    .font(.system(size: 16))
                    .foregroundColor(tokens.accent)
                Text("MuseLoop")
                    .font(WorkbenchFont.title)
                    .foregroundColor(tokens.text)
            }
            .padding(.horizontal, WorkbenchSpace.s3)
            .padding(.top, WorkbenchSpace.s4)
            .padding(.bottom, WorkbenchSpace.s3)

            // 分区（最多两级）
            VStack(alignment: .leading, spacing: 0) {
                ForEach(Section.allCases) { item in
                    sidebarRow(item)
                    if !item.children.isEmpty, section == item {
                        VStack(alignment: .leading, spacing: 0) {
                            ForEach(item.children, id: \.self) { child in
                                HStack(spacing: WorkbenchSpace.s2) {
                                    Text(child)
                                        .font(WorkbenchFont.bodySm)
                                        .foregroundColor(tokens.muted)
                                        .padding(.leading, WorkbenchSpace.s5)
                                    Spacer()
                                }
                                .padding(.vertical, WorkbenchSpace.s1)
                                .padding(.trailing, WorkbenchSpace.s3)
                            }
                        }
                    }
                }
            }

            Spacer(minLength: 0)

            // 底部状态条：只放环境与资源（不放关键操作）
            VStack(alignment: .leading, spacing: WorkbenchSpace.s1) {
                HStack(spacing: WorkbenchSpace.s1) {
                    Circle()
                        .fill(healthDotColor)
                        .frame(width: 6, height: 6)
                    Text(model.healthSummary.isEmpty ? "未连接" : model.healthSummary)
                        .font(WorkbenchFont.monoSm)
                        .foregroundColor(tokens.muted)
                        .lineLimit(1)
                }
            }
            .padding(.horizontal, WorkbenchSpace.s3)
            .padding(.vertical, WorkbenchSpace.s3)
        }
        .frame(width: 216)
        .background(tokens.sidebar)
    }

    private func sidebarRow(_ item: Section) -> some View {
        let selected = section == item
        return HStack(spacing: WorkbenchSpace.s2) {
            Image(systemName: item.icon)
                .font(.system(size: 12))
                .foregroundColor(selected ? tokens.accent : tokens.muted)
                .frame(width: 16)
            Text(item.title)
                .font(WorkbenchFont.body)
                .foregroundColor(selected ? tokens.text : tokens.muted)
            Spacer()
            // 徽章只给「需要你处理」的计数
            if item == .overview, model.needsYouCount + model.toReviewCount > 0 {
                countBadge(model.needsYouCount + model.toReviewCount)
            }
        }
        .padding(.horizontal, WorkbenchSpace.s3)
        .padding(.vertical, WorkbenchSpace.s1)
        .background(selected ? tokens.element : Color.clear)
        .contentShape(Rectangle())
        .onTapGesture { section = item }
    }

    /// 底部状态条的点：全正常=绿，有真失败=红，其余=灰。
    private var healthDotColor: Color {
        let states = model.healthComponents.map { $0.1 }
        if states.isEmpty { return tokens.idle }
        if states.contains(where: { if case .other = $0 { return true }; return false }) { return tokens.failed }
        return tokens.toReview
    }

    private func countBadge(_ count: Int) -> some View {
        Text(String(count))
            .font(WorkbenchFont.micro)
            .foregroundColor(tokens.text)
            .padding(.horizontal, 6)
            .padding(.vertical, 1)
            .background(tokens.accent.opacity(0.16))
            .clipShape(RoundedRectangle(cornerRadius: 4))
    }

    // MARK: - 主区（工具栏 + 内容）

    private func main(width: CGFloat) -> some View {
        VStack(spacing: 0) {
            toolbar(width: width)
            Divider().overlay(tokens.border)
            content(width: width)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(tokens.canvas)
    }

    private func toolbar(width: CGFloat) -> some View {
        HStack(spacing: WorkbenchSpace.s3) {
            Text(section == .overview ? "运行总览" : section.title)
                .font(WorkbenchFont.titleLg)
                .foregroundColor(tokens.text)

            Spacer()

            // 搜索
            HStack(spacing: WorkbenchSpace.s1) {
                Image(systemName: "magnifyingglass")
                    .font(.system(size: 11))
                    .foregroundColor(tokens.muted)
                TextField("搜索会话 / agent", text: $searchText)
                    .textFieldStyle(.plain)
                    .font(WorkbenchFont.bodySm)
                    .foregroundColor(tokens.text)
                    .frame(width: 140)
            }
            .padding(.horizontal, WorkbenchSpace.s2)
            .padding(.vertical, WorkbenchSpace.s1)
            .background(tokens.element)
            .clipShape(RoundedRectangle(cornerRadius: WorkbenchRadius.control))

            // 主操作：只有「新建会话」是彩色主操作，其余走中性 ghost
            toolbarButton("新建会话", filled: true)
            toolbarButton("刷新", filled: false)
            toolbarButton("收回执", filled: false)

            // 检视器开关（窄窗口自动收起）
            if !isNarrow(width: width) {
                toolbarButton(isInspectorShown ? "收起检视器" : "展开检视器", filled: false)
            }
        }
        .padding(.horizontal, WorkbenchSpace.s5)
        .padding(.vertical, WorkbenchSpace.s3)
        .background(tokens.canvas)
    }

    private func toolbarButton(_ title: String, filled: Bool) -> some View {
        HStack(spacing: WorkbenchSpace.s1) {
            Image(systemName: filled ? "plus" : "arrow.clockwise")
                .font(.system(size: 10, weight: .semibold))
            Text(title).font(WorkbenchFont.button)
        }
        .foregroundColor(filled ? tokens.onPrimary : tokens.text)
        .padding(.horizontal, WorkbenchSpace.s3)
        .padding(.vertical, WorkbenchSpace.s1)
        .background(filled ? tokens.primary : Color.clear)
        .overlay(
            RoundedRectangle(cornerRadius: WorkbenchRadius.control)
                .stroke(filled ? Color.clear : tokens.border, lineWidth: 1)
        )
        .clipShape(RoundedRectangle(cornerRadius: WorkbenchRadius.control))
    }

    // MARK: - 内容区

    @ViewBuilder
    private func content(width: CGFloat) -> some View {
        HStack(spacing: 0) {
            listColumn
            if isInspectorShown && !isNarrow(width: width) {
                Divider().overlay(tokens.border)
                inspector
                    .frame(width: 360)
            }
        }
    }

    private var filteredRows: [WorkbenchModel.Row] {
        let keyword = searchText.trimmingCharacters(in: .whitespaces).lowercased()
        guard !keyword.isEmpty else { return model.rows }
        return model.rows.filter {
            $0.name.lowercased().contains(keyword)
                || $0.profile.lowercased().contains(keyword)
                || $0.sessionName.lowercased().contains(keyword)
        }
    }

    private var listColumn: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 0) {
                if let message = model.errorMessage {
                    emptyState(
                        title: "连不上 cao-server",
                        detail: message,
                        action: "刷新"
                    )
                } else if model.rows.isEmpty {
                    emptyState(
                        title: "现在没有 agent 在跑",
                        detail: "这台机器上的 cao-server 里还没有 session。派一个活，它就会出现在这里。",
                        action: "新建会话"
                    )
                } else {
                    // 分组顺序：置顶 → 等你处理 → 待你看 → 运行中 → 已完成/空闲
                    ForEach(groupTitles, id: \.self) { title in
                        groupHeader(title)
                        ForEach(rows(inGroup: title)) { row in
                            rowView(row)
                        }
                    }
                }
            }
            .padding(.horizontal, WorkbenchSpace.s5)
            .padding(.vertical, WorkbenchSpace.s3)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
    }

    private var groupTitles: [String] {
        var titles: [String] = []
        for title in ["等你处理", "待你看", "运行中", "已完成 / 空闲"] {
            if !rows(inGroup: title).isEmpty { titles.append(title) }
        }
        return titles
    }

    private func rows(inGroup title: String) -> [WorkbenchModel.Row] {
        switch title {
        case "等你处理":
            return filteredRows.filter { $0.status == .waitingUserAnswer }
        case "待你看":
            return filteredRows.filter { $0.status == .completed }
        case "运行中":
            return filteredRows.filter { $0.status == .processing }
        default:
            return filteredRows.filter {
                $0.status == .idle || $0.status == .stopped || $0.status == .error || $0.status == .unknown
            }
        }
    }

    private func groupHeader(_ title: String) -> some View {
        Text(title.uppercased())
            .font(WorkbenchFont.micro)
            .foregroundColor(tokens.muted)
            .padding(.top, WorkbenchSpace.s4)
            .padding(.bottom, WorkbenchSpace.s2)
    }

    private func rowView(_ row: WorkbenchModel.Row) -> some View {
        let selected = selectedRowID == row.id
        return HStack(alignment: .top, spacing: WorkbenchSpace.s2) {
            // 状态点：颜色只在点上
            Circle()
                .fill(statusColor(row.status))
                .frame(width: 7, height: 7)
                .padding(.top, 6)

            VStack(alignment: .leading, spacing: 2) {
                HStack(spacing: WorkbenchSpace.s2) {
                    Text(row.name)
                        .font(WorkbenchFont.body)
                        .foregroundColor(tokens.text)
                        .lineLimit(1)
                    // 产物标记：回执 / 产物
                    if row.hasArtifact {
                        HStack(spacing: 2) {
                            Image(systemName: "doc.text")
                                .font(.system(size: 9))
                            Text("回执 \(row.receiptCount)")
                                .font(WorkbenchFont.micro)
                        }
                        .foregroundColor(tokens.muted)
                        .padding(.horizontal, 5)
                        .padding(.vertical, 1)
                        .clipShape(RoundedRectangle(cornerRadius: 4))
                    }
                    Spacer()
                    // 已运行时长
                    Text(row.elapsed)
                        .font(WorkbenchFont.monoSm)
                        .foregroundColor(tokens.muted)
                }
                HStack(spacing: WorkbenchSpace.s2) {
                    Text(row.activity)
                        .font(WorkbenchFont.bodySm)
                        .foregroundColor(tokens.muted)
                        .lineLimit(1)
                    if let waiting = row.waitingFor {
                        Text(waiting)
                            .font(WorkbenchFont.caption)
                            .foregroundColor(tokens.needsYou)
                    }
                }
                HStack(spacing: WorkbenchSpace.s2) {
                    Text(row.profile)
                        .font(WorkbenchFont.monoSm)
                        .foregroundColor(tokens.muted)
                    Text(row.sessionName)
                        .font(WorkbenchFont.monoSm)
                        .foregroundColor(tokens.muted.opacity(0.7))
                }
            }
        }
        .padding(.vertical, WorkbenchSpace.s2)
        .padding(.horizontal, WorkbenchSpace.s2)
        .background(selected ? tokens.element : Color.clear)
        .clipShape(RoundedRectangle(cornerRadius: WorkbenchRadius.row))
        .contentShape(Rectangle())
        .onTapGesture {
            // 列表 → peek：选中即在右侧看，不离开列表。
            selectedRowID = row.id
            inspectorMode = .peek
            isInspectorShown = true
            model.loadReceipts(for: row.id)
        }
    }

    private func statusColor(_ status: CAOTerminalStatus) -> Color {
        switch status {
        case .waitingUserAnswer: return tokens.needsYou
        case .completed: return tokens.toReview
        case .error: return tokens.failed
        case .processing: return tokens.working
        case .stopped: return tokens.background
        case .idle, .unknown: return tokens.idle
        }
    }

    /// 空态：结构化组件（标题 + 一句说明 + 一个可点的下一步）。
    private func emptyState(title: String, detail: String, action: String) -> some View {
        VStack(alignment: .leading, spacing: WorkbenchSpace.s2) {
            Text(title)
                .font(WorkbenchFont.title)
                .foregroundColor(tokens.text)
            Text(detail)
                .font(WorkbenchFont.body)
                .foregroundColor(tokens.muted)
                .frame(maxWidth: 420, alignment: .leading)
            Text(action)
                .font(WorkbenchFont.button)
                .foregroundColor(tokens.text)
                .padding(.horizontal, WorkbenchSpace.s3)
                .padding(.vertical, WorkbenchSpace.s1)
                .overlay(RoundedRectangle(cornerRadius: WorkbenchRadius.control).stroke(tokens.border, lineWidth: 1))
                .clipShape(RoundedRectangle(cornerRadius: WorkbenchRadius.control))
                .padding(.top, WorkbenchSpace.s1)
        }
        .padding(.top, WorkbenchSpace.s8)
    }

    // MARK: - 检视器（peek / attach）

    private var selectedRow: WorkbenchModel.Row? {
        model.rows.first { $0.id == selectedRowID }
    }

    private var inspector: some View {
        VStack(alignment: .leading, spacing: 0) {
            if let row = selectedRow {
                // 头部：名字 + profile + 状态词 + 三级切换
                VStack(alignment: .leading, spacing: WorkbenchSpace.s2) {
                    HStack(spacing: WorkbenchSpace.s2) {
                        Circle().fill(statusColor(row.status)).frame(width: 7, height: 7)
                        Text(row.name)
                            .font(WorkbenchFont.title)
                            .foregroundColor(tokens.text)
                            .lineLimit(1)
                        Spacer()
                    }
                    HStack(spacing: WorkbenchSpace.s2) {
                        Text(statusWord(row.status))
                            .font(WorkbenchFont.caption)
                            .foregroundColor(tokens.muted)
                        Text(row.id)
                            .font(WorkbenchFont.monoSm)
                            .foregroundColor(tokens.muted.opacity(0.7))
                    }
                    // peek / attach 切换
                    HStack(spacing: 0) {
                        modeButton("peek", title: "预览", mode: .peek)
                        modeButton("attach", title: "接管终端", mode: .attach)
                    }
                }
                .padding(.horizontal, WorkbenchSpace.s4)
                .padding(.top, WorkbenchSpace.s4)
                .padding(.bottom, WorkbenchSpace.s3)

                Divider().overlay(tokens.border)

                if inspectorMode == .attach {
                    attachBody(row)
                } else {
                    peekBody(row)
                }
            } else {
                VStack(alignment: .leading, spacing: WorkbenchSpace.s2) {
                    Text("还没选中 agent")
                        .font(WorkbenchFont.title)
                        .foregroundColor(tokens.text)
                    Text("在左边点一行，这里会显示它最近的输出、回执和它在问什么，并且能直接回一句。")
                        .font(WorkbenchFont.body)
                        .foregroundColor(tokens.muted)
                        .fixedSize(horizontal: false, vertical: true)
                }
                .padding(WorkbenchSpace.s4)
            }
        }
        .frame(maxHeight: .infinity, alignment: .top)
        .background(tokens.panel)
    }

    private func modeButton(_ key: String, title: String, mode: InspectorMode) -> some View {
        let active = inspectorMode == mode
        return Text(title)
            .font(WorkbenchFont.button)
            .foregroundColor(active ? tokens.text : tokens.muted)
            .padding(.horizontal, WorkbenchSpace.s3)
            .padding(.vertical, WorkbenchSpace.s1)
            .background(active ? tokens.element : Color.clear)
            .clipShape(RoundedRectangle(cornerRadius: WorkbenchRadius.row))
            .onTapGesture { inspectorMode = mode }
    }

    private func peekBody(_ row: WorkbenchModel.Row) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            // 页签
            HStack(spacing: WorkbenchSpace.s1) {
                ForEach(PeekTab.allCases) { tab in
                    Text(tab.title)
                        .font(WorkbenchFont.caption)
                        .foregroundColor(peekTab == tab ? tokens.text : tokens.muted)
                        .padding(.horizontal, WorkbenchSpace.s2)
                        .padding(.vertical, WorkbenchSpace.s1)
                        .background(peekTab == tab ? tokens.element : Color.clear)
                        .clipShape(RoundedRectangle(cornerRadius: WorkbenchRadius.row))
                        .onTapGesture { peekTab = tab }
                }
                Spacer()
            }
            .padding(.horizontal, WorkbenchSpace.s4)
            .padding(.vertical, WorkbenchSpace.s2)

            Divider().overlay(tokens.border)

            ScrollView {
                VStack(alignment: .leading, spacing: WorkbenchSpace.s3) {
                    switch peekTab {
                    case .output:
                        Text(row.lastOutput.isEmpty ? "还没有输出。" : row.lastOutput)
                            .font(WorkbenchFont.mono)
                            .foregroundColor(tokens.text)
                            .textSelection(.enabled)
                            .frame(maxWidth: .infinity, alignment: .leading)
                    case .receipt:
                        if model.receipts.isEmpty {
                            Text("这个 agent 没有回执。")
                                .font(WorkbenchFont.body)
                                .foregroundColor(tokens.muted)
                        } else {
                            ForEach(Array(model.receipts.enumerated()), id: \.offset) { _, item in
                                VStack(alignment: .leading, spacing: 2) {
                                    Text(item.0)
                                        .font(WorkbenchFont.monoSm)
                                        .foregroundColor(tokens.muted)
                                    Text(item.1)
                                        .font(WorkbenchFont.bodySm)
                                        .foregroundColor(tokens.text)
                                        .fixedSize(horizontal: false, vertical: true)
                                }
                                .padding(.bottom, WorkbenchSpace.s2)
                            }
                        }
                    case .approval:
                        approvalCard(row)
                    }
                }
                .padding(WorkbenchSpace.s4)
            }

            // 直接回一句
            HStack(spacing: WorkbenchSpace.s2) {
                Text("回一句…")
                    .font(WorkbenchFont.bodySm)
                    .foregroundColor(tokens.muted)
                    .padding(.horizontal, WorkbenchSpace.s2)
                    .padding(.vertical, WorkbenchSpace.s1)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .background(tokens.element)
                    .clipShape(RoundedRectangle(cornerRadius: WorkbenchRadius.control))
                Text("发送")
                    .font(WorkbenchFont.button)
                    .foregroundColor(tokens.onPrimary)
                    .padding(.horizontal, WorkbenchSpace.s3)
                    .padding(.vertical, WorkbenchSpace.s1)
                    .background(tokens.primary)
                    .clipShape(RoundedRectangle(cornerRadius: WorkbenchRadius.control))
            }
            .padding(WorkbenchSpace.s4)
        }
    }

    /// 审批三选项 + 作用域与时效（DIRECTIONS.md 5.3）。
    private func approvalCard(_ row: WorkbenchModel.Row) -> some View {
        VStack(alignment: .leading, spacing: WorkbenchSpace.s2) {
            Text(row.status == .waitingUserAnswer ? "它在等你批准" : "没有待批准的请求")
                .font(WorkbenchFont.body)
                .foregroundColor(tokens.text)
            if row.status == .waitingUserAnswer {
                HStack(spacing: WorkbenchSpace.s1) {
                    Text("作用域：本会话")
                        .font(WorkbenchFont.caption)
                        .foregroundColor(tokens.muted)
                    Text("·")
                        .font(WorkbenchFont.caption)
                        .foregroundColor(tokens.muted)
                    Text("时效：这次")
                        .font(WorkbenchFont.caption)
                        .foregroundColor(tokens.muted)
                }
                HStack(spacing: WorkbenchSpace.s2) {
                    approvalButton("Yes", filled: true)
                    approvalButton("No", filled: false)
                    approvalButton("以后都允许这条", filled: false)
                }
                .padding(.top, WorkbenchSpace.s1)
            }
        }
    }

    private func approvalButton(_ title: String, filled: Bool) -> some View {
        Text(title)
            .font(WorkbenchFont.button)
            .foregroundColor(filled ? tokens.onPrimary : tokens.text)
            .padding(.horizontal, WorkbenchSpace.s3)
            .padding(.vertical, WorkbenchSpace.s1)
            .background(filled ? tokens.primary : Color.clear)
            .overlay(
                RoundedRectangle(cornerRadius: WorkbenchRadius.control)
                    .stroke(filled ? Color.clear : tokens.border, lineWidth: 1)
            )
            .clipShape(RoundedRectangle(cornerRadius: WorkbenchRadius.control))
    }

    /// attach：接管成完整终端画面（真实输出全文）。
    private func attachBody(_ row: WorkbenchModel.Row) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: WorkbenchSpace.s2) {
                Text(row.profile)
                    .font(WorkbenchFont.monoSm)
                    .foregroundColor(tokens.muted)
                Text(row.workingDirectory)
                    .font(WorkbenchFont.monoSm)
                    .foregroundColor(tokens.muted.opacity(0.7))
                Spacer()
                Text("已接管")
                    .font(WorkbenchFont.caption)
                    .foregroundColor(tokens.muted)
            }
            .padding(.horizontal, WorkbenchSpace.s4)
            .padding(.vertical, WorkbenchSpace.s2)
            Divider().overlay(tokens.border)
            ScrollView {
                Text(row.lastOutput.isEmpty ? "（终端还没有输出。）" : row.lastOutput)
                    .font(WorkbenchFont.mono)
                    .foregroundColor(tokens.text)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(WorkbenchSpace.s4)
            }
        }
    }

    private func statusWord(_ status: CAOTerminalStatus) -> String {
        switch status {
        case .waitingUserAnswer: return "等你"
        case .completed: return "待你看"
        case .error: return "失败"
        case .processing: return "运行中"
        case .stopped: return "后台"
        case .idle: return "空闲"
        case .unknown: return "未知"
        }
    }
}

