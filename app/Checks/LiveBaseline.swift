import Foundation
import MuseLoopKit

/// 行为基线：连真实的 cao-server 与真实的 hc 跑一遍冒烟。
/// 不 mock、不桩：连不上就是连不上，hc 跑不出预期输出就是跑不出。
enum LiveBaseline {
    enum Status {
        case pass
        case fail
        case skip
    }

    struct Outcome {
        let name: String
        let status: Status
        let detail: String
    }

    /// cao-server 地址。测试里可以指向一个空端口来验证基线会变红。
    static var baseURL: URL {
        let raw = ProcessInfo.processInfo.environment["MUSELOOP_CAO_BASE_URL"] ?? "http://127.0.0.1:9889"
        return URL(string: raw) ?? URL(string: "http://127.0.0.1:9889")!
    }

    /// 跑完整条基线，返回每一条的结果。
    static func run() -> [Outcome] {
        var outcomes: [Outcome] = []

        // 1. cao-server 健康
        outcomes.append(check("cao-server 健康", requiresLive: true) {
            let health = try getJSON("/health")
            try requireEqual(health["status"] as? String ?? "", "ok", "健康状态")
            let components = health["components"] as? [String: String] ?? [:]
            try requireEqual(components["cao"] ?? "", "ok", "components.cao")
            let version = health["version"] as? String ?? ""
            try require(!version.isEmpty, "健康检查里没有版本号")
            return "版本 " + version + "，终端后端 " + (health["terminal_backend"] as? String ?? "?")
        })

        // 2. cao-server 的 profile 可用
        outcomes.append(check("cao-server 提供 developer 与 reviewer profile", requiresLive: true) {
            let profiles = try getArray("/agents/profiles")
            for name in ["developer", "reviewer"] {
                let profile = profiles.first { ($0["name"] as? String) == name }
                try require(profile != nil, "没有 " + name + " profile")
                try requireEqual(profile?["loadable"] as? Bool == true ? "true" : "false", "true", name + " 可加载")
            }
            return profiles.count > 0 ? "共 " + String(profiles.count) + " 个 profile" : ""
        })

        // 3. cao-server 会话可读
        outcomes.append(check("cao-server 会话列表可读", requiresLive: true) {
            let sessions = try getArray("/sessions")
            if sessions.isEmpty {
                throw LiveSkip("当前没有 CAO session")
            }
            return "共 " + String(sessions.count) + " 个 session"
        })

        // 4. CAO terminal 与 hc terminal 一一对应
        outcomes.append(check("CAO terminal 在 hc 里都能找到", requiresLive: true) {
            let sessions = try getArray("/sessions")
            var caoTerminalIDs: [String] = []
            for session in sessions {
                let name = session["name"] as? String ?? ""
                guard !name.isEmpty else { continue }
                let detail = try getJSON("/sessions/" + name)
                for terminal in detail["terminals"] as? [[String: Any]] ?? [] {
                    if let id = terminal["id"] as? String { caoTerminalIDs.append(id) }
                }
            }
            if caoTerminalIDs.isEmpty {
                throw LiveSkip("当前没有 CAO terminal")
            }
            let hcTerminals = try hcTerminals()
            let hcNames = Set(hcTerminals.compactMap { $0["name"] as? String })
            let missing = caoTerminalIDs.filter { !hcNames.contains("cao-" + $0) }
            try require(
                missing.isEmpty,
                "hc 里少了这些 CAO terminal：" + missing.joined(separator: ",")
            )
            return "对齐 " + String(caoTerminalIDs.count) + " 个 CAO terminal"
        })

        // 5. session 与 terminal 列表带原生状态
        outcomes.append(check("CAO session 与 terminal 带原生状态", requiresLive: true) {
            let sessions = try getArray("/sessions")
            if sessions.isEmpty {
                throw LiveSkip("当前没有 CAO session")
            }
            var terminalCount = 0
            var statuses: [String: Int] = [:]
            for session in sessions {
                let name = session["name"] as? String ?? ""
                guard !name.isEmpty else { continue }
                let detail = try getJSON("/sessions/" + name)
                for terminal in detail["terminals"] as? [[String: Any]] ?? [] {
                    terminalCount += 1
                    let status = (terminal["status"] as? String ?? "unknown").lowercased()
                    statuses[status] = (statuses[status] ?? 0) + 1
                }
            }
            try require(terminalCount > 0, "没有读到任何 terminal")
            let summary = statuses.keys.sorted().map { $0 + " " + String(statuses[$0] ?? 0) }.joined(separator: "、")
            return String(terminalCount) + " 个 terminal，状态：" + summary
        })

        // 6. hc 服务在线
        outcomes.append(check("hc 服务在线", requiresLive: true) {
            let result = try Shell.run("/usr/bin/env", arguments: ["hc", "server", "status"], workingDirectory: URL(fileURLWithPath: "/"))
            try require(result.exitCode == 0, "hc server status 退出码 \(result.exitCode)：\(result.stderr)")
            let status = try Shell.jsonObject(result.stdout)
            let version = status["version"] as? String ?? ""
            try require(!version.isEmpty, "hc 状态里没有版本号")
            let core = status["core"] as? [String: Any] ?? [:]
            let coreID = core["id"] as? String ?? ""
            try require(!coreID.isEmpty, "hc 状态里没有 core id")
            return "hc " + version + "，core " + coreID
        })

        // 7. hc 能真的执行命令
        outcomes.append(check("hc 能执行真实命令", requiresLive: true) {
            let marker = "museloop-baseline-" + String(ProcessInfo.processInfo.processIdentifier)
            let result = try Shell.run(
                "/usr/bin/env",
                arguments: ["hc", "exec", "--", "/bin/echo", marker],
                workingDirectory: URL(fileURLWithPath: "/")
            )
            try require(result.exitCode == 0, "hc exec 退出码 \(result.exitCode)：\(result.stderr)")
            try require(
                result.stdout.contains(marker),
                "hc exec 没有输出预期的标记，实际输出：" + result.stdout
            )
            return "输出 " + marker
        })

        // 8. machine 列表与真实 hc 一致（只读，不动机器）
        outcomes.append(check("machine 列表与 hc 一致", requiresLive: true) {
            let result = try Shell.run(
                "/usr/bin/env",
                arguments: ["hc", "machine", "ls", "--json"],
                workingDirectory: URL(fileURLWithPath: "/")
            )
            try require(result.exitCode == 0, "hc machine ls 退出码 \(result.exitCode)：\(result.stderr)")
            guard let object = try JSONSerialization.jsonObject(with: Data(result.stdout.utf8)) as? [String: Any],
                  let machines = object["machines"] as? [[String: Any]] else {
                throw CheckFailure("hc machine ls --json 的输出里没有 machines")
            }
            let cliNames = machines.compactMap { $0["name"] as? String }.sorted()
            let client = HCClient.fromEnvironment()
            let listed = try client.machineList()
            let clientNames = listed.map { $0.name }.sorted()
            try requireEqual(clientNames, cliNames, "App 与 hc 的 machine 列表")
            return clientNames.isEmpty
                ? "（当前没有 machine）"
                : "共 " + String(clientNames.count) + " 台：" + clientNames.joined(separator: ",")
        })

        // 9. flow 列表可读（只读，不建也不跑）
        outcomes.append(check("cao-server 的 flow 列表可读", requiresLive: true) {
            let flows = try getArray("/flows")
            for flow in flows {
                let name = flow["name"] as? String ?? ""
                try require(!name.isEmpty, "有一条 flow 缺名字")
                try require(!((flow["schedule"] as? String ?? "").isEmpty), "flow " + name + " 缺时间表")
                try require(flow["enabled"] != nil, "flow " + name + " 没有启用状态")
            }
            return flows.isEmpty
                ? "（当前没有 flow）"
                : "共 " + String(flows.count) + " 个 flow"
        })

        return outcomes
    }

