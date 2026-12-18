import Foundation

/// 一次安装探测的结论。
///
/// 探针只把原始输出归类成结论，原始输出不进这个类型、不进日志、不回显。
public enum InstallationProbeResult: Equatable, Sendable {
    /// 找到了 CLI。
    case installed(path: String)
    /// 确定没装。
    case notInstalled
    /// 这个 provider 不支持安装检查（例如没有可执行文件的概念）。
    case unsupported(reason: String)
    /// 在，但身份还没确认（版本或来源对不上）。
    case identityPending(reason: String)
    /// 探测失败：超时、找不到可执行文件、命令跑不起来。
    case failed(reasonCode: String, reason: String)
}

/// 一次认证探测的结论。
public enum AuthenticationProbeResult: Equatable, Sendable {
    /// 已登录。
    case authorized
    /// 确定没登录。
    case unauthorized
    /// 本地有凭据但没被验证过。不算就绪。
    case configured
    /// 不需要登录。
    case notApplicable
    /// 这个 provider 不支持认证检查。
    case unsupported(reason: String)
    /// 判断不出来（含超时与找不到可执行文件）。
    case failed(reasonCode: String, reason: String)
}

/// 就绪探测的注入口。
///
/// 真实实现去跑本机的 provider CLI；检查里注入假实现，
/// 于是不需要在检查里真的启动用户机器上的 CLI。
public protocol ReadinessProbing: Sendable {
    /// 只解析可执行文件路径：**不启动任何 agent CLI、不探认证**。
    ///
    /// 启动路径只准用这一个。规格 #69：启动只做一次有上限（≤500ms）的
    /// 二进制路径探测，不启动任何 agent CLI、不探认证。
    ///
    /// 没有这条能力的 provider 如实报「不支持」，不能在启动路径上启动 agent CLI。
    func probePresence(providerID: String) -> InstallationProbeResult
    /// 探测 provider 的安装态。
    func probeInstallation(providerID: String) -> InstallationProbeResult
    /// 探测 provider 的认证态。
    func probeAuthentication(providerID: String) -> AuthenticationProbeResult
}

/// 协调器的错误。
public enum ReadinessCoordinatorError: Error, Equatable, CustomStringConvertible {
    /// 清单里没有这个 provider。
    case unknownProvider(String)

    public var description: String {
        switch self {
        case .unknownProvider(let id):
            return "未知 provider：\(id)"
        }
    }
}

/// 失败后的退避安排。给「体检」页与检查用。
public struct ReadinessRetrySchedule: Equatable, Sendable {
    /// 安装检查的连续失败次数。
    public let installationFailures: Int
    /// 安装检查下一次允许重查的时间。
    public let installationNextRetryAt: Date?
    /// 认证检查的连续失败次数。
    public let authenticationFailures: Int
    /// 认证检查下一次允许重查的时间。
    public let authenticationNextRetryAt: Date?

    public init(installationFailures: Int,
                installationNextRetryAt: Date?,
                authenticationFailures: Int,
                authenticationNextRetryAt: Date?) {
        self.installationFailures = installationFailures
        self.installationNextRetryAt = installationNextRetryAt
        self.authenticationFailures = authenticationFailures
        self.authenticationNextRetryAt = authenticationNextRetryAt
    }
}

