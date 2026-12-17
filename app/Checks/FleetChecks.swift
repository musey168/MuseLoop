import Foundation
import MuseLoopKit

/// 票 #11 的检查：fleet 概况与 worker 列表。
///
/// 一律连真实的 cao-server：真读 /fleet/status 与 /fleet/workers，
/// 不做 mock。本机没有部署 fleet 时（真实 cao-server 回 503），
/// 需要真 fleet 数据的用例标 @requires-live 显式跳过，
/// 而「接口不可用时给出明确错误」这条照样跑得通——那正是本机的真实情况。
enum FleetChecks {
    static func run(_ runner: CheckRunner) {
        let client = CAOClient.fromEnvironment()
        let fleetClient = CAOFleetClient(client: client)

        // 真实 cao-server 在不在场：不在场就把依赖它的用例显式跳过。
        var serverDown: String? = nil
        do {
            _ = try client.health()
        } catch let error as OperationError {
            serverDown = "cao-server 连不上（" + client.baseURL.absoluteString + "）：" + error.cause
        } catch {
            serverDown = "cao-server 健康检查异常：" + String(describing: error)
        }

        if let serverDown {
            runner.skip("fleet 概况与 worker 列表与真实 CAO 一致", serverDown)
            runner.skip("fleet 接口不可用时给出明确错误", serverDown)
        } else {
            // 真实读一次：接口通就走「数据一致」这条，不通就走「明确错误」那条。
            switch readFleet(fleetClient: fleetClient) {
            case .available:
                runner.check("fleet 概况与 worker 列表与真实 CAO 一致") {
                    try checkConsistentWithCAO(client: client, fleetClient: fleetClient)
                }
                runner.check("fleet 接口不可用时给出明确错误") {
                    try checkExplicitErrorWhenUnavailable(client: client)
                }
            case .unavailable(let reason):
                // 本机没部署 fleet 是真实情况，不是失败。
                runner.skip(
                    "fleet 概况与 worker 列表与真实 CAO 一致",
                    "本机没有部署 fleet（真实 cao-server 的 /fleet/status 不可用）：" + reason
                )
                runner.check("fleet 接口不可用时给出明确错误") {
                    try checkExplicitErrorWhenUnavailable(client: client)
                }
            }
        }

        runner.check("worker 列表的字段映射与 CAO 契约一致") {
            try checkFieldMapping()
        }
        runner.check("fleet 概况为空与读失败都有明确状态") {
            try checkStates()
        }
    }

    // MARK: - 读真实 fleet 的结果

    /// 读一次真实 fleet 的结果。
    private enum FleetRead {
        /// 接口通：拿到了概况与 worker 列表。
        case available
        /// 接口不通：带着服务端自己的说明。
        case unavailable(String)
    }

    /// 真读一次 fleet。接口不可用时不抛错，把服务端的话带出来。
    private static func readFleet(fleetClient: CAOFleetClient) -> FleetRead {
        do {
            _ = try fleetClient.fetchSnapshot()
            return .available
        } catch {
            return .unavailable(CAOFleetMessage.describe(error))
        }
    }

    // MARK: - 验收标准对应检查

    /// 验收标准 3：显示出来的 fleet 概况与 worker 列表与真实 CAO 的数据一致。
    ///
    /// 做法：同一台真实 cao-server 上，一边拿原始 JSON，一边用 App 的解析器，
    /// 逐个字段比对。App 自己改一个字都藏不住。
    private static func checkConsistentWithCAO(client: CAOClient, fleetClient: CAOFleetClient) throws {
        // 概况。
        let rawStatus = try rawGet(client, "/fleet/status")
        guard rawStatus.isSuccess,
              let rawStatusObject = try JSONSerialization.jsonObject(with: rawStatus.data) as? [String: Any] else {
            throw CheckFailure("GET /fleet/status 没有返回 JSON 对象")
        }
        let decodedStatus = try fleetClient.fetchStatus()
        try requireEqual(decodedStatus.broker, rawStatusObject["broker"] as? String ?? "", "fleet 概况的 broker")
        try requireEqual(decodedStatus.live, rawStatusObject["live"] as? Int ?? -1, "fleet 概况的 live")
        try requireEqual(
            decodedStatus.cleanupPending,
            rawStatusObject["cleanup_pending"] as? Int ?? -1,
            "fleet 概况的 cleanup_pending"
        )
        let rawStates = rawStatusObject["states"] as? [String: Any] ?? [:]
        var expectedStates: [String: Int] = [:]
        for (key, value) in rawStates {
            if let count = value as? Int { expectedStates[key] = count }
        }
        try requireEqual(decodedStatus.states, expectedStates, "fleet 概况的租约状态分布")

        // worker 列表：默认只列活着的 worker，与 CAO 的 GET /fleet/workers 一致。
        let live = try compareWorkers(client: client, fleetClient: fleetClient, query: [])
        // 带 all=true：连已结算的租约一起列出来（服务端会多给几行，字段里还有 null）。
        let all = try compareWorkers(
            client: client,
            fleetClient: fleetClient,
            query: [URLQueryItem(name: "all", value: "true")]
        )
        try require(all.count >= live.count, "勾上「包含已结算的租约」后行数反而变少了")
        print("      · 逐字段比对了概况与 " + String(live.count) + " 个活着的 worker、"
            + String(all.count) + " 个（含已结算）worker，全部与真实 CAO 一致")
    }

