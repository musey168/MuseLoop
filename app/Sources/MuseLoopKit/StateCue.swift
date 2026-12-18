import Foundation

/// 状态语义的三通道（票 #52 B6）。
///
/// 颜色只是第四个冗余通道，永远不是唯一线索。三个界面
/// （会话列表、workflow 列表、运行详情）都用这一个模型，不各写一遍：
///
/// 1. **图标**（`icon`）：形状。SF Symbol 名，同一类状态在三个界面里同一个图标。
/// 2. **文案**（`label`）：界面上看得见的字。各领域沿用自己的既有说法。
/// 3. **朗读短语**（`accessibilityPhrase`）：屏幕阅读器读出来的整句。
///
/// 另有一个字形通道（`glyph`）：图标渲染不出来时的纯文本形态，
/// 抄用 CAO Web UI 2.5.5 `web/src/components/workflow/stateCues.tsx` 的口径
/// （每个状态带形状、文字、朗读短语三样，颜色只是额外的第四样）。
public struct StateCue: Equatable, Sendable {
    /// 状态分类。图标与字形由它决定，文案与朗读短语由各领域自己的说法决定。
    public let kind: StateCueKind
    /// 图标通道：SF Symbol 名。
    public let icon: String
    /// 文案通道：界面上看得见的文字。
    public let label: String
    /// 朗读通道：屏幕阅读器读出来的整句。
    public let accessibilityPhrase: String
    /// 字形通道：图标渲染不出来时的纯文本形态。
    public let glyph: String

    public init(
        kind: StateCueKind,
        icon: String,
        label: String,
        accessibilityPhrase: String,
        glyph: String
    ) {
        self.kind = kind
        self.icon = icon
        self.label = label
        self.accessibilityPhrase = accessibilityPhrase
        self.glyph = glyph
    }
}

/// 状态分类。三个界面共用同一套分类，所以「在跑」在哪儿都是同一个图标。
public enum StateCueKind: String, CaseIterable, Sendable {
    /// 排队中（还没开始执行）。
    case pending
    /// 在执行。
    case running
    /// 停下来了，等着下一步（等回答、等批准）。
    case waiting
    /// 做完了。
    case completed
    /// 没成功。
    case failed
    /// 被人停掉。
    case cancelled
    /// 没执行（跳过）。
    case skipped
    /// 闲着，没有任务。
    case idle
    /// 已经停下。
    case stopped
    /// 认不出的状态。
    case unknown

    /// 图标通道：形状。各领域统一用这一套，形状本身就能区分状态。
    public var icon: String {
        switch self {
        case .pending: return "circle"
        case .running: return "arrow.triangle.2.circlepath"
        case .waiting: return "hourglass"
        case .completed: return "checkmark.circle"
        case .failed: return "xmark.circle"
        case .cancelled: return "slash.circle"
        case .skipped: return "arrow.right.circle"
        case .idle: return "circle.dashed"
        case .stopped: return "stop.circle"
        case .unknown: return "questionmark.circle"
        }
    }

    /// 字形通道：图标渲染不出来时的纯文本形态。
    public var glyph: String {
        switch self {
        case .pending: return "○"
        case .running: return "▶"
        case .waiting: return "⋯"
        case .completed: return "✓"
        case .failed: return "✗"
        case .cancelled: return "⊘"
        case .skipped: return "»"
        case .idle: return "◦"
        case .stopped: return "■"
        case .unknown: return "?"
        }
    }

    /// 一句话解释：朗读短语里的补充说明，说清这个状态到底意味着什么。
    public var explanation: String {
        switch self {
        case .pending: return L10n.s("Not started yet")
        case .running: return L10n.s("Executing")
        case .waiting: return L10n.s("Waiting for the next step")
        case .completed: return L10n.s("Finished")
        case .failed: return L10n.s("Did not succeed")
        case .cancelled: return L10n.s("Stopped by someone")
        case .skipped: return L10n.s("Did not run")
        case .idle: return L10n.s("No task")
        case .stopped: return L10n.s("Stopped #2")
        case .unknown: return L10n.s("Unrecognized state")
        }
    }

