import SwiftUI

// MARK: - 数据模型（纯值，渲染时从真实 cao-server 拼出来）

/// 左栏的一行：状态点 + 名字/profile + 摘要 + 时长 + 是否在等你。
struct RaceV5Row: Identifiable {
    let id: String
    /// 显示名（人给的说明，没有就用 profile 名）。
    let name: String
    /// profile 名（等宽字）。
    let profile: String
    /// 一行活动摘要。
    let summary: String
    /// 六态之一。
    let status: RaceV5Status
    /// 已运行时长。
    let duration: String
    /// 「等你 3m」这种等了你多久的说明，没有就是 nil。
    let waiting: String?
    /// 行尾产物标记（回执 / diff / 文件 / run）。
    let artifacts: [String]
    /// 是不是置顶。
    let pinned: Bool
}

/// 中栏的一条回执。
struct RaceV5Receipt: Identifiable {
    enum Kind {
        /// worker 交上来的回执。
        case receipt
        /// 提问 / 等你回答。
        case question
        /// 产物。
        case artifact
    }
    let id: String
    let kind: Kind
    let title: String
    let body: String
    /// 时间戳（等宽）。
    let time: String
    /// 产物标记。
    let artifacts: [String]
    /// 折叠的完成步骤数量（0 表示这条不是折叠组）。
    let collapsedSteps: Int
    /// 折叠组的耗时。
    let collapsedDuration: String
    /// 折叠组是不是展开着（展开时把里面的回执列出来）。
    let expanded: Bool
    /// 展开时要显示的子条目。
    let children: [RaceV5Receipt]
}

/// 右栏的 worker 实时画面。
struct RaceV5Terminal {
    /// terminal id（等宽）。
    let id: String
    /// provider 名。
    let provider: String
    /// 模型名（没有就空）。
    let model: String
    /// 实时流里的行（等宽）。
    let lines: [String]
    /// 连不上时的人话说明。
    let error: String?
}

/// 一屏要渲染的全部数据。
struct RaceV5Data {
    /// 当前会话名。
    var sessionTitle: String
    /// 左栏的行。
    var rows: [RaceV5Row]
    /// 中栏的回执流。
    var receipts: [RaceV5Receipt]
    /// 右栏的终端。
    var terminal: RaceV5Terminal?
    /// 空态说明（数据读不到时写清是什么读不到）。
    var emptyNote: String?
}

// MARK: - 外壳

/// v5 三栏 SOLO 的整屏外壳。
///
/// 左＝会话/任务清单，中＝对话与回执流，右＝worker 实时画面。
/// 左右两栏都能折叠，折叠后中央永远是回执流。
struct RaceV5Shell: View {
    let data: RaceV5Data
    let theme: RaceV5Theme
    /// 左栏是否展开。
    let leftExpanded: Bool
    /// 右栏是否展开。
    let rightExpanded: Bool

    var body: some View {
        VStack(spacing: 0) {
            V5Header(data: data, theme: theme)
            Divider().overlay(theme.border)
            HStack(spacing: 0) {
                if leftExpanded {
                    V5LeftColumn(data: data, theme: theme)
                        .frame(width: 300)
                    Divider().overlay(theme.border)
                }
                V5CenterColumn(data: data, theme: theme)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                if rightExpanded {
                    Divider().overlay(theme.border)
                    V5RightColumn(data: data, theme: theme)
                        .frame(width: 420)
                }
            }
        }
        .background(theme.bg)
        .foregroundColor(theme.text)
        .environment(\.colorScheme, theme.isDark ? .dark : .light)
    }
}

// MARK: - 顶栏

/// 顶栏（56px）：品牌 + 视图标题 + 环境信息。
private struct V5Header: View {
    let data: RaceV5Data
    let theme: RaceV5Theme

    var body: some View {
        HStack(spacing: 12) {
            RoundedRectangle(cornerRadius: 8, style: .continuous)
                .fill(theme.accent)
                .frame(width: 28, height: 28)
                .overlay(
                    Text("M")
                        .font(.system(size: 15, weight: .bold))
                        .foregroundColor(theme.primaryForeground)
                )
            Text("MuseLoop")
                .font(.system(size: 20, weight: .semibold))
                .foregroundColor(theme.text)
            Text("三栏工作台")
                .font(.system(size: 13))
                .foregroundColor(theme.muted)

            Spacer(minLength: 12)

            HStack(spacing: 6) {
                Image(systemName: "square.stack.3d.right")
                    .font(.system(size: 12, weight: .medium))
                Text(String(data.rows.count) + " 个会话")
                    .font(.system(size: 12))
                    .monospacedDigit()
            }
            .foregroundColor(theme.muted)

            HStack(spacing: 6) {
                Circle().fill(theme.green).frame(width: 8, height: 8)
                Text("Live")
                    .font(.system(size: 12, weight: .medium))
            }
            .foregroundColor(theme.green)

            Text(theme.name)
                .font(.system(size: 12))
                .foregroundColor(theme.muted)
                .padding(.horizontal, 8)
                .padding(.vertical, 4)
                .background(theme.element, in: RoundedRectangle(cornerRadius: 4, style: .continuous))
        }
        .padding(.horizontal, 16)
        .frame(height: 56)
        .background(theme.bg)
    }
}

