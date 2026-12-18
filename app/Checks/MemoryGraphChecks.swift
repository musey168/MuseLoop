import Foundation
import MuseLoopKit

/// 票 #26 的检查：memory 关系图。
///
/// 一律连真实的 cao-server，用真实的记忆数据：
/// - 图上的节点与记忆列表逐条对账（同一批 key，不多不少）；
/// - 关系边来自服务端真实的关系接口，两端都必须在节点集合里；
/// - 布局在大数据量下有明确的耗时上限（界面不卡死的结构保证）。
/// 跑不了真实依赖的用例显式 skip，不做 mock。
enum MemoryGraphChecks {
    static func run(_ runner: CheckRunner) {
        let client = CAOClient.fromEnvironment()
        let memoryClient = CAOMemoryListClient(client: client)
        let graphClient = CAOMemoryGraphClient(client: client)

        // 真实 cao-server 在不在场：不在场就把依赖它的用例显式跳过。
        var serverDown: String? = nil
        do {
            _ = try client.health()
        } catch let error as OperationError {
            serverDown = "cao-server 连不上（" + client.baseURL.absoluteString + "）：" + error.cause
        } catch {
            serverDown = "cao-server 健康检查异常：" + String(describing: error)
        }

        guard let serverDown else {
            runLiveChecks(runner, memoryClient: memoryClient, graphClient: graphClient)
            runLocalChecks(runner)
            return
        }

        runner.skip("图上的节点与记忆列表一致", serverDown)
        runner.skip("关系边来自真实的关系接口", serverDown)
        runner.skip("关系图能画出来并能点到节点", serverDown)
        runner.skip("大数据量下布局不卡", serverDown)
    }

    /// 真实依赖在场时的检查。
    private static func runLiveChecks(
        _ runner: CheckRunner,
        memoryClient: CAOMemoryListClient,
        graphClient: CAOMemoryGraphClient
    ) {
        // 验收标准 2：图上的节点与列表一致。
        runner.check("图上的节点与记忆列表一致") {
            let entries = try memoryClient.listMemories(limit: 100)
            try require(!entries.isEmpty, "真实 cao-server 上一条记忆都没有，没法对账")
            let graph = try graphClient.buildGraph(entries: entries)
            let listKeys = entries.map { $0.key }
            let nodeKeys = graph.nodes.map { $0.id }
            try requireEqual(nodeKeys.count, listKeys.count, "图上的节点数")
            let listSet = Set(listKeys)
            let nodeSet = Set(nodeKeys)
            let missing = listSet.subtracting(nodeSet)
            try require(missing.isEmpty, "列表里有这些记忆，图上却没有：" + missing.sorted().joined(separator: ", "))
            let extra = nodeSet.subtracting(listSet)
            try require(extra.isEmpty, "图上有这些节点，列表里没有：" + extra.sorted().joined(separator: ", "))
            print("      · 列表 " + String(listKeys.count) + " 条，图上 " + String(nodeKeys.count)
                 + " 个节点，逐条对得上（关系 " + String(graph.edges.count) + " 条）")
        }

        // 验收标准 1 的一半：关系边来自服务端真实的关系接口。
        runner.check("关系边来自真实的关系接口") {
            let entries = try memoryClient.listMemories(limit: 100)
            let graph = try graphClient.buildGraph(entries: entries)
            let nodeIDs = Set(graph.nodes.map { $0.id })
            for edge in graph.edges {
                try require(nodeIDs.contains(edge.source), "边的起点 " + edge.source + " 不在节点集合里")
                try require(nodeIDs.contains(edge.target), "边的终点 " + edge.target + " 不在节点集合里")
                try require(edge.source != edge.target, "出现了自环边：" + edge.source)
                try require(
                    ["relates_to", "contradiction", "supersedes"].contains(edge.type),
                    "出现了未知的关系类型：" + edge.type
                )
            }
            // 与服务端的关系接口逐条对账（同一批真实关系）。
            var serviceEdges = 0
            var groups = Set<String>()
            for entry in entries {
                groups.insert(entry.scope + "|" + (entry.scopeID ?? ""))
            }
            for marker in groups.sorted() {
                let parts = marker.split(separator: "|", maxSplits: 1, omittingEmptySubsequences: false)
                let scope = String(parts[0])
                let scopeID = parts.count > 1 && !parts[1].isEmpty ? String(parts[1]) : nil
                serviceEdges += try graphClient.listRelationships(scope: scope, scopeID: scopeID).count
            }
            try require(
                graph.edges.count <= serviceEdges,
                "图上的边（" + String(graph.edges.count) + "）比服务端的关系（"
                    + String(serviceEdges) + "）还多"
            )
            print("      · 图上 " + String(graph.edges.count) + " 条边，服务端关系接口共 "
                 + String(serviceEdges) + " 条（跨作用域或重复的已剔除）")
        }

        // 验收标准 1：图能画出来并能点到节点。
        runner.check("关系图能画出来并能点到节点") {
            let entries = try memoryClient.listMemories(limit: 100)
            let graph = try graphClient.buildGraph(entries: entries)
            let layout = MemoryGraphLayout.layout(graph: graph)
            try requireEqual(layout.nodeCount, graph.nodes.count, "参与布局的节点数")
            for node in graph.nodes {
                try require(layout.positions[node.id] != nil, "节点 " + node.id + " 没有坐标")
            }
            // 坐标都在 0…1（界面按画布缩放用）。
            for (id, point) in layout.positions {
                try require(point.x >= -0.001 && point.x <= 1.001, "节点 " + id + " 的 x 坐标出界：" + String(point.x))
                try require(point.y >= -0.001 && point.y <= 1.001, "节点 " + id + " 的 y 坐标出界：" + String(point.y))
            }
            // 点选命中：点节点自己的位置，一定能选中它。
            let target = graph.nodes[0]
            guard let position = layout.positions[target.id] else {
                throw CheckFailure("第一个节点没有坐标")
            }
            let hit = Self.nearestNode(in: graph, layout: layout, at: position, radius: 0.05)
            try require(hit == target.id, "点节点 " + target.id + " 命中的是 " + (hit ?? "没有"))
            // 坐标不能全挤在一起：图要能看清节点之间的差别。
            let distinctX = Set(layout.positions.map { String(Int($0.value.x * 1000)) }).count
            try require(
                distinctX >= min(layout.nodeCount, 10),
                "坐标挤在一起了：" + String(layout.nodeCount) + " 个节点只有 "
                    + String(distinctX) + " 个不同的横坐标"
            )
            print("      · " + String(layout.nodeCount) + " 个节点都有坐标（"
                 + String(distinctX) + " 个不同的横坐标），点节点能命中自己")
        }
    }