/// 就绪协调器：缓存快照 + 按用途的 Ensure。
///
/// 三条规矩：
///   - `snapshot()` 只读缓存，不做任何原生工作；
///   - `ensure(_:purpose:)` 按用途的时效要求补齐检查，等齐了才返回；
///   - 同一个 provider 的同一个检查在飞时共享，多个调用方只跑一次原生探测。
///
/// 失败语义照旧版：失败或超时的观察记成 `stale`，并**保留上次的状态**
/// （旧版 preserveInstallationFailure / preserveAuthenticationFailure）；
/// 连续失败时按退避节奏重试，display 用途在退避窗口内复用缓存。
public actor ReadinessCoordinator {
    /// 一个 provider 的登记信息。
    public struct ProviderDescriptor: Equatable, Sendable {
        public let id: String
        public let label: String

        public init(id: String, label: String) {
            self.id = id
            self.label = label
        }
    }

    /// 协调器的可调参数。
    public struct Configuration: Sendable {
        /// 展示用途的时效（秒）。默认取 `ReadinessPurpose.display.maxAge`。
        public var displayTTL: TimeInterval
        /// 动作用途的时效（秒）。默认取 `ReadinessPurpose.launch.maxAge`。
        public var launchTTL: TimeInterval
        /// 单次安装探测的上限（秒）。排队时间不计入。
        public var installTimeout: TimeInterval
        /// 单次认证探测的上限（秒）。排队时间不计入。
        public var authenticationTimeout: TimeInterval
        /// 单次 presence（只探路径）探测的上限（秒）。规格要求 ≤500ms。
        public var presenceTimeout: TimeInterval
        /// 一轮 ensure 的整体上限（秒）：到点后剩下的 provider 不再探测。
        public var overallTimeout: TimeInterval
        /// 同时最多跑几个原生探测。
        public var maxConcurrentProbes: Int
        /// 排队等闸门许可的上限（秒）。排队不计入单次探测上限。
        public var queueTimeout: TimeInterval
        /// 连续失败后的自动重试退避（秒）。
        public var retryDelays: [TimeInterval]
        /// 按 provider 覆盖安装探测上限（秒）。慢的 provider 需要更长。
        public var installTimeoutOverrides: [String: TimeInterval]
        /// 按 provider 覆盖认证探测上限（秒）。
        public var authenticationTimeoutOverrides: [String: TimeInterval]
        /// 时钟。检查里可以注入假时钟来验证时效策略。
        public var now: @Sendable () -> Date

        public init(displayTTL: TimeInterval = ReadinessPurpose.display.maxAge,
                    launchTTL: TimeInterval = ReadinessPurpose.launch.maxAge,
                    installTimeout: TimeInterval = 2,
                    authenticationTimeout: TimeInterval = 10,
                    presenceTimeout: TimeInterval = 0.5,
                    overallTimeout: TimeInterval = 45,
                    maxConcurrentProbes: Int = 4,
                    queueTimeout: TimeInterval = 30,
                    retryDelays: [TimeInterval] = [15, 60, 300],
                    installTimeoutOverrides: [String: TimeInterval] = [:],
                    authenticationTimeoutOverrides: [String: TimeInterval] = [:],
                    now: @escaping @Sendable () -> Date = { Date() }) {
            self.displayTTL = displayTTL
            self.launchTTL = launchTTL
            self.installTimeout = installTimeout
            self.authenticationTimeout = authenticationTimeout
            self.presenceTimeout = presenceTimeout
            self.overallTimeout = overallTimeout
            self.maxConcurrentProbes = maxConcurrentProbes
            self.queueTimeout = queueTimeout
            self.retryDelays = retryDelays
            self.installTimeoutOverrides = installTimeoutOverrides
            self.authenticationTimeoutOverrides = authenticationTimeoutOverrides
            self.now = now
        }

        /// 某个用途对应的时效上限。
        public func ttl(for purpose: ReadinessPurpose) -> TimeInterval {
            switch purpose {
            case .display: return displayTTL
            case .launch: return launchTTL
            }
        }

        /// 某个 provider 的安装探测上限。
        public func installTimeout(for providerID: String) -> TimeInterval {
            installTimeoutOverrides[providerID] ?? installTimeout
        }

        /// 某个 provider 的认证探测上限。
        public func authenticationTimeout(for providerID: String) -> TimeInterval {
            authenticationTimeoutOverrides[providerID] ?? authenticationTimeout
        }
    }

    /// 一个检查维度的失败与作废状态。
    ///
    /// 安装与认证各有一份：一次安装失败不该把认证的退避也推后。
    private struct DimensionState {
        /// 连续失败次数，决定退避节奏。
        var failures = 0
        /// 下一次允许重查的时间。
        var nextRetryAt: Date?
        /// 重试代次：过期的重试任务自己作废。
        var retryGeneration = 0
        /// 显式作废：invalidate 之后必须重查。
        var invalidated = false
        /// 上一次检查失败：必须重查。
        var stale = false
        /// 版本号：探测在飞时被 invalidate，探测结果就不算数。
        var version = 0
    }

    private struct Entry {
        var label: String
        /// 完整安装检查（可能启动 CLI）的观察。
        var installation: InstallationObservation?
        /// presence（只探路径）的观察。**不参与**完整检查的新鲜度判断。
        var presence: InstallationObservation?
        var authentication: AuthenticationObservation?
        /// 完整安装检查**成功**的时间。
        var installCheckedAt: Date?
        var authCheckedAt: Date?
        var presenceCheckedAt: Date?
        var install = DimensionState()
        var auth = DimensionState()
    }

    /// 一次原生检查的结果。共享在飞检查时，多个调用方拿到同一份结果。
    private struct CheckOutcome {
        let installation: InstallationObservation?
        let authentication: AuthenticationObservation?
        /// 这一轮检查是不是失败了。失败要退避重试。
        let failed: Bool
        /// 探测**开始**时的版本号：应用结果时和当前版本比，不一致就说明
        /// 探测在飞时被 invalidate 过，这次结果不算数。
        let version: Int
        /// presence 探测找到的可执行文件路径。
        var path: String? = nil
    }

    /// 在飞的一次探测。
    private struct InFlight {
        let task: Task<CheckOutcome, Never>
        /// 探测开始时的版本号。
        let version: Int
    }

    private enum CheckKey: Hashable {
        case installation(String)
        case authentication(String)
        case presence(String)
    }

    private var entries: [String: Entry] = [:]
    private var order: [String] = []
    private var inFlight: [CheckKey: InFlight] = [:]
    private let probes: ReadinessProbing
    private let configuration: Configuration
    /// 原生探测的并发闸门：同时最多跑 maxConcurrentProbes 个。
    private let gate: AsyncSemaphore
    /// presence 单独的闸门：启动路径的 500ms 不该排在别的探测后面。
    private let presenceGate: AsyncSemaphore

    /// 建一个协调器。`providers` 是要跟踪的 provider 清单（通常来自 CAO）。
    public init(providers: [ProviderDescriptor],
                probes: ReadinessProbing,
                configuration: Configuration = Configuration()) {
        self.probes = probes
        self.configuration = configuration
        self.gate = AsyncSemaphore(value: max(1, configuration.maxConcurrentProbes))
        self.presenceGate = AsyncSemaphore(value: max(8, configuration.maxConcurrentProbes * 4))
        for provider in providers {
            entries[provider.id] = Entry(label: provider.label)
            order.append(provider.id)
        }
    }

    /// 缓存快照：只读缓存，不做任何原生工作。
    ///
    /// 新鲜度按 `purpose` 的时效策略算：展示看五分钟，动作看三十秒。
    public func snapshot(purpose: ReadinessPurpose = .display) -> [ReadinessSnapshot] {
        let ttl = configuration.ttl(for: purpose)
        let now = configuration.now()
        return order.compactMap { id in
            guard let entry = entries[id] else { return nil }
            return snapshotLocked(id: id, entry: entry, ttl: ttl, now: now)
        }
    }

    /// 按用途补齐检查，等齐了再返回快照。
    ///
    /// - Parameters:
    ///   - providerIDs: 要保证的 provider；nil 表示全部。**只返回请求的这些**。
    ///   - purpose: 用途，决定时效策略：展示五分钟，动作三十秒。
    /// - Throws: 清单里没有的 provider 报 `ReadinessCoordinatorError.unknownProvider`。
    public func ensure(providerIDs: [String]?, purpose: ReadinessPurpose) async throws -> [ReadinessSnapshot] {
        let ids = try normalize(providerIDs)
        let deadline = configuration.now().addingTimeInterval(configuration.overallTimeout)
        await runProviders(ids, purpose: purpose, deadline: deadline, includeAuthentication: true)
        return snapshots(for: ids, purpose: purpose)
    }

    /// 只补安装检查，不探认证。
    ///
    /// 旧版的 `EnsureInstallation`：后台预热用，不该在启动路径上启动 agent CLI。
    public func ensureInstallation(providerIDs: [String]?, purpose: ReadinessPurpose) async throws -> [ReadinessSnapshot] {
        let ids = try normalize(providerIDs)
        let deadline = configuration.now().addingTimeInterval(configuration.overallTimeout)
        await runProviders(ids, purpose: purpose, deadline: deadline, includeAuthentication: false)
        return snapshots(for: ids, purpose: purpose)
    }

    /// presence-only：只解析可执行文件路径，不启动任何 agent CLI、不探认证。
    ///
    /// 启动路径只准用这个入口。它有**独立**的短上限（默认 500ms），
    /// 并且不继承正在跑的完整检查的结论——那条检查正在用执行能力验证身份，
    /// 它的旧状态不能当作「装了」。
    ///
    /// 13 个 provider 也只花一份 500ms：路径探测是并发的，而且走自己的闸门，
    /// 不排在安装/认证探测后面。
    public func ensurePresence(providerIDs: [String]?) async throws -> [PresenceResult] {
        let ids = try normalize(providerIDs)
        let deadline = configuration.now().addingTimeInterval(configuration.presenceTimeout)
        var collected: [String: PresenceResult] = [:]
        await withTaskGroup(of: (String, PresenceResult).self) { group in
            for id in ids {
                group.addTask {
                    let result = await self.presenceResult(for: id, deadline: deadline)
                    return (id, result)
                }
            }
            for await (id, result) in group {
                collected[id] = result
            }
        }
        return ids.compactMap { collected[$0] }
    }

    /// 一个 provider 的 presence 结果：走缓存、或者只探路径。
    private func presenceResult(for id: String, deadline: Date) async -> PresenceResult {
        guard let entry = entries[id] else {
            return PresenceResult(providerID: id,
                                 label: "",
                                 installation: InstallationObservation(state: .unknown,
                                                                   freshness: .stale,
                                                                   reasonCode: ReadinessReasonCode.notChecked,
                                                                   reason: "没有登记这个 provider。"))
        }
        let now = configuration.now()
        // 缓存还在就直接用：反复调 findInstalled 不该反复付这 500ms。
        if let presence = entry.presence,
           !entry.install.invalidated,
           let checkedAt = entry.presenceCheckedAt,
           now.timeIntervalSince(checkedAt) <= configuration.presenceTimeout {
            return PresenceResult(providerID: id, label: entry.label, installation: presence, path: nil)
        }
        let observation: InstallationObservation
        let path: String?
        if inFlight[.installation(id)] != nil {
            // 完整检查在飞：presence 不继承它，也不共享它。
            observation = InstallationObservation(
                state: .unknown,
                freshness: .fresh,
                checkedAt: configuration.now(),
                attemptedAt: configuration.now(),
                reasonCode: ReadinessReasonCode.presenceInFlightExecution,
                reason: "正在跑完整安装检查，路径探测不继承它的结论。"
            )
            path = nil
        } else {
            let probe = await runPresenceProbe(id, deadline: deadline)
            observation = probe.observation
            path = probe.path
        }
        var updated = entries[id] ?? entry
        updated.presence = observation
        updated.presenceCheckedAt = configuration.now()
        entries[id] = updated
        return PresenceResult(providerID: id, label: entry.label, installation: observation, path: path)
    }

    /// 启动路径要的答案：这台机器上有没有可用的 agent CLI。
    ///
    /// 只有所有 presence 检查都给出确定结论（都没找到）时才是 `.missing`；
    /// 有检查超时、失败或还在跑，就只能报 `.unconfirmed`——没找到不等于没有。
    public func findInstalled(providerIDs: [String]? = nil) async -> PresenceOutcome {
        guard let results = try? await ensurePresence(providerIDs: providerIDs) else {
            return .unconfirmed
        }
        for result in results {
            if result.installation.state == .installed, let path = result.path {
                return .found(providerID: result.providerID, path: path)
            }
        }
        var unconfirmed = false
        for result in results {
            switch result.installation.state {
            case .installed:
                continue
            case .notInstalled:
                continue
            case .unknown:
                unconfirmed = true
            }
        }
        return unconfirmed ? .unconfirmed : .missing
    }

    /// 把某个 provider 的观察标成过期，下次 ensure 会重查。
    ///
    /// 照旧版语义：**保留上次的状态**，只把新鲜度标成过期；
    /// 刷新期间界面不会从「已安装」退回「未知」。
    public func invalidate(providerID: String) {
        guard var entry = entries[providerID] else { return }
        entry.install.invalidated = true
        entry.install.version += 1
        entry.auth.invalidated = true
        entry.auth.version += 1
        entry.install.nextRetryAt = nil
        entry.auth.nextRetryAt = nil
        entries[providerID] = entry
    }

    /// 显式刷新：先作废再按用途补齐。给「重新检测」用。
    public func forceEnsure(providerIDs: [String]?, purpose: ReadinessPurpose) async throws -> [ReadinessSnapshot] {
        for id in try normalize(providerIDs) {
            invalidate(providerID: id)
        }
        return try await ensure(providerIDs: providerIDs, purpose: purpose)
    }

    /// 某个 provider 的失败退避安排。
    public func retrySchedule(providerID: String) -> ReadinessRetrySchedule {
        guard let entry = entries[providerID] else {
            return ReadinessRetrySchedule(installationFailures: 0,
                                         installationNextRetryAt: nil,
                                         authenticationFailures: 0,
                                         authenticationNextRetryAt: nil)
        }
        return ReadinessRetrySchedule(installationFailures: entry.install.failures,
                                     installationNextRetryAt: entry.install.nextRetryAt,
                                     authenticationFailures: entry.auth.failures,
                                     authenticationNextRetryAt: entry.auth.nextRetryAt)
    }

    // MARK: - 内部

    /// 只取请求的这些 provider 的快照。
    private func snapshots(for ids: [String], purpose: ReadinessPurpose) -> [ReadinessSnapshot] {
        let ttl = configuration.ttl(for: purpose)
        let now = configuration.now()
        return ids.compactMap { id in
            guard let entry = entries[id] else { return nil }
            return snapshotLocked(id: id, entry: entry, ttl: ttl, now: now)
        }
    }

    /// 规整 provider id：去重、保序；没登记的直接报错。
    private func normalize(_ providerIDs: [String]?) throws -> [String] {
        guard let providerIDs else { return order }
        var seen: Set<String> = []
        var ids: [String] = []
        for id in providerIDs {
            guard entries[id] != nil else {
                throw ReadinessCoordinatorError.unknownProvider(id)
            }
            if seen.insert(id).inserted {
                ids.append(id)
            }
        }
        return ids
    }

    /// 并发地给每个 provider 补齐检查。
    ///
    /// 并发上限由 `maxConcurrentProbes` 控制；**整体上限由 deadline 真正兜住**：
    /// 到点后剩下的 provider 不再探测，直接记成过期。
    private func runProviders(_ ids: [String],
                              purpose: ReadinessPurpose,
                              deadline: Date,
                              includeAuthentication: Bool) async {
        await withTaskGroup(of: Void.self) { group in
            for id in ids {
                group.addTask {
                    await self.ensureProvider(id,
                                             purpose: purpose,
                                             deadline: deadline,
                                             includeAuthentication: includeAuthentication)
                }
            }
        }
    }

    /// 一个 provider 的完整补齐：安装 → 认证。
    private func ensureProvider(_ id: String,
                                purpose: ReadinessPurpose,
                                deadline: Date,
                                includeAuthentication: Bool) async {
        guard var entry = entries[id] else { return }
        let ttl = configuration.ttl(for: purpose)
        let now = configuration.now()

        // 退避窗口内（display 用途）复用缓存，不重探（旧版 retry_delayed）。
        // launch 用途不吃退避：动作要的是当下状态。
        if purpose == .display, let nextRetryAt = entry.install.nextRetryAt, now < nextRetryAt {
            return
        }

        let installNeeded = needsInstall(entry, ttl: ttl, now: now)
        var installState = entry.installation?.state

        if installNeeded {
            if configuration.now() >= deadline {
                // 整体上限到了：不探了，记成过期（保留上次状态）。
                applyInstall(failureOutcome(id,
                                           reasonCode: ReadinessReasonCode.installCheckTimeout,
                                           reason: "整体检测时限到了，没再探这个 provider。"),
                            to: id)
                return
            }
            let outcome = await runInstallProbe(id, deadline: deadline)
            installState = outcome.installation?.state
            applyInstall(outcome, to: id)
        }

        guard includeAuthentication else { return }

        entry = entries[id] ?? entry
        // 安装失败时认证无从谈起；认证自己也在退避窗口里就复用缓存。
        if entry.install.stale { return }
        if purpose == .display, let nextRetryAt = entry.auth.nextRetryAt, configuration.now() < nextRetryAt {
            return
        }
        let authNeeded = needsAuthentication(entry, ttl: ttl, now: configuration.now())
        switch installState {
        case .installed:
            if authNeeded {
                if configuration.now() >= deadline {
                    applyAuthentication(failureOutcome(id,
                                                       reasonCode: ReadinessReasonCode.authCheckTimeout,
                                                       reason: "整体检测时限到了，没再探这个 provider。"),
                                        to: id)
                    return
                }
                let outcome = await runAuthenticationProbe(id, deadline: deadline)
                applyAuthentication(outcome, to: id)
            }
        case .notInstalled:
            if authNeeded {
                applyAuthentication(CheckOutcome(installation: nil,
                                                authentication: skippedAuthentication(),
                                                failed: false,
                                                version: entry.auth.version),
                                    to: id)
            }
        case .unknown, .none:
            if authNeeded {
                applyAuthentication(CheckOutcome(installation: nil,
                                                authentication: inconclusiveAuthentication(),
                                                failed: false,
                                                version: entry.auth.version),
                                    to: id)
            }
        }
    }

    /// 安装检查要不要跑。
    private func needsInstall(_ entry: Entry, ttl: TimeInterval, now: Date) -> Bool {
        if entry.install.invalidated { return true }
        if entry.install.stale { return true }
        guard let checkedAt = entry.installCheckedAt else { return true }
        return now.timeIntervalSince(checkedAt) > ttl
    }

    /// 认证检查要不要跑。
    private func needsAuthentication(_ entry: Entry, ttl: TimeInterval, now: Date) -> Bool {
        if entry.auth.invalidated { return true }
        if entry.auth.stale { return true }
        guard let checkedAt = entry.authCheckedAt else { return true }
        return now.timeIntervalSince(checkedAt) > ttl
    }

    private func snapshotLocked(id: String, entry: Entry, ttl: TimeInterval, now: Date) -> ReadinessSnapshot {
        let installChecking = inFlight[.installation(id)] != nil
        let authChecking = inFlight[.authentication(id)] != nil

        let installFreshness = freshness(of: entry.installCheckedAt,
                                         ttl: ttl,
                                         now: now,
                                         invalidated: entry.install.invalidated || entry.install.stale,
                                         checking: installChecking)
        let authFreshness = freshness(of: entry.authCheckedAt,
                                      ttl: ttl,
                                      now: now,
                                      invalidated: entry.auth.invalidated || entry.auth.stale,
                                      checking: authChecking)

        let installation = InstallationObservation(
            state: entry.installation?.state ?? .unknown,
            freshness: installFreshness,
            checkedAt: entry.installation?.checkedAt,
            attemptedAt: entry.installation?.attemptedAt,
            reasonCode: installChecking ? ReadinessReasonCode.checking
                                        : (entry.installation?.reasonCode ?? ReadinessReasonCode.notChecked),
            reason: installChecking ? "正在检测安装状态。"
                                    : (entry.installation?.reason ?? "还没有检测过安装状态。")
        )
        let authentication = AuthenticationObservation(
            state: entry.authentication?.state ?? .unknown,
            freshness: authFreshness,
            checkedAt: entry.authentication?.checkedAt,
            attemptedAt: entry.authentication?.attemptedAt,
            reasonCode: authChecking ? ReadinessReasonCode.checking
                                     : (entry.authentication?.reasonCode ?? ReadinessReasonCode.notChecked),
            reason: authChecking ? "正在检测认证状态。"
                                 : (entry.authentication?.reason ?? "还没有检测过认证状态。")
        )

        return ReadinessSnapshot(
            providerID: id,
            label: entry.label,
            installation: installation,
            authentication: authentication,
            effectiveReadiness: effectiveReadiness(installation: installation.state,
                                                  authentication: authentication.state)
        )
    }

    private func freshness(of checkedAt: Date?,
                          ttl: TimeInterval,
                          now: Date,
                          invalidated: Bool,
                          checking: Bool) -> ReadinessFreshness {
        if checking { return .checking }
        if invalidated { return .stale }
        guard let checkedAt else { return .stale }
        return now.timeIntervalSince(checkedAt) > ttl ? .stale : .fresh
    }

    // MARK: - 原生探测

    /// 跑一次安装探测。成功的观察带 checkedAt（探测返回的时刻）；
    /// 失败的只带 attemptedAt，并且**保留上次的状态**。
    private func runInstallProbe(_ id: String, deadline: Date?) async -> CheckOutcome {
        let key = CheckKey.installation(id)
        // 撞上在跑的 presence 检查：等它结束再查（旧版等 process-free 那轮结束再重试）。
        // presence 的结论不能满足正常检查——正常检查自己探。
        if let presenceCall = inFlight[.presence(id)] {
            _ = await presenceCall.task.value
            inFlight[.presence(id)] = nil
        }
        let version = entries[id]?.install.version ?? 0
        if let existing = inFlight[key] {
            // 已经有一次在飞的原生探测：共享它，不重复跑。
            let outcome = await existing.task.value
            inFlight[key] = nil
            // 探测在飞时被 invalidate 过：这次结果不算数，要重查。
            if (entries[id]?.install.version ?? 0) != existing.version {
                return await runInstallProbe(id, deadline: deadline)
            }
            return outcome
        }
        let probes = self.probes
        let timeout = configuration.installTimeout(for: id)
        let queueTimeout = configuration.queueTimeout
        let gate = self.gate
        let attemptedAt = configuration.now()
        let clock = configuration.now
        let now = configuration.now
        let task = Task.detached(priority: .utility) { () -> CheckOutcome in
            let finished = await Self.runBounded(timeout: timeout,
                                                queueTimeout: queueTimeout,
                                                deadline: deadline,
                                                now: now,
                                                gate: gate) {
                probes.probeInstallation(providerID: id)
            }
            let observation: InstallationObservation
            var failed = false
            switch finished {
            case .success(.installed(let path)):
                observation = InstallationObservation(
                    state: .installed,
                    freshness: .fresh,
                    checkedAt: clock(),
                    attemptedAt: attemptedAt,
                    reasonCode: ReadinessReasonCode.installed,
                    reason: "已找到 CLI：\(path)"
                )
            case .success(.notInstalled):
                observation = InstallationObservation(
                    state: .notInstalled,
                    freshness: .fresh,
                    checkedAt: clock(),
                    attemptedAt: attemptedAt,
                    reasonCode: ReadinessReasonCode.notInstalled,
                    reason: "没有在本机找到这个 provider 的 CLI。"
                )
            case .success(.unsupported(let reason)):
                observation = InstallationObservation(
                    state: .unknown,
                    freshness: .fresh,
                    checkedAt: clock(),
                    attemptedAt: attemptedAt,
                    reasonCode: ReadinessReasonCode.installCheckUnsupported,
                    reason: reason
                )
            case .success(.identityPending(let reason)):
                observation = InstallationObservation(
                    state: .unknown,
                    freshness: .fresh,
                    checkedAt: clock(),
                    attemptedAt: attemptedAt,
                    reasonCode: ReadinessReasonCode.installIdentityPending,
                    reason: reason
                )
            case .success(.failed(let reasonCode, let reason)):
                failed = true
                observation = Self.failedInstallation(reasonCode: reasonCode, reason: reason, attemptedAt: attemptedAt)
            case .timedOut:
                failed = true
                observation = Self.failedInstallation(reasonCode: ReadinessReasonCode.installCheckTimeout,
                                                     reason: "安装检测超时（\(Int(timeout)) 秒）。",
                                                     attemptedAt: attemptedAt)
            case .cancelled:
                failed = true
                observation = Self.failedInstallation(reasonCode: ReadinessReasonCode.installCheckCancelled,
                                                     reason: "安装检测被取消。",
                                                     attemptedAt: attemptedAt)
            }
            return CheckOutcome(installation: observation, authentication: nil, failed: failed, version: version)
        }
        inFlight[key] = InFlight(task: task, version: version)
        let outcome = await task.value
        inFlight[key] = nil
        return outcome
    }

    /// 跑一次认证探测。
    private func runAuthenticationProbe(_ id: String, deadline: Date?) async -> CheckOutcome {
        let key = CheckKey.authentication(id)
        let version = entries[id]?.auth.version ?? 0
        if let existing = inFlight[key] {
            let outcome = await existing.task.value
            inFlight[key] = nil
            if (entries[id]?.auth.version ?? 0) != existing.version {
                return await runAuthenticationProbe(id, deadline: deadline)
            }
            return outcome
        }
        let probes = self.probes
        let timeout = configuration.authenticationTimeout(for: id)
        let queueTimeout = configuration.queueTimeout
        let gate = self.gate
        let attemptedAt = configuration.now()
        let clock = configuration.now
        let now = configuration.now
        let task = Task.detached(priority: .utility) { () -> CheckOutcome in
            let finished = await Self.runBounded(timeout: timeout,
                                                queueTimeout: queueTimeout,
                                                deadline: deadline,
                                                now: now,
                                                gate: gate) {
                probes.probeAuthentication(providerID: id)
            }
            let observation: AuthenticationObservation
            var failed = false
            switch finished {
            case .success(.authorized):
                observation = AuthenticationObservation(
                    state: .authorized,
                    freshness: .fresh,
                    checkedAt: clock(),
                    attemptedAt: attemptedAt,
                    reasonCode: ReadinessReasonCode.authorized,
                    reason: "已登录。"
                )
            case .success(.unauthorized):
                observation = AuthenticationObservation(
                    state: .unauthorized,
                    freshness: .fresh,
                    checkedAt: clock(),
                    attemptedAt: attemptedAt,
                    reasonCode: ReadinessReasonCode.unauthorized,
                    reason: "未登录。"
                )
            case .success(.configured):
                observation = AuthenticationObservation(
                    state: .configured,
                    freshness: .fresh,
                    checkedAt: clock(),
                    attemptedAt: attemptedAt,
                    reasonCode: ReadinessReasonCode.authConfigured,
                    reason: "本地有凭据，但没有验证过它还能用。"
                )
            case .success(.notApplicable):
                observation = AuthenticationObservation(
                    state: .notApplicable,
                    freshness: .fresh,
                    checkedAt: clock(),
                    attemptedAt: attemptedAt,
                    reasonCode: ReadinessReasonCode.authNotApplicable,
                    reason: "这个 provider 不需要登录。"
                )
            case .success(.unsupported(let reason)):
                observation = AuthenticationObservation(
                    state: .unknown,
                    freshness: .fresh,
                    checkedAt: clock(),
                    attemptedAt: attemptedAt,
                    reasonCode: ReadinessReasonCode.authCheckUnsupported,
                    reason: reason
                )
            case .success(.failed(let reasonCode, let reason)):
                failed = true
                observation = Self.failedAuthentication(reasonCode: reasonCode, reason: reason, attemptedAt: attemptedAt)
            case .timedOut:
                failed = true
                observation = Self.failedAuthentication(reasonCode: ReadinessReasonCode.authCheckTimeout,
                                                      reason: "认证检测超时（\(Int(timeout)) 秒）。",
                                                      attemptedAt: attemptedAt)
            case .cancelled:
                failed = true
                observation = Self.failedAuthentication(reasonCode: ReadinessReasonCode.authCheckCancelled,
                                                      reason: "认证检测被取消。",
                                                      attemptedAt: attemptedAt)
            }
            return CheckOutcome(installation: nil, authentication: observation, failed: failed, version: version)
        }
        inFlight[key] = InFlight(task: task, version: version)
        let outcome = await task.value
        inFlight[key] = nil
        return outcome
    }

    /// 跑一次 presence 探测：只解析路径。
    ///
    /// 走自己的闸门（不排在安装/认证探测后面），
    /// 并且单次上限取「presence 整体预算里还剩多少」，启动路径不会拖成 6.5 秒。
    private func runPresenceProbe(_ id: String, deadline: Date) async -> (observation: InstallationObservation, path: String?) {
        let key = CheckKey.presence(id)
        if let existing = inFlight[key] {
            let outcome = await existing.task.value
            inFlight[key] = nil
            let observation = outcome.installation
                ?? Self.failedInstallation(reasonCode: ReadinessReasonCode.installCheckFailed,
                                           reason: "presence 探测没有结果。",
                                           attemptedAt: configuration.now())
            return (observation, outcome.path)
        }
        let probes = self.probes
        let queueTimeout = configuration.queueTimeout
        let gate = self.presenceGate
        let attemptedAt = configuration.now()
        let clock = configuration.now
        let now = configuration.now
        let budget = max(0, deadline.timeIntervalSince(attemptedAt))
        let task = Task.detached(priority: .utility) { () -> CheckOutcome in
            let finished = await Self.runBounded(timeout: budget,
                                                queueTimeout: queueTimeout,
                                                deadline: nil,
                                                now: now,
                                                gate: gate) {
                probes.probePresence(providerID: id)
            }
            let observation: InstallationObservation
            var path: String?
            var failed = false
            switch finished {
            case .success(.installed(let found)):
                path = found
                observation = InstallationObservation(
                    state: .installed,
                    freshness: .fresh,
                    checkedAt: clock(),
                    attemptedAt: attemptedAt,
                    reasonCode: ReadinessReasonCode.installed,
                    reason: found
                )
            case .success(.notInstalled):
                observation = InstallationObservation(
                    state: .notInstalled,
                    freshness: .fresh,
                    checkedAt: clock(),
                    attemptedAt: attemptedAt,
                    reasonCode: ReadinessReasonCode.notInstalled,
                    reason: "没有在本机找到这个 provider 的 CLI。"
                )
            case .success(.unsupported(let reason)):
                observation = InstallationObservation(
                    state: .unknown,
                    freshness: .fresh,
                    checkedAt: clock(),
                    attemptedAt: attemptedAt,
                    reasonCode: ReadinessReasonCode.installCheckUnsupported,
                    reason: reason
                )
            case .success(.identityPending(let reason)):
                observation = InstallationObservation(
                    state: .unknown,
                    freshness: .fresh,
                    checkedAt: clock(),
                    attemptedAt: attemptedAt,
                    reasonCode: ReadinessReasonCode.installIdentityPending,
                    reason: reason
                )
            case .success(.failed(let reasonCode, let reason)):
                failed = true
                observation = Self.failedInstallation(reasonCode: reasonCode, reason: reason, attemptedAt: attemptedAt)
            case .timedOut:
                failed = true
                observation = Self.failedInstallation(reasonCode: ReadinessReasonCode.installCheckTimeout,
                                                     reason: "路径探测超时（\(Int(budget * 1000)) 毫秒）。",
                                                     attemptedAt: attemptedAt)
            case .cancelled:
                failed = true
                observation = Self.failedInstallation(reasonCode: ReadinessReasonCode.installCheckCancelled,
                                                     reason: "路径探测被取消。",
                                                     attemptedAt: attemptedAt)
            }
            return CheckOutcome(installation: observation, authentication: nil, failed: failed, version: 0, path: path)
        }
        inFlight[key] = InFlight(task: task, version: 0)
        let outcome = await task.value
        inFlight[key] = nil
        let observation = outcome.installation
            ?? Self.failedInstallation(reasonCode: ReadinessReasonCode.installCheckFailed,
                                       reason: "presence 探测没有结果。",
                                       attemptedAt: attemptedAt)
        return (observation, outcome.path)
    }

    // MARK: - 结果落库

    /// 应用一次安装检查的结果。
    ///
    /// 失败时照旧版 `preserveInstallationFailure`：**保留上次的状态与检查时间**，
    /// 只把新鲜度标成过期、原因码换成这次失败的；
    /// 并且标记为「必须重查」，下一次 ensure 会重新探。
    private func applyInstall(_ outcome: CheckOutcome, to id: String) {
        guard var entry = entries[id] else { return }
        if outcome.failed, let failure = outcome.installation {
            let previousState = entry.installation?.state ?? .unknown
            let previousCheckedAt = entry.installation?.checkedAt
            entry.installation = InstallationObservation(
                state: previousState,
                freshness: .stale,
                checkedAt: previousCheckedAt,
                attemptedAt: failure.attemptedAt,
                reasonCode: failure.reasonCode,
                reason: failure.reason
            )
            // 失败之后必须重查。
            entry.install.stale = true
            // 安装没查成，认证也过期（旧版 installFailed 时把认证标成 Stale）。
            entry.auth.stale = true
        } else if let observation = outcome.installation {
            entry.installation = observation
            entry.installCheckedAt = observation.checkedAt
            entry.install.stale = false
        }
        // 探测在飞时被 invalidate 过：这次结果不算数，下次还要查。
        if entry.install.version == outcome.version {
            entry.install.invalidated = false
        }
        entries[id] = entry
        if outcome.failed {
            recordFailure(id, dimension: .installation)
        } else {
            recordSuccess(id, dimension: .installation)
        }
    }

    /// 应用一次认证检查的结果。
    private func applyAuthentication(_ outcome: CheckOutcome, to id: String) {
        guard var entry = entries[id] else { return }
        if outcome.failed, let failure = outcome.authentication {
            let previousState = entry.authentication?.state ?? .unknown
            let previousCheckedAt = entry.authentication?.checkedAt
            entry.authentication = AuthenticationObservation(
                state: previousState,
                freshness: .stale,
                checkedAt: previousCheckedAt,
                attemptedAt: failure.attemptedAt,
                reasonCode: failure.reasonCode,
                reason: failure.reason
            )
            entry.auth.stale = true
        } else if let observation = outcome.authentication {
            entry.authentication = observation
            entry.authCheckedAt = observation.checkedAt
            entry.auth.stale = false
        }
        if entry.auth.version == outcome.version {
            entry.auth.invalidated = false
        }
        entries[id] = entry
        if outcome.failed {
            recordFailure(id, dimension: .authentication)
        } else {
            recordSuccess(id, dimension: .authentication)
        }
    }

    /// 整体上限到了：造一个失败结果（保留上次状态）。
    private func failureOutcome(_ id: String, reasonCode: String, reason: String) -> CheckOutcome {
        let version = entries[id]?.install.version ?? 0
        return CheckOutcome(installation: Self.failedInstallation(reasonCode: reasonCode,
                                                                  reason: reason,
                                                                  attemptedAt: configuration.now()),
                            authentication: nil,
                            failed: true,
                            version: version)
    }

    /// 失败一次：记失败次数，按退避节奏安排后台重试。
    ///
    /// 安装与认证各记各的：一次安装失败不该把认证的退避也推后。
    private func recordFailure(_ id: String, dimension: Dimension) {
        guard var entry = entries[id] else { return }
        switch dimension {
        case .installation:
            entry.install.failures += 1
            let delay = nextDelay(for: entry.install.failures)
            entry.install.nextRetryAt = configuration.now().addingTimeInterval(delay)
            entry.install.retryGeneration += 1
            let generation = entry.install.retryGeneration
            entries[id] = entry
            scheduleRetry(id, dimension: dimension, generation: generation, delay: delay)
        case .authentication:
            entry.auth.failures += 1
            let delay = nextDelay(for: entry.auth.failures)
            entry.auth.nextRetryAt = configuration.now().addingTimeInterval(delay)
            entry.auth.retryGeneration += 1
            let generation = entry.auth.retryGeneration
            entries[id] = entry
            scheduleRetry(id, dimension: dimension, generation: generation, delay: delay)
        }
    }

    /// 成功一次：清掉失败计数与待重试。
    private func recordSuccess(_ id: String, dimension: Dimension) {
        guard var entry = entries[id] else { return }
        switch dimension {
        case .installation:
            entry.install.failures = 0
            entry.install.nextRetryAt = nil
            entry.install.retryGeneration += 1
        case .authentication:
            entry.auth.failures = 0
            entry.auth.nextRetryAt = nil
            entry.auth.retryGeneration += 1
        }
        entries[id] = entry
    }

    /// 第 n 次失败该等多久。
    private func nextDelay(for failures: Int) -> TimeInterval {
        let delays = configuration.retryDelays
        guard !delays.isEmpty else { return 0 }
        return delays[min(max(failures - 1, 0), delays.count - 1)]
    }

    /// 退避重试：到点后再查一次；如果这期间已经查成功了，这一轮就作废。
    private func scheduleRetry(_ id: String, dimension: Dimension, generation: Int, delay: TimeInterval) {
        guard delay > 0 else { return }
        Task { [weak self] in
            try? await Task.sleep(nanoseconds: UInt64(delay * 1_000_000_000))
            await self?.runScheduledRetry(id, dimension: dimension, generation: generation)
        }
    }

    private func runScheduledRetry(_ id: String, dimension: Dimension, generation: Int) async {
        guard var entry = entries[id] else { return }
        switch dimension {
        case .installation:
            guard entry.install.retryGeneration == generation, entry.install.nextRetryAt != nil else { return }
            entry.install.nextRetryAt = nil
        case .authentication:
            guard entry.auth.retryGeneration == generation, entry.auth.nextRetryAt != nil else { return }
            entry.auth.nextRetryAt = nil
        }
        entries[id] = entry
        _ = try? await ensure(providerIDs: [id], purpose: .display)
    }

    /// 检查的两个维度。
    private enum Dimension {
        case installation
        case authentication
    }

    // MARK: - 观察构造

    /// 失败的安装观察：**stale**，状态与检查时间保留上次成功的结论。
    private static func failedInstallation(reasonCode: String, reason: String, attemptedAt: Date) -> InstallationObservation {
        InstallationObservation(
            state: .unknown,
            freshness: .stale,
            checkedAt: nil,
            attemptedAt: attemptedAt,
            reasonCode: reasonCode,
            reason: reason
        )
    }

    /// 失败的认证观察：**stale**，状态与检查时间保留上次成功的结论。
    private static func failedAuthentication(reasonCode: String, reason: String, attemptedAt: Date) -> AuthenticationObservation {
        AuthenticationObservation(
            state: .unknown,
            freshness: .stale,
            checkedAt: nil,
            attemptedAt: attemptedAt,
            reasonCode: reasonCode,
            reason: reason
        )
    }

    /// 没装，认证跳过：这是一次**成功**的观察（不需要再查）。
    private func skippedAuthentication() -> AuthenticationObservation {
        let now = configuration.now()
        return AuthenticationObservation(
            state: .unknown,
            freshness: .fresh,
            checkedAt: now,
            attemptedAt: now,
            reasonCode: ReadinessReasonCode.authSkippedNotInstalled,
            reason: "provider 未安装，跳过认证检测。"
        )
    }

    /// 安装状态未知，认证无从谈起：也是一次成功的观察。
    private func inconclusiveAuthentication() -> AuthenticationObservation {
        let now = configuration.now()
        return AuthenticationObservation(
            state: .unknown,
            freshness: .fresh,
            checkedAt: now,
            attemptedAt: now,
            reasonCode: ReadinessReasonCode.authCheckInconclusive,
            reason: "安装状态未知，认证检测给不出结论。"
        )
    }

    // MARK: - 有上限的原生检查

    /// 跑一次有上限的原生检查：超时就算超时，不无限等。
    private enum Bounded<T: Sendable>: Sendable {
        case success(T)
        case timedOut
        case cancelled
    }

    /// 先排队拿闸门许可，**拿到许可后才起表**：
    /// 排队时间不计入单次探测上限（旧版在拿到 worker 槽位后才起超时）。
    private static func runBounded<T: Sendable>(timeout: TimeInterval,
                                                queueTimeout: TimeInterval,
                                                deadline: Date?,
                                                now: @escaping @Sendable () -> Date,
                                                gate: AsyncSemaphore,
                                                _ operation: @escaping @Sendable () -> T) async -> Bounded<T> {
        guard await gate.acquire(timeout: queueTimeout) else {
            // 排队排不上：当作没跑成。
            return .timedOut
        }
        // 整体上限：拿到许可后才看deadline，
        // 这样排在后面的 provider 到点就不再探（旧版到点不探、记过期）。
        if let deadline, now() >= deadline {
            gate.release()
            return .timedOut
        }
        let box = FirstValueBox<Bounded<T>>()
        let operationTask = Task.detached(priority: .utility) {
            box.set(Bounded<T>.success(operation()))
            // 探针自己跑完才还许可：挂住的探针占着槽位，
            // 所以探针自己必须带上限。
            gate.release()
        }
        let timerTask = Task.detached(priority: .utility) {
            try? await Task.sleep(nanoseconds: UInt64(max(timeout, 0) * 1_000_000_000))
            box.set(Bounded<T>.timedOut)
        }
        let first = await box.value()
        operationTask.cancel()
        timerTask.cancel()
        switch first {
        case .value(let bounded):
            return bounded
        case .cancelled:
            return .cancelled
        }
    }
}

