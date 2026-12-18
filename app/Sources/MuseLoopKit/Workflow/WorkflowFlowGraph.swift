import Foundation
import CoreGraphics

/// 流程图里一个步骤的状态线索。
///
/// 状态不能只靠颜色区分（色盲、截图、黑白打印都会失真），
/// 所以每种状态都带三样东西：图标（SF Symbol 名字）、字形（一个短符号）、中文文案。
/// 界面把三样都画出来，颜色只当补充。
public struct WorkflowFlowStateCue: Equatable, Sendable {
    /// SF Symbol 名字（界面用它取图标）。
    public let iconName: String
    /// 短字形（颜色之外的第二线索）。
    public let glyph: String
    /// 中文文案（这一步到底怎么了）。
    public let text: String

    public init(iconName: String, glyph: String, text: String) {
        self.iconName = iconName
        self.glyph = glyph
        self.text = text
    }

    /// 服务端写的每种状态对应的线索。
    ///
    /// 文案与 `CAOWorkflowStepDetail.stateDisplayName` 一致（同一份口径），
    /// 这样图上的说法与步骤列表里的说法不会打架。
    private static let table: [String: WorkflowFlowStateCue] = [
        "pending": WorkflowFlowStateCue(iconName: "clock", glyph: "…", text: "排队中"),
        "running": WorkflowFlowStateCue(iconName: "play.circle", glyph: "▶", text: "执行中"),
        "completed": WorkflowFlowStateCue(iconName: "checkmark.circle", glyph: "✓", text: "已完成"),
        "completed_unvalidated": WorkflowFlowStateCue(
            iconName: "checkmark.circle",
            glyph: "✓!",
            text: "已完成（未校验）"
        ),
        "failed": WorkflowFlowStateCue(iconName: "xmark.circle", glyph: "✕", text: "失败"),
        "skipped": WorkflowFlowStateCue(iconName: "minus.circle", glyph: "−", text: "已跳过"),
        "rerun_authorized": WorkflowFlowStateCue(
            iconName: "arrow.clockwise.circle",
            glyph: "↻",
            text: "已批准重跑"
        ),
        "replay_authorized": WorkflowFlowStateCue(
            iconName: "arrow.triangle.2.circlepath",
            glyph: "⟳",
            text: "已批准复用结果"
        ),
        "retried": WorkflowFlowStateCue(iconName: "arrow.clockwise.circle", glyph: "↻", text: "已重试"),
        "cancelled": WorkflowFlowStateCue(iconName: "xmark.circle", glyph: "⊘", text: "已取消")
    ]

    /// 某个状态（服务端原文）对应的线索。
    ///
    /// 认不出的状态按原文显示，不猜它是什么意思。
    public static func cue(for state: String?) -> WorkflowFlowStateCue {
        let key = (state ?? "pending").lowercased()
        if let known = table[key] {
            return known
        }
        guard let state, !state.isEmpty else {
            return table["pending"]!
        }
        return WorkflowFlowStateCue(iconName: "questionmark.circle", glyph: "?", text: state)
    }

    /// 这个状态是不是服务端写过的那种（认得出来）。
    public static func isKnown(_ state: String?) -> Bool {
        guard let state else { return false }
        return table[state.lowercased()] != nil
    }
}

/// 流程图里的一个步骤（编辑器与运行页共用同一份描述）。
public struct WorkflowFlowStep: Equatable, Sendable, Identifiable {
    /// 步骤标识。
    public let id: String
    /// 怎么把步骤交给 agent：handoff / assign / send_message。
    /// nil 表示还不知道（运行页读不到 spec 时就是这个情况）。
    public let call: String?
    /// 用哪个 profile。
    public let agent: String?
    /// 用哪个 provider。
    public let provider: String?
    /// 步骤状态（服务端原文）。没有状态就是编辑器里那种「还没跑」。
    public let state: String?

    public init(id: String, call: String? = nil, agent: String? = nil, provider: String? = nil, state: String? = nil) {
        self.id = id
        self.call = call
        self.agent = agent
        self.provider = provider
        self.state = state
    }
}

/// 流程图的排版尺寸（点）。
///
/// 全是固定值：同样的步骤永远画出同样的图，
/// 这样「编辑器里的图」与「保存后的 spec 画出的图」能逐点对上。
public struct WorkflowFlowMetrics: Equatable, Sendable {
    /// 编排器节点的宽。
    public var orchestratorWidth: Double = 220
    /// 编排器节点的高。
    public var orchestratorHeight: Double = 30
    /// 主干竖线的 x 坐标。
    public var trunkX: Double = 14
    /// 主干到节点之间留给连线标签的宽。
    public var edgeLabelWidth: Double = 92
    /// 主干到节点的额外留白。
    public var nodeGapX: Double = 12
    /// 步骤节点的宽。
    public var nodeWidth: Double = 268
    /// 相邻两行之间的留白。
    public var rowGap: Double = 16
    /// 编排器与第一行之间的留白。
    public var topGap: Double = 18
    /// 节点里标题那行的高。
    public var titleHeight: Double = 18
    /// 节点里「profile on provider」那行的高。
    public var subtitleHeight: Double = 14
    /// 节点里状态那行的高。
    public var stateHeight: Double = 16
    /// 节点上下留白合计。
    public var verticalPadding: Double = 12
    /// 画布右边的留白。
    public var canvasPadding: Double = 10