// MARK: - 左栏：会话 / 任务清单

private struct V5LeftColumn: View {
    let data: RaceV5Data
    let theme: RaceV5Theme

    /// 按分组顺序排好的行（置顶 → 等你处理 → 待你看 → 运行中 → 已完成/空闲）。
    private var groups: [(title: String, rows: [RaceV5Row])] {
        var pinned: [RaceV5Row] = []
        var byStatus: [RaceV5Status: [RaceV5Row]] = [:]
        for row in data.rows {
            if row.pinned {
                pinned.append(row)
            } else {
                byStatus[row.status, default: []].append(row)
            }
        }
        var result: [(String, [RaceV5Row])] = []
        if !pinned.isEmpty {
            result.append(("置顶", pinned))
        }
        let titles: [(RaceV5Status, String)] = [
            (.needsYou, "等你处理"),
            (.toReview, "待你看"),
            (.running, "运行中"),
            (.background, "后台"),
            (.failed, "失败"),
            (.idle, "已完成")
        ]
        for (status, title) in titles {
            let rows = byStatus[status] ?? []
            if !rows.isEmpty {
                result.append((title, rows))
            }
        }
        return result
    }

    var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: 8) {
                HStack(spacing: 6) {
                    Image(systemName: "magnifyingglass")
                        .font(.system(size: 12))
                    Text("搜索会话 / profile")
                        .font(.system(size: 13))
                }
                .foregroundColor(theme.passive)
                .padding(.horizontal, 12)
                .frame(height: 32)
                .background(theme.element, in: RoundedRectangle(cornerRadius: 10, style: .continuous))
                .overlay(
                    RoundedRectangle(cornerRadius: 10, style: .continuous)
                        .stroke(theme.border, lineWidth: 1)
                )

                Button(action: {}) {
                    HStack(spacing: 4) {
                        Image(systemName: "plus")
                            .font(.system(size: 11, weight: .bold))
                        Text("新建")
                            .font(.system(size: 13, weight: .medium))
                    }
                    .foregroundColor(theme.primaryForeground)
                    .padding(.horizontal, 10)
                    .frame(height: 32)
                    .background(theme.primary, in: RoundedRectangle(cornerRadius: 10, style: .continuous))
                }
            }
            .padding(.horizontal, 12)
            .padding(.top, 12)
            .padding(.bottom, 8)

            Divider().overlay(theme.border)

            if data.rows.isEmpty {
                V5EmptyState(
                    icon: "tray",
                    title: "还没有会话",
                    message: data.emptyNote ?? "本机 cao-server 上还没有会话。新建一个，worker 跑起来后会出现在这里。",
                    action: "新建会话",
                    theme: theme,
                    compact: true
                )
                Spacer()
            } else {
                // 离屏渲染时 ScrollView 的内容画不出来，所以这里不用 ScrollView，
                // 直接用 VStack（截图是静态的一屏，超出部分被裁掉）。
                VStack(alignment: .leading, spacing: 0) {
                    ForEach(groups, id: \.title) { group in
                        VStack(alignment: .leading, spacing: 0) {
                            HStack(spacing: 6) {
                                Text(group.title.uppercased())
                                    .font(.system(size: 11, weight: .medium))
                                    .tracking(0.2)
                                    .foregroundColor(theme.muted)
                                Text(String(group.rows.count))
                                    .font(.system(size: 11))
                                    .foregroundColor(theme.passive)
                                Spacer()
                            }
                            .padding(.horizontal, 12)
                            .padding(.top, 12)
                            .padding(.bottom, 6)

                            ForEach(group.rows) { row in
                                V5RowView(row: row, theme: theme)
                                Divider().overlay(theme.border.opacity(0.7))
                            }
                        }
                    }
                }
                .padding(.bottom, 12)
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
            }
        }
        .background(theme.sidebar)
    }
}