/// 只记第一个值的盒子：并发竞速用。
public enum FirstValue<Value> {
    /// 第一个到的值。
    case value(Value)
    /// 等待方被取消。
    case cancelled
}

/// 盒子的实现：先到先得，后来者被忽略；等待方可取消。
public final class FirstValueBox<Value>: @unchecked Sendable {
    private let lock = NSLock()
    private var stored: FirstValue<Value>?
    private var waiters: [CheckedContinuation<FirstValue<Value>, Never>] = []

    public init() {}

    /// 已经写入的值；还没人写入时是 nil。
    public var current: FirstValue<Value>? {
        lock.lock()
        defer { lock.unlock() }
        return stored
    }

    /// 写入第一个值，后来的写入被忽略。
    public func set(_ value: Value) {
        store(.value(value))
    }

    /// 等待方被取消时唤醒：写取消标记，先到先得。
    public func cancel() {
        store(.cancelled)
    }

    /// 等第一个值。等待方被取消时不会永远挂着。
    public func value() async -> FirstValue<Value> {
        await withTaskCancellationHandler {
            await withCheckedContinuation { continuation in
                lock.lock()
                if let stored {
                    lock.unlock()
                    continuation.resume(returning: stored)
                    return
                }
                waiters.append(continuation)
                lock.unlock()
            }
        } onCancel: {
            self.cancel()
        }
    }