    public init() {}
}

/// 流程图里的一个节点（已经排好版，界面照坐标画）。
public struct WorkflowFlowNode: Equatable, Sendable, Identifiable {
    /// 节点种类。
    public enum Kind: Equatable, Sendable {
        /// 编排器（CAO 引擎）。
        case orchestrator
        /// 一个步骤。
        case step
    }

    /// 节点标识（编排器是 "orchestrator"）。
    public let id: String
    /// 节点种类。
    public let kind: Kind
    /// 步骤序号（编排器是 0，步骤从 1 开始）。
    public let number: Int
    /// 节点主标题（步骤是它的标识）。
    public let title: String
    /// 节点副标题（profile 与 provider）。没有就是 nil。
    public let subtitle: String?
    /// 怎么把这一步交给 agent。
    public let call: String?
    /// 这个调用类型是不是「还没建成」（服务端会拒跑）。
    public let isReserved: Bool
    /// 步骤状态（服务端原文）。编辑器里是 nil。
    public let state: String?
    /// 节点框（画布坐标）。
    public let frame: CGRect

    public init(
        id: String,
        kind: Kind,
        number: Int,
        title: String,
        subtitle: String? = nil,
        call: String? = nil,
        isReserved: Bool = false,
        state: String? = nil,
        frame: CGRect
    ) {
        self.id = id
        self.kind = kind
        self.number = number
        self.title = title
        self.subtitle = subtitle
        self.call = call
        self.isReserved = isReserved
        self.state = state
        self.frame = frame
    }

    /// 状态线索（没有状态就是 nil）。
    public var cue: WorkflowFlowStateCue? {
        guard state != nil else { return nil }
        return WorkflowFlowStateCue.cue(for: state)
    }
}

/// 流程图里的一条连线（编排器 → 某个步骤）。
public struct WorkflowFlowEdge: Equatable, Sendable {
    /// 起点节点标识。
    public let fromID: String
    /// 终点节点标识。
    public let toID: String
    /// 连线上的标签（步骤序号与调用类型）。
    public let label: String
    /// 「还没建成」的说明（没有就是 nil）。
    public let reservedNote: String?
    /// 连线起点（画布坐标）。
    public let start: CGPoint
    /// 连线终点（画布坐标）。
    public let end: CGPoint

    public init(
        fromID: String,
        toID: String,
        label: String,
        reservedNote: String? = nil,
        start: CGPoint,
        end: CGPoint
    ) {
        self.fromID = fromID
        self.toID = toID
        self.label = label
        self.reservedNote = reservedNote
        self.start = start
        self.end = end
    }

    /// 这条连线是不是指向「还没建成」的调用类型。
    public var isReserved: Bool { reservedNote != nil }
}

/// 主干竖线（编排器往下连到各步骤）。
public struct WorkflowFlowTrunk: Equatable, Sendable {
    /// 起点（编排器底边）。
    public let start: CGPoint
    /// 终点（最后一条连线的位置）。
    public let end: CGPoint

    public init(start: CGPoint, end: CGPoint) {
        self.start = start
        self.end = end
    }
}

/// 一张流程图：编排器节点 + 步骤节点 + 带调用类型的连线。
///
/// 编辑器与运行页共用这一张图：编辑器画的是草稿（还没跑，没有状态），
/// 运行页画的是服务端那次运行（每步带状态）。
public struct WorkflowFlowGraph: Equatable, Sendable {
    /// 编排器节点的标识。
    public static let orchestratorID = "orchestrator"

    /// 所有节点（第一个是编排器，之后是步骤，顺序即调用顺序）。
    public let nodes: [WorkflowFlowNode]
    /// 连线（每条从编排器到一个步骤）。
    public let edges: [WorkflowFlowEdge]
    /// 主干竖线。
    public let trunk: WorkflowFlowTrunk
    /// 画布大小。
    public let canvasSize: CGSize
    /// 排版尺寸。
    public let metrics: WorkflowFlowMetrics

    /// 步骤节点（去掉编排器）。
    public var stepNodes: [WorkflowFlowNode] {
        nodes.filter { $0.kind == .step }
    }

    /// 编排器节点。
    public var orchestrator: WorkflowFlowNode? {
        nodes.first { $0.kind == .orchestrator }
    }

