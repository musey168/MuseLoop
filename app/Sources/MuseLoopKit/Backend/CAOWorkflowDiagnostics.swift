import Foundation

/// 诊断包里的一个步骤结果（CAO 的 StepOutcome）。
///
/// 只有状态与结构化失败种类，没有自由文本。
public struct CAODiagnosticStepOutcome: Equatable, Sendable, Identifiable {
    /// 步骤标识。
    public let stepID: String
    /// 步骤状态。
    public let state: String
    /// 失败种类。
    public let errorKind: String?

    public var id: String { stepID }

    public init(stepID: String, state: String, errorKind: String? = nil) {
        self.stepID = stepID
        self.state = state
        self.errorKind = errorKind
    }

    /// 从 CAO 的 StepOutcome 解析。缺 step_id 的不算一条。
    public init?(json: [String: Any]) {
        let stepID = json["step_id"] as? String ?? ""
        guard !stepID.isEmpty else { return nil }
        self.init(
            stepID: stepID,
            state: json["state"] as? String ?? "unknown",
            errorKind: json["error_kind"] as? String
        )
    }

    /// 状态的中文标签。认不出的原值按原文显示，不猜。
    public var stateDisplayName: String {
        switch state.lowercased() {
        case "pending": return "排队中"
        case "running": return "执行中"
        case "completed": return "已完成"
        case "completed_unvalidated": return "已完成（未校验）"
        case "failed": return "失败"
        case "skipped": return "已跳过"
        default: return state
        }
    }
}

/// 诊断包里的环境信息（CAO 的 BundleEnvironment）。
public struct CAODiagnosticEnvironment: Equatable, Sendable {
    /// 这次运行用到的 provider。
    public let providers: [String]
    /// 这次运行用到的 profile。
    public let agentProfiles: [String]
    /// 这次运行用到的 engine。
    public let engines: [String]

    public init(providers: [String] = [], agentProfiles: [String] = [], engines: [String] = []) {
        self.providers = providers
        self.agentProfiles = agentProfiles
        self.engines = engines
    }

    /// 从 CAO 的 BundleEnvironment 解析。缺了就当空。
    public init(json: [String: Any]) {
        self.init(
            providers: (json["providers"] as? [String]) ?? [],
            agentProfiles: (json["agent_profiles"] as? [String]) ?? [],
            engines: (json["engines"] as? [String]) ?? []
        )
    }

    /// 有没有记录到环境信息。
    public var isEmpty: Bool {
        providers.isEmpty && agentProfiles.isEmpty && engines.isEmpty
    }
}

/// 诊断包里的产物引用（CAO 的 BundleReferences）。
///
/// 只有引用，没有正文。
public struct CAODiagnosticReferences: Equatable, Sendable {
    /// 终端日志的引用个数（正文不在包里）。
    public let terminalCount: Int
    /// 产物引用列表。
    public let artifacts: [String]

    public init(terminalCount: Int = 0, artifacts: [String] = []) {
        self.terminalCount = terminalCount
        self.artifacts = artifacts
    }

    /// 从 CAO 的 BundleReferences 解析。缺了就当空。
    public init(json: [String: Any]) {
        let terminals = json["terminals"] as? [[String: Any]] ?? []
        self.init(
            terminalCount: terminals.count,
            artifacts: (json["artifacts"] as? [String]) ?? []
        )
    }
}

/// 诊断包里的一段输出摘录（CAO 的 BundleExcerpt）。
///
/// 只有开了输出采集时才有；摘录是限长的，不是脱敏。
public struct CAODiagnosticExcerpt: Equatable, Sendable, Identifiable {
    /// 步骤标识。
    public let stepID: String
    /// 摘录正文。
    public let excerpt: String

    public var id: String { stepID }

    public init(stepID: String, excerpt: String) {
        self.stepID = stepID
        self.excerpt = excerpt
    }

    /// 从 CAO 的 BundleExcerpt 解析。缺 step_id 的不算一段。
    public init?(json: [String: Any]) {
        let stepID = json["step_id"] as? String ?? ""
        guard !stepID.isEmpty else { return nil }
        self.init(stepID: stepID, excerpt: json["excerpt"] as? String ?? "")
    }
}