    /// 基准文案。各领域有自己的说法时用自己的，没有时用它。
    public var canonicalLabel: String {
        switch self {
        case .pending: return L10n.s("Queued")
        case .running: return L10n.s("Running")
        case .waiting: return L10n.s("Waiting")
        case .completed: return L10n.s("Completed")
        case .failed: return L10n.s("Failed")
        case .cancelled: return L10n.s("Cancelled")
        case .skipped: return L10n.s("Skipped")
        case .idle: return L10n.s("Idle")
        case .stopped: return L10n.s("Stopped")
        case .unknown: return L10n.s("Unknown")
        }
    }

    /// 颜色通道：只是冗余的一层，永远不是唯一线索。
    public var tintRole: BrandColorRole {
        switch self {
        case .running, .pending, .waiting: return .brandBlue
        case .failed: return .ink
        default: return .muted
        }
    }
}

/// 三个界面的状态都从这里取语义，保证「同一个状态 = 同一套三通道」。
public enum StateCueFactory {
    /// 会话列表里的 terminal 状态。
    public static func terminal(_ status: CAOTerminalStatus) -> StateCue {
        cue(kind: terminalKind(status), domain: L10n.s("Terminal"), label: status.displayName)
    }

    /// 会话列表里的 session 状态（CAO 给的是原始字符串，按原文显示，不猜）。
    public static func session(_ status: String) -> StateCue {
        cue(kind: sessionKind(status), domain: L10n.s("Session"), label: status)
    }

    /// workflow 列表里的运行状态。
    public static func run(_ run: CAOWorkflowRun) -> StateCue {
        cue(kind: runKind(run.state), domain: L10n.s("Run #2"), label: run.stateDisplayName)
    }

    /// 运行详情页里的运行整体状态。
    public static func run(_ detail: CAOWorkflowRunDetail) -> StateCue {
        cue(kind: runKind(detail.state), domain: L10n.s("Run #2"), label: detail.stateDisplayName)
    }

    /// 运行详情页里的步骤状态。
    public static func step(_ step: CAOWorkflowStepDetail) -> StateCue {
        cue(kind: stepKind(step.state), domain: L10n.s("Step"), label: step.stateDisplayName)
    }

    /// 造一条三通道语义。文案与朗读短语按领域拼。
    static func cue(kind: StateCueKind, domain: String, label: String) -> StateCue {
        let text = label.isEmpty ? kind.canonicalLabel : label
        return StateCue(
            kind: kind,
            icon: kind.icon,
            label: text,
            accessibilityPhrase: domain + L10n.s("Status: ") + text + L10n.s("(") + kind.explanation + L10n.s(") #3"),
            glyph: kind.glyph
        )
    }

    /// terminal 状态 → 分类。
    public static func terminalKind(_ status: CAOTerminalStatus) -> StateCueKind {
        switch status {
        case .idle: return .idle
        case .processing: return .running
        case .completed: return .completed
        case .waitingUserAnswer: return .waiting
        case .error: return .failed
        case .stopped: return .stopped
        case .unknown: return .unknown
        }
    }

    /// session 状态（原始字符串）→ 分类。认不出的当未知，不猜。
    public static func sessionKind(_ raw: String) -> StateCueKind {
        switch raw.lowercased() {
        case "active": return .running
        case "idle": return .idle
        case "closed", "stopped": return .stopped
        default: return .unknown
        }
    }

    /// 运行状态 → 分类。认不出的当未知，不猜。
    public static func runKind(_ raw: String) -> StateCueKind {
        switch raw.lowercased() {
        case "running": return .running
        case "pending": return .pending
        case "completed": return .completed
        case "failed": return .failed
        case "cancelled": return .cancelled
        default: return .unknown
        }
    }

    /// 步骤状态 → 分类。认不出的当未知，不猜。
    public static func stepKind(_ raw: String) -> StateCueKind {
        switch raw.lowercased() {
        case "pending": return .pending
        case "running": return .running
        case "completed", "completed_unvalidated": return .completed
        case "failed": return .failed
        case "skipped": return .skipped
        case "rerun_authorized", "replay_authorized": return .waiting
        default: return .unknown
        }
    }
}