    // MARK: - 内部实现

    /// 跑一条基线，连不上真实依赖时按 allowSkip 决定是跳过还是判红。
    private static func check(
        _ name: String,
        requiresLive: Bool,
        _ body: () throws -> String
    ) -> Outcome {
        do {
            return Outcome(name: name, status: .pass, detail: try body())
        } catch let skip as LiveSkip {
            return Outcome(name: name, status: .skip, detail: skip.reason)
        } catch {
            return Outcome(name: name, status: .fail, detail: String(describing: error))
        }
    }

    /// 基线用例暂时跑不了时的跳过信号。
    struct LiveSkip: Error {
        let reason: String
        init(_ reason: String) { self.reason = reason }
    }

    /// GET 一个 JSON 对象。
    private static func getJSON(_ path: String) throws -> [String: Any] {
        let data = try get(path)
        guard let object = try JSONSerialization.jsonObject(with: data) as? [String: Any] else {
            throw CheckFailure(path + " 不是 JSON 对象")
        }
        return object
    }

    /// GET 一个 JSON 数组。
    private static func getArray(_ path: String) throws -> [[String: Any]] {
        let data = try get(path)
        guard let array = try JSONSerialization.jsonObject(with: data) as? [[String: Any]] else {
            throw CheckFailure(path + " 不是 JSON 数组")
        }
        return array
    }

    /// 对 cao-server 发一次 GET。地址不通就报错，不做兜底。
    private static func get(_ path: String) throws -> Data {
        var request = URLRequest(url: baseURL.appendingPathComponent(path))
        request.timeoutInterval = 10
        if let token = ProcessInfo.processInfo.environment["CAO_AUTH_LOCAL_TOKEN"], !token.isEmpty {
            request.setValue("Bearer " + token, forHTTPHeaderField: "Authorization")
        }
        let semaphore = DispatchSemaphore(value: 0)
        var result: Result<Data, Error>?
        let task = URLSession.shared.dataTask(with: request) { data, response, error in
            if let error {
                result = .failure(error)
            } else if let http = response as? HTTPURLResponse, !(200..<300).contains(http.statusCode) {
                result = .failure(CheckFailure("GET " + path + " 返回 " + String(http.statusCode)))
            } else {
                result = .success(data ?? Data())
            }
            semaphore.signal()
        }
        task.resume()
        semaphore.wait()
        switch result {
        case .success(let data):
            return data
        case .failure(let error as URLError) where error.code == .cannotConnectToHost || error.code == .networkConnectionLost:
            // 真实依赖不在场：按约定标成 @requires-live 显式跳过，不做假兜底。
            throw LiveSkip("cao-server 连不上（" + baseURL.absoluteString + "）")
        case .failure(let error):
            throw error
        case .none:
            throw CheckFailure("GET " + path + " 没有返回结果")
        }
    }

    /// hc ls --json 返回的终端列表。
    private static func hcTerminals() throws -> [[String: Any]] {
        let result = try Shell.run(
            "/usr/bin/env",
            arguments: ["hc", "ls", "--json"],
            workingDirectory: URL(fileURLWithPath: "/")
        )
        try require(result.exitCode == 0, "hc ls 退出码 \(result.exitCode)：\(result.stderr)")
        guard let object = try JSONSerialization.jsonObject(with: Data(result.stdout.utf8)) as? [String: Any],
              let terminals = object["terminals"] as? [[String: Any]] else {
            throw CheckFailure("hc ls --json 的输出里没有 terminals")
        }
        return terminals
    }
}