    // MARK: - 造图

    /// 按一批步骤造图。
    ///
    /// 排版是竖着排的：编排器在最上面，主干往下，每一步一行。
    /// 这样节点天然不重叠，步数再多也只是图变长，不会挤成一团读不出来。
    public static func build(steps: [WorkflowFlowStep], metrics: WorkflowFlowMetrics = WorkflowFlowMetrics()) -> WorkflowFlowGraph {
        var nodes: [WorkflowFlowNode] = []
        var edges: [WorkflowFlowEdge] = []

        nodes.append(
            WorkflowFlowNode(
                id: orchestratorID,
                kind: .orchestrator,
                number: 0,
                title: "编排器（CAO 引擎）",
                frame: CGRect(x: 0, y: 0, width: metrics.orchestratorWidth, height: metrics.orchestratorHeight)
            )
        )

        let nodeX = metrics.trunkX + metrics.edgeLabelWidth + metrics.nodeGapX
        var rowTop = metrics.orchestratorHeight + metrics.topGap
        var lastEdgeY = metrics.orchestratorHeight

        for (index, step) in steps.enumerated() {
            let number = index + 1
            let height = nodeHeight(for: step, metrics: metrics)
            let nodeID = step.id.isEmpty ? String(number) : step.id
            let frame = CGRect(x: nodeX, y: rowTop, width: metrics.nodeWidth, height: height)
            let edgeY = rowTop + height / 2
            // 调用类型先归一：spec 里没写 call 字段就是 handoff（对齐 CAO 的
            // `spec.call ?? 'handoff'`）；nil 是「不知道」，不是 handoff。
            let effectiveCall = WorkflowFlowGraph.resolvedCall(step.call)
            let reserved = isReservedCall(effectiveCall)
            let callText = effectiveCall ?? "调用类型未知"
            let label = String(number) + " · " + callText
            nodes.append(
                WorkflowFlowNode(
                    id: nodeID,
                    kind: .step,
                    number: number,
                    title: nodeID,
                    subtitle: subtitle(for: step),
                    call: effectiveCall,
                    isReserved: reserved,
                    state: step.state,
                    frame: frame
                )
            )
            edges.append(
                WorkflowFlowEdge(
                    fromID: orchestratorID,
                    toID: nodeID,
                    label: label,
                    reservedNote: reserved ? "还没建成" : nil,
                    start: CGPoint(x: metrics.trunkX, y: edgeY),
                    end: CGPoint(x: nodeX, y: edgeY)
                )
            )
            lastEdgeY = edgeY
            rowTop = rowTop + height + metrics.rowGap
        }

        let trunk = WorkflowFlowTrunk(
            start: CGPoint(x: metrics.trunkX, y: metrics.orchestratorHeight),
            end: CGPoint(x: metrics.trunkX, y: lastEdgeY)
        )
        let canvasWidth = nodeX + metrics.nodeWidth + metrics.canvasPadding
        let canvasHeight = steps.isEmpty
            ? metrics.orchestratorHeight + metrics.canvasPadding
            : rowTop - metrics.rowGap + metrics.canvasPadding
        return WorkflowFlowGraph(
            nodes: nodes,
            edges: edges,
            trunk: trunk,
            canvasSize: CGSize(width: canvasWidth, height: canvasHeight),
            metrics: metrics
        )
    }

    /// 从编辑器草稿造图（没有状态：还没跑）。
    public static func from(draft: WorkflowDraft) -> WorkflowFlowGraph {
        let steps = draft.steps.map { step in
            WorkflowFlowStep(id: step.id, call: step.call, agent: step.agent, provider: step.provider, state: nil)
        }
        return build(steps: steps)
    }

    /// 从 spec 文档造图（编辑器里保存前的那份文件）。
    public static func from(spec: CAOWorkflowSpecDocument) -> WorkflowFlowGraph {
        let steps = spec.steps.map { step in
            WorkflowFlowStep(id: step.id, call: step.call, agent: step.agent, provider: step.provider, state: nil)
        }
        return build(steps: steps)
    }