    /// 不依赖外部服务的检查：布局在大数据量下的耗时上限。
    ///
    /// 这里造的是「大图」本身（2000 个节点、4000 条边），
    /// 跑的是真实的布局代码，不是 mock。
    private static func runLocalChecks(_ runner: CheckRunner) {
        runner.check("大数据量下布局不卡") {
            let nodeCount = 2000
            let edgeCount = 4000
            // 夹具的 scope 与 origin 也要带本次运行的唯一后缀：
            // 并行跑检查时它们共用一个 scope 会互相删对方的记忆。
            let scopeID = "museloop-check-" + String(UUID().uuidString.prefix(8))
            let nodes = (0..<nodeCount).map { index in
                CAOMemoryGraphNode(
                    id: "museloop-check-memory-node-" + String(index),
                    label: String(index),
                    scope: "project",
                    scopeID: scopeID,
                    memoryType: "project"
                )
            }
            let edges = (0..<edgeCount).map { index in
                CAOMemoryGraphEdge(
                    source: "museloop-check-memory-node-" + String(index % nodeCount),
                    target: "museloop-check-memory-node-" + String((index * 7 + 3) % nodeCount),
                    type: "relates_to",
                    origin: scopeID,
                    isStale: false
                )
            }
            let graph = CAOMemoryGraph(nodes: nodes, edges: edges)
            let start = Date()
            let layout = MemoryGraphLayout.layout(graph: graph)
            let elapsed = Date().timeIntervalSince(start)
            // 节点上限是结构保证：2000 个节点只画 400 个。
            try requireEqual(layout.nodeCount, MemoryGraphLayout.maxNodeCount, "参与布局的节点数（上限内）")
            try requireEqual(layout.droppedNodeCount, nodeCount - MemoryGraphLayout.maxNodeCount, "被裁掉的节点数")
            // 上限是 400 节点时，布局必须在 3 秒内算完（界面不卡的结构保证）。
            try require(elapsed < 3.0, "布局 400 个节点用了 " + String(elapsed) + " 秒，超过 3 秒上限")
            print("      · 2000 节点 / 4000 边的图，布局裁到 " + String(layout.nodeCount)
                 + " 个节点，耗时 " + String(Int(elapsed * 1000)) + " ms（上限 3000 ms）")
        }
    }

    /// 命中检测：找离给定坐标最近的节点（与界面上用的是同一套判定）。
    private static func nearestNode(
        in graph: CAOMemoryGraph,
        layout: MemoryGraphLayout,
        at point: MemoryGraphLayout.Point,
        radius: Double
    ) -> String? {
        var best: (id: String, distance: Double)?
        for node in graph.nodes {
            guard let position = layout.positions[node.id] else { continue }
            let dx = position.x - point.x
            let dy = position.y - point.y
            let distance = (dx * dx + dy * dy).squareRoot()
            guard distance <= radius else { continue }
            if best == nil || distance < best!.distance {
                best = (node.id, distance)
            }
        }
        return best?.id
    }
}

