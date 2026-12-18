import Foundation
import MuseLoopKit

/// machine 管理自检：真跑五类操作（添加、列出、连接、重命名、移除），
/// 外加一次失败（连不存在的 machine），把真实结果打印成 JSON。
///
/// 界面看不到（worker 终端里 GUI 进程接不到窗口服务），所以用 App 进程自己跑：
/// 走界面上的那个数据源（MachineListModel）。
///
/// 「另一台机器」用本机沙箱 core 冒充：herdr-core 拒绝连回本 core，
/// 所以沙箱给 hc 一套自己的 XDG 目录，那里有一个独立 core，core id 与本 session 的不同。
/// 用完就删机器、停沙箱 core、删沙箱目录，不给本机留垃圾。
enum MachineSelfCheck {
    /// 自检结果：JSON 文本 + 是否成功。
    struct Summary {
        let json: String
        let succeeded: Bool
    }

    /// 自检用的机器名：带本次运行的随机后缀，两个自检同时跑不会撞。
    static let machineName = "museloop-app-check-" + UUID().uuidString.prefix(8).lowercased()

    /// 重命名后的名字。
    ///
    /// hc 的 machine 名上限是 32 个字符：原名 25 字符再接 "-renamed" 是 33 字符，
    /// hc 会直接拒（票 #50 冒烟时真跑出来的）。所以另取一个短名。
    static let renamedMachineName = "ms-r-" + UUID().uuidString.prefix(6).lowercased()

    /// hc 的 machine 名上限（字符数）。超了会被 hc 直接拒。
    static let machineNameLimit = 32

    /// 只读一遍：读 machine 列表并报真实结果（界面加载态与每一行）。
    @MainActor
    static func runListOnly() -> Summary {
        let model = MachineListModel()
        model.refresh()
        wait(until: { !model.isLoading }, timeout: 20)
        var payload: [String: Any] = [
            "state": stateText(model.state),
            "message": model.errorMessage ?? "",
            "machines": model.machines.map { machine -> [String: Any] in
                [
                    "name": machine.name,
                    "target": machine.target,
                    "host": machine.host,
                    "version": machine.version,
                    "state": machine.state,
                    "via": machine.via,
                    "temporary": machine.temporary
                ]
            }
        ]
        if model.errorMessage != nil {
            return Summary(json: jsonText(payload), succeeded: false)
        }
        return Summary(json: jsonText(payload), succeeded: true)
    }

