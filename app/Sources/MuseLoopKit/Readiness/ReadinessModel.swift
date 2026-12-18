import Foundation

/// provider 的安装态：CLI 有没有在本机找到。
///
/// 三态而不是两态：「没找到」和「找不了」必须分开——后者是读不到路径、
/// 探测超时或者根本没查过，界面提示与下一步都不同。
public enum ProviderInstallationState: String, Equatable, Sendable, CaseIterable {
    /// 找到了 CLI。
    case installed
    /// 确定没装：所有安装检查都跑完了，都没找到。
    case notInstalled = "not_installed"
    /// 判断不出来：读不到、超时、或者根本没查过。
    case unknown
}

/// provider 的认证态。
public enum ProviderAuthenticationState: String, Equatable, Sendable, CaseIterable {
    /// 已登录，探针拿到了确定的通过结论。
    case authorized
    /// 确定没登录。
    case unauthorized
    /// 本地有凭据，但没有任何东西证明它还能用。
    ///
    /// 这一态故意不算就绪：被吊销的 key 和能用的 key 在磁盘上长得一样。
    case configured
    /// 这个 provider 不需要登录（例如本地网关）。
    case notApplicable = "not_applicable"
    /// 判断不出来。
    case unknown
}

/// 有效就绪：由安装态与认证态推导出来的结论。
public enum ProviderEffectiveReadiness: String, Equatable, Sendable, CaseIterable {
    /// 能用。
    case ready
    /// 确定不能用：确定没装，或者确定没登录。
    case notReady = "not_ready"
    /// 不能下结论：要么有东西读不到，要么凭据没验证过。
    case unknown
}

/// 新鲜度：一条观察有多新，能不能直接拿来用。
public enum ReadinessFreshness: String, Equatable, Sendable, CaseIterable {
    /// 新鲜：直接满足当前用途的时效要求。
    case fresh
    /// 过期：该重查了。
    case stale
    /// 正在查：共享的一次原生探测已经在飞。
    case checking
}

/// 用途：决定用哪条时效策略。
public enum ReadinessPurpose: String, Equatable, Sendable, CaseIterable {
    /// 展示用：五分钟内的新鲜度都算数。
    case display
    /// 动作用（派活、启动）：更严，三十秒。
    case launch

    /// 该用途允许的最大观察年龄（秒）。
    ///
    /// 这是时效策略的唯一真源：协调器的默认 TTL 从这里取。
    public var maxAge: TimeInterval {
        switch self {
        case .display: return 300
        case .launch: return 30
        }
    }
}

/// 安装观察：一次安装检查的结果。
public struct InstallationObservation: Equatable, Sendable {
    public let state: ProviderInstallationState
    public let freshness: ReadinessFreshness
    /// 这次检查**成功**的时间；失败、超时或从没查过时是 nil。
    public let checkedAt: Date?
    /// 这次**尝试**的时间；只要开跑过就有值。
    public let attemptedAt: Date?
    /// 机器可读的原因码。
    public let reasonCode: String
    /// 人话原因。永远不含凭据内容。
    public let reason: String

    public init(state: ProviderInstallationState,
                freshness: ReadinessFreshness,
                checkedAt: Date? = nil,
                attemptedAt: Date? = nil,
                reasonCode: String,
                reason: String) {
        self.state = state
        self.freshness = freshness
        self.checkedAt = checkedAt
        self.attemptedAt = attemptedAt
        self.reasonCode = reasonCode
        self.reason = reason
    }
}

/// 认证观察：一次认证检查的结果。
public struct AuthenticationObservation: Equatable, Sendable {
    public let state: ProviderAuthenticationState
    public let freshness: ReadinessFreshness
    public let checkedAt: Date?
    public let attemptedAt: Date?
    public let reasonCode: String
    public let reason: String

    public init(state: ProviderAuthenticationState,
                freshness: ReadinessFreshness,
                checkedAt: Date? = nil,
                attemptedAt: Date? = nil,
                reasonCode: String,
                reason: String) {
        self.state = state
        self.freshness = freshness
        self.checkedAt = checkedAt
        self.attemptedAt = attemptedAt
        self.reasonCode = reasonCode
        self.reason = reason
    }
}

