import Foundation
import Combine
import MuseLoopKit

/// 界面上「machine 管理」的数据源。
///
/// machine 是 herdr-core 记住的另一台 core：本机用 ssh 或一条命令连过去，
/// 跑在上面的 terminal 由那边的 core 托管。
/// 这里做五件事：添加、列出、连接、重命名、移除。
///
/// 失败时原因原样给界面：herdr-core 的错误分类（unreachable / machine_unknown / name_taken …）
/// 由 HCError 翻译成人话，服务端给的原文与 hint 一并保留。
@MainActor
final class MachineListModel: ObservableObject {
    /// 页面状态：还没读 / 正在读 / 空 / 失败 / 有内容。
    enum State: Equatable {
        case idle
        case loading
        case empty
        case failed(String)
        case loaded

        /// 失败时的说明（其他态为空）。
        var failureMessage: String? {
            if case .failed(let message) = self { return message }
            return nil
        }
    }

    /// 读到的 machine 列表。
    @Published private(set) var machines: [HCMachine] = []
    /// 当前状态。
    @Published private(set) var state: State = .idle
    /// 最近一次读失败的说明。
    @Published private(set) var errorMessage: String?
    /// 最近一次动作成功的结果说明。
    @Published private(set) var actionMessage: String?
    /// 最近一次动作失败的原因。
    @Published private(set) var actionErrorMessage: String?
    /// 正在做的动作标识（空表示没有动作在跑）。
    @Published private(set) var busyAction: String?
    /// 正在读列表。
    @Published private(set) var isLoading = false

    private let client: HCClient

    init(client: HCClient = HCClient.fromEnvironment()) {
        self.client = client
    }

    /// 读一遍 machine 列表。
    func refresh() {
        isLoading = true
        errorMessage = nil
        if machines.isEmpty { state = .loading }
        let client = self.client
        DispatchQueue.global(qos: .userInitiated).async { [weak self] in
            do {
                let machines = try client.machineList()
                DispatchQueue.main.async {
                    self?.applyList(machines)
                }
            } catch {
                DispatchQueue.main.async {
                    self?.applyListFailure(error)
                }
            }
        }
    }

    /// 添加一台 machine。
    ///
    /// - Parameters:
    ///   - target: ssh 目标（vps、can@10.0.0.7、~/.ssh/config 里的 Host）。
    ///   - name: 本 core 给它的名字。用 via 时必填。
    ///   - session: 对端的 hc session。
    ///   - via: 代替 ssh 的连接命令。
    ///   - temporary: 是不是短命机器。
    func add(
        target: String?,
        name: String?,
        session: String?,
        via: String?,
        temporary: Bool
    ) {
        let request = HCMachineAddRequest(
            target: target,
            name: name,
            session: session,
            via: via,
            temporary: temporary
        )
        perform(action: "add") { [client] in
            let machine = try client.machineAdd(request)
            return L10n.s("Added machine  #2") + machine.name + L10n.s("(") + machine.host + L10n.s(") #2")
        }
    }

    /// 立刻连一次 machine。
    func connect(name: String) {
        perform(action: "connect:" + name) { [client] in
            let machine = try client.machineConnect(name)
            let state = machine.state.isEmpty ? L10n.s("Unknown") : machine.state
            return L10n.s("Connected machine ") + machine.name + L10n.s(", current state ") + state
        }
    }

    /// 给 machine 换名字。
    func rename(name: String, newName: String) {
        perform(action: "rename:" + name) { [client] in
            let machine = try client.machineRename(name, newName: newName)
            return L10n.s("Added machine ") + name + L10n.s(" renamed to ") + machine.name
        }
    }

    /// 移除 machine（对端的 terminal 继续跑着）。
    func remove(name: String) {
        perform(action: "remove:" + name) { [client] in
            let removed = try client.machineRemove(name)
            return L10n.s("Removed machine ") + removed
        }
    }

    // MARK: - 内部实现

    /// 跑一个动作：成功给结果说明，失败把原因写进 actionErrorMessage。
    private func perform(action: String, work: @escaping () throws -> String) {
        guard busyAction == nil else { return }
        busyAction = action
        actionMessage = nil
        actionErrorMessage = nil
        DispatchQueue.global(qos: .userInitiated).async { [weak self] in
            do {
                let message = try work()
                DispatchQueue.main.async {
                    guard let self else { return }
                    self.busyAction = nil
                    self.actionMessage = message
                    self.refresh()
                }
            } catch {
                DispatchQueue.main.async {
                    guard let self else { return }
                    self.busyAction = nil
                    let text = Self.describe(error)
                    self.actionErrorMessage = text
                    self.logFailure(action: action, error: error)
                }
            }
        }
    }

    /// 读到新列表。
    private func applyList(_ machines: [HCMachine]) {
        self.machines = machines
        self.errorMessage = nil
        self.isLoading = false
        self.state = machines.isEmpty ? .empty : .loaded
        Logger.shared.log(
            .info,
            "machine.list.refreshed",
            L10n.s("Read the machine list"),
            fields: ["subject": "herdr-core", "machines": String(machines.count)]
        )
    }

    /// 读失败：保留上一次的内容，错误单独呈现。
    private func applyListFailure(_ error: Error) {
        self.isLoading = false
        let message = Self.describe(error)
        self.errorMessage = message
        self.state = .failed(message)
        if let operationError = error as? OperationError {
            Logger.shared.failure(
                operationError,
                event: "machine.list.failed",
                fields: ["subject": "herdr-core"]
            )
        } else {
            Logger.shared.log(
                .error,
                "machine.list.failed",
                L10n.s("Failed to read the machine list: ") + message,
                fields: ["subject": "herdr-core"]
            )
        }
    }

    /// 动作失败：写日志（界面上给 actionErrorMessage）。
    private func logFailure(action: String, error: Error) {
        let message = Self.describe(error)
        Logger.shared.log(
            .error,
            "machine.action.failed",
            L10n.s("The machine action failed: ") + action + L10n.s(": ") + message,
            fields: ["subject": "herdr-core", "action": action]
        )
    }

    /// 把错误翻成人话。
    static func describe(_ error: Error) -> String {
        if let rpcError = error as? HCRPCError { return rpcError.description }
        if let operationError = error as? OperationError { return operationError.description }
        return String(describing: error)
    }
}
