import Foundation
import MuseLoopKit

/// 票 #26 的自检：无界面真跑一遍 memory 关系图。
///
/// 一律连真实的 cao-server，用真实记忆数据：
/// 读列表 → 读关系 → 拼图 → 算布局 → 点一个节点读正文。
enum MemoryGraphSelfCheck {
    /// 自检结果：JSON 文本 + 是否成功。
    struct Summary {
        let json: String
        let succeeded: Bool
    }

    /// 走 Backend 的客户端真跑一遍：拼图、布局、点节点读正文。
    static func run() -> Summary {
        let memoryClient = CAOMemoryListClient()
        let graphClient = CAOMemoryGraphClient()
        do {
            let entries = try memoryClient.listMemories(limit: 100)
            guard !entries.isEmpty else {
                return Summary(json: jsonText(["error": "真实 cao-server 上一条记忆都没有"]), succeeded: false)
            }
            let graph = try graphClient.buildGraph(entries: entries)
            let layout = MemoryGraphLayout.layout(graph: graph)
            // 点第一个节点，读它的正文（真读）。
            var detailKey = ""
            var detailBytes = 0
            if let first = graph.nodes.first {
                let detail = try memoryClient.memoryDetail(
                    key: first.id,
                    scope: first.scope,
                    scopeID: first.scopeID
                )
                detailKey = first.id
                detailBytes = detail.content.count
            }
            let payload: [String: Any] = [
                "listCount": entries.count,
                "nodeCount": graph.nodes.count,
                "edgeCount": graph.edges.count,
                "droppedEdgeCount": graph.droppedEdgeCount,
                "scopeErrors": graph.scopeErrors,
                "layoutNodeCount": layout.nodeCount,
                "layoutDroppedNodeCount": layout.droppedNodeCount,
                "layoutMilliseconds": Int(layout.elapsedMilliseconds.rounded()),
                "nodeKeys": graph.nodes.map { $0.id },
                "edgePairs": graph.edges.map { [$0.source, $0.target, $0.type] },
                "selectedNode": detailKey,
                "selectedContentBytes": detailBytes
            ]
            return Summary(json: jsonText(payload), succeeded: true)
        } catch {
            return Summary(json: jsonText(["error": describe(error)]), succeeded: false)
        }
    }

    /// 走界面上的那个数据源（MemoryGraphModel）跑一遍。
    @MainActor
    static func runThroughModel() -> Summary {
        let model = MemoryGraphModel()
        let entries: [CAOMemorySummary]
        do {
            entries = try CAOMemoryListClient().listMemories(limit: 100)
        } catch {
            return Summary(json: jsonText(["error": describe(error)]), succeeded: false)
        }
        model.reload(entries: entries)
        let deadline = Date().addingTimeInterval(30)
        while Date() < deadline, model.isLoading {
            RunLoop.current.run(until: Date().addingTimeInterval(0.2))
        }
        guard model.errorMessage == nil, !model.nodes.isEmpty else {
            return Summary(
                json: jsonText(["error": model.errorMessage ?? "没有读到记忆，图是空的"]),
                succeeded: false
            )
        }
        // 点一个节点：正文要能读出来。
        let target = model.nodes[0]
        model.select(nodeID: target.id)
        let detailDeadline = Date().addingTimeInterval(20)
        while Date() < detailDeadline, model.selectedDetail == nil, model.detailErrorMessage == nil {
            RunLoop.current.run(until: Date().addingTimeInterval(0.2))
        }
        let payload: [String: Any] = [
            "state": "loaded",
            "listCount": entries.count,
            "nodeCount": model.nodes.count,
            "edgeCount": model.edges.count,
            "droppedEdgeCount": model.droppedEdgeCount,
            "layoutNodeCount": model.layout.nodeCount,
            "layoutDroppedNodeCount": model.layout.droppedNodeCount,
            "layoutMilliseconds": Int(model.layout.elapsedMilliseconds.rounded()),
            "selectedNode": target.id,
            "selectedContentBytes": model.selectedDetail?.content.count ?? 0,
            "selectedError": model.detailErrorMessage ?? ""
        ]
        return Summary(json: jsonText(payload), succeeded: model.detailErrorMessage == nil)
    }

    /// 把错误翻成人话。
    private static func describe(_ error: Error) -> String {
        if let caoError = error as? CAOError { return caoError.description }
        if let operationError = error as? OperationError { return operationError.description }
        return String(describing: error)
    }

    /// JSON 序列化。
    private static func jsonText(_ payload: [String: Any]) -> String {
        guard let data = try? JSONSerialization.data(withJSONObject: payload, options: [.prettyPrinted, .sortedKeys]),
              let text = String(data: data, encoding: .utf8) else {
            return "{}"
        }
        return text
    }
}

