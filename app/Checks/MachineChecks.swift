import Foundation
import MuseLoopKit

/// 票 #45 的检查：machine 管理（添加、列出、连接、重命名、移除）。
/// 一律跑真实 hc，不做 mock。
///
/// 「另一台机器」用本机沙箱 core 冒充：herdr-core 拒绝连回本 core，
/// 所以沙箱给 hc 一套自己的 XDG 目录，那里有一个独立 core，core id 与本 session 的不同。
/// 用完删机器、停沙箱 core、删沙箱目录。
enum MachineChecks {
    /// 自检用的机器名：带进程号。
    ///
    /// 两个进程同时跑检查时不会互相删对方的机器；上次跑崩了留下的同名机器
    /// 也不会挡住这次（名字带进程号，撞不上）。
    static var machineName: String {
        "museloop-check-" + String(ProcessInfo.processInfo.processIdentifier)
    }

    static func run(_ runner: CheckRunner) {
        guard HCTransport.locateBinary() != nil else {
            let reason = "PATH 上找不到 hc，也找不到 herdr-core"
            runner.skip("machine 列表与真实 hc 一致", reason)
            runner.skip("添加、列出、连接、重命名、移除五类操作可用", reason)
            runner.skip("连接失败时给出原因", reason)
            runner.skip("添加失败时给出原因", reason)
            return
        }

        let client = HCClient.fromEnvironment()
        var sandbox: HCScratchCore?

        runner.check("machine 列表与真实 hc 一致") {
            try checkListMatchesCLI(client)
        }

        // 沙箱 core 只在需要写机器时才起：起一次，用完就停。
        do {
            let created = HCScratchCore()
            _ = try created.start()
            sandbox = created
        } catch {
            let reason = "起不了沙箱 core：" + MachineChecks.describe(error)
            runner.skip("添加、列出、连接、重命名、移除五类操作可用", reason)
            runner.skip("连接失败时给出原因", reason)
            runner.skip("添加失败时给出原因", reason)
            return
        }
        defer {
            sandbox?.stop()
            sandbox?.destroy()
        }

        runner.check("添加、列出、连接、重命名、移除五类操作可用") {
            try checkFiveOperations(client, sandbox: sandbox)
        }
        runner.check("连接失败时给出原因") {
            try checkConnectFailure(client)
        }
        runner.check("添加失败时给出原因") {
            try checkAddFailure(client)
        }
    }

    // MARK: - 验收标准对应检查

    /// 验收标准 3：App 读到的 machine 列表与真实 hc 的机器列表一致。
    private static func checkListMatchesCLI(_ client: HCClient) throws {
        let fromClient = try client.machineList().map(\.name).sorted()
        let fromCLI = try cliMachineNames()
        try requireEqual(fromClient, fromCLI, "App 与 hc 的 machine 列表")
        print("      · machine 列表一致：" + (fromClient.isEmpty ? "（空）" : fromClient.joined(separator: ",")))
    }

