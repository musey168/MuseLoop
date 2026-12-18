import Foundation
import MuseLoopKit

/// 状态三通道的检查（票 #52 B6）。
///
/// 断言的是「去掉颜色后语义还在」：图标、文案、朗读短语三样都得在，
/// 而且同一领域里不同的状态不能撞成同一个意思。
enum StateCueChecks {
    static func run(_ runner: CheckRunner) {
        runner.check("三通道齐全：每个状态都有图标、文案与朗读短语") {
            for status in CAOTerminalStatus.allCases {
                let cue = StateCueFactory.terminal(status)
                try require(!cue.icon.isEmpty, "terminal 状态 " + status.rawValue + " 没有图标")
                try require(!cue.label.isEmpty, "terminal 状态 " + status.rawValue + " 没有文案")
                try require(
                    !cue.accessibilityPhrase.isEmpty,
                    "terminal 状态 " + status.rawValue + " 没有朗读短语"
                )
                try require(
                    cue.accessibilityPhrase.contains(cue.label),
                    "terminal 状态 " + status.rawValue + " 的朗读短语里没有文案："
                        + cue.accessibilityPhrase
                )
            }
            for state in runStates {
                let cue = StateCueFactory.run(runFixture(state: state))
                try require(!cue.icon.isEmpty, "运行状态 " + state + " 没有图标")
                try require(!cue.label.isEmpty, "运行状态 " + state + " 没有文案")
                try require(!cue.accessibilityPhrase.isEmpty, "运行状态 " + state + " 没有朗读短语")
            }
            for state in stepStates {
                let cue = StateCueFactory.step(stepFixture(state: state))
                try require(!cue.icon.isEmpty, "步骤状态 " + state + " 没有图标")
                try require(!cue.label.isEmpty, "步骤状态 " + state + " 没有文案")
                try require(!cue.accessibilityPhrase.isEmpty, "步骤状态 " + state + " 没有朗读短语")
            }
        }

        runner.check("去掉颜色后语义不丢：同一领域里不同状态的三元组互不相同") {
            try requireUnique(
                CAOTerminalStatus.allCases.map { StateCueFactory.terminal($0) },
                domain: "terminal"
            )
            try requireUnique(
                runStates.map { StateCueFactory.run(runFixture(state: $0)) },
                domain: "运行"
            )
            try requireUnique(
                stepStates.map { StateCueFactory.step(stepFixture(state: $0)) },
                domain: "步骤"
            )
        }

        runner.check("颜色相同的两个状态，去掉颜色也分得清") {
            // 颜色是第四个冗余通道：同色的状态（都在跑与排队中都是蓝的）
            // 靠图标、文案、朗读短语照样分得清。
            let cues = [
                StateCueFactory.terminal(.processing),
                StateCueFactory.terminal(.waitingUserAnswer),
                StateCueFactory.run(runFixture(state: "running")),
                StateCueFactory.run(runFixture(state: "pending")),
                StateCueFactory.step(stepFixture(state: "running")),
                StateCueFactory.step(stepFixture(state: "pending"))
            ]
            var byTint: [BrandColorRole: [StateCue]] = [:]
            for cue in cues {
                byTint[cue.kind.tintRole, default: []].append(cue)
            }
            for (tint, group) in byTint where group.count > 1 {
                try requireUnique(group, domain: tint.rawValue + " 这一组同色状态")
            }
        }

        runner.check("三个界面共用同一套图标：同一个状态在哪儿都是同一个图标") {
            let terminal = StateCueFactory.terminal(.processing)
            let run = StateCueFactory.run(runFixture(state: "running"))
            let step = StateCueFactory.step(stepFixture(state: "running"))
            try requireEqual(terminal.icon, run.icon, "terminal 在干活与运行在跑的图标")
            try requireEqual(run.icon, step.icon, "运行与步骤在跑的图标")
            try requireEqual(
                StateCueFactory.terminal(.error).icon,
                StateCueFactory.run(runFixture(state: "failed")).icon,
                "terminal 出错与运行失败的图标"
            )
        }

        runner.check("认不出的原值按原文显示，不猜") {
            let cue = StateCueFactory.run(runFixture(state: "weird_state"))
            try requireEqual(cue.label, "weird_state", "认不出的运行状态按原文显示")
            try requireEqual(cue.kind, .unknown, "认不出的运行状态归到未知")
            try require(
                cue.accessibilityPhrase.contains("weird_state"),
                "认不出的运行状态朗读短语里要有原文：" + cue.accessibilityPhrase
            )
        }

        runner.check("三处状态展示都走同一个共用组件") {
            let views = [
                "app/Sources/MuseLoop/SessionListView.swift",
                "app/Sources/MuseLoop/WorkflowListView.swift",
                "app/Sources/MuseLoop/WorkflowRunDetailView.swift"
            ]
            for path in views {
                let text = try readSource(path)
                try require(
                    text.contains("StateCueView("),
                    path + " 没有用共用的 StateCueView 组件"
                )
                // 不许各写一遍自己的状态组件。
                for forbidden in ["struct StateCue", "struct StatusBadge", "struct StatusCue", "struct StateBadge"] {
                    try require(
                        !text.contains(forbidden),
                        path + " 自己定义了一个状态组件（" + forbidden + "），应该用共用组件"
                    )
                }
            }
            // 共用组件自己得把三通道都给上：图标、文字、朗读短语。
            let component = try readSource("app/Sources/MuseLoop/StateCueView.swift")
            try require(component.contains("struct StateCueView"), "共用组件文件里没有 StateCueView")
            try require(component.contains("Image(systemName:"), "共用组件没有画图标")
            try require(component.contains("Text("), "共用组件没有写文案")
            try require(
                component.contains("accessibilityLabel("),
                "共用组件没有给屏幕阅读器朗读短语"
            )
        }
    }

    /// 断言这些状态的「图标 + 文案 + 朗读短语」三元组互不相同。
    private static func requireUnique(_ cues: [StateCue], domain: String) throws {
        var seen: [String: String] = [:]
        for cue in cues {
            let key = cue.icon + "|" + cue.label + "|" + cue.accessibilityPhrase
            if let previous = seen[key] {
                throw CheckFailure(domain + "：两个状态撞成同一个意思了：" + previous + " 与 " + cue.label)
            }
            seen[key] = cue.label
        }
    }

    /// 运行状态的全集（含一个认不出的）。
    private static let runStates = ["running", "completed", "failed", "cancelled", "pending", "weird_state"]

    /// 步骤状态的全集（含一个认不出的）。
    private static let stepStates = [
        "pending", "running", "completed", "completed_unvalidated",
        "failed", "skipped", "rerun_authorized", "replay_authorized", "weird_state"
    ]

    /// 造一个运行（只为了拿它的状态语义）。
    private static func runFixture(state: String) -> CAOWorkflowRun {
        CAOWorkflowRun(
            runID: "run-check",
            workflowName: "check",
            state: state,
            tier: "yaml",
            startedAt: ""
        )
    }

    /// 造一个步骤（只为了拿它的状态语义）。
    private static func stepFixture(state: String) -> CAOWorkflowStepDetail {
        CAOWorkflowStepDetail(id: "step-check", state: state, attempts: 1)
    }

    /// 读仓库里的一个源码文件。
    private static func readSource(_ relativePath: String) throws -> String {
        let url = RepositoryLayout.root.appendingPathComponent(relativePath)
        guard let text = try? String(contentsOf: url, encoding: .utf8) else {
            throw CheckFailure("读不到源码：" + url.path)
        }
        return text
    }
}