    /// 从一次运行造图（每步带服务端给的状态）。
    ///
    /// 调用类型从 spec 里按步骤标识查：运行详情本身不带调用类型。
    /// 读不到 spec 时调用类型就是「未知」，图上写明，不猜。
    ///
    /// **运行还没写出 step 行时退回用 spec 的步骤**（对齐 CAO 的 runFlowSteps：
    /// `run.steps.length > 0 ? run.steps : specSteps`）。刚起跑的那一瞬运行页
    /// 只有编排器一个节点，而编辑器里能看到全部步骤 —— 那不是「这个 workflow
    /// 没有步骤」，是运行还没记下步骤行。
    public static func from(run: CAOWorkflowRunDetail, spec: CAOWorkflowSpecDocument?) -> WorkflowFlowGraph {
        var specByID: [String: CAOWorkflowSpecStep] = [:]
        for step in spec?.steps ?? [] {
            specByID[step.id] = step
        }
        let steps: [WorkflowFlowStep]
        if run.steps.isEmpty {
            // 还没有 step 行：退回用 spec 的步骤（此时还没有状态可画）。
            steps = (spec?.steps ?? []).map { specStep in
                WorkflowFlowStep(
                    id: specStep.id,
                    call: specStep.call,
                    agent: specStep.agent,
                    provider: specStep.provider,
                    state: nil
                )
            }
        } else {
            steps = run.steps.map { step -> WorkflowFlowStep in
                let specStep = specByID[step.id]
                return WorkflowFlowStep(
                    id: step.id,
                    call: specStep?.call,
                    agent: specStep?.agent,
                    provider: specStep?.provider,
                    state: step.state
                )
            }
        }
        return build(steps: steps)
    }

    /// 归一调用类型：spec 里没写 call 字段就是 handoff。
    ///
    /// 服务端只跑 handoff（或没有 call）的步骤（models/workflow.py：
    /// "handoff (or no call) is the only one the engine runs"），
    /// 所以 spec 里没有 call 字段的步骤照 handoff 画（对齐 CAO 的
    /// `spec.call ?? 'handoff'`）。
    ///
    /// nil 是「不知道」（运行页读不到 spec 时），不能当成 handoff ——
    /// 不知道就说不知道，不猜。
    public static func resolvedCall(_ call: String?) -> String? {
        guard let call else { return nil }
        let trimmed = call.trimmingCharacters(in: .whitespacesAndNewlines)
        if trimmed.isEmpty { return "handoff" }
        return trimmed
    }

    /// 调用类型是不是「还没建成」（服务端会拒跑）。
    ///
    /// 服务端只跑 handoff：别的调用类型（assign、send_message，以及以后
    /// 服务端加了但还没接上的类型）一律拒跑，所以**任何非 handoff 的 call**
    /// 都标成「还没建成」，不能只认 assign / send_message 这两个已知名字。
    public static func isReservedCall(_ call: String?) -> Bool {
        guard let call else { return false }
        let trimmed = call.trimmingCharacters(in: .whitespacesAndNewlines)
        if trimmed.isEmpty { return false }
        return trimmed != "handoff"
    }

    // MARK: - 排版细节

    /// 一个节点有多高（按它有几行内容算）。
    private static func nodeHeight(for step: WorkflowFlowStep, metrics: WorkflowFlowMetrics) -> Double {
        var height = metrics.verticalPadding + metrics.titleHeight
        if subtitle(for: step) != nil {
            height += metrics.subtitleHeight
        }
        if step.state != nil {
            height += metrics.stateHeight
        }
        return height
    }

    /// 节点的副标题：profile 与 provider。
    private static func subtitle(for step: WorkflowFlowStep) -> String? {
        let agent = step.agent ?? ""
        let provider = step.provider ?? ""
        if agent.isEmpty && provider.isEmpty { return nil }
        if agent.isEmpty {
            return "未指定 profile · provider " + provider
        }
        if provider.isEmpty {
            return agent + " · 未指定 provider"
        }
        return agent + " on " + provider
    }

    // MARK: - 自检用的几何检查

    /// 两个节点框是不是真的压在一起了（挨着不算）。
    public func overlappingNodePairs() -> [WorkflowFlowNodePair] {
        var pairs: [WorkflowFlowNodePair] = []
        for i in nodes.indices {
            for j in nodes.index(after: i)..<nodes.endIndex {
                if nodes[i].frame.intersects(nodes[j].frame) {
                    pairs.append(WorkflowFlowNodePair(first: nodes[i].id, second: nodes[j].id))
                }
            }
        }
        return pairs
    }

    /// 出了画布的节点标识。
    public func outOfBoundsNodeIDs() -> [String] {
        let bounds = CGRect(origin: .zero, size: canvasSize)
        return nodes.compactMap { node in
            if node.frame.origin.x < 0 || node.frame.origin.y < 0 { return node.id }
            if node.frame.maxX > bounds.maxX + 0.5 || node.frame.maxY > bounds.maxY + 0.5 { return node.id }
            return nil
        }
    }
}

/// 一对压在一起的节点（自检报告用）。
public struct WorkflowFlowNodePair: Equatable, Sendable {
    /// 压在一起的第一个节点标识。
    public let first: String
    /// 压在一起的第二个节点标识。
    public let second: String

    public init(first: String, second: String) {
        self.first = first
        self.second = second
    }

    /// 人话说法（报告里直接用）。
    public var displayName: String {
        first + " 与 " + second
    }
}
