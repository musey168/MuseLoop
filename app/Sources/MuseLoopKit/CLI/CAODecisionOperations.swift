import Foundation

/// 本地启动决定里的一个决策点。
public struct CAODecisionPointState: Sendable, Equatable, Identifiable {
    /// 决策点名，例如 `model.route`。
    public let point: String
    /// 当前状态：off / shadow / on。
    public let state: String
    /// 用的哪个 decider（没有就空）。
    public let decider: String?

    public var id: String { self.point }

    public init(point: String, state: String, decider: String?) {
        self.point = point
        self.state = state
        self.decider = decider
    }
}

/// `cao decisions status` 解析出来的本地启动决定状态。
public struct CAODecisionStatus: Sendable, Equatable {
    /// 各决策点的状态。
    public let points: [CAODecisionPointState]
    /// 是否处于全局停手状态。
    public let halted: Bool
    /// 原始输出，一字不改。
    public let raw: String

    public init(points: [CAODecisionPointState], halted: Bool, raw: String) {
        self.points = points
        self.halted = halted
        self.raw = raw
    }

    /// 按名字找决策点。
    public func point(_ name: String) -> CAODecisionPointState? {
        self.points.first { $0.point == name }
    }
}

/// 系统页操作本地启动决定的操作层。
///
/// 约定同 `CAOSettingsOperations`：真的起 `cao` 子进程，
/// 命令失败抛 `CAOCLIError`（带退出码与 stderr），解析失败不吞错。
public struct CAODecisionOperations: Sendable {
    /// 子进程运行器。
    public var runner: CAOCLIRunner

    public init(runner: CAOCLIRunner = CAOCLIRunner()) {
        self.runner = runner
    }

    /// `cao decisions set` 接受的决策点。
    public static let points: [String] = [
        "model.route",
        "effort.route",
        "provider.route",
        "task.features"
    ]

    /// `cao decisions set` 接受的状态。
    public static let states: [String] = ["off", "shadow", "on"]

    /// 读当前生效的本地决定状态。
    public func status() throws -> CAODecisionStatus {
        let result = try self.runner.runChecked(
            CAOCLICommand(
                id: "decisions.status",
                title: "本地决策状态",
                subtitle: "cao decisions status",
                arguments: ["decisions", "status"]
            )
        )
        return try Self.decodeStatus(result.stdout)
    }

    /// 设置一个决策点的状态。写操作：真实落盘。
    @discardableResult
    public func setPoint(_ point: String, state: String) throws -> CAOCLIResult {
        guard Self.points.contains(point) else {
            throw CAOSettingsError.invalidDecisionPoint(point)
        }
        guard Self.states.contains(state) else {
            throw CAOSettingsError.invalidDecisionState(state)
        }
        return try self.runner.runChecked(
            CAOCLICommand(
                id: "decisions.set",
                title: "设置决策点",
                subtitle: "cao decisions set " + point + " " + state,
                arguments: ["decisions", "set", point, state],
                isReadOnly: false
            )
        )
    }

    /// 全局停手：所有决策点停掉，等外部请求收尾。
    @discardableResult
    public func haltAll() throws -> CAOCLIResult {
        return try self.runner.runChecked(
            CAOCLICommand(
                id: "decisions.off",
                title: "全局停手",
                subtitle: "cao decisions off",
                arguments: ["decisions", "off"],
                isReadOnly: false
            )
        )
    }

    /// 解析 `cao decisions status` 的 JSON 输出。
    ///
    /// 认不出来时抛错并带上原因，不猜、不编条目。
    public static func decodeStatus(_ stdout: String) throws -> CAODecisionStatus {
        guard let data = stdout.data(using: .utf8),
              let object = try? JSONSerialization.jsonObject(with: data),
              let dictionary = object as? [String: Any] else {
            throw CAOSettingsError.decisionStatusUnreadable("输出不是 JSON 对象")
        }
        guard let rawPoints = dictionary["points"] as? [String: Any] else {
            throw CAOSettingsError.decisionStatusUnreadable("输出里没有 points 段")
        }
        var items: [CAODecisionPointState] = []
        for name in rawPoints.keys.sorted() {
            guard let point = rawPoints[name] as? [String: Any] else { continue }
            let state = point["state"] as? String ?? ""
            let decider = point["decider"] as? String
            items.append(CAODecisionPointState(point: name, state: state, decider: decider))
        }
        return CAODecisionStatus(
            points: items,
            halted: (dictionary["halted"] as? Bool) ?? false,
            raw: stdout
        )
    }
}
