import Foundation
import Combine
import MuseLoopKit

/// 「记忆关系图」的数据源：把记忆列表变成一张图。
///
/// 节点来自票 #25 的记忆列表（同一批条目），边来自 CAO 的关系接口，
/// 所以图上的节点与列表里的条目天然一致。
///
/// 布局在后台线程算（弹簧模型对大图要跑一会儿），算完再回主线程更新界面。
@MainActor
final class MemoryGraphModel: ObservableObject {
    /// 图里的节点。
    @Published private(set) var nodes: [CAOMemoryGraphNode] = []
    /// 图里的边。
    @Published private(set) var edges: [CAOMemoryGraphEdge] = []
    /// 布局结果（节点 id → 坐标）。
    @Published private(set) var layout: MemoryGraphLayout = MemoryGraphLayout(
        positions: [:], nodeCount: 0, droppedNodeCount: 0, elapsedMilliseconds: 0
    )
    /// 正在拼图或算布局。
    @Published private(set) var isLoading = false
    /// 最近一次失败的说明（人话）。
    @Published private(set) var errorMessage: String?
    /// 选中的节点 id（点节点看正文）。
    @Published var selectedNodeID: String?
    /// 选中节点的正文（读记忆详情）。
    @Published private(set) var selectedDetail: CAOMemoryDetail?
    /// 读正文失败的原因。
    @Published private(set) var detailErrorMessage: String?
    /// 拼图时被丢掉的关系数（两端不都在节点集合里）。
    @Published private(set) var droppedEdgeCount = 0
    /// 某个作用域的关系查不到时的说明（不影响别的作用域）。
    @Published private(set) var scopeErrors: [String] = []

    private let graphClient: CAOMemoryGraphClient
    /// 每次重画的自增编号：只有最新一次的结果能落地（避免旧结果覆盖新结果）。
    private var reloadToken = 0

    init(graphClient: CAOMemoryGraphClient = CAOMemoryGraphClient()) {
        self.graphClient = graphClient
    }

    /// 界面状态：加载中 / 空态 / 错误态 / 内容态。
    var state: CAOMemoryListState {
        CAOMemoryListState.resolve(
            entryCount: nodes.count,
            errorMessage: errorMessage,
            isLoading: isLoading
        )
    }

    /// 用一批记忆条目重新画图。
    ///
    /// - Parameter entries: 节点来源（与记忆列表同一批）。
    func reload(entries: [CAOMemorySummary]) {
        reloadToken += 1
        let token = reloadToken
        isLoading = true
        errorMessage = nil
        let client = graphClient
        DispatchQueue.global(qos: .userInitiated).async { [weak self] in
            do {
                let graph = try client.buildGraph(entries: entries)
                let layout = MemoryGraphLayout.layout(graph: graph)
                DispatchQueue.main.async {
                    guard self?.reloadToken == token else { return }
                    self?.apply(graph: graph, layout: layout)
                }
            } catch {
                DispatchQueue.main.async {
                    guard self?.reloadToken == token else { return }
                    self?.apply(error: error)
                }
            }
        }
    }

    /// 点节点：读那条记忆的正文。
    func select(nodeID: String?) {
        selectedNodeID = nodeID
        selectedDetail = nil
        detailErrorMessage = nil
        guard let nodeID,
              let node = nodes.first(where: { $0.id == nodeID }) else { return }
        let client = graphClient
        DispatchQueue.global(qos: .userInitiated).async { [weak self] in
            do {
                let detail = try client.memoryClient.memoryDetail(
                    key: node.id,
                    scope: node.scope,
                    scopeID: node.scopeID
                )
                DispatchQueue.main.async {
                    guard self?.selectedNodeID == nodeID else { return }
                    self?.selectedDetail = detail
                }
            } catch {
                DispatchQueue.main.async {
                    guard self?.selectedNodeID == nodeID else { return }
                    self?.detailErrorMessage = CAOMemoryGraphClient.describe(error)
                }
            }
        }
    }

    /// 画布上某个坐标上的节点（点选命中检测）。
    ///
    /// - Parameters:
    ///   - point: 归一化坐标（0…1）。
    ///   - radius: 命中半径（归一化坐标下的半径）。
    func node(at point: MemoryGraphLayout.Point, radius: Double) -> CAOMemoryGraphNode? {
        var best: (node: CAOMemoryGraphNode, distance: Double)?
        for node in nodes {
            guard let position = layout.positions[node.id] else { continue }
            let dx = position.x - point.x
            let dy = position.y - point.y
            let distance = (dx * dx + dy * dy).squareRoot()
            guard distance <= radius else { continue }
            if best == nil || distance < best!.distance {
                best = (node, distance)
            }
        }
        return best?.node
    }

    /// 节点的度数（连着几条边），界面上用它决定节点大小。
    ///
    /// 度数在拼图时算好存下来：界面每帧都要用，
    /// 每次现算就是 O(节点数 × 边数)，大图上会把帧率拖垮。
    func degree(of nodeID: String) -> Int {
        degrees[nodeID] ?? 0
    }

    /// 每个节点的度数。
    private var degrees: [String: Int] = [:]

    /// 画好了。
    private func apply(graph: CAOMemoryGraph, layout: MemoryGraphLayout) {
        nodes = graph.nodes
        edges = graph.edges
        var degrees: [String: Int] = [:]
        for edge in graph.edges {
            degrees[edge.source, default: 0] += 1
            degrees[edge.target, default: 0] += 1
        }
        self.degrees = degrees
        self.layout = layout
        droppedEdgeCount = graph.droppedEdgeCount
        scopeErrors = graph.scopeErrors
        errorMessage = nil
        isLoading = false
        Logger.shared.log(
            .info,
            "memory.graph.ready",
            "画出 CAO memory 关系图",
            fields: [
                "subject": "cao-server",
                "nodes": String(graph.nodes.count),
                "edges": String(graph.edges.count),
                "layout_ms": String(Int(layout.elapsedMilliseconds.rounded()))
            ]
        )
    }

    /// 失败。
    private func apply(error: Error) {
        isLoading = false
        errorMessage = CAOMemoryGraphClient.describe(error)
        Logger.shared.log(
            .error,
            "memory.graph.failed",
            "读 CAO memory 关系失败：" + (errorMessage ?? ""),
            fields: ["subject": "cao-server"]
        )
    }
}