    /// 验收标准 1：五类操作都能用（真实机器：沙箱 core）。
    private static func checkFiveOperations(_ client: HCClient, sandbox: HCScratchCore?) throws {
        guard let sandbox else {
            throw CheckFailure("没有沙箱 core")
        }
        // 添加
        let added = try client.machineAdd(
            HCMachineAddRequest(name: machineName, via: sandbox.viaCommand, temporary: true)
        )
        try requireEqual(added.name, machineName, "添加后的名字")
        try require(!added.id.isEmpty, "添加结果里没有对端 core 的 id")
        try require(added.via, "添加结果没有标出这是 via 连接")
        try require(added.temporary, "添加结果没有标出这是短命机器")
        print("      · 已添加：" + added.name + "（对端 " + added.host + "，hc " + added.version + "）")

        // 列出
        let listed = try client.machineList()
        try require(
            listed.contains { $0.name == machineName },
            "列表里没有刚添加的 " + machineName
        )
        print("      · 列表里有 " + machineName + "，共 " + String(listed.count) + " 台")

        // 连接
        let connected = try client.machineConnect(machineName)
        try requireEqual(connected.name, machineName, "连接结果的名字")
        print("      · 已连接：" + connected.name + "，状态 " + (connected.state.isEmpty ? "未知" : connected.state))

        // 重命名
        let renamed = machineName + "-renamed"
        let afterRename = try client.machineRename(machineName, newName: renamed)
        try requireEqual(afterRename.name, renamed, "重命名后的名字")
        let listedAfterRename = try client.machineList()
        try require(
            listedAfterRename.contains { $0.name == renamed },
            "重命名后列表里没有 " + renamed
        )
        try require(
            !listedAfterRename.contains { $0.name == machineName },
            "重命名后旧名字还在列表里"
        )
        print("      · 已重命名：" + machineName + " → " + renamed)

        // 移除
        let removed = try client.machineRemove(renamed)
        try requireEqual(removed, renamed, "移除返回的名字")
        let listedAfterRemove = try client.machineList()
        try require(
            !listedAfterRemove.contains { $0.name == renamed },
            "移除后列表里还有 " + renamed
        )
        print("      · 已移除：" + removed + "，列表剩 " + String(listedAfterRemove.count) + " 台")
    }

    /// 验收标准 2：连不存在的 machine 要给出原因。
    private static func checkConnectFailure(_ client: HCClient) throws {
        do {
            _ = try client.machineConnect("museloop-no-such-machine")
            throw CheckFailure("连不存在的 machine 却成功了")
        } catch let error as HCRPCError {
            try requireEqual(error.kind, "machine_unknown", "错误分类")
            try require(!error.readable.isEmpty, "错误没有可读说明")
            try require(!error.nextStep.isEmpty, "错误没有下一步")
            try require(
                error.readable.contains("找不到") || error.readable.contains("不存在"),
                "错误说明要人话：" + error.readable
            )
            print("      · 连接失败的原因：" + error.description)
        }
    }

    /// 验收标准 2（添加）：连不上的目标也要给出原因。
    private static func checkAddFailure(_ client: HCClient) throws {
        do {
            _ = try client.machineAdd(
                HCMachineAddRequest(target: "museloop-nonexistent.invalid", name: "museloop-bad")
            )
            throw CheckFailure("连不上的目标却添加成功了")
        } catch let error as HCRPCError {
            try requireEqual(error.kind, "unreachable", "错误分类")
            try require(!error.readable.isEmpty, "错误没有可读说明")
            try require(!error.nextStep.isEmpty, "错误没有下一步")
            print("      · 添加失败的原因：" + error.description)
        }
    }

    // MARK: - 内部实现

    /// 跑一次 hc CLI（机器列表），解析出名字。
    private static func cliMachineNames() throws -> [String] {
        guard let binary = HCTransport.locateBinary() else {
            throw CheckFailure("PATH 上找不到 hc")
        }
        let process = Process()
        process.executableURL = URL(fileURLWithPath: binary)
        process.arguments = ["machine", "ls", "--json"]
        let output = Pipe()
        let errorPipe = Pipe()
        process.standardOutput = output
        process.standardError = errorPipe
        try process.run()
        let data = output.fileHandleForReading.readDataToEndOfFile()
        let errorData = errorPipe.fileHandleForReading.readDataToEndOfFile()
        process.waitUntilExit()
        guard process.terminationStatus == 0 else {
            let stderr = String(data: errorData, encoding: .utf8) ?? ""
            throw CheckFailure("hc machine ls 失败：" + (stderr.isEmpty ? "退出码 " + String(process.terminationStatus) : stderr))
        }
        guard let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let machines = json["machines"] as? [[String: Any]] else {
            throw CheckFailure("hc machine ls 的输出里没有 machines")
        }
        return machines.compactMap { $0["name"] as? String }.sorted()
    }

    /// 把错误翻成人话。
    static func describe(_ error: Error) -> String {
        if let rpcError = error as? HCRPCError { return rpcError.description }
        if let operationError = error as? OperationError { return operationError.description }
        return String(describing: error)
    }
}
