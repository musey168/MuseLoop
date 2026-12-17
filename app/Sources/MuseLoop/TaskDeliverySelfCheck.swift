import Foundation
import AppKit
import MuseLoopKit

/// 票 #19 的无界面自检：给 conductor 发任务。
///
/// 跑的是界面上真正那条路：
/// - TaskDeliveryModel（界面的数据源）读列表、挑 conductor；
/// - 用模型把任务送进 conductor 的终端；
/// - 盯着 session 列表，等 conductor 派出来的 worker 出现并带状态。
///
/// 从 worker 终端起 App 进程接不到窗口服务，所以这里不用窗口：
/// 真连接 + 真画面回显 + 真 worker 出现就是证据。
enum TaskDeliverySelfCheck {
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

        // 1. 建真 session，profile 挑一个像 conductor 的（supervisor 之类）。
        let client = CAOClient.fromEnvironment()
        let catalog = CAOAgentCatalogClient(client: client)
        guard let profile = conductorProfile(catalog: catalog),
              let provider = installedProvider(catalog: catalog) else {
            payload["stage"] = "profile"
            payload["error"] = "找不到可用的 conductor profile 或 provider"
            return Outcome(json: SelfCheckReport.terminalJSON(payload), passed: false)
        }
        let creator = CAOSessionCreator(client: client)
        let created: CAOCreatedSession
        do {
            created = try creator.create(
                CAOSessionCreateRequest(agentProfile: profile, provider: provider)
            )
        } catch {
            payload["stage"] = "create"
            payload["error"] = NewSessionModel.describe(error)
            return Outcome(json: SelfCheckReport.terminalJSON(payload), passed: false)
        }
        defer { deleteSession(client: client, sessionName: created.sessionName) }

        // 2. 走界面上的数据源。
        let model = TaskDeliveryModel()
        model.load()
        let loadDeadline = Date().addingTimeInterval(20)
        while Date() < loadDeadline, model.terminals.isEmpty {
            RunLoop.current.run(until: Date().addingTimeInterval(0.2))
        }
        model.selectedTerminalID = created.terminalID
        let marker = "MUSELOOP_APP_T19_" + String(created.terminalID.prefix(4))
        model.taskText = marker + " 请立刻用你的 assign 工具派一个 worker（用 developer profile）去读一下 /tmp 目录下的文件名，把结果回报给我，回报里带上这串标记。不要先问我问题，直接派活。"

        // 3. 发送。
        model.send()
        let sendDeadline = Date().addingTimeInterval(120)
        while Date() < sendDeadline, model.isSending {
            RunLoop.current.run(until: Date().addingTimeInterval(0.2))
        }

        guard let result = model.result else {
            payload["stage"] = "send"
            payload["error"] = "发送没有结果"
            return Outcome(json: SelfCheckReport.terminalJSON(payload), passed: false)
        }
        payload["conductor"] = created.terminalID
        payload["session"] = created.sessionName
        payload["taskMarker"] = marker
        payload["framesSent"] = result.framesSent
        payload["echoed"] = result.echoed
        payload["submitted"] = result.submitted
        payload["submittedEvidence"] = result.submittedEvidence
        payload["failureReason"] = result.failureReason ?? ""

        // 4. 等 conductor 派出来的 worker 出现。
        let workerDeadline = Date().addingTimeInterval(180)
        while Date() < workerDeadline, model.spawnedWorkers.isEmpty {
            RunLoop.current.run(until: Date().addingTimeInterval(0.5))
        }
        let workers = model.spawnedWorkers
        payload["workers"] = workers.map { worker -> [String: Any] in
            [
                "id": worker.id,
                "profile": worker.agentProfile,
                "status": worker.status.rawValue,
                "statusLabel": worker.status.displayName
            ]
        }

        let ok = result.succeeded
            && result.echoed
            && !workers.isEmpty
            && workers.contains { $0.status != .unknown }
        payload["ok"] = ok
        return Outcome(json: SelfCheckReport.terminalJSON(payload), passed: ok)
    }

    /// 像 conductor 的 profile 名。
    private static func conductorProfile(catalog: CAOAgentCatalogClient) -> String? {
        guard let profiles = try? catalog.fetchProfiles() else { return nil }
        let candidates = profiles.filter { $0.loadable }
        return candidates.first { CAOTaskDelivery.looksLikeConductor(profile: $0.name) }?.name
            ?? candidates.first?.name
    }

    /// 装好的 provider（优先 codex）。
    private static func installedProvider(catalog: CAOAgentCatalogClient) -> String? {
        guard let providers = try? catalog.fetchProviders() else { return nil }
        return providers.first { $0.name == "codex" && $0.installed }?.name
            ?? providers.first { $0.installed }?.name
    }

    /// 用完的 session 删掉，不给别人的 CAO 留垃圾。
    private static func deleteSession(client: CAOClient, sessionName: String) {
        guard !sessionName.isEmpty else { return }
        _ = try? client.request(method: "DELETE", path: "/sessions/" + sessionName)
    }
}
