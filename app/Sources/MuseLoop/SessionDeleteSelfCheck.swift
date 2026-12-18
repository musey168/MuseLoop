import Foundation
import MuseLoopKit

/// B8 的自检：真跑一遍界面上的「删除 session」与「改单个 agent 描述」。
///
/// 走的是界面上那个数据源（SessionListModel），不是另写一条路：
/// 建一个夹具 session → 刷新列表看得见它 → 改一次描述读回一致 → 真删 → 列表里没有了。
/// 用完把夹具删掉，不给别人的 CAO 留垃圾。
enum SessionDeleteSelfCheck {
    /// 自检结果：JSON 文本 + 是否成功。
    struct Summary {
        let json: String
        let succeeded: Bool
    }

    @MainActor
    static func run() -> Summary {
        let client = CAOClient.fromEnvironment()
        let catalog = CAOAgentCatalogClient(client: client)
        let creator = CAOSessionCreator(client: client)
        let sessionName = "museloop-app-ticket06-" + String(UUID().uuidString.prefix(8).lowercased())

        var created: CAOCreatedSession?
        do {
            let profiles = try catalog.fetchProfiles()
            guard let profile = profiles.first(where: { $0.loadable }) ?? profiles.first else {
                return failure("没有可用 profile")
            }
            guard let provider = try catalog.fetchProviders().first(where: { $0.installed }) else {
                return failure("本机没有装好的 provider")
            }
            let detail = try catalog.fetchProfileDetail(name: profile.name)
            created = try creator.create(
                CAOSessionCreateRequest(
                    agentProfile: profile.name,
                    provider: provider.name,
                    model: detail.model,
                    sessionName: sessionName
                )
            )
        } catch {
            return failure(SessionListModel.describe(error))
        }
        guard let created else {
            return failure("没建出夹具 session")
        }

        // 界面上的那个数据源：刷新后要看得见夹具 session 与它的 terminal。
        let model = SessionListModel()
        model.refresh()
        if !waitUntil(timeout: 30, { !model.isLoading }) {
            return failure("刷新列表超时")
        }
        let visible = model.snapshot?.sessions.contains { $0.name == created.sessionName } ?? false
        guard visible else {
            return failure("列表里没看见刚建的 session " + created.sessionName)
        }
        let plan = SessionDeletePlan(
            sessionName: created.sessionName,
            terminals: model.displayTerminals(inSession: created.sessionName).map { $0.caoTerminal }
        )

        // 改一次描述（走模型），读回一致。
        let text = "票 06 自检 " + String(UUID().uuidString.prefix(6).lowercased())
        model.updateDescription(terminalID: created.terminalID, description: text)
        if !waitUntil(timeout: 30, { model.actionMessage != nil || model.descriptionErrorMessage != nil }) {
            return failure("改描述超时")
        }
        if let failureMessage = model.descriptionErrorMessage {
            return failure(failureMessage)
        }
        let readBack = model.snapshot?.terminals.first { $0.id == created.terminalID }?.description ?? ""
        guard readBack == text else {
            return failure("描述读回来不一致：" + readBack)
        }

        // 真删（走模型）。删完列表里不该再有它。
        model.deleteSession(name: created.sessionName)
        if !waitUntil(timeout: 60, { model.deletingSessionName == nil && model.actionMessage != nil }) {
            return failure("删除超时")
        }
        if let failureMessage = model.actionErrorMessage {
            return failure(failureMessage)
        }
        model.refresh()
        if !waitUntil(timeout: 30, { !model.isLoading }) {
            return failure("删完刷新超时")
        }
        let stillThere = model.snapshot?.sessions.contains { $0.name == created.sessionName } ?? false

        let payload: [String: Any] = [
            "session": created.sessionName,
            "terminalId": created.terminalID,
            "deletePlanTerminals": plan.terminalIDs,
            "deletePlanWarning": plan.warningText,
            "description": readBack,
            "descriptionMatches": readBack == text,
            "actionMessage": model.actionMessage ?? "",
            "stillInListAfterDelete": stillThere,
            "succeeded": !stillThere && readBack == text
        ]
        return Summary(json: jsonText(payload), succeeded: !stillThere && readBack == text)
    }

    /// 跑主循环，直到条件成立或超时。
    private static func waitUntil(timeout: TimeInterval, _ condition: () -> Bool) -> Bool {
        let deadline = Date().addingTimeInterval(timeout)
        while Date() < deadline {
            if condition() { return true }
            RunLoop.current.run(until: Date().addingTimeInterval(0.2))
        }
        return condition()
    }

    /// 失败结果。
    private static func failure(_ message: String) -> Summary {
        Summary(json: jsonText(["error": message]), succeeded: false)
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
