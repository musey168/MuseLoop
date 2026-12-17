import SwiftUI
import MuseLoopKit

/// 分屏工作区：一个窗口里同时看多个 terminal。
///
/// 结构照 CAO Web UI 2.5.5 的 workspace 页：
/// 上面是格数切换与 terminal 清单，下面是 1 / 2 / 4 格画面。
struct SplitWorkspaceView: View {
    /// 数据源。
    @ObservedObject var model: SplitWorkspaceModel
    private let palette: BrandPalette

    init(model: SplitWorkspaceModel, palette: BrandPalette? = nil) {
        self.model = model
        self.palette = palette ?? (try? BrandPalette.loadFromBundledResources()) ?? BrandPalette(hexes: [:])
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            toolbar
            panes
        }
        .padding(12)
        .background(palette.color(for: .canvas))
    }

    /// 工具栏：格数切换 + 打开 terminal。
    private var toolbar: some View {
        HStack(spacing: 8) {
            Text("分屏工作区")
                .font(.system(size: 13, weight: .semibold))
                .foregroundColor(palette.color(for: .ink))
            ForEach(PaneCount.allCases, id: \.self) { count in
                Button(count.title) {
                    model.setPaneCount(count)
                }
                .font(.system(size: 12, weight: model.layout.count == count ? .semibold : .regular))
                .buttonStyle(.plain)
                .foregroundColor(model.layout.count == count ? palette.color(for: .brandBlue) : palette.color(for: .muted))
            }
            Divider()
            terminalMenu
            Spacer()
            Text("当前 " + String(model.layout.count.rawValue) + " 格 · 焦点第 " + String(model.layout.focused + 1) + " 格")
                .font(.system(size: 11))
                .foregroundColor(palette.color(for: .muted))
        }
    }

    /// 打开 terminal 的菜单：分屏打开或放进当前格。
    private var terminalMenu: some View {
        Menu {
            if model.terminals.isEmpty {
                Text("还没有 terminal")
            }
            ForEach(model.terminals) { terminal in
                Menu(terminal.agentProfile + " · " + String(terminal.id.prefix(8))) {
                    Button("分屏打开") { model.open(terminal, split: true) }
                    Button("在当前格打开") { model.open(terminal, split: false) }
                }
            }
        } label: {
            Text("打开 terminal")
                .font(.system(size: 12))
        }
    }

    /// 格子区。
    @ViewBuilder
    private var panes: some View {
        switch model.layout.count {
        case .one:
            HStack(spacing: 8) { pane(index: 0) }
        case .two:
            HStack(spacing: 8) {
                pane(index: 0)
                pane(index: 1)
            }
        case .four:
            VStack(spacing: 8) {
                HStack(spacing: 8) {
                    pane(index: 0)
                    pane(index: 1)
                }
                HStack(spacing: 8) {
                    pane(index: 2)
                    pane(index: 3)
                }
            }
        }
    }

    /// 一格。
    @ViewBuilder
    private func pane(index: Int) -> some View {
        let terminalID = index < model.layout.panes.count ? model.layout.panes[index] : nil
        if let terminalID,
           let terminal = model.terminals.first(where: { $0.id == terminalID }) {
            TerminalPaneView(
                workspace: model,
                terminal: terminal,
                host: model.host(for: terminalID),
                focused: index == model.layout.focused,
                onFocus: { model.focusPane(index) },
                onClose: { model.closePane(index) },
                palette: palette
            )
        } else {
            emptyPane(index: index)
        }
    }

    /// 空格子：说清楚这里是空的，并告诉用户怎么放 terminal 进来。
    private func emptyPane(index: Int) -> some View {
        VStack(spacing: 6) {
            Text("第 " + String(index + 1) + " 格是空的")
                .font(.system(size: 12, weight: .semibold))
                .foregroundColor(palette.color(for: .ink))
            Text("从上面的菜单里选一个 terminal，分屏打开就能同屏看两个。")
                .font(.system(size: 11))
                .foregroundColor(palette.color(for: .muted))
                .fixedSize(horizontal: false, vertical: true)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .padding(8)
        .background(palette.color(for: .canvas))
        .overlay(
            RoundedRectangle(cornerRadius: 6)
                .stroke(palette.color(for: .muted), lineWidth: 1)
        )
    }
}