    /// 一份 worker 列表：原始 JSON 与 App 解析出来的结果逐字段比对。
    private static func compareWorkers(
        client: CAOClient,
        fleetClient: CAOFleetClient,
        query: [URLQueryItem]
    ) throws -> [CAOFleetWorker] {
        let rawWorkers = try rawGet(client, "/fleet/workers", query: query)
        guard rawWorkers.isSuccess,
              let rawWorkersObject = try JSONSerialization.jsonObject(with: rawWorkers.data) as? [String: Any],
              let rawRows = rawWorkersObject["workers"] as? [[String: Any]] else {
            throw CheckFailure("GET /fleet/workers 没有返回 workers 数组")
        }
        let includeSettled = query.contains { $0.name == "all" }
        let decodedWorkers = try fleetClient.fetchWorkers(includeSettled: includeSettled)
        try requireEqual(decodedWorkers.count, rawRows.count, "worker 列表的行数")
        for (index, row) in rawRows.enumerated() {
            let worker = decodedWorkers[index]
            try requireEqual(worker.workerID, row["worker_id"] as? String ?? "", "worker 标识")
            try requireEqual(worker.state, row["state"] as? String ?? "unknown", "worker 状态")
            try requireEqual(worker.reason, optionalString(row["reason"]), "worker 状态原因")
            try requireEqual(worker.agentProfile, optionalString(row["agent_profile"]), "worker 的 profile")
            try requireEqual(worker.provider, optionalString(row["provider"]), "worker 的 provider")
            try requireEqual(worker.ageSeconds, optionalInt(row["age_seconds"]), "worker 的租约年龄")
            try requireEqual(worker.workloadPresent, row["workload_present"] as? Bool ?? false, "worker 有没有负载")
            try requireEqual(worker.cleanupPending, row["cleanup_pending"] as? Bool ?? false, "worker 要不要清理")
            try requireEqual(worker.leaseTracked, row["lease_tracked"] as? Bool ?? false, "worker 的租约有没有被记账")
        }
        return decodedWorkers
    }