    private func store(_ value: FirstValue<Value>) {
        lock.lock()
        if stored != nil {
            lock.unlock()
            return
        }
        stored = value
        let pending = waiters
        waiters = []
        lock.unlock()
        for waiter in pending {
            waiter.resume(returning: value)
        }
    }
}

/// 原生探测的并发闸门。
///
/// 排队有上限：排不上就告诉调用方，而不是无限等。
final class AsyncSemaphore: @unchecked Sendable {
    private let lock = NSLock()
    private var permits: Int
    private var waiters: [UUID: CheckedContinuation<Bool, Never>] = [:]

    init(value: Int) {
        permits = max(1, value)
    }

    /// 拿一个许可，最多等 timeout 秒。排队时间不计入探测上限。
    func acquire(timeout: TimeInterval) async -> Bool {
        let id = UUID()
        let timer = Task.detached(priority: .utility) {
            try? await Task.sleep(nanoseconds: UInt64(max(timeout, 0) * 1_000_000_000))
            self.timeOut(id)
        }
        let acquired = await withTaskCancellationHandler {
            await withCheckedContinuation { continuation in
                lock.lock()
                if permits > 0 {
                    permits -= 1
                    lock.unlock()
                    continuation.resume(returning: true)
                    return
                }
                waiters[id] = continuation
                lock.unlock()
            }
        } onCancel: {
            self.timeOut(id)
        }
        timer.cancel()
        return acquired
    }

    /// 排队超时：把等待者从队列里摘掉，许可留给别人。
    private func timeOut(_ id: UUID) {
        lock.lock()
        guard let continuation = waiters.removeValue(forKey: id) else {
            lock.unlock()
            return
        }
        lock.unlock()
        continuation.resume(returning: false)
    }

    /// 还一个许可：优先给等着的下一个。
    func release() {
        lock.lock()
        if let next = waiters.first {
            waiters.removeValue(forKey: next.key)
            lock.unlock()
            next.value.resume(returning: true)
            return
        }
        permits += 1
        lock.unlock()
    }
}
