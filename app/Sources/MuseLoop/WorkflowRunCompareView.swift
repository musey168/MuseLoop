import SwiftUI
import MuseLoopKit

/// 「运行对比」这一段：挑一次别的运行，按步骤对齐看差异。
///
/// 结构照 CAO Web UI 2.5.5 的运行对比：上方选对比对象，下方是一张对齐表。
/// 只在一边出现的步骤显式标出来（added / removed），不静默丢掉。
struct RunCompareSection: View {
    @ObservedObject var model: WorkflowRunCompareModel
    private let palette: BrandPalette

    init(model: WorkflowRunCompareModel, palette: BrandPalette? = nil) {
        self.model = model
        self.palette = palette ?? (try? BrandPalette.loadFromBundledResources()) ?? BrandPalette(hexes: [:])
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 8) {
                Text(L10n.s("Compare runs"))
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundColor(palette.color(for: .ink))
                if model.comparison != nil {
                    Button(L10n.s("Try again")) {
                        model.compare()
                    }
                    .font(.system(size: 11))
                    .disabled(model.isLoading)
                } else {
                    Button(L10n.s("Compare")) {
                        model.compare()
                    }
                    .font(.system(size: 11))
                    .disabled(model.isLoading || model.selectedRunID.isEmpty)
                }
                Spacer()
            }

            if model.candidates.isEmpty {
                Text(L10n.s("CAO has no other run to compare with"))
                    .font(.system(size: 11))
                    .foregroundColor(palette.color(for: .muted))
            } else {
                Picker(L10n.s("Comparison target"), selection: $model.selectedRunID) {
                    Text(L10n.s("Pick a run…")).tag("")
                    ForEach(model.candidates) { run in
                        Text(label(for: run)).tag(run.runID)
                    }
                }
                .labelsHidden()
                .pickerStyle(.menu)
                .font(.system(size: 11))
            }

            if model.isLoading {
                Text(L10n.s("Comparing…"))
                    .font(.system(size: 11))
                    .foregroundColor(palette.color(for: .muted))
            }

            if let message = model.errorMessage {
                Text(message)
                    .font(.system(size: 11))
                    .foregroundColor(palette.color(for: .ink))
                    .fixedSize(horizontal: false, vertical: true)
            }

            if let comparison = model.comparison {
                summary(comparison)
                table(comparison)
                if !comparison.outputDiffs.isEmpty {
                    outputDiffSection(comparison)
                }
            }
        }
    }

    /// 一句话结论：两次运行有没有差别。
    private func summary(_ comparison: CAORunComparison) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(L10n.s("Baseline ") + comparison.baselineRunID + L10n.s("  Compare ") + comparison.compareRunID)
                .font(.system(size: 10, design: .monospaced))
                .foregroundColor(palette.color(for: .muted))
            Text(comparison.isIdentical
                 ? L10n.s("Both runs have the same every step")
                 : L10n.s("Steps that differ ") + String(comparison.differentSteps.count) + L10n.s(" (total ") + String(comparison.steps.count) + L10n.s(" steps)"))
                .font(.system(size: 11, weight: .semibold))
                .foregroundColor(palette.color(for: .ink))
        }
    }

    /// 对齐表：步骤、两边都有还是在一边有、基线、对比。
    private func table(_ comparison: CAORunComparison) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            HStack(spacing: 8) {
                Text(L10n.s("Step")).frame(width: 110, alignment: .leading)
                Text(L10n.s("Status")).frame(width: 90, alignment: .leading)
                Text(L10n.s("Baseline")).frame(maxWidth: .infinity, alignment: .leading)
                Text(L10n.s("Compare")).frame(maxWidth: .infinity, alignment: .leading)
            }
            .font(.system(size: 10, weight: .semibold))
            .foregroundColor(palette.color(for: .muted))
            ForEach(comparison.steps) { step in
                HStack(spacing: 8) {
                    Text(step.stepID)
                        .frame(width: 110, alignment: .leading)
                        .font(.system(size: 10, design: .monospaced))
                    Text(step.statusDisplayName)
                        .frame(width: 90, alignment: .leading)
                        .font(.system(size: 10))
                        .foregroundColor(palette.color(for: step.isDifferent ? .ink : .muted))
                    Text(step.baseline?.summary ?? L10n.s("None #2"))
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .font(.system(size: 10))
                        .foregroundColor(palette.color(for: .muted))
                    Text(step.compare?.summary ?? L10n.s("None #2"))
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .font(.system(size: 10))
                        .foregroundColor(palette.color(for: .muted))
                }
                .foregroundColor(palette.color(for: .ink))
            }
        }
    }

    /// 输出引用层面的差异（CAO 只比引用，不比正文）。
    private func outputDiffSection(_ comparison: CAORunComparison) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(L10n.s("Output reference difference"))
                .font(.system(size: 11, weight: .semibold))
                .foregroundColor(palette.color(for: .ink))
            ForEach(comparison.outputDiffs) { diff in
                Text(diff.stepID + L10n.s(": baseline ") + describe(diff.baselineRefs) + L10n.s(" → compare ") + describe(diff.compareRefs))
                    .font(.system(size: 10, design: .monospaced))
                    .foregroundColor(palette.color(for: .muted))
            }
        }
    }

    private func describe(_ refs: [String]) -> String {
        refs.isEmpty ? L10n.s("None") : refs.joined(separator: L10n.s(", "))
    }

    private func label(for run: CAOWorkflowRun) -> String {
        let shortID = run.runID.count > 8 ? String(run.runID.prefix(8)) : run.runID
        return run.workflowName + " · " + shortID + " · " + run.stateDisplayName
    }
}

