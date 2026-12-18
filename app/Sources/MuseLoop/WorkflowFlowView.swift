import SwiftUI
import MuseLoopKit

/// workflow 的流程图：编排器节点 → 各步骤节点 → 带调用类型的连线。
///
/// 编辑器与运行页共用这一个组件：
/// 编辑器画草稿（还没跑，所以没有状态），运行页画服务端那次运行（每步带状态）。
/// 画法照 CAO Web UI 2.5.5 的 WorkflowFlow：编排器在最上面，主干往下，每步一行，
/// 连线上写「第几步 · 调用类型」。步骤状态用图标 + 字形 + 文案三样表示，颜色只当补充。
struct WorkflowFlowView: View {
    /// 要画的那张图。
    let graph: WorkflowFlowGraph
    /// 品牌配色。
    private let palette: BrandPalette
    /// 图下面的一句话说明（比如「读不到 spec，调用类型未知」）。
    var note: String?
    /// 画布最多占多高（点）：步数多时图变长，但别把整页挤没。
    var maxHeight: Double

    init(
        graph: WorkflowFlowGraph,
        palette: BrandPalette? = nil,
        note: String? = nil,
        maxHeight: Double = 420
    ) {
        self.graph = graph
        self.palette = palette ?? (try? BrandPalette.loadFromBundledResources()) ?? BrandPalette(hexes: [:])
        self.note = note
        self.maxHeight = maxHeight
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            header
            if graph.stepNodes.isEmpty {
                Text(L10n.s("This workflow has no steps yet"))
                    .font(.system(size: 11))
                    .foregroundColor(palette.color(for: .muted))
            } else {
                canvas
            }
            if let note {
                Text(note)
                    .font(.system(size: 11))
                    .foregroundColor(palette.color(for: .muted))
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
    }

    /// 标题栏：图上有什么。
    private var header: some View {
        HStack(spacing: 8) {
            Text(L10n.s("Flow chart"))
                .font(.system(size: 12, weight: .semibold))
                .foregroundColor(palette.color(for: .ink))
            Text(L10n.f("Steps in the orchestrator: %d", graph.stepNodes.count))
                .font(.system(size: 11))
                .foregroundColor(palette.color(for: .muted))
            Spacer()
        }
    }

    /// 画布：连线画在 Canvas 上，节点与标签摆在上层。
    private var canvas: some View {
        ScrollView([.horizontal, .vertical]) {
            ZStack(alignment: .topLeading) {
                edgesCanvas
                    .frame(width: graph.canvasSize.width, height: graph.canvasSize.height)
                ForEach(graph.nodes) { node in
                    nodeView(node)
                        .offset(x: node.frame.minX, y: node.frame.minY)
                }
                ForEach(Array(graph.edges.enumerated()), id: \.offset) { _, edge in
                    edgeLabel(edge)
                }
            }
            .frame(width: graph.canvasSize.width, height: graph.canvasSize.height, alignment: .topLeading)
        }
        .frame(maxHeight: maxHeight)
    }

    /// 主干与各条连线。
    private var edgesCanvas: some View {
        Canvas { context, _ in
            var trunk = Path()
            trunk.move(to: graph.trunk.start)
            trunk.addLine(to: graph.trunk.end)
            context.stroke(trunk, with: .color(palette.color(for: .muted).opacity(0.6)), lineWidth: 2)

            for edge in graph.edges {
                var path = Path()
                path.move(to: edge.start)
                path.addLine(to: edge.end)
                let color = edge.isReserved
                    ? palette.color(for: .ink).opacity(0.8)
                    : palette.color(for: .muted).opacity(0.8)
                if edge.isReserved {
                    // 「还没建成」的连线画成虚线：光看颜色也认得出来。
                    context.stroke(path, with: .color(color), style: StrokeStyle(lineWidth: 2, dash: [4, 3]))
                } else {
                    context.stroke(path, with: .color(color), lineWidth: 2)
                }
                // 箭头（指向步骤节点）。
                var arrow = Path()
                arrow.move(to: CGPoint(x: edge.end.x - 6, y: edge.end.y - 4))
                arrow.addLine(to: CGPoint(x: edge.end.x, y: edge.end.y))
                arrow.addLine(to: CGPoint(x: edge.end.x - 6, y: edge.end.y + 4))
                context.stroke(arrow, with: .color(color), lineWidth: 2)
            }
        }
    }

    /// 连线上的标签：第几步 · 调用类型。
    private func edgeLabel(_ edge: WorkflowFlowEdge) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            Text(edge.label)
                .font(.system(size: 10, design: .monospaced))
                .foregroundColor(palette.color(for: .muted))
                .fixedSize(horizontal: true, vertical: false)
            if let note = edge.reservedNote {
                Text(note)
                    .font(.system(size: 10))
                    .foregroundColor(palette.color(for: .ink))
                    .fixedSize(horizontal: true, vertical: false)
            }
        }
        .offset(x: edge.start.x + 4, y: edge.start.y - 26)
    }

    /// 一个节点：编排器或步骤。
    private func nodeView(_ node: WorkflowFlowNode) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            Text(node.title)
                .font(.system(size: 11, weight: .semibold, design: .monospaced))
                .foregroundColor(palette.color(for: .ink))
                .lineLimit(1)
                .truncationMode(.middle)
            if let subtitle = node.subtitle {
                Text(subtitle)
                    .font(.system(size: 10))
                    .foregroundColor(palette.color(for: .muted))
                    .lineLimit(1)
                    .truncationMode(.tail)
            }
            if let cue = node.cue {
                HStack(spacing: 4) {
                    Image(systemName: cue.iconName)
                        .font(.system(size: 10))
                    Text(cue.glyph)
                        .font(.system(size: 10, design: .monospaced))
                    Text(cue.text)
                        .font(.system(size: 10, weight: .semibold))
                }
                .foregroundColor(color(for: node.state))
            }
        }
        .padding(.horizontal, 6)
        .padding(.vertical, 6)
        .frame(width: node.frame.width, height: node.frame.height, alignment: .topLeading)
        .background(palette.color(for: .white))
        .overlay(
            RoundedRectangle(cornerRadius: 6)
                .stroke(palette.color(for: .muted).opacity(0.5), lineWidth: 1)
        )
    }

    /// 状态对应的颜色（只当补充，图标与文案才是主线）。
    private func color(for state: String?) -> Color {
        guard let state else { return palette.color(for: .muted) }
        switch state.lowercased() {
        case "running": return palette.color(for: .brandBlue)
        case "completed", "completed_unvalidated": return palette.color(for: .ink)
        case "failed", "cancelled": return palette.color(for: .ink)
        default: return palette.color(for: .muted)
        }
    }
}