/// 一个 provider 的就绪快照：三个维度 + 新鲜度。
public struct ReadinessSnapshot: Equatable, Sendable {
    public let providerID: String
    public let label: String
    public let installation: InstallationObservation
    public let authentication: AuthenticationObservation
    /// 有效就绪。永远由安装态与认证态推导，不单独存。
    public let effectiveReadiness: ProviderEffectiveReadiness

    public init(providerID: String,
                label: String,
                installation: InstallationObservation,
                authentication: AuthenticationObservation,
                effectiveReadiness: ProviderEffectiveReadiness) {
        self.providerID = providerID
        self.label = label
        self.installation = installation
        self.authentication = authentication
        self.effectiveReadiness = effectiveReadiness
    }
}

/// 推导有效就绪：unknown 不当作否定结论，configured 也不当作就绪。
///
/// - 安装：没装 → 确定不能用；装不上来（unknown）→ 不能下结论；装了 → 看认证。
/// - 认证：authorized / not_applicable → 就绪；unauthorized → 确定不能用；
///   configured 与 unknown → 不能下结论（凭据没被验证过，既不能当就绪，
///   也不该挡住一次派活）。
public func effectiveReadiness(installation: ProviderInstallationState,
                               authentication: ProviderAuthenticationState) -> ProviderEffectiveReadiness {
    switch installation {
    case .notInstalled:
        return .notReady
    case .unknown:
        return .unknown
    case .installed:
        switch authentication {
        case .authorized, .notApplicable:
            return .ready
        case .unauthorized:
            return .notReady
        case .configured, .unknown:
            return .unknown
        }
    }
}

/// presence-only（只探路径）的结果：有没有找到 CLI，别的什么都不查。
public struct PresenceResult: Equatable, Sendable {
    public let providerID: String
    public let label: String
    /// 安装观察。presence 只填这一条，认证不参与。
    public let installation: InstallationObservation
    /// 找到的可执行文件路径；没找到时是 nil。
    public let path: String?

    public init(providerID: String, label: String, installation: InstallationObservation, path: String? = nil) {
        self.providerID = providerID
        self.label = label
        self.installation = installation
        self.path = path
    }
}

/// 启动路径要的答案：这台机器上有没有可用的 agent CLI。
public enum PresenceOutcome: Equatable, Sendable {
    /// 找到了：provider id 与它的可执行文件路径。
    case found(providerID: String, path: String)
    /// 确定没有：所有检查都跑完了，都没找到。
    case missing
    /// 不能断定没有：有检查超时、失败或还在跑。
    case unconfirmed
}

/// 就绪状态的稳定原因码。取名与旧版一致，避免打断对外契约。
public enum ReadinessReasonCode {
    public static let notChecked = "not_checked"
    public static let checking = "checking"
    public static let installed = "installed"
    public static let notInstalled = "not_installed"
    public static let installCheckUnsupported = "install_check_unsupported"
    public static let installIdentityPending = "install_identity_pending"
    public static let installCheckTimeout = "install_check_timeout"
    public static let installCheckFailed = "install_check_failed"
    public static let installCheckCancelled = "install_check_cancelled"
    public static let authorized = "authorized"
    public static let unauthorized = "unauthorized"
    public static let authConfigured = "auth_configured_unverified"
    public static let authNotApplicable = "auth_not_applicable"
    public static let authCheckUnsupported = "auth_check_unsupported"
    public static let authCheckInconclusive = "auth_check_inconclusive"
    public static let authCheckTimeout = "auth_check_timeout"
    public static let authCheckFailed = "auth_check_failed"
    public static let authCheckCancelled = "auth_check_cancelled"
    public static let authSkippedNotInstalled = "auth_skipped_not_installed"
    /// 完整安装检查在飞时，路径探测不继承它的结论。
    public static let presenceInFlightExecution = "presence_in_flight_execution"
}