/// 一次运行的诊断包（CAO 的 DiagnosticBundle）。
///
/// 这是「导出诊断包」的读模型：spec 标识与内容哈希、输入、事件时间线与缺口、
/// 步骤结果、环境信息、终端与产物引用、以及（开了采集时）输出摘录。
public struct CAODiagnosticBundle: Equatable, Sendable {
    /// 跑的是哪个 workflow（spec 标识）。
    public let specID: String
    /// spec 快照的内容哈希。
    public let specContentHash: String
    /// 输入原文（服务端限长整理过，不是脱敏）。
    public let inputs: String
    /// 事件条数。
    public let eventCount: Int
    /// 事件缺口条数。
    public let gapCount: Int
    /// 每一步的结果。
    public let stepOutcomes: [CAODiagnosticStepOutcome]
    /// 环境信息。
    public let environment: CAODiagnosticEnvironment
    /// 终端与产物引用。
    public let references: CAODiagnosticReferences
    /// 输出摘录。
    public let excerpts: [CAODiagnosticExcerpt]
    /// 服务端有没有开输出采集（决定摘录是不是空的）。
    public let captureEnabled: Bool
    /// 服务端返回的原始正文（导出时原样落盘）。
    public let rawJSON: String

    public init(
        specID: String,
        specContentHash: String,
        inputs: String,
        eventCount: Int,
        gapCount: Int,
        stepOutcomes: [CAODiagnosticStepOutcome] = [],
        environment: CAODiagnosticEnvironment = CAODiagnosticEnvironment(),
        references: CAODiagnosticReferences = CAODiagnosticReferences(),
        excerpts: [CAODiagnosticExcerpt] = [],
        captureEnabled: Bool = false,
        rawJSON: String = ""
    ) {
        self.specID = specID
        self.specContentHash = specContentHash
        self.inputs = inputs
        self.eventCount = eventCount
        self.gapCount = gapCount
        self.stepOutcomes = stepOutcomes
        self.environment = environment
        self.references = references
        self.excerpts = excerpts
        self.captureEnabled = captureEnabled
        self.rawJSON = rawJSON
    }

    /// 从 CAO 的 DiagnosticBundle 解析。缺 spec_id 的不算一个诊断包。
    public init?(json: [String: Any], rawJSON: String = "") {
        let specID = json["spec_id"] as? String ?? ""
        guard !specID.isEmpty else { return nil }
        let outcomeRows = json["step_outcomes"] as? [[String: Any]] ?? []
        let excerptRows = json["excerpts"] as? [[String: Any]] ?? []
        self.init(
            specID: specID,
            specContentHash: json["spec_content_hash"] as? String ?? "",
            inputs: json["inputs"] as? String ?? "",
            eventCount: (json["events"] as? [[String: Any]])?.count ?? 0,
            gapCount: (json["gaps"] as? [[String: Any]])?.count ?? 0,
            stepOutcomes: outcomeRows.compactMap { CAODiagnosticStepOutcome(json: $0) },
            environment: CAODiagnosticEnvironment(json: json["environment"] as? [String: Any] ?? [:]),
            references: CAODiagnosticReferences(json: json["references"] as? [String: Any] ?? [:]),
            excerpts: excerptRows.compactMap { CAODiagnosticExcerpt(json: $0) },
            captureEnabled: json["capture_enabled"] as? Bool ?? false,
            rawJSON: rawJSON
        )
    }

    /// 摘录有没有内容。
    public var hasExcerpts: Bool {
        !excerpts.isEmpty
    }
}

/// 读一次运行的诊断包：GET /workflows/runs/{run_id}/diagnostics。
///
/// 复用票 #9 的 CAOClient：所有 HTTP 都走 CAOTransport 这一个出口。
public struct CAOWorkflowDiagnosticsClient {
    /// 底层 CAO 客户端。
    public let client: CAOClient

    public init(client: CAOClient = CAOClient.fromEnvironment()) {
        self.client = client
    }