/// 清单里的一行（双行，52px）。
private struct V5RowView: View {
    let row: RaceV5Row
    let theme: RaceV5Theme

    var body: some View {
        HStack(alignment: .top, spacing: 8) {
            Circle()
                .fill(row.status.color(theme))
                .frame(width: 8, height: 8)
                .padding(.top, 5)

            VStack(alignment: .leading, spacing: 3) {
                HStack(spacing: 6) {
                    Text(row.name)
                        .font(.system(size: 14, weight: .medium))
                        .foregroundColor(theme.text)
                        .lineLimit(1)
                    Text(row.profile)
                        .font(.system(size: 11, design: .monospaced))
                        .foregroundColor(theme.muted)
                        .lineLimit(1)
                    Spacer(minLength: 4)
                    Text(row.duration)
                        .font(.system(size: 11, design: .monospaced))
                        .foregroundColor(theme.muted)
                }

                HStack(spacing: 6) {
                    Text(row.summary)
                        .font(.system(size: 12))
                        .foregroundColor(theme.muted)
                        .lineLimit(1)
                    Spacer(minLength: 4)
                    if let waiting = row.waiting {
                        Text(waiting)
                            .font(.system(size: 11, weight: .medium))
                            .foregroundColor(theme.blue)
                            .padding(.horizontal, 6)
                            .padding(.vertical, 2)
                            .background(theme.blue.opacity(0.18), in: RoundedRectangle(cornerRadius: 4, style: .continuous))
                    }
                    ForEach(row.artifacts, id: \.self) { artifact in
                        Text(artifact)
                            .font(.system(size: 11))
                            .foregroundColor(theme.muted)
                            .padding(.horizontal, 5)
                            .padding(.vertical, 2)
                            .background(theme.element, in: RoundedRectangle(cornerRadius: 4, style: .continuous))
                    }
                }
            }
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 8)
        .frame(minHeight: 52, alignment: .top)
    }
}

// MARK: - 中栏：对话与回执流

private struct V5CenterColumn: View {
    let data: RaceV5Data
    let theme: RaceV5Theme

    var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: 10) {
                Image(systemName: "text.bubble")
                    .font(.system(size: 13))
                    .foregroundColor(theme.accent)
                Text(data.sessionTitle)
                    .font(.system(size: 16, weight: .semibold))
                    .foregroundColor(theme.text)
                Text("回执流")
                    .font(.system(size: 12))
                    .foregroundColor(theme.muted)
                Spacer()
                V5GhostButton(icon: "arrow.clockwise", theme: theme, label: "刷新")
                V5GhostButton(icon: "chevron.right.2", theme: theme, label: "收起右栏")
            }
            .padding(.horizontal, 16)
            .frame(height: 44)
            .background(theme.bg)

            Divider().overlay(theme.border)

            if data.receipts.isEmpty {
                V5EmptyState(
                    icon: "tray",
                    title: "还没有回执",
                    message: data.emptyNote ?? "worker 交回来的回执会按时间顺序出现在这里；完成的步骤默认折叠成一行摘要。",
                    action: "刷新",
                    theme: theme,
                    compact: false
                )
                Spacer()
            } else {
                VStack(alignment: .leading, spacing: 0) {
                    ForEach(data.receipts) { receipt in
                        V5ReceiptView(receipt: receipt, theme: theme)
                    }
                }
                .padding(.horizontal, 16)
                .padding(.vertical, 16)
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
            }

            Divider().overlay(theme.border)

            HStack(spacing: 8) {
                HStack(spacing: 6) {
                    Image(systemName: "arrowshape.turn.up.left")
                        .font(.system(size: 12))
                    Text("回一句…")
                        .font(.system(size: 13))
                }
                .foregroundColor(theme.passive)
                .padding(.horizontal, 12)
                .frame(height: 32)
                .background(theme.element, in: RoundedRectangle(cornerRadius: 10, style: .continuous))
                .overlay(
                    RoundedRectangle(cornerRadius: 10, style: .continuous)
                        .stroke(theme.border, lineWidth: 1)
                )
                V5GhostButton(icon: "paperplane", theme: theme, label: "发送")
            }
            .padding(.horizontal, 16)
            .padding(.vertical, 12)
            .background(theme.bg)
        }
        .background(theme.bg)
    }
}

/// 中栏的一条回执。
private struct V5ReceiptView: View {
    let receipt: RaceV5Receipt
    let theme: RaceV5Theme

