import Foundation
import Darwin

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
        guard let data = try? readLocked() else { return [] }
        return WorkflowApprovalLedger.parse(data)
    }

    /// 某个计划最近一次决定。
    public func decision(forPlanID planID: String) -> WorkflowApprovalDecision? {
        decisions().last { $0.planID == planID }
    }

    /// 记一条决定。写文件失败就抛错：拒绝没记下来是不能装作记下了的。
    ///
    /// 票 #48：「读旧内容—加一条—写回去」这一整段必须锁住同一个文件。
    /// 不锁的话两次写撞在一起，后写的那份会把先写的那份覆盖掉：
    /// 「拒绝过这个计划」这件事就凭空没了（静默失败）。
    public func record(_ decision: WorkflowApprovalDecision) throws {
        let directory = fileURL.deletingLastPathComponent()
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        let fd = try openLocked()
        defer { close(fd) }
        var all = WorkflowApprovalLedger.parse(WorkflowApprovalLedger.readAll(fd))
        all.append(decision)
        let payload: [String: Any] = ["decisions": all.map(WorkflowApprovalLedger.encode)]
        let data = try JSONSerialization.data(withJSONObject: payload, options: [.prettyPrinted])
        _ = ftruncate(fd, 0)
        _ = lseek(fd, 0, SEEK_SET)
        try WorkflowApprovalLedger.writeAll(fd, data)
    }

    // MARK: - 内部实现

    /// 读台账文件。读的时候也上锁：不然可能读到别人写了一半的文件。
    private func readLocked() throws -> Data {
        guard FileManager.default.fileExists(atPath: fileURL.path) else { return Data() }
        let fd = open(fileURL.path, O_RDONLY)
        guard fd >= 0 else {
            throw OperationError(
                location: "审批台账 " + fileURL.path,
                usage: "台账文件要在本机可读",
                nextStep: "检查目录权限后重试",
                cause: "打不开台账文件：" + String(cString: strerror(errno))
            )
        }
        defer { close(fd) }
        while flock(fd, LOCK_SH) != 0 {
            if errno == EINTR { continue }
            throw OperationError(
                location: "审批台账 " + fileURL.path,
                usage: "台账文件要在本机可读",
                nextStep: "检查目录权限后重试",
                cause: "锁不住台账文件：" + String(cString: strerror(errno))
            )
        }
        return WorkflowApprovalLedger.readAll(fd)
    }

    /// 打开台账文件并加写锁（锁到关掉句柄为止）。
    private func openLocked() throws -> Int32 {
        let fd = open(fileURL.path, O_RDWR | O_CREAT, 0o644)
        guard fd >= 0 else {
            throw OperationError(
                location: "审批台账 " + fileURL.path,
                usage: "台账文件要在本机可写",
                nextStep: "检查目录权限后重试",
                cause: "打不开台账文件：" + String(cString: strerror(errno))
            )
        }
        while flock(fd, LOCK_EX) != 0 {
            if errno == EINTR { continue }
            let reason = String(cString: strerror(errno))
            close(fd)
            throw OperationError(
                location: "审批台账 " + fileURL.path,
                usage: "台账文件要在本机可写",
                nextStep: "检查目录权限后重试",
                cause: "锁不住台账文件：" + reason
            )
        }
        return fd
    }

    /// 把一个文件描述符里的内容全部读出来。
    private static func readAll(_ fd: Int32) -> Data {
        var data = Data()
        let capacity = 8192
        var buffer = [UInt8](repeating: 0, count: capacity)
        while true {
            let count = buffer.withUnsafeMutableBytes { pointer in
                Darwin.read(fd, pointer.baseAddress, capacity)
            }
            if count <= 0 { break }
            data.append(buffer, count: count)
        }
        return data
    }

    /// 把数据全部写进一个文件描述符。
    private static func writeAll(_ fd: Int32, _ data: Data) throws {
        try data.withUnsafeBytes { pointer in
            guard let base = pointer.baseAddress else { return }
            var offset = 0
            while offset < pointer.count {
                let written = Darwin.write(fd, base.advanced(by: offset), pointer.count - offset)
                if written <= 0 {
                    throw OperationError(
                        location: "审批台账 " + URL(fileURLWithPath: "/").path,
                        usage: "台账文件要在本机可写",
                        nextStep: "检查磁盘空间与目录权限后重试",
                        cause: "写台账文件失败"
                    )
                }
                offset += written
            }
        }
    }

    /// 解析台账文件的内容。坏掉就当没有记录，不让界面因此崩掉。
    private static func parse(_ data: Data) -> [WorkflowApprovalDecision] {
        guard !data.isEmpty,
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
