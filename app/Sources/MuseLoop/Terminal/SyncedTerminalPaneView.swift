import SwiftUI
import Combine
import MuseLoopKit

/// 事件时间线选中一条事件后，下方显示的那一步的终端（票 B13）。
///
/// 口径照 CAO Web UI 2.5.5 的 SyncedTerminalPane，三支：
/// - 事件带了那一刻的字节窗口（terminal_offset_start / terminal_offset_len）：
///   按这段字节区间读输出（CAO 的 U5 区间接口），显示**事件发生那一刻**的画面；
/// - 事件带 step_id：显示**这一步现在的**终端（步骤在跑读实时画面，结束后读存档）；
/// - 事件是运行级的：没有终端，明确说没有（不显示一片空白）。
///
/// 服务端今天还没填 offset 字段（实测一直是 null），但字段已经在事件表里，
/// 所以这一支照样留着：CAO 一填上就能直接用。
///
/// 画面复用票 #29 的 `StepTerminalModel`（不另起一套终端数据源），
/// 全程只读：这里不发输入帧，也不改终端尺寸。
struct SyncedTerminalPaneView: View {
    /// 选中的事件（没选就是 nil）。
    let event: CAOWorkflowEvent?
    /// 选中事件那一步的终端数据源（运行详情里还没这一步时是 nil）。
    let terminal: StepTerminalModel?
    /// 这一步在运行详情里的当前状态（运行详情比事件新，所以终端标识优先用它）。
    let context: CAOSyncedTerminalPaneContext?
    /// 字节窗口那一支的数据源。
    @StateObject private var offsetModel = SyncedTerminalOffsetModel()
    private let palette: BrandPalette

    init(
        event: CAOWorkflowEvent?,
        terminal: StepTerminalModel?,
        context: CAOSyncedTerminalPaneContext? = nil,
        palette: BrandPalette? = nil
    ) {
        self.event = event
        self.terminal = terminal
        self.context = context
        self.palette = palette ?? (try? BrandPalette.loadFromBundledResources()) ?? BrandPalette(hexes: [:])
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            header
            content
        }
        .padding(8)
        .background(palette.color(for: .white))
        .task(id: offsetTaskID) {
            await loadOffsetWindow()
        }
    }

    /// 面板该怎么显示（决策放在 Kit 层，检查能直接验）。
    private var decision: CAOSyncedTerminalPaneDecision {
        guard let event else { return .noSelection }
        return event.syncedPaneDecision(context: context)
    }

    /// 字节窗口那一支的标识：换事件就换标识，顺手把那段输出读回来。
    private var offsetTaskID: String {
        guard case .offsetWindow(let terminalID, let start, let length) = decision else {
            return "none"
        }
        return terminalID + "|" + String(start) + "|" + String(length)
    }

    /// 读那一段字节窗口（只有这一支才读）。
    ///
    /// 标了 @MainActor：字节窗口的数据源是主线程上的模型，
    /// `.task` 的闭包不在主线程上，得靠 await 跳回来。
    @MainActor
    private func loadOffsetWindow() async {
        guard case .offsetWindow(let terminalID, let start, let length) = decision else {
            offsetModel.reset()
            return
        }
        offsetModel.load(terminalID: terminalID, offset: start, length: length)
    }

    private var header: some View {
        HStack(spacing: 6) {
            Text(L10n.s("Step terminal"))
                .font(.system(size: 11, weight: .semibold))
                .foregroundColor(palette.color(for: .ink))
            if let stepID = decision.stepID {
                Text(stepID)
                    .font(.system(size: 10, design: .monospaced))
                    .foregroundColor(palette.color(for: .muted))
            }
            if let terminalID = decision.terminalID, !terminalID.isEmpty {
                Text(terminalID)
                    .font(.system(size: 10, design: .monospaced))
                    .foregroundColor(palette.color(for: .muted))
            }
            Spacer()
        }
    }

    @ViewBuilder
    private var content: some View {
        switch decision {
        case .noSelection:
            placeholder(L10n.s("Pick an event to see the terminal of its step here."))
        case .runLevelEvent:
            placeholder(L10n.s("This event belongs to the run itself and has no matching step terminal."))
        case .stepTerminal(let stepID, _):
            stepTerminalSection(stepID: stepID)
        case .offsetWindow(_, let start, let length):
            offsetWindowSection(start: start, length: length)
        }
    }

    /// 占位说明（没有终端可看时显示）。
    ///
    /// 注意：这里一律用 `Text(verbatim:)`。
    /// 字面量加拼接会让 SwiftUI 的类型检查器在 LocalizedStringKey 与 String
    /// 两个重载之间反复试，复杂一点就直接超时
    /// （2026-12-18 实测，commit 665891c 修的就是这个问题）。
    private func placeholder(_ text: String) -> some View {
        Text(verbatim: text)
            .font(.system(size: 11))
            .foregroundColor(palette.color(for: .muted))
            .fixedSize(horizontal: false, vertical: true)
    }

    /// 选中的是步骤事件：显示那一步现在的终端。
    ///
    /// 单独拎成一个方法：ViewBuilder 里塞太多层，类型检查器会超时。
    private func stepTerminalSection(stepID: String) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(verbatim: L10n.s("Shows step ") + stepID + L10n.s(" is the current terminal, not the one at the moment the event happened."))
                .font(.system(size: 10))
                .foregroundColor(palette.color(for: .muted))
                .fixedSize(horizontal: false, vertical: true)
            if let terminal {
                StepTerminalView(model: terminal, palette: palette)
            } else {
                placeholder(L10n.s("Still waiting for the run details of this step (this fills in as soon as they are read)."))
            }
        }
    }

    /// 事件带了那一刻的字节窗口：显示那一段输出。
    private func offsetWindowSection(start: Int, length: Int) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(verbatim: L10n.s("Shows the output at the moment the event happened (bytes ") + start.formatted(.number) + "–" + (start + length).formatted(.number) + L10n.s("). "))
                .font(.system(size: 10))
                .foregroundColor(palette.color(for: .muted))
                .fixedSize(horizontal: false, vertical: true)
            offsetBody
        }
    }

    /// 字节窗口的内容：读的时候说在读，失败说原因，成功显示那一段。
    @ViewBuilder
    private var offsetBody: some View {
        if offsetModel.isLoading {
            placeholder(L10n.s("Reading that byte window…"))
        } else if let message = offsetModel.errorMessage {
            placeholder(message)
        } else if offsetModel.text.isEmpty {
            placeholder(L10n.s("This section has no output."))
        } else {
            ScrollView {
                Text(verbatim: offsetModel.text)
                    .font(.system(size: 11, design: .monospaced))
                    .foregroundColor(palette.color(for: .ink))
                    .textSelection(.enabled)
                    .frame(maxWidth: .infinity, alignment: .leading)
            }
            .frame(minWidth: 460, minHeight: 120)
        }
    }
}

