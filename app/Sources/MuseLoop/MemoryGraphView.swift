import SwiftUI
import MuseLoopKit

/// 「记忆关系图」：一张图画出记忆之间的关系，点节点能读那条记忆的正文。
///
/// 画法：用 Canvas 一次画完所有边与节点（不是每个节点一个 SwiftUI 视图），
/// 所以节点多时也不会把界面线程塞满。拖动画布平移，点节点看正文。
struct MemoryGraphView: View {
    @ObservedObject var model: MemoryGraphModel
    private let palette: BrandPalette

    /// 画布平移量（点）。
    @State private var offset: CGSize = .zero
    /// 画布缩放倍数（1 = 原大小）。
    @State private var zoom: Double = 1
    /// 正在拖动画布（拖动中不触发点选）。
    @State private var isDragging = false
    /// 拖动起点。
    @State private var dragStart: CGSize = .zero

    /// 节点基础半径（点）。
    private let baseRadius: Double = 5
    /// 点选命中半径（点）。
    private let hitRadius: Double = 12

    init(model: MemoryGraphModel, palette: BrandPalette? = nil) {
        self.model = model
        self.palette = palette ?? (try? BrandPalette.loadFromBundledResources()) ?? BrandPalette(hexes: [:])
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            header
            exportBanner
            content
        }
        .padding(12)
        .background(palette.color(for: .canvas))
    }

    /// vault 目录名（相对服务端导出根目录；服务端会把它关在自己的目录里）。
    @State private var vaultName: String = "museloop-vault"

    /// 标题栏：节点数、边数、重置视图。
    private var header: some View {
        HStack(spacing: 8) {
            Text(L10n.s("Memory relation graph"))
                .font(.system(size: 13, weight: .semibold))
                .foregroundColor(palette.color(for: .ink))
            if model.nodes.count > 0 {
                Text(L10n.s("Node ") + model.nodes.count.formatted(.number)
                     + L10n.s(" · relation ") + model.edges.count.formatted(.number))
                    .font(.system(size: 11))
                    .foregroundColor(palette.color(for: .muted))
            }
            Spacer()
            Button(L10n.s("Zoom out")) {
                zoom = max(zoom / 1.25, 0.4)
            }
            .font(.system(size: 12))
            .disabled(model.nodes.isEmpty)
            Button(L10n.s("Zoom in")) {
                zoom = min(zoom * 1.25, 4)
            }
            .font(.system(size: 12))
            .disabled(model.nodes.isEmpty)
            Button(L10n.s("Reset the view")) {
                offset = .zero
                zoom = 1
            }
            .font(.system(size: 12))
            .disabled(model.nodes.isEmpty)
            TextField(L10n.s("Vault name"), text: $vaultName)
                .textFieldStyle(.roundedBorder)
                .font(.system(size: 11))
                .frame(width: 150)
            Button {
                exportToObsidian()
            } label: {
                Text(verbatim: Self.exportButtonTitle(
                    scopeName: model.exportScopeDisplayName,
                    isExporting: model.isExportingVault
                ))
            }
            .font(.system(size: 12))
            .disabled(model.isExportingVault || model.nodes.isEmpty || model.exportScope == nil)
        }
    }

    /// 导出按钮的标题：写清在导哪个作用域。
    ///
    /// 用 `Text(verbatim:)`：字面量加拼接会让类型检查器在
    /// LocalizedStringKey 与 String 两个重载之间反复试，复杂一点就超时。
    static func exportButtonTitle(scopeName: String, isExporting: Bool) -> String {
        if isExporting {
            return L10n.s("Exporting…")
        }
        if scopeName.isEmpty {
            return L10n.s("Export to Obsidian")
        }
        return L10n.s("Export to Obsidian (") + scopeName + L10n.s(") #2")
    }

    /// 导出结果或失败原因：失败时必须看得到原因。
    @ViewBuilder
    private var exportBanner: some View {
        if let reason = model.exportBlockedReason {
            Text(verbatim: reason)
                .font(.system(size: 11))
                .foregroundColor(palette.color(for: .muted))
                .fixedSize(horizontal: false, vertical: true)
        }
        if let message = model.exportMessage {
            Text(message)
                .font(.system(size: 11))
                .foregroundColor(palette.color(for: .brandBlue))
                .fixedSize(horizontal: false, vertical: true)
        }
        if let error = model.exportErrorMessage {
            Text(error)
                .font(.system(size: 11))
                .foregroundColor(palette.color(for: .ink))
                .fixedSize(horizontal: false, vertical: true)
        }
    }

    /// 把当前这张图导出成 Obsidian vault。
    private func exportToObsidian() {
        guard let target = model.exportScope else { return }
        model.exportToObsidian(scope: target.scope, scopeID: target.scopeID, dest: vaultName)
    }

    @ViewBuilder
    private var content: some View {
        switch model.state {
        case .idle:
            Text(L10n.s("The graph is not drawn yet"))
                .font(.system(size: 12))
                .foregroundColor(palette.color(for: .muted))
        case .loading:
            Text(L10n.s("Reading CAO's memory relations and computing the layout…"))
                .font(.system(size: 12))
                .foregroundColor(palette.color(for: .muted))
        case .empty:
            VStack(alignment: .leading, spacing: 4) {
                Text(L10n.s("There is no memory to draw"))
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundColor(palette.color(for: .ink))
                Text(L10n.s("There is no memory in the current list. Record one on the list page, or clear the filter."))
                    .font(.system(size: 12))
                    .foregroundColor(palette.color(for: .muted))
                    .fixedSize(horizontal: false, vertical: true)
            }
        case .failed(let message):
            VStack(alignment: .leading, spacing: 4) {
                Text(L10n.s("The relation graph cannot be drawn"))
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundColor(palette.color(for: .ink))
                Text(message)
                    .font(.system(size: 11))
                    .foregroundColor(palette.color(for: .muted))
                    .fixedSize(horizontal: false, vertical: true)
            }
        case .loaded:
            HStack(alignment: .top, spacing: 12) {
                canvas
                sidePanel
            }
        }
    }

    /// 画布：可拖动、可点选的区域。
    private var canvas: some View {
        GeometryReader { proxy in
            Canvas { context, size in
                drawGraph(context: context, size: size)
            }
            .background(palette.color(for: .canvas).opacity(0.4))
            .clipShape(RoundedRectangle(cornerRadius: 6))
            .overlay(
                RoundedRectangle(cornerRadius: 6)
                    .stroke(palette.color(for: .muted).opacity(0.3), lineWidth: 1)
            )
            .gesture(
                DragGesture(minimumDistance: 2)
                    .onChanged { value in
                        if !isDragging {
                            isDragging = true
                            dragStart = offset
                        }
                        offset = CGSize(
                            width: dragStart.width + value.translation.width,
                            height: dragStart.height + value.translation.height
                        )
                    }
                    .onEnded { _ in
                        isDragging = false
                    }
            )
            .onTapGesture { location in
                guard !isDragging else { return }
                model.select(nodeID: nodeID(at: location, in: proxy.size))
            }
        }
        .frame(minWidth: 320, minHeight: 320)
    }

    /// 右侧：选中节点的正文，或者提示怎么用。
    private var sidePanel: some View {
        VStack(alignment: .leading, spacing: 4) {
            if let nodeID = model.selectedNodeID {
                Text(nodeID)
                    .font(.system(size: 12, weight: .semibold, design: .monospaced))
                    .foregroundColor(palette.color(for: .ink))
                    .fixedSize(horizontal: false, vertical: true)
                if let detail = model.selectedDetail {
                    Text(detail.summary.memoryType)
                        .font(.system(size: 11))
                        .foregroundColor(palette.color(for: .muted))
                    ScrollView {
                        Text(detail.content)
                            .font(.system(size: 11, design: .monospaced))
                            .foregroundColor(palette.color(for: .ink))
                            .textSelection(.enabled)
                            .frame(maxWidth: .infinity, alignment: .leading)
                    }
                } else if let error = model.detailErrorMessage {
                    Text(error)
                        .font(.system(size: 11))
                        .foregroundColor(palette.color(for: .muted))
                        .fixedSize(horizontal: false, vertical: true)
                } else {
                    Text(L10n.s("Reading the body text…"))
                        .font(.system(size: 11))
                        .foregroundColor(palette.color(for: .muted))
                }
            } else {
                Text(L10n.s("Click a node to read that memory's body text. Drag the canvas to pan, and use the zoom buttons to change the view."))
                    .font(.system(size: 11))
                    .foregroundColor(palette.color(for: .muted))
                    .fixedSize(horizontal: false, vertical: true)
            }
            if model.droppedEdgeCount > 0 {
                Text(L10n.s(" has ") + model.droppedEdgeCount.formatted(.number)
                     + L10n.s(" relations point at memories outside the list, so they are not drawn on the graph."))
                    .font(.system(size: 10))
                    .foregroundColor(palette.color(for: .muted))
                    .fixedSize(horizontal: false, vertical: true)
            }
            ForEach(model.scopeErrors, id: \.self) { message in
                Text(L10n.s("Failed to read relations: ") + message)
                    .font(.system(size: 10))
                    .foregroundColor(palette.color(for: .muted))
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
        .frame(width: 260)
    }

    // MARK: - 画图

    /// 把边与节点画到画布上。
    ///
    /// 一次 Canvas 绘制：节点多的时候也只有这一遍绘制，不会每个节点一个视图。
    private func drawGraph(context: GraphicsContext, size: CGSize) {
        let positions = model.layout.positions
        guard !positions.isEmpty else { return }
        let inset: Double = 24
        let drawableWidth = max(size.width - inset * 2, 1)
        let drawableHeight = max(size.height - inset * 2, 1)

        /// 归一化坐标 → 画布坐标（含平移）。
        func point(for id: String) -> CGPoint? {
            guard let normalized = positions[id] else { return nil }
            return CGPoint(
                x: (inset + normalized.x * drawableWidth) * zoom + offset.width,
                y: (inset + normalized.y * drawableHeight) * zoom + offset.height
            )
        }

        // 边：矛盾关系用另一种颜色画出来。
        for edge in model.edges {
            guard let from = point(for: edge.source), let to = point(for: edge.target) else { continue }
            var path = Path()
            path.move(to: from)
            path.addLine(to: to)
            context.stroke(
                path,
                with: .color(edge.isContradiction
                             ? palette.color(for: .ink).opacity(0.75)
                             : palette.color(for: .muted).opacity(0.7)),
                lineWidth: edge.isContradiction ? 1.8 : 1.2
            )
        }

        // 节点：连接的边越多，节点越大。
        for node in model.nodes {
            guard let center = point(for: node.id) else { continue }
            let radius = baseRadius + min(Double(model.degree(of: node.id)), 6) * 1.6
            let isSelected = model.selectedNodeID == node.id
            let rect = CGRect(
                x: center.x - radius,
                y: center.y - radius,
                width: radius * 2,
                height: radius * 2
            )
            context.fill(
                Path(ellipseIn: rect),
                with: .color(isSelected
                             ? palette.color(for: .brandBlue)
                             : palette.color(for: .brandBlue).opacity(0.75))
            )
            if isSelected {
                context.stroke(
                    Path(ellipseIn: rect.insetBy(dx: -2, dy: -2)),
                    with: .color(palette.color(for: .ink)),
                    lineWidth: 1.5
                )
            }
        }

        // 标签：先标选中的那个，再标其余不会互相压住的。
        // 全标出来的话节点一多就糊成一片（实测 28 个节点时标签互相叠着）。
        var labelRects: [CGRect] = []
        let labelHeight: Double = 11

        /// 这个标签的位置会不会跟已经放过的不压着。
        func labelFits(at origin: CGPoint, text: String) -> Bool {
            let labelWidth = max(Double(text.count) * 5.6 + 4, 12)
            let rect = CGRect(
                x: origin.x,
                y: origin.y - labelHeight / 2,
                width: labelWidth,
                height: labelHeight
            )
            for placed in labelRects where placed.intersects(rect) {
                return false
            }
            labelRects.append(rect)
            return true
        }

        // 选中的节点先放，保证它一定有标签。
        let ordered = model.nodes.sorted { lhs, rhs in
            let leftSelected = model.selectedNodeID == lhs.id
            let rightSelected = model.selectedNodeID == rhs.id
            if leftSelected != rightSelected { return leftSelected }
            // 接着按度数排：连接多的先放（先放下的不容易被压住）。
            let left = model.degree(of: lhs.id)
            let right = model.degree(of: rhs.id)
            return left == right ? lhs.id < rhs.id : left > right
        }
        for node in ordered {
            guard let center = point(for: node.id) else { continue }
            // 标签默认放节点右边；右边放不下就翻到左边（不然会被画布切掉）。
            let labelWidth = max(Double(node.label.count) * 5.6 + 4, 12)
            let originX = center.x + 8 + labelWidth > size.width
                ? center.x - 8 - labelWidth
                : center.x + 8
            let origin = CGPoint(x: originX, y: center.y - 6)
            guard labelFits(at: origin, text: node.label) else { continue }
            context.draw(
                Text(node.label)
                    .font(.system(size: 9, design: .monospaced))
                    .foregroundColor(palette.color(for: .ink)),
                at: origin,
                anchor: .leading
            )
        }
    }

    /// 点选命中检测：把点击位置换算成归一化坐标，找最近的节点。
    private func nodeID(at location: CGPoint, in size: CGSize) -> String? {
        let inset: Double = 24
        let drawableWidth = max(size.width - inset * 2, 1)
        let drawableHeight = max(size.height - inset * 2, 1)
        let normalized = MemoryGraphLayout.Point(
            x: ((Double(location.x) - offset.width) / zoom - inset) / drawableWidth,
            y: ((Double(location.y) - offset.height) / zoom - inset) / drawableHeight
        )
        let radius = hitRadius / max(drawableWidth, drawableHeight) / zoom
        return model.node(at: normalized, radius: radius)?.id
    }
}

