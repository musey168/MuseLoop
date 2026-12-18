import Foundation
import AppKit
import MuseLoopKit

/// 票 #52 B1 的无界面自检：系统页的只读 health 面板。
///
/// 跑两段：
/// 1. 真的 cao-server：GET /health 的逐组件结果要能摆出来；
/// 2. 没人听的端口：面板要给出明确的原因与下一步，不空白。
enum HealthCardSelfCheck {
    /// 自检结果。
    struct Outcome {
        /// 打印用的 JSON。
        var json: String
        /// 有没有全过。
        var passed: Bool
    }

    /// 跑一遍。
    @MainActor
    static func run() -> Outcome {
        var payload: [String: Any] = ["ok": false]

        // 1. 真的 cao-server。
        let client = CAOClient.fromEnvironment()
        let model = HealthPanelModel(client: client)
        model.refresh()
        wait(timeout: 20) { model.state == .loading }
        payload["endpoint"] = client.url(for: "/health").absoluteString
        switch model.state {
        case .loaded(let health):
            let components = CAOHealthProbe.components(of: health)
            payload["status"] = health.status
            payload["version"] = health.version
            payload["terminalBackend"] = health.terminalBackend
            payload["components"] = components.map { ["name": $0.name, "state": $0.state.displayLabel] }
            payload["componentCount"] = components.count
            // 断言：面板要把逐组件结果摆出来，不能是空的。
            if components.isEmpty {
                payload["stage"] = "live"
                payload["error"] = "健康检查里没有组件，面板摆不出逐组件结果"
                return Outcome(json: SelfCheckReport.terminalJSON(payload), passed: false)
            }
            if health.version.isEmpty {
                payload["stage"] = "live"
                payload["error"] = "健康检查里没有版本号"
                return Outcome(json: SelfCheckReport.terminalJSON(payload), passed: false)
            }
        case .failed(let message):
            payload["stage"] = "live"
            payload["error"] = message
            return Outcome(json: SelfCheckReport.terminalJSON(payload), passed: false)
        default:
            payload["stage"] = "live"
            payload["error"] = "health 面板没有给出结果"
            return Outcome(json: SelfCheckReport.terminalJSON(payload), passed: false)
        }

        // 2. 没人听的端口：必须说清原因与下一步。
        guard let port = LoopbackPorts.unusedPort() else {
            payload["stage"] = "deadport"
            payload["error"] = "拿不到一个没人听的本机端口"
            return Outcome(json: SelfCheckReport.terminalJSON(payload), passed: false)
        }
        let deadURL = URL(string: "http://127.0.0.1:" + String(port))!
        let deadModel = HealthPanelModel(client: CAOClient(baseURL: deadURL, timeout: 5))
        deadModel.refresh()
        wait(timeout: 20) { deadModel.state == .loading }
        guard let failure = deadModel.state.failureMessage else {
            payload["stage"] = "deadport"
            payload["error"] = "指向没人听的端口时，面板没有给出失败说明"
            return Outcome(json: SelfCheckReport.terminalJSON(payload), passed: false)
        }
        payload["deadPort"] = String(port)
        payload["deadPortMessage"] = failure
        payload["deadPortMessageChars"] = failure.count
        // 不绑死具体措辞：只要求「说了原因」并且「说了下一步」。
        payload["deadPortHasReason"] = failure.count > 0
        payload["deadPortHasNextStep"] = failure.contains("下一步")

        let ok = (payload["componentCount"] as? Int ?? 0) > 0
            && payload["deadPortHasReason"] as? Bool == true
            && payload["deadPortHasNextStep"] as? Bool == true
        payload["ok"] = ok
        return Outcome(json: SelfCheckReport.terminalJSON(payload), passed: ok)
    }

    /// 等条件成立（跑主线程队列里的异步结果）。
    private static func wait(timeout: TimeInterval, until condition: () -> Bool) {
        let deadline = Date().addingTimeInterval(timeout)
        while Date() < deadline, condition() {
            RunLoop.current.run(until: Date().addingTimeInterval(0.05))
        }
    }
}