    /// 验收标准 2：fleet 接口不可用时给出明确错误，不静默空白。
    ///
    /// 两个真实场景都要覆盖：
    /// - 真实的 cao-server 此刻不可用（没部署 fleet 时它回 503）：
    ///   App 的错误说明必须与服务端原文一致，不是自己编的一句话，也不是空白。
    /// - 指向一个没人听的端口：连接被拒也要有明确说明。
    private static func checkExplicitErrorWhenUnavailable(client: CAOClient) throws {
        // 场景一：真实的 cao-server 的 fleet 接口不可用（503）。
        let raw = try rawGet(client, "/fleet/status")
        if !raw.isSuccess {
            let parsed = CAOError.parse(body: raw.data)
            try require(!parsed.detail.isEmpty, "服务端回了错误但没有给说明（HTTP " + String(raw.statusCode) + "）")
            let fleetClient = CAOFleetClient(client: client)
            var message = ""
            do {
                _ = try fleetClient.fetchStatus()
                throw CheckFailure("服务端回了 HTTP " + String(raw.statusCode) + "，App 却读成了成功")
            } catch let error as CAOError {
                try requireEqual(error.statusCode, raw.statusCode, "App 看到的状态码")
                try requireEqual(error.detail, parsed.detail, "App 展示的错误说明与服务端原文")
                message = CAOFleetMessage.describe(error)
            }
            try require(!message.isEmpty, "错误说明是空的")
            try require(message.contains("fleet"), "错误说明里没说是 fleet 的问题：" + message)
            try require(message.contains("下一步"), "错误说明里没有下一步：" + message)
            let state = CAOFleetState.resolve(snapshot: nil, errorMessage: message, isLoading: false)
            try requireEqual(state, .failed(message), "读失败时的界面状态")
            print("      · 接口不可用（HTTP " + String(raw.statusCode) + "）时错误说明与服务端原文一致，界面状态是 failed")
        } else {
            // 服务端此刻是通的：这条用例改用「指向没人听的端口」来验同一件事。
            print("      · 真实 cao-server 的 fleet 接口此刻是通的，改用「没人听的端口」验证错误态")
        }

        // 场景二：没人听的端口（真实连接被拒）。
        let port = try NetProbe.findFreePort()
        let deadClient = CAOClient(baseURL: URL(string: "http://127.0.0.1:" + String(port))!, timeout: 3)
        do {
            _ = try CAOFleetClient(client: deadClient).fetchSnapshot()
            throw CheckFailure("连不上的端口却读出了 fleet")
        } catch {
            let message = CAOFleetMessage.describe(error)
            try require(!message.isEmpty, "错误说明是空的")
            try require(message.contains("下一步"), "错误说明里没有下一步：" + message)
            let state = CAOFleetState.resolve(snapshot: nil, errorMessage: message, isLoading: false)
            try requireEqual(state, .failed(message), "读失败时的界面状态")
            print("      · 端口没人听时错误说明明确：" + message)
        }
    }

    /// worker 列表的字段映射要与 CAO 2.5.5 的契约一致。
    ///
    /// 契约来源（只读参考）：
    /// - 服务端放行的字段白名单：api/main.py 的 _FLEET_WORKER_FIELDS；
    /// - 前端类型：web/src/api.ts 的 FleetWorker。
    ///
    /// 这条用例不连服务器：它验的是「App 显示的每一列有没有取对字段」，
    /// 免得字段名写错时界面上显示成一片未知。
    private static func checkFieldMapping() throws {
        let row: [String: Any] = [
            "worker_id": "w-01",
            "state": "running",
            "reason": "task in flight",
            "agent_profile": "developer",
            "provider": "codex",
            "age_seconds": 42,
            "workload_present": true,
            "cleanup_pending": false,
            "lease_tracked": true
        ]
        guard let worker = CAOFleetWorker(json: row) else {
            throw CheckFailure("完整的 worker 行解析不出来")
        }
        try requireEqual(worker.workerID, "w-01", "worker 标识")
        try requireEqual(worker.state, "running", "worker 状态")
        try requireEqual(worker.reason ?? "", "task in flight", "worker 状态原因")
        try requireEqual(worker.agentProfile ?? "", "developer", "worker 的 profile")
        try requireEqual(worker.provider ?? "", "codex", "worker 的 provider")
        try requireEqual(worker.ageSeconds ?? -1, 42, "worker 的租约年龄")
        try requireEqual(worker.workloadPresent, true, "worker 有没有负载")
        try requireEqual(worker.cleanupPending, false, "worker 要不要清理")
        try requireEqual(worker.leaseTracked, true, "worker 的租约有没有被记账")
        try requireEqual(worker.ageText, "42 秒", "租约年龄的显示文案")

        // 服务端给 null 的字段要显示成「没有」，不是 0、不是空串。
        let nullRow: [String: Any] = [
            "worker_id": "w-02",
            "state": "settled",
            "reason": NSNull(),
            "agent_profile": NSNull(),
            "provider": NSNull(),
            "age_seconds": NSNull(),
            "workload_present": false,
            "cleanup_pending": true,
            "lease_tracked": false
        ]
        guard let nullWorker = CAOFleetWorker(json: nullRow) else {
            throw CheckFailure("带 null 的 worker 行解析不出来")
        }
        try requireEqual(nullWorker.reason == nil, true, "null 的原因")
        try requireEqual(nullWorker.agentProfile == nil, true, "null 的 profile")
        try requireEqual(nullWorker.provider == nil, true, "null 的 provider")
        try requireEqual(nullWorker.ageSeconds == nil, true, "null 的租约年龄")
        try requireEqual(nullWorker.ageText, "", "没有年龄时的显示文案")
        try requireEqual(nullWorker.cleanupPending, true, "待清理标记")

        // 缺 worker_id 的行要被丢掉，不能造出一个没有标识的 worker。
        try requireEqual(CAOFleetWorker(json: ["state": "running"]) == nil, true, "缺 worker_id 的行")
        // 缺 state 的行按未知处理，不猜。
        guard let noState = CAOFleetWorker(json: ["worker_id": "w-03"]) else {
            throw CheckFailure("缺 state 的 worker 行解析不出来")
        }
        try requireEqual(noState.state, "unknown", "缺 state 时的状态")

        // 概况的字段映射。
        guard let status = CAOFleetStatus(json: [
            "broker": "http://127.0.0.1:9890",
            "live": 2,
            "cleanup_pending": 1,
            "states": ["running": 2, "settled": 1]
        ]) else {
            throw CheckFailure("fleet 概况解析不出来")
        }
        try requireEqual(status.broker, "http://127.0.0.1:9890", "概况的 broker")
        try requireEqual(status.live, 2, "概况的活 worker 数")
        try requireEqual(status.cleanupPending, 1, "概况的待清理数")
        try requireEqual(status.states, ["running": 2, "settled": 1], "概况的状态分布")
        // 形状不对就当解析失败，不拿空值当 0。
        try requireEqual(CAOFleetStatus(json: ["broker": "x"]) == nil, true, "缺 live 的概况")
        print("      · 概况与 worker 的每个字段都取对了，null 与缺字段也不乱猜")
    }

