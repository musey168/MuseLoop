import SwiftUI
import MuseLoopKit

/// 删除 CAO session 的二次确认框。
///
/// 删除 session 会连它名下的所有 terminal 一起拆掉，**不可撤销**：
/// 正在跑的 agent 会被直接终止，它的终端画面与历史都没了。
/// 所以这个框必须把「会没了哪些 terminal」一条条列出来，让人看得见后果再点确认。
struct SessionDeleteSheet: View {
    /// 要删的 session 与它名下会一起没的 terminal（同一份清单，检查也核对它）。
    let plan: SessionDeletePlan
    /// 正在删（按钮禁用，避免连点两次）。
    let isDeleting: Bool
    /// 删除失败的说明（人话）。
    let errorMessage: String?
    /// 点确认删除。
    let onConfirm: () -> Void
    /// 点取消。
    let onCancel: () -> Void

    private let palette: BrandPalette

    init(
        plan: SessionDeletePlan,
        isDeleting: Bool,
        errorMessage: String?,
        onConfirm: @escaping () -> Void,
        onCancel: @escaping () -> Void,
        palette: BrandPalette? = nil
    ) {
        self.plan = plan
        self.isDeleting = isDeleting
        self.errorMessage = errorMessage
        self.onConfirm = onConfirm
        self.onCancel = onCancel
        self.palette = palette ?? (try? BrandPalette.loadFromBundledResources()) ?? BrandPalette(hexes: [:])
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text(L10n.s("Delete session “") + plan.sessionName + L10n.s("”"))
                .font(.system(size: 14, weight: .semibold))
                .foregroundColor(palette.color(for: .ink))

            Text(plan.warningText)
                .font(.system(size: 12))
                .foregroundColor(palette.color(for: .muted))
                .fixedSize(horizontal: false, vertical: true)

            if plan.terminals.isEmpty {
                Text(L10n.s("There is no terminal under this session right now."))
                    .font(.system(size: 12))
                    .foregroundColor(palette.color(for: .muted))
            } else {
                Text(L10n.s("Terminals that will disappear: "))
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundColor(palette.color(for: .ink))
                ScrollView {
                    VStack(alignment: .leading, spacing: 3) {
                        ForEach(plan.terminals) { terminal in
                            terminalRow(terminal)
                        }
                    }
                }
                .frame(maxHeight: 180)
            }

            if let errorMessage {
                Text(errorMessage)
                    .font(.system(size: 11))
                    .foregroundColor(palette.color(for: .ink))
                    .fixedSize(horizontal: false, vertical: true)
            }

            HStack(spacing: 8) {
                Spacer()
                Button(L10n.s("Cancel")) {
                    onCancel()
                }
                .font(.system(size: 12))
                Button(isDeleting ? L10n.s("Deleting…") : L10n.s("Confirm Delete")) {
                    onConfirm()
                }
                .font(.system(size: 12, weight: .semibold))
                .disabled(isDeleting)
            }
        }
        .padding(16)
        .frame(width: 460)
        .background(palette.color(for: .canvas))
    }

    private func terminalRow(_ terminal: CAOTerminalSummary) -> some View {
        HStack(spacing: 6) {
            Text(terminal.agentProfile)
                .font(.system(size: 12, weight: .semibold))
                .foregroundColor(palette.color(for: .ink))
            Text(String(terminal.id.prefix(8)))
                .font(.system(size: 11, design: .monospaced))
                .foregroundColor(palette.color(for: .muted))
            Text(terminal.status.displayName)
                .font(.system(size: 11))
                .foregroundColor(palette.color(for: .muted))
            if let description = terminal.description, !description.isEmpty {
                Text(description)
                    .font(.system(size: 11))
                    .foregroundColor(palette.color(for: .muted))
                    .lineLimit(1)
            }
            Spacer()
        }
    }
}