    private var icon: String {
        switch receipt.kind {
        case .receipt: return "checkmark.seal.fill"
        case .question: return "questionmark.circle.fill"
        case .artifact: return "doc.text.fill"
        }
    }

    private var iconColor: Color {
        switch receipt.kind {
        case .receipt: return theme.green
        case .question: return theme.blue
        case .artifact: return theme.accent
        }
    }

    var body: some View {
        HStack(alignment: .top, spacing: 10) {
            Image(systemName: icon)
                .font(.system(size: 13))
                .foregroundColor(iconColor)
                .frame(width: 20, height: 20)

            VStack(alignment: .leading, spacing: 6) {
                if receipt.collapsedSteps > 0 {
                    HStack(spacing: 6) {
                        Image(systemName: receipt.expanded ? "chevron.down" : "chevron.right")
                            .font(.system(size: 10, weight: .semibold))
                            .foregroundColor(theme.muted)
                        Text("已完成 " + String(receipt.collapsedSteps) + " 步")
                            .font(.system(size: 13, weight: .medium))
                            .foregroundColor(theme.text)
                        Text(receipt.collapsedDuration)
                            .font(.system(size: 11, design: .monospaced))
                            .foregroundColor(theme.muted)
                        Spacer(minLength: 4)
                        Text(receipt.time)
                            .font(.system(size: 11, design: .monospaced))
                            .foregroundColor(theme.muted)
                    }
                    .padding(.horizontal, 10)
                    .padding(.vertical, 8)
                    .background(theme.panel, in: RoundedRectangle(cornerRadius: 8, style: .continuous))
                    .overlay(
                        RoundedRectangle(cornerRadius: 8, style: .continuous)
                            .stroke(theme.border, lineWidth: 1)
                    )

                    if receipt.expanded {
                        VStack(alignment: .leading, spacing: 6) {
                            ForEach(receipt.children) { child in
                                HStack(alignment: .top, spacing: 6) {
                                    Circle()
                                        .fill(theme.green)
                                        .frame(width: 5, height: 5)
                                        .padding(.top, 6)
                                    Text(child.title)
                                        .font(.system(size: 13))
                                        .foregroundColor(theme.text)
                                    Spacer(minLength: 4)
                                    Text(child.time)
                                        .font(.system(size: 11, design: .monospaced))
                                        .foregroundColor(theme.muted)
                                }
                            }
                        }
                        .padding(.leading, 8)
                    }
                } else {
                    HStack(spacing: 8) {
                        Text(receipt.title)
                            .font(.system(size: 14, weight: .medium))
                            .foregroundColor(theme.text)
                            .lineLimit(1)
                        Spacer(minLength: 4)
                        Text(receipt.time)
                            .font(.system(size: 11, design: .monospaced))
                            .foregroundColor(theme.muted)
                    }
                    Text(receipt.body)
                        .font(.system(size: 13))
                        .foregroundColor(theme.muted)
                        .lineLimit(3)
                        .fixedSize(horizontal: false, vertical: true)
                    if !receipt.artifacts.isEmpty {
                        HStack(spacing: 6) {
                            ForEach(receipt.artifacts, id: \.self) { artifact in
                                HStack(spacing: 4) {
                                    Image(systemName: artifactIcon(artifact))
                                        .font(.system(size: 10))
                                    Text(artifact)
                                        .font(.system(size: 11))
                                }
                                .foregroundColor(theme.muted)
                                .padding(.horizontal, 6)
                                .padding(.vertical, 3)
                                .background(theme.element, in: RoundedRectangle(cornerRadius: 4, style: .continuous))
                            }
                        }
                    }
                }
            }
        }
        .padding(.vertical, 8)
        .overlay(alignment: .bottom) {
            Divider().overlay(theme.border.opacity(0.6))
        }
    }

    private func artifactIcon(_ artifact: String) -> String {
        switch artifact {
        case "回执": return "text.bubble"
        case "diff": return "arrow.triangle.branch"
        case "文件": return "doc"
        case "run": return "play.circle"
        default: return "tag"
        }
    }
}

// MARK: - 右栏：worker 实时画面

private struct V5RightColumn: View {
    let data: RaceV5Data
    let theme: RaceV5Theme

