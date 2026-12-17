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
                Text("运行对比")
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundColor(palette.color(for: .ink))
                if model.comparison != nil {
                    Button("换一次") {
                        model.compare()
                    }
                    .font(.system(size: 11))
                    .disabled(model.isLoading)
                } else {
                    Button("对比") {
                        model.compare()
                    }
                    .font(.system(size: 11))
                    .disabled(model.isLoading || model.selectedRunID.isEmpty)
                }
                Spacer()
            }

            if model.candidates.isEmpty {
                Text("CAO 上还没有别的运行可以对比")
                    .font(.system(size: 11))
                    .foregroundColor(palette.color(for: .muted))
            } else {
                Picker("对比对象", selection: $model.selectedRunID) {
                    Text("选一次运行…").tag("")
                    ForEach(model.candidates) { run in
                        Text(label(for: run)).tag(run.runID)
                    }
                }
                .labelsHidden()
                .pickerStyle(.menu)
                .font(.system(size: 11))
            }

            if model.isLoading {
                Text("正在对比…")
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
            Text("基线 " + comparison.baselineRunID + "　对比 " + comparison.compareRunID)
                .font(.system(size: 10, design: .monospaced))
                .foregroundColor(palette.color(for: .muted))
            Text(comparison.isIdentical
                 ? "两次运行的每一步都一样"
                 : "有差别的步骤 " + String(comparison.differentSteps.count) + " 个（总 " + String(comparison.steps.count) + " 步）")
                .font(.system(size: 11, weight: .semibold))
                .foregroundColor(palette.color(for: .ink))
        }
    }

    /// 对齐表：步骤、两边都有还是在一边有、基线、对比。
    private func table(_ comparison: CAORunComparison) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            HStack(spacing: 8) {
                Text("步骤").frame(width: 110, alignment: .leading)
                Text("状态").frame(width: 90, alignment: .leading)
                Text("基线").frame(maxWidth: .infinity, alignment: .leading)
                Text("对比").frame(maxWidth: .infinity, alignment: .leading)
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
                    Text(step.baseline?.summary ?? "没有")
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .font(.system(size: 10))
                        .foregroundColor(palette.color(for: .muted))
                    Text(step.compare?.summary ?? "没有")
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
            Text("输出引用差异")
                .font(.system(size: 11, weight: .semibold))
                .foregroundColor(palette.color(for: .ink))
            ForEach(comparison.outputDiffs) { diff in
                Text(diff.stepID + "：基线 " + describe(diff.baselineRefs) + " → 对比 " + describe(diff.compareRefs))
                    .font(.system(size: 10, design: .monospaced))
                    .foregroundColor(palette.color(for: .muted))
            }
        }
    }

    private func describe(_ refs: [String]) -> String {
        refs.isEmpty ? "无" : refs.joined(separator: "、")
    }

    private func label(for run: CAOWorkflowRun) -> String {
        let shortID = run.runID.count > 8 ? String(run.runID.prefix(8)) : run.runID
        return run.workflowName + " · " + shortID + " · " + run.stateDisplayName
    }
}

