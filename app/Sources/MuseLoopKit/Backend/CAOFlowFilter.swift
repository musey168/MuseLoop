import Foundation

/// flow 的来源分类。
///
/// CAO 的 flow 记录里没有「来源」字段，来源是它用的那个 agent profile 的来源：
/// profile 是 CAO 自带的（built-in）还是本机自己写的（local）。
/// profile 在 CAO 里读不到时归到「未知」，不假装它是哪一种。
public enum CAOFlowSourceFilter: String, CaseIterable, Sendable {
    /// 不按来源筛。
    case all
    /// 用的 profile 是 CAO 自带的。
    case builtIn
    /// 用的 profile 是本机自己写的。
    case local
    /// 读不到这个 profile 的来源。
    case unknown

    /// 下拉里的中文说法。
    public var displayName: String {
        switch self {
        case .all: return "全部来源"
        case .builtIn: return "内置 profile"
        case .local: return "本地 profile"
        case .unknown: return "来源未知"
        }
    }

    /// 按 CAO 给的 profile 来源原文分类。
    public static func classify(profileSource source: String?) -> CAOFlowSourceFilter {
        guard let source, !source.isEmpty else { return .unknown }
        switch source.lowercased() {
        case "built-in", "builtin": return .builtIn
        case "local": return .local
        default: return .unknown
        }
    }
}

/// flow 列表的过滤条件（票 #52 的 B11）。
///
/// 过滤放前端：flow 列表一次就全取回来了（GET /flows），
/// 筛选在界面上做，不给服务端加参数。
public struct CAOFlowFilter: Equatable, Sendable {
    /// 按 provider 筛。空串表示不按 provider 筛。
    public var provider: String
    /// 按来源筛。
    public var source: CAOFlowSourceFilter

    public init(provider: String = "", source: CAOFlowSourceFilter = .all) {
        self.provider = provider
        self.source = source
    }

    /// 不筛任何东西。
    public static let all = CAOFlowFilter()

    /// 有没有真的在筛（没筛就别显示「筛掉了 N 条」这种话）。
    public var isActive: Bool {
        !provider.isEmpty || source != .all
    }

    /// 一个 flow 是否落在过滤条件里。
    ///
    /// - Parameters:
    ///   - flow: 要判定的 flow。
    ///   - profileSources: profile 名到 profile 来源（built-in / local）的对照。读不到就传空字典。
    public func matches(_ flow: CAOFlow, profileSources: [String: String]) -> Bool {
        if !provider.isEmpty && flow.provider != provider {
            return false
        }
        if source != .all {
            let flowSource = CAOFlowSourceFilter.classify(
                profileSource: profileSources[flow.agentProfile]
            )
            if flowSource != source {
                return false
            }
        }
        return true
    }

    /// 过滤一批 flow。
    public func apply(to flows: [CAOFlow], profileSources: [String: String]) -> [CAOFlow] {
        guard isActive else { return flows }
        return flows.filter { matches($0, profileSources: profileSources) }
    }
}