    /// 概况为空、读失败、正在读，都有明确状态，不靠空白表达。
    private static func checkStates() throws {
        let emptySnapshot = CAOFleetSnapshot(
            status: CAOFleetStatus(broker: "http://127.0.0.1:9890", live: 0, cleanupPending: 0, states: [:]),
            workers: []
        )
        try require(emptySnapshot.isWorkerListEmpty, "空列表的判断")
        try requireEqual(
            CAOFleetState.resolve(snapshot: emptySnapshot, errorMessage: nil, isLoading: false),
            .loaded(emptySnapshot),
            "fleet 存在但没有 worker 时的界面状态（不是错误，也不是空白）"
        )
        try requireEqual(
            CAOFleetState.resolve(snapshot: nil, errorMessage: nil, isLoading: true),
            .loading,
            "正在读时的界面状态"
        )
        try requireEqual(
            CAOFleetState.resolve(snapshot: nil, errorMessage: nil, isLoading: false),
            .idle,
            "还没读时的界面状态"
        )
        try requireEqual(
            CAOFleetState.resolve(snapshot: nil, errorMessage: "读不到 fleet", isLoading: false),
            .failed("读不到 fleet"),
            "读失败时的界面状态"
        )
        print("      · 空列表、加载中、读失败都是有名字的状态")
    }

    // MARK: - 内部工具

    /// 真发一次 GET 拿原始响应（不走 CAOClient 的抛错逻辑，所以能拿到 503 的原文）。
    ///
    /// HTTP 出口还是 CAOTransport 这一个。
    private static func rawGet(
        _ client: CAOClient,
        _ path: String,
        query: [URLQueryItem] = []
    ) throws -> CAOTransport.Response {
        var components = URLComponents(url: client.url(for: path), resolvingAgainstBaseURL: false)
        if !query.isEmpty {
            components?.queryItems = query
        }
        guard let url = components?.url else {
            throw CheckFailure("拼不出请求地址：" + path)
        }
        var request = URLRequest(url: url)
        request.httpMethod = "GET"
        if let token = client.token, !token.isEmpty {
            request.setValue("Bearer " + token, forHTTPHeaderField: "Authorization")
        }
        return try CAOTransport.send(
            request,
            timeout: client.timeout,
            usage: "cao-server 必须常驻在 " + client.baseURL.absoluteString + "，App 只访问本机回环地址",
            nextStep: "先在终端跑 curl -s " + url.absoluteString + " 看有没有响应；没响应就启动 cao-server，之后重试本操作"
        )
    }

    /// JSON 里的字符串字段（null 当没有）。
    private static func optionalString(_ value: Any?) -> String? {
        if let text = value as? String { return text }
        return nil
    }

    /// JSON 里的整数字段（null 当没有）。
    private static func optionalInt(_ value: Any?) -> Int? {
        if let number = value as? Int { return number }
        return nil
    }
}
