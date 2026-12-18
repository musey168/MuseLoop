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
    /// 正在导出 Obsidian vault。
    @Published private(set) var isExportingVault = false
    /// 导出结果说明（人话）。有值就是刚导完。
    @Published private(set) var exportMessage: String?
    /// 导出失败的原因（人话）。有值就是失败。
    @Published private(set) var exportErrorMessage: String?
    /// 这张图是按哪个作用域加载的（导出 Obsidian 时服务端按它投影）。
    @Published private(set) var graphScope: String = ""
    /// 该作用域内的归属（project 作用域导出时服务端要 scope_id）。
    @Published private(set) var graphScopeID: String?

    private let graphClient: CAOMemoryGraphClient
    /// 导出用的客户端（与服务端 POST /graph/memory/export 对话）。
    private let exportClient: CAOMemoryGraphExportClient
    /// 每次重画的自增编号：只有最新一次的结果能落地（避免旧结果覆盖新结果）。
    private var reloadToken = 0

    init(
        graphClient: CAOMemoryGraphClient = CAOMemoryGraphClient(),
        exportClient: CAOMemoryGraphExportClient = CAOMemoryGraphExportClient()
    ) {
        self.graphClient = graphClient
        self.exportClient = exportClient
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
    /// - Parameters:
    ///   - entries: 节点来源（与记忆列表同一批）。
    ///   - scope: 加载这批条目时用的作用域过滤（空 = 没过滤）。
    ///     记下来是因为导出到 Obsidian 是服务端按「一个作用域」投影的，
    ///     作用域必须跟加载时用的一致，不能从图上第一个节点猜。
    func reload(entries: [CAOMemorySummary], scope: String = "") {
        reloadToken += 1
        let token = reloadToken
        let resolved = CAOMemoryExportScope.resolve(entries: entries, filterScope: scope)
        graphScope = resolved?.scope ?? ""
        graphScopeID = resolved?.scopeID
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

    // MARK: - 导出 Obsidian vault

    /// 导出时服务端按哪个作用域投影。
    ///
    /// 取的是**加载这张图时用的作用域**（reload 时记下的），
    /// 不是从图上第一个节点猜的：列表里混了多个作用域时，
    /// 第一个节点只代表其中一条，猜出来的作用域是错的。
    var exportScope: (scope: String, scopeID: String?)? {
        guard !graphScope.isEmpty else { return nil }
        return (graphScope, graphScopeID)
    }

    /// 导出被挡住的原因（作用域说不准时）。能导出就是 nil。
    var exportBlockedReason: String? {
        guard exportScope == nil, !nodes.isEmpty else { return nil }
        return L10n.s("The current list mixes several scopes. Pick one scope above, then export to Obsidian.")
    }

    /// 导出作用域的显示名（界面上说清楚导的是哪个作用域）。
    var exportScopeDisplayName: String {
        guard let scope = exportScope else { return "" }
        if let scopeID = scope.scopeID, !scopeID.isEmpty {
            return scope.scope + " / " + scopeID
        }
        return scope.scope
    }

    /// 把关系图导出成 Obsidian vault（服务端落盘：一节点一个 Markdown 笔记）。
    ///
    /// - Parameters:
    ///   - dest: vault 目录名（相对服务端导出根目录，不能带路径）。
    func exportToObsidian(scope: String, scopeID: String?, dest: String) {
        guard !isExportingVault else { return }
        isExportingVault = true
        exportMessage = nil
        exportErrorMessage = nil
        let client = exportClient
        DispatchQueue.global(qos: .userInitiated).async { [weak self] in
            do {
                let result = try client.exportObsidian(scope: scope, scopeID: scopeID, dest: dest)
                DispatchQueue.main.async {
                    self?.isExportingVault = false
                    let count = result.writtenFiles.count
                    // vault 目录就是第一个文件所在的目录（服务端把它关在导出根目录下面），
                    // 把它说清楚，用户才能直接拿这个目录去开 Obsidian。
                    let directory = result.writtenFiles.first.map { path -> String in
                        (path as NSString).deletingLastPathComponent
                    } ?? ""
                    self?.exportMessage = L10n.s("Exported ") + String(count) + L10n.s(" Markdown notes into the vault “")
                        + result.dest + L10n.s("”") + (directory.isEmpty ? "" : L10n.s(": ") + directory)
                    Logger.shared.log(
                        .info,
                        "memory.graph.exported",
                        L10n.s("Export relation graph to the Obsidian vault"),
                        fields: [
                            "subject": "cao-server",
                            "sink": result.sink,
                            "dest": result.dest,
                            "files": String(count)
                        ]
                    )
                }
            } catch {
                DispatchQueue.main.async {
                    self?.isExportingVault = false
                    self?.exportErrorMessage = CAOMemoryGraphExportClient.describe(error)
                    Logger.shared.log(
                        .error,
                        "memory.graph.export.failed",
                        L10n.s("Failed to export the relation graph to the Obsidian vault: ") + CAOMemoryGraphExportClient.describe(error),
                        fields: ["subject": "cao-server"]
                    )
                }
            }
        }
    }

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
            L10n.s("Draw the CAO memory relation graph"),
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
            L10n.s("Failed to read CAO memory relations: ") + (errorMessage ?? ""),
            fields: ["subject": "cao-server"]
        )
    }
}
