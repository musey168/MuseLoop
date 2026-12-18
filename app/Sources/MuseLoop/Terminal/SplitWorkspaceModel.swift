import Foundation
import Combine
import MuseLoopKit

/// 分屏工作区的数据源：一个窗口里同时看几个 terminal。
///
/// 规则照 CAO Web UI 2.5.5 的 workspace：
/// - 布局是纯值（MuseLoopKit 的 SplitLayout），这里只管把它应用到画面上；
/// - 每个 terminal 有自己的连接与字节缓冲（票 #12 的 TerminalDetailModel），
///   画面宿主（票 #15 的 TerminalHostPool）一直留着，切换布局时只是换个格子挂上去，
///   所以回滚内容不会丢；
/// - 画面尺寸变了就把新尺寸发给服务端（票 #13 的尺寸帧）。
@MainActor
final class SplitWorkspaceModel: ObservableObject {
    /// 当前布局（哪几格显示哪个 terminal）。
    @Published private(set) var layout: SplitLayout = .empty
    /// 可打开的 terminal 清单（来自会话列表）。
    @Published private(set) var terminals: [CAOTerminalSummary] = []
    /// 每格当前的输入提示（票 #51 第 2 条：字节没原样送到时的提醒）。
    /// 键是 terminal 标识，值是要显示的那句话。
    @Published private(set) var inputNotices: [String: String] = [:]

    /// 画面宿主池：切换布局时画面不销毁，历史内容留着。
    let pool = TerminalHostPool()
    /// 每个 terminal 的连接与字节缓冲。
    private var sessions: [String: TerminalDetailModel] = [:]
    /// 订阅各连接的输入提示（提示变了要能立刻显示出来）。
    private var cancellables: Set<AnyCancellable> = []
    private let logger: Logger

    init(logger: Logger = .shared) {
        self.logger = logger
    }

    // MARK: - 清单与布局

    /// 更新可打开的 terminal 清单，并清掉已经不在的格子。
    func updateTerminals(_ list: [CAOTerminalSummary]) {
        terminals = list
        let live = Set(list.map { $0.id })
        layout = SplitLayout.retainTerminals(layout, live)
        pool.retain(live)
    }

    /// 打开一个 terminal。
    /// - Parameter split: true 表示分屏打开（另开一格），false 表示放进当前焦点格。
    func open(_ terminal: CAOTerminalSummary, split: Bool = false) {
        _ = ensureSession(for: terminal)
        layout = split
            ? SplitLayout.openInSplit(layout, terminal.id)
            : SplitLayout.openInFocused(layout, terminal.id)
        logger.log(
            .info,
            "workspace.terminal.opened",
            split ? L10n.s("Open terminal in a split pane") : L10n.s("Open a terminal in the current pane"),
            fields: ["subject": "museloop-app", "terminal": String(terminal.id.prefix(8)), "paneCount": String(layout.count.rawValue)]
        )
    }

    /// 换格数（1 / 2 / 4）。
    func setPaneCount(_ count: PaneCount) {
        layout = SplitLayout.setPaneCount(layout, count)
        logger.log(
            .info,
            "workspace.layout.changed",
            L10n.s("Change the number of split panes"),
            fields: ["subject": "museloop-app", "paneCount": String(layout.count.rawValue)]
        )
    }

    /// 关掉一格。
    func closePane(_ index: Int) {
        layout = SplitLayout.closePane(layout, index)
    }

    /// 把焦点挪到一格。
    func focusPane(_ index: Int) {
        layout = SplitLayout.focusPane(layout, index)
    }

    /// 当前屏幕上显示着的 terminal 标识。
    var visibleTerminalIDs: [String] {
        SplitLayout.visibleTerminals(layout)
    }

    /// 某个 terminal 的连接与字节缓冲（没有就建一个并连上）。
    func session(for terminalID: String) -> TerminalDetailModel? {
        sessions[terminalID]
    }

    /// 某个 terminal 的画面宿主。
    func host(for terminalID: String) -> TerminalHost {
        pool.host(for: terminalID)
    }

    // MARK: - 内部

    /// 取（没有就建）某个 terminal 的连接，并把画面宿主接上。
    private func ensureSession(for terminal: CAOTerminalSummary) -> TerminalDetailModel {
        if let existing = sessions[terminal.id] { return existing }
        let model = TerminalDetailModel(terminalID: terminal.id)
        sessions[terminal.id] = model
        // 票 #51 第 2 条：这一格的输入有字节没原样送到时，要把提示显示出来。
        // 数据源是各连接自己的模型，这里订阅一下它的提示变化（否则格子不会刷新）。
        model.$inputNotice
            .sink { [weak self] notice in
                Task { @MainActor [weak self] in
                    self?.inputNotices[terminal.id] = notice
                }
            }
            .store(in: &cancellables)
        let host = pool.host(for: terminal.id)
        // 字节来源：连接收到的字节交给画面宿主，宿主喂进终端视图。
        host.pendingBytes = { [weak model] in
            model?.output.drain() ?? []
        }
        // 键：终端视图的按键字节原样送给连接（票 #13 的输入帧）。
        host.onInput = { [weak model] bytes in
            model?.sendInput(bytes: bytes)
        }
        // 尺寸：画面尺寸变了就把新尺寸发给服务端（票 #13 的尺寸帧）。
        host.onSizeChange = { [weak model] rows, cols in
            model?.sendResize(rows: rows, cols: cols)
        }
        // 连上（票 #12 的数据源）。
        model.start()
        return model
    }
}
