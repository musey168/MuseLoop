import Foundation

/// 一次审批决定。
///
/// 批准与拒绝都记：CAO 后端只提供批准接口，没有拒绝接口，
/// 所以「谁拒绝了哪个计划」只能由 App 侧留痕。
public struct WorkflowApprovalDecision: Codable, Equatable, Sendable, Identifiable {
    /// 决定的种类。
    public enum Decision: String, Codable, Equatable, Sendable {
        /// 批准了，允许这个计划运行。
        case approved = "approved"
        /// 拒绝了，不允许这个计划运行。
        case rejected = "rejected"
    }

    /// 被决定的计划标识。
    public let planID: String
    /// 决定本身。
    public let decision: Decision
    /// 决定针对的 workflow 名。
    public let workflowName: String
    /// 决定的时间（ISO-8601 原文）。
    public let decidedAt: String
    /// 人的说明（拒绝原因等）。可以为空。
    public let note: String

    public var id: String { planID + ":" + decidedAt }

    public init(
        planID: String,
        decision: Decision,
        workflowName: String,
        decidedAt: String,
        note: String = ""
    ) {
        self.planID = planID
        self.decision = decision
        self.workflowName = workflowName
        self.decidedAt = decidedAt
        self.note = note
    }

    /// 决定的中文标签。
    public var decisionDisplayName: String {
        switch decision {
        case .approved: return "已批准"
        case .rejected: return "已拒绝"
        }
    }

    /// 建一条决定：时间取当前时刻（ISO-8601）。
    public static func make(
        planID: String,
        decision: Decision,
        workflowName: String,
        note: String = "",
        now: Date = Date()
    ) -> WorkflowApprovalDecision {
        WorkflowApprovalDecision(
            planID: planID,
            decision: decision,
            workflowName: workflowName,
            decidedAt: ISO8601DateFormatter().string(from: now),
            note: note
        )
    }
}

/// 审批决定的本地台账。
///
/// CAO 后端只提供「批准」，没有「拒绝」；被拒绝的计划也要有记录，
/// 所以决定写在本机一个 JSON 文件里（默认在 App 状态目录旁）。
///
/// 文件格式：{"decisions": [ ... ]}，最新的在最后。
/// 文件不存在或坏了就当没有记录，不让界面因此崩掉。
public struct WorkflowApprovalLedger: Sendable {
    /// 环境变量：改台账文件位置（检查与排障时用，隔离自己的状态）。
    public static let fileEnvironmentKey = "MUSELOOP_APPROVAL_LEDGER_FILE"
    /// 台账文件名。
    public static let fileName = "workflow-approvals.json"

    /// 台账文件路径。
    public let fileURL: URL

    /// 用环境变量或默认路径建台账。
    public init(
        fileURL: URL? = nil,
        environment: [String: String] = ProcessInfo.processInfo.environment
    ) {
        if let fileURL {
            self.fileURL = fileURL
        } else if let raw = environment[Self.fileEnvironmentKey], !raw.isEmpty {
            self.fileURL = URL(fileURLWithPath: raw)
        } else {
            self.fileURL = FileManager.default.homeDirectoryForCurrentUser
                .appendingPathComponent("Library/Application Support/MuseLoop", isDirectory: true)
                .appendingPathComponent(Self.fileName)
        }
    }

    /// 全部决定（按写入顺序，最新的在最后）。
    public func decisions() -> [WorkflowApprovalDecision] {
        guard let data = try? Data(contentsOf: fileURL),
              let object = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let rows = object["decisions"] as? [[String: Any]] else {
            return []
        }
        return rows.compactMap { row in
            guard let planID = row["plan_id"] as? String, !planID.isEmpty,
                  let rawDecision = row["decision"] as? String,
                  let decision = WorkflowApprovalDecision.Decision(rawValue: rawDecision) else {
                return nil
            }
            return WorkflowApprovalDecision(
                planID: planID,
                decision: decision,
                workflowName: row["workflow_name"] as? String ?? "",
                decidedAt: row["decided_at"] as? String ?? "",
                note: row["note"] as? String ?? ""
            )
        }
    }

    /// 某个计划最近一次决定。
    public func decision(forPlanID planID: String) -> WorkflowApprovalDecision? {
        decisions().last { $0.planID == planID }
    }

    /// 记一条决定。写文件失败就抛错：拒绝没记下来是不能装作记下了的。
    public func record(_ decision: WorkflowApprovalDecision) throws {
        var all = decisions()
        all.append(decision)
        let payload: [String: Any] = ["decisions": all.map(WorkflowApprovalLedger.encode)]
        let data = try JSONSerialization.data(withJSONObject: payload, options: [.prettyPrinted])
        let directory = fileURL.deletingLastPathComponent()
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        try data.write(to: fileURL, options: .atomic)
    }

    /// 一条决定写成 JSON 里的字典。
    private static func encode(_ decision: WorkflowApprovalDecision) -> [String: Any] {
        [
            "plan_id": decision.planID,
            "decision": decision.decision.rawValue,
            "workflow_name": decision.workflowName,
            "decided_at": decision.decidedAt,
            "note": decision.note
        ]
    }
}
