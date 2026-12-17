import Foundation
import MuseLoopKit

/// workflow 夹具的公共做法（票 #27、票 #28 的检查都用它）。
///
/// 两条规矩，都是为了让检查能自给自足：
///
/// 1. 夹具名带本次运行的随机后缀：每次跑都不一样，
///    多个 worker 并行跑时不会互相删掉对方的夹具。
/// 2. 用之前先确保夹具在：先删掉同名残留再重建，不依赖上一次运行留下的状态。
///
/// 建夹具建不起来（权限、上游限制）时由调用方显式 SKIP，不算失败。
enum WorkflowFixtures {
    /// 本次运行专属的随机后缀：每次跑检查都不一样，别的进程也不会撞。
    ///
    /// 一次运行内固定不变：同一条检查前后用到的是同一个夹具名。
    private static let runToken = UUID().uuidString.prefix(8).lowercased()

    /// 本次运行专属的夹具名：别的进程、别的运行都不会撞。
    static func name(_ base: String) -> String {
        base + "-" + String(runToken)
    }

    /// 备好一个夹具：删掉同名残留再重建，返回夹具名。
    ///
    /// - Parameters:
    ///   - client: CAO 客户端。
    ///   - base: 夹具名前缀（后面自动加进程号）。
    ///   - sourceTemplate: 夹具源码；里面的 `__FIXTURE_NAME__` 会被换成夹具名。
    ///   - tier: 夹具类型：yaml 或 python。
    static func ensure(
        client: CAOClient,
        base: String,
        sourceTemplate: String,
        tier: String
    ) throws -> String {
        let fixtureName = name(base)
        let source = sourceTemplate.replacingOccurrences(of: "__FIXTURE_NAME__", with: fixtureName)
        delete(client: client, name: fixtureName)
        do {
            try create(client: client, name: fixtureName, source: source, tier: tier)
        } catch let error as CAOError where error.statusCode == 409 {
            // 并发时撞了同名（另一个进程刚建好）：删掉重建一次。
            delete(client: client, name: fixtureName)
            try create(client: client, name: fixtureName, source: source, tier: tier)
        }
        return fixtureName
    }

    /// 夹具在不在 CAO 的索引里。
    static func exists(client: CAOClient, name: String) -> Bool {
        guard let rows = try? client.get("/workflows").jsonArray else { return false }
        return rows.contains { ($0["name"] as? String) == name }
    }

    /// 删掉夹具（本来就不存在也算成功）。
    static func delete(client: CAOClient, name: String) {
        _ = try? client.request(method: "DELETE", url: client.url(for: "/workflows/" + name))
    }

    /// 建夹具。
    private static func create(client: CAOClient, name: String, source: String, tier: String) throws {
        let result = try client.request(
            method: "POST",
            url: client.url(for: "/workflows"),
            json: ["name": name, "source": source, "tier": tier]
        )
        guard result.jsonObject != nil else {
            throw CheckFailure("建 workflow 夹具 " + name + " 没有返回结果")
        }
    }
}