/// 字节窗口那一支的数据源：按事件带的 offset/length 读那一段输出。
///
/// 只读一段字节，不接实时流、不改终端尺寸。
@MainActor
final class SyncedTerminalOffsetModel: ObservableObject {
    /// 读回来的那一段（服务端给的原文）。
    @Published private(set) var text: String = ""
    /// 正在读。
    @Published private(set) var isLoading = false
    /// 读失败的说明（人话）。
    @Published private(set) var errorMessage: String?

    private let reader: CAOOutputReader
    /// 自增编号：只有最后一次请求的结果能落地。
    private var token = 0

    init(reader: CAOOutputReader = CAOOutputReader()) {
        self.reader = reader
    }

    /// 清空（切到别的分支时用）。
    func reset() {
        token += 1
        text = ""
        isLoading = false
        errorMessage = nil
    }

    /// 读那一段字节窗口。
    func load(terminalID: String, offset: Int, length: Int) {
        token += 1
        let current = token
        isLoading = true
        errorMessage = nil
        text = ""
        let reader = self.reader
        Task.detached {
            do {
                let range = try reader.fetchRange(terminalID: terminalID, offset: offset, length: length)
                await MainActor.run { [weak self] in
                    guard let self, self.token == current else { return }
                    self.text = range.data
                    self.isLoading = false
                }
            } catch {
                await MainActor.run { [weak self] in
                    guard let self, self.token == current else { return }
                    self.errorMessage = Self.describe(error)
                    self.isLoading = false
                }
            }
        }
    }

    /// 把错误翻成人话。
    static func describe(_ error: Error) -> String {
        if let caoError = error as? CAOError { return caoError.description }
        if let operationError = error as? OperationError { return operationError.description }
        return String(describing: error)
    }
}