    /// 读一次运行的诊断包。
    public func fetchDiagnostics(runID: String) throws -> CAODiagnosticBundle {
        let id = runID.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !id.isEmpty else {
            throw OperationError(
                location: "CAO 诊断包 GET /workflows/runs/{run_id}/diagnostics",
                usage: "GET /workflows/runs/{run_id}/diagnostics 需要一个运行标识",
                nextStep: "在运行列表里点某个运行的「详情」再试",
                cause: "没有选中运行"
            )
        }
        let url = try runURL(runID: id)
        let result = try client.request(method: "GET", url: url)
        guard let object = result.jsonObject,
              let bundle = CAODiagnosticBundle(json: object, rawJSON: result.text) else {
            throw OperationError(
                location: "CAO 诊断包 GET " + url.absoluteString,
                usage: "GET /workflows/runs/{run_id}/diagnostics 返回 DiagnosticBundle：{spec_id, spec_content_hash, inputs, events, step_outcomes, environment, references}",
                nextStep: "确认 cao-server 正常，再点导出重试",
                cause: "响应正文里没有可解析的诊断包：" + String(result.text.prefix(200))
            )
        }
        return bundle
    }

    // MARK: - 内部实现

    /// 一次运行的地址。名字做百分号编码，避免路径被截断。
    private func runURL(runID: String) throws -> URL {
        guard let encoded = runID.addingPercentEncoding(
            withAllowedCharacters: .alphanumerics.union(CharacterSet(charactersIn: "-._~"))
        ) else {
            throw OperationError(
                location: "CAO 诊断包 GET /workflows/runs/{run_id}/diagnostics",
                usage: "运行标识只含字母数字与 -._~",
                nextStep: "换一个运行再试",
                cause: "运行标识编不出合法地址：" + runID
            )
        }
        return client.url(for: "/workflows/runs/" + encoded + "/diagnostics")
    }
}

// 里面只有一个不可变的 CAOClient，可以跨线程用。
extension CAOWorkflowDiagnosticsClient: Sendable {}

/// 把诊断包写成文件（导出）。
///
/// 落盘的是服务端给的原始正文：服务端已经限长整理过，这里不再改内容。
public enum CAODiagnosticsExporter {
    /// 诊断包的文件名。
    public static func fileName(runID: String) -> String {
        let safe = runID.addingPercentEncoding(
            withAllowedCharacters: .alphanumerics.union(CharacterSet(charactersIn: "-._~"))
        ) ?? "run"
        return "diagnostics-" + safe + ".json"
    }

    /// 把诊断包写进指定目录，返回写好的文件地址。
    ///
    /// - Parameters:
    ///   - bundle: 服务端给的诊断包。
    ///   - runID: 运行标识（决定文件名）。
    ///   - directory: 目标目录（不存在就建）。
    public static func export(bundle: CAODiagnosticBundle, runID: String, to directory: URL) throws -> URL {
        let target = directory.appendingPathComponent(fileName(runID: runID))
        return try write(bundle: bundle, runID: runID, toFile: target)
    }

    /// 把诊断包写进指定文件，返回写好的文件地址。
    ///
    /// 落盘的是服务端给的原始正文：服务端已经限长整理过，这里不再改内容。
    ///
    /// - Parameters:
    ///   - bundle: 服务端给的诊断包。
    ///   - runID: 运行标识（只用于文件名兜底与日志）。
    ///   - fileURL: 目标文件（父目录不存在就建）。
    public static func write(bundle: CAODiagnosticBundle, runID: String, toFile fileURL: URL) throws -> URL {
        let body = bundle.rawJSON.isEmpty ? "{}" : bundle.rawJSON
        guard let data = body.data(using: .utf8) else {
            throw OperationError(
                location: "导出诊断包",
                usage: "诊断包正文要能编成 UTF-8 文本",
                nextStep: "重新导出一次",
                cause: "诊断包正文编不出 UTF-8"
            )
        }
        let directory = fileURL.deletingLastPathComponent()
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        try data.write(to: fileURL, options: .atomic)
        return fileURL
    }
}