    /// 走界面上的那个数据源跑一遍。
    @MainActor
    static func runThroughModel() -> Summary {
        let model = MachineListModel()
        let sandbox = HCScratchCore()
        var payload: [String: Any] = [:]

        // 夹具名必须短于 hc 的上限，否则添加/重命名会被直接拒（票 #50 冒烟时真跑出来的）。
        for name in [machineName, renamedMachineName] {
            guard name.count <= machineNameLimit else {
                return failure("自检夹具名超长：" + name + "（" + String(name.count) + " 字符）")
            }
        }

        do {
            payload["sandboxCorePID"] = try sandbox.start()
        } catch {
            return failure("起不了沙箱 core：" + describe(error))
        }

        // 收尾：机器一定删掉，沙箱 core 一定停掉，目录一定删掉。
        defer {
            // 直接用客户端删（同步）：界面上的那个方法异步，这里要保证删干净。
            let client = HCClient.fromEnvironment()
            _ = try? client.machineRemove(machineName)
            _ = try? client.machineRemove(renamedMachineName)
            sandbox.stop()
            sandbox.destroy()
        }

        // 1. 列出 machine。
        model.refresh()
        wait(until: { !model.isLoading }, timeout: 20)
        payload["machinesBefore"] = model.machines.map(\.name)
        guard model.errorMessage == nil else {
            return failure("读 machine 列表失败：" + (model.errorMessage ?? ""))
        }

        // 2. 添加：连到沙箱 core（via 命令）。
        model.add(target: nil, name: machineName, session: nil, via: sandbox.viaCommand, temporary: true)
        wait(until: { model.busyAction == nil }, timeout: 60)
        guard model.actionErrorMessage == nil else {
            return failure("添加 machine 失败：" + (model.actionErrorMessage ?? ""))
        }
        payload["addMessage"] = model.actionMessage ?? ""

        // 3. 列表里必须出现它。
        model.refresh()
        wait(until: { !model.isLoading }, timeout: 20)
        let added = model.machines.first { $0.name == machineName }
        guard let added else {
            return failure("添加后列表里没有 " + machineName)
        }
        payload["added"] = [
            "name": added.name,
            "host": added.host,
            "version": added.version,
            "via": added.via,
            "temporary": added.temporary
        ]

        // 4. 连接一次。
        model.connect(name: machineName)
        wait(until: { model.busyAction == nil }, timeout: 60)
        guard model.actionErrorMessage == nil else {
            return failure("连接 machine 失败：" + (model.actionErrorMessage ?? ""))
        }
        payload["connectMessage"] = model.actionMessage ?? ""

        // 5. 重命名。
        let renamed = renamedMachineName
        model.rename(name: machineName, newName: renamed)
        wait(until: { model.busyAction == nil }, timeout: 60)
        guard model.actionErrorMessage == nil else {
            return failure("重命名 machine 失败：" + (model.actionErrorMessage ?? ""))
        }
        payload["renameMessage"] = model.actionMessage ?? ""
        model.refresh()
        wait(until: { !model.isLoading }, timeout: 20)
        let renamedThere = model.machines.contains { $0.name == renamed }
        payload["renamedAppeared"] = renamedThere
        guard renamedThere else {
            return failure("重命名后列表里没有 " + renamed)
        }

        // 6. 移除。
        model.remove(name: renamed)
        wait(until: { model.busyAction == nil }, timeout: 60)
        guard model.actionErrorMessage == nil else {
            return failure("移除 machine 失败：" + (model.actionErrorMessage ?? ""))
        }
        payload["removeMessage"] = model.actionMessage ?? ""
        model.refresh()
        wait(until: { !model.isLoading }, timeout: 20)
        let gone = !model.machines.contains { $0.name == renamed }
        payload["removedGone"] = gone
        guard gone else {
            return failure("移除后列表里还有 " + renamed)
        }

        // 7. 失败要有原因：连一台不存在的 machine。
        model.connect(name: "museloop-no-such-machine")
        wait(until: { model.busyAction == nil }, timeout: 60)
        let failureMessage = model.actionErrorMessage ?? ""
        payload["failureMessage"] = failureMessage
        guard !failureMessage.isEmpty else {
            return failure("连不存在的 machine 没有给出原因")
        }

        return Summary(json: jsonText(payload), succeeded: true)
    }

    /// 等一个条件成立（最多 timeout 秒）。
    @MainActor
    private static func wait(until condition: () -> Bool, timeout: TimeInterval) {
        let deadline = Date().addingTimeInterval(timeout)
        while Date() < deadline {
            if condition() { return }
            RunLoop.current.run(until: Date().addingTimeInterval(0.2))
        }
    }

    /// 失败结果。
    private static func failure(_ message: String) -> Summary {
        Summary(json: jsonText(["error": message]), succeeded: false)
    }

    /// 界面状态的名字（调试用）。
    private static func stateText(_ state: MachineListModel.State) -> String {
        switch state {
        case .idle: return "idle"
        case .loading: return "loading"
        case .empty: return "empty"
        case .failed: return "failed"
        case .loaded: return "loaded"
        }
    }

    /// 把错误翻成人话。
    private static func describe(_ error: Error) -> String {
        if let rpcError = error as? HCRPCError { return rpcError.description }
        if let operationError = error as? OperationError { return operationError.description }
        return String(describing: error)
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
