import Foundation
import MuseLoopKit

/// fleet 页自检：真读一次真实的 cao-server，把真实结果打印成 JSON。
///
/// 界面在 worker 终端里看不到（GUI 进程接不到窗口服务），所以用 App 进程自己跑：
/// 走界面上的那个数据源（FleetModel），把界面状态与每一行 worker 都打出来。
///
/// fleet 没部署时（cao-server 回 503）也算跑通了：那时界面状态是「读不到 fleet」
/// 并带着服务端自己的说明，这正是要验收的行为。
enum FleetSelfCheck {
    /// 自检结果：JSON 文本 + 是否成功。
    struct Summary {
        let json: String
        let succeeded: Bool
    }

    /// 无界面读一遍 fleet：走 CAOClient，打印概况与 worker 列表。
    static func run() -> Summary {
        let client = CAOFleetClient()
        do {
            let snapshot = try client.fetchSnapshot()
            return Summary(json: jsonText(payload(snapshot: snapshot, errorMessage: nil)), succeeded: true)
        } catch {
            let message = CAOFleetMessage.describe(error)
            return Summary(
                json: jsonText([
                    "state": "failed",
                    "error": message,
                    "statusCode": statusCode(error)
                ]),
                succeeded: false
            )
        }
    }

    /// 走界面上的那个数据源跑一遍（票 #11）。
    ///
    /// - Parameter includeSettled: true 时勾上「包含已结算的租约」，
    ///   读的是 GET /fleet/workers?all=true。
    @MainActor
    static func runThroughModel(includeSettled: Bool = false) -> Summary {
        let model = FleetModel()
        model.includeSettled = includeSettled
        model.refresh()
        wait(until: { !model.isLoading }, timeout: 20)

        var payload: [String: Any] = [
            "state": stateText(model.state),
            "error": model.errorMessage ?? "",
            "includeSettled": includeSettled
        ]
        if let snapshot = model.snapshot {
            payload["status"] = statusPayload(snapshot.status)
            payload["workers"] = workerPayload(snapshot.workers)
        } else {
            payload["status"] = NSNull()
            payload["workers"] = []
        }

        // 成功 = 界面落在一个明确的状态上：读到内容，或读到明确的错误说明。
        // 停在「还没读」这种含糊状态里才算失败。
        let definite: Bool
        switch model.state {
        case .loaded:
            definite = true
        case .failed(let message):
            definite = !message.isEmpty
        case .idle, .loading:
            definite = false
        }
        return Summary(json: jsonText(payload), succeeded: definite)
    }

    /// 等一个条件成立（最多 timeout 秒）。
    @MainActor
    private static func wait(until condition: () -> Bool, timeout: TimeInterval) {
        let deadline = Date().addingTimeInterval(timeout)
        while Date() < deadline {
            if condition() { return }
            RunLoop.current.run(until: Date().addingTimeInterval(0.2))
        }
    }

    /// 概况与列表一起打印。
    private static func payload(snapshot: CAOFleetSnapshot, errorMessage: String?) -> [String: Any] {
        [
            "state": "loaded",
            "error": errorMessage ?? "",
            "status": statusPayload(snapshot.status),
            "workers": workerPayload(snapshot.workers)
        ]
    }

    /// worker 列表。
    private static func workerPayload(_ workers: [CAOFleetWorker]) -> [[String: Any]] {
        workers.map { worker in
            [
                "worker_id": worker.workerID,
                "state": worker.state,
                "reason": worker.reason ?? "",
                "agent_profile": worker.agentProfile ?? "",
                "provider": worker.provider ?? "",
                "age_seconds": worker.ageSeconds ?? -1,
                "workload_present": worker.workloadPresent,
                "cleanup_pending": worker.cleanupPending,
                "lease_tracked": worker.leaseTracked
            ]
        }
    }

    /// fleet 概况。
    private static func statusPayload(_ status: CAOFleetStatus) -> [String: Any] {
        var states: [String: Int] = [:]
        for (key, value) in status.states { states[key] = value }
        return [
            "broker": status.broker,
            "live": status.live,
            "cleanup_pending": status.cleanupPending,
            "states": states
        ]
    }

    /// 界面状态的名字（调试用）。
    private static func stateText(_ state: CAOFleetState) -> String {
        switch state {
        case .idle: return "idle"
        case .loading: return "loading"
        case .failed: return "failed"
        case .loaded: return "loaded"
        }
    }

    /// 错误的状态码（传输层失败时没有状态码）。
    private static func statusCode(_ error: Error) -> Int {
        (error as? CAOError)?.statusCode ?? -1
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
