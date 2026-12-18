import Foundation

/// 组件探针的显示口径（照 CAO Web UI 2.5.5 的 HealthCard）。
///
/// 服务端用 which 探各个二进制，unavailable 只说明「没装」，
/// 不是故障，所以它是中性色；红色留给真正失败的状态。
public enum CAOHealthComponentState: Equatable, Sendable {
    /// 正常。
    case ok
    /// 没装（不是故障）。
    case unavailable
    /// 其它状态：原样带出来。
    case other(String)

    /// 把服务端给的状态串归类。
    public static func classify(_ raw: String) -> CAOHealthComponentState {
        switch raw {
        case "ok": return .ok
        case "unavailable": return .unavailable
        default: return .other(raw)
        }
    }

    /// 界面上显示的字。
    public var displayLabel: String {
        switch self {
        case .ok: return "正常"
        case .unavailable: return "未安装"
        case .other(let raw): return raw.isEmpty ? "未知" : raw
        }
    }
}

/// health 面板的探测逻辑（只读）。
///
/// 界面与检查共用这一层：面板显示什么、检查断言什么，口径只有一份。
public enum CAOHealthProbe {
    /// 探一次 /health。连不上就是失败，不猜。
    public static func fetch(client: CAOClient) -> Result<CAOHealth, Error> {
        do {
            return .success(try client.health())
        } catch {
            return .failure(error)
        }
    }

    /// 把错误翻成人话：**原因 + 下一步**。
    ///
    /// 面板在读不到的时候必须说清「哪儿错了、接下来做什么」，
    /// 不能只显示一片空白，也不能只显示一个错误码。
    public static func describe(_ error: Error) -> String {
        if let operationError = error as? OperationError {
            return operationError.cause + "。下一步：" + operationError.nextStep
        }
        if let caoError = error as? CAOError {
            return caoError.description
        }
        return String(describing: error)
    }

    /// 组件清单：按名字排序，界面逐条显示。
    public static func components(of health: CAOHealth) -> [CAOHealthComponent] {
        health.components
            .map { CAOHealthComponent(name: $0.key, state: CAOHealthComponentState.classify($0.value)) }
            .sorted { $0.name < $1.name }
    }
}

/// 一个组件的探针结果。
public struct CAOHealthComponent: Equatable, Sendable, Identifiable {
    /// 组件名（例如 cao、herdr-core、claude）。
    public let name: String
    /// 它的状态。
    public let state: CAOHealthComponentState

    public var id: String { name }

    public init(name: String, state: CAOHealthComponentState) {
        self.name = name
        self.state = state
    }
}
