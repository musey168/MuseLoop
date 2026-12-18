import Foundation
import MuseLoopKit

/// 票 #52 B1 的检查：系统页的只读 health 面板。
///
/// 跑的是真东西：真的 cao-server 的 GET /health、真的没人听的本机端口。
/// 不 mock 服务端；cao-server 不在场时把依赖它的用例显式跳过。
enum HealthCardChecks {
    static func run(_ runner: CheckRunner) {
        let client = CAOClient.fromEnvironment()

        // 真实 cao-server 在不在场：不在场就把依赖它的用例显式跳过。
        var serverDown: String?
        do {
            _ = try client.health()
        } catch let error as OperationError {
            serverDown = "cao-server 连不上（" + client.baseURL.absoluteString + "）：" + error.cause
        } catch {
            serverDown = "cao-server 健康检查异常：" + String(describing: error)
        }

        if let serverDown {
            runner.skip("health 面板：真实 cao-server 的逐组件结果读得到", serverDown)
        } else {
            runner.check("health 面板：真实 cao-server 的逐组件结果读得到") {
                try checkLiveComponents(client: client)
            }
        }

        runner.check("health 面板：指向没人听的端口时给出原因与下一步") {
            try checkDeadPort()
        }

        runner.check("health 面板：组件状态按三类显示") {
            try checkComponentStates()
        }
    }

    /// 真实 cao-server：逐组件的结果都能摆出来。
    private static func checkLiveComponents(client: CAOClient) throws {
        guard case .success(let health) = CAOHealthProbe.fetch(client: client) else {
            throw CheckFailure("健康检查没成功")
        }
        try require(!health.components.isEmpty, "健康检查里没有组件")
        try require(!health.version.isEmpty, "健康检查里没有版本号")
        let components = CAOHealthProbe.components(of: health)
        try requireEqual(components.count, health.components.count, "组件条数")
        // 组件按名字排序，界面逐条显示，顺序稳定。
        let names = components.map { $0.name }
        try requireEqual(names, names.sorted(), "组件顺序")
        print("      · 读到 " + String(components.count) + " 个组件：" + names.joined(separator: "、"))
    }

    /// 没人听的端口：面板要说清原因与下一步，不空白。
    private static func checkDeadPort() throws {
        guard let port = LoopbackPorts.unusedPort() else {
            throw CheckFailure("拿不到一个没人听的本机端口")
        }
        let url = URL(string: "http://127.0.0.1:" + String(port))!
        let client = CAOClient(baseURL: url, timeout: 5)
        guard case .failure(let error) = CAOHealthProbe.fetch(client: client) else {
            throw CheckFailure("指向没人听的端口竟然探成功了")
        }
        let message = CAOHealthProbe.describe(error)
        try require(!message.isEmpty, "失败说明是空的")
        try require(message.contains("下一步"), "失败说明里没有下一步：" + message)
        print("      · 失败说明：" + message)
    }

    /// 组件状态的三类口径。
    private static func checkComponentStates() throws {
        try requireEqual(CAOHealthComponentState.classify("ok"), .ok, "ok 的归类")
        try requireEqual(CAOHealthComponentState.classify("unavailable"), .unavailable, "unavailable 的归类")
        try requireEqual(CAOHealthComponentState.classify("degraded"), .other("degraded"), "其它状态的归类")
        try requireEqual(CAOHealthComponentState.ok.displayLabel, "正常", "ok 的显示")
        try requireEqual(CAOHealthComponentState.unavailable.displayLabel, "未安装", "unavailable 的显示")
        try requireEqual(CAOHealthComponentState.other("").displayLabel, "未知", "空状态的显示")
    }
}