    var body: some View {
        VStack(spacing: 0) {
            if let terminal = data.terminal {
                HStack(spacing: 8) {
                    Image(systemName: "terminal")
                        .font(.system(size: 13))
                        .foregroundColor(theme.accent)
                    Text(terminal.id)
                        .font(.system(size: 12, design: .monospaced))
                        .foregroundColor(theme.text)
                    Text(terminal.provider)
                        .font(.system(size: 12))
                        .foregroundColor(theme.muted)
                        .padding(.horizontal, 6)
                        .padding(.vertical, 2)
                        .background(theme.element, in: RoundedRectangle(cornerRadius: 4, style: .continuous))
                    if !terminal.model.isEmpty {
                        Text(terminal.model)
                            .font(.system(size: 12))
                            .foregroundColor(theme.muted)
                    }
                    Spacer()
                    V5GhostButton(icon: "chevron.right.2", theme: theme, label: "收起")
                }
                .padding(.horizontal, 12)
                .frame(height: 40)
                .background(theme.bg)

                Divider().overlay(theme.border)

                if terminal.lines.isEmpty {
                    V5EmptyState(
                        icon: "terminal",
                        title: "终端没有画面",
                        message: terminal.error ?? "这条终端现在没有输出。",
                        action: "重新连接",
                        theme: theme,
                        compact: false
                    )
                    Spacer()
                } else {
                    VStack(alignment: .leading, spacing: 2) {
                        ForEach(Array(terminal.lines.enumerated()), id: \.offset) { _, line in
                            Text(line.isEmpty ? " " : line)
                                .font(.system(size: 12, design: .monospaced))
                                .foregroundColor(theme.text.opacity(0.85))
                                .lineLimit(1)
                                .truncationMode(.tail)
                        }
                    }
                    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
                    .padding(12)
                    .clipped()
                    .background(theme.bg)
                }

                Divider().overlay(theme.border)

                HStack(spacing: 8) {
                    HStack(spacing: 6) {
                        Image(systemName: "chevron.left.forwardslash.chevron.right")
                            .font(.system(size: 12))
                        Text("输入并发送 ⏎")
                            .font(.system(size: 13))
                    }
                    .foregroundColor(theme.passive)
                    .padding(.horizontal, 12)
                    .frame(height: 32)
                    .background(theme.element, in: RoundedRectangle(cornerRadius: 10, style: .continuous))
                    .overlay(
                        RoundedRectangle(cornerRadius: 10, style: .continuous)
                            .stroke(theme.border, lineWidth: 1)
                    )
                    Spacer()
                }
                .padding(.horizontal, 12)
                .padding(.vertical, 10)
                .background(theme.bg)
            } else {
                V5EmptyState(
                    icon: "terminal",
                    title: "没有选中的 worker",
                    message: data.emptyNote ?? "左边选一个会话，这里显示它的实时终端画面。",
                    action: "选一个会话",
                    theme: theme,
                    compact: false
                )
                Spacer()
            }
        }
        .background(theme.bg)
    }
}

// MARK: - 共享小组件

/// 幽灵按钮（中性，不抢主操作）。
private struct V5GhostButton: View {
    let icon: String
    let theme: RaceV5Theme
    let label: String

    var body: some View {
        HStack(spacing: 4) {
            Image(systemName: icon)
                .font(.system(size: 11, weight: .medium))
            Text(label)
                .font(.system(size: 12))
        }
        .foregroundColor(theme.muted)
        .padding(.horizontal, 8)
        .frame(height: 28)
        .background(theme.element, in: RoundedRectangle(cornerRadius: 8, style: .continuous))
    }
}

/// 结构化空态：图标 + 标题 + 一句说明 + 一个可点的下一步。
private struct V5EmptyState: View {
    let icon: String
    let title: String
    let message: String
    let action: String
    let theme: RaceV5Theme
    let compact: Bool

    var body: some View {
        VStack(spacing: 8) {
            Image(systemName: icon)
                .font(.system(size: compact ? 22 : 28))
                .foregroundColor(theme.muted)
            Text(title)
                .font(.system(size: 16, weight: .semibold))
                .foregroundColor(theme.text)
            Text(message)
                .font(.system(size: 13))
                .foregroundColor(theme.muted)
                .multilineTextAlignment(.center)
                .lineLimit(3)
            HStack(spacing: 4) {
                Image(systemName: "arrow.right")
                    .font(.system(size: 11, weight: .semibold))
                Text(action)
                    .font(.system(size: 13, weight: .medium))
            }
            .foregroundColor(theme.accent)
            .padding(.horizontal, 12)
            .frame(height: 32)
            .background(theme.element, in: RoundedRectangle(cornerRadius: 10, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: 10, style: .continuous)
                    .stroke(theme.border, lineWidth: 1)
            )
        }
        .padding(.horizontal, 32)
        .padding(.vertical, compact ? 24 : 48)
        .frame(maxWidth: .infinity)
    }
}
