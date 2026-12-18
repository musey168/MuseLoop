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

/// 就绪协调器：缓存快照 + 按用途的 Ensure。
///
/// 三条规矩：
///   - `snapshot()` 只读缓存，不做任何原生工作；
///   - `ensure(_:purpose:)` 按用途的时效要求补齐检查，等齐了才返回；
///   - 同一个 provider 的同一个检查在飞时共享，多个调用方只跑一次原生探测。
///
/// 失败语义照旧版：探测失败或超时的观察记成 `stale`、`checkedAt` 留空，
/// 所以下一次 ensure 必然重查；连续失败时按退避节奏在后台自动重试。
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
        /// 单次安装探测的上限（秒）。
        public var installTimeout: TimeInterval
        /// 单次认证探测的上限（秒）。
        public var authenticationTimeout: TimeInterval
        /// 单次 presence（只探路径）探测的上限（秒）。规格要求 ≤500ms。
        public var presenceTimeout: TimeInterval
        /// 一轮 ensure 的整体上限（秒）：超时后剩下的 provider 不再探测。
        public var overallTimeout: TimeInterval
        /// 同时最多跑几个原生探测。
        public var maxConcurrentProbes: Int
        /// 连续失败后的自动重试退避（秒）。
        public var retryDelays: [TimeInterval]
        /// 时钟。检查里可以注入假时钟来验证时效策略。
        public var now: @Sendable () -> Date

        public init(displayTTL: TimeInterval = ReadinessPurpose.display.maxAge,
                    launchTTL: TimeInterval = ReadinessPurpose.launch.maxAge,
                    installTimeout: TimeInterval = 2,
                    authenticationTimeout: TimeInterval = 10,
                    presenceTimeout: TimeInterval = 0.5,
                    overallTimeout: TimeInterval = 45,
                    maxConcurrentProbes: Int = 4,
                    retryDelays: [TimeInterval] = [15, 60, 300],
                    now: @escaping @Sendable () -> Date = { Date() }) {
            self.displayTTL = displayTTL
            self.launchTTL = launchTTL
            self.installTimeout = installTimeout
            self.authenticationTimeout = authenticationTimeout
            self.presenceTimeout = presenceTimeout
            self.overallTimeout = overallTimeout
            self.maxConcurrentProbes = maxConcurrentProbes
            self.retryDelays = retryDelays
            self.now = now
        }

        /// 某个用途对应的时效上限。
        public func ttl(for purpose: ReadinessPurpose) -> TimeInterval {
            switch purpose {
            case .display: return displayTTL
            case .launch: return launchTTL
            }
        }
    }

    private struct Entry {
        var label: String
        /// 完整安装检查（可能启动 CLI）的观察。
        var installation: InstallationObservation?
        var authentication: AuthenticationObservation?
        /// 完整安装检查**成功**的时间；失败时留空，于是下次必然重查。
        var installCheckedAt: Date?
        var authCheckedAt: Date?
        /// 显式作废标记：invalidate 之后必须重查。
        var installInvalidated: Bool
        var authInvalidated: Bool
        /// 版本号：探测在飞时被 invalidate，探测结果就不算数。
        var installVersion: Int
        var authVersion: Int
        /// 连续失败次数，决定退避节奏。
        var failures: Int
        /// 下一次自动重试的时间。
        var nextRetryAt: Date?
        /// 重试代次：过期的重试任务自己作废。
        var retryGeneration: Int
    }

    /// 一次原生检查的结果。共享在飞检查时，多个调用方拿到同一份结果。
    private struct CheckOutcome {
        let installation: InstallationObservation?
        let authentication: AuthenticationObservation?
        /// 这一轮检查是不是失败了。失败要退避重试。
        let failed: Bool
        /// presence 探测找到的可执行文件路径。
        var path: String? = nil
    }

    private enum CheckKey: Hashable {
        case installation(String)
        case authentication(String)
        case presence(String)
    }

    private var entries: [String: Entry] = [:]
    private var order: [String] = []
    private var inFlight: [CheckKey: Task<CheckOutcome, Never>] = [:]
    private let probes: ReadinessProbing
    private let configuration: Configuration
    /// 原生探测的并发闸门：同时最多跑 maxConcurrentProbes 个。
    private let gate: AsyncSemaphore

    /// 建一个协调器。`providers` 是要跟踪的 provider 清单（通常来自 CAO）。
    public init(providers: [ProviderDescriptor],
                probes: ReadinessProbing,
                configuration: Configuration = Configuration()) {
        self.probes = probes
        self.configuration = configuration
        self.gate = AsyncSemaphore(value: max(1, configuration.maxConcurrentProbes))
        for provider in providers {
            entries[provider.id] = Entry(label: provider.label,
                                        installInvalidated: false,
                                        authInvalidated: false,
                                        installVersion: 0,
                                        authVersion: 0,
                                        failures: 0,
                                        retryGeneration: 0)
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
    /// 启动路径只准用这个入口。它有自己的短上限（默认 500ms），
    /// 并且不继承正在跑的完整检查的结论——那条检查正在用执行能力验证身份，
    /// 它的旧状态不能当作「装了」。
    public func ensurePresence(providerIDs: [String]?) async throws -> [PresenceResult] {
        let ids = try normalize(providerIDs)
        var results: [PresenceResult] = []
        for id in ids {
            guard let entry = entries[id] else { continue }
            let observation: InstallationObservation
            let path: String?
            if inFlight[.installation(id)] != nil {
                // 完整检查在飞：presence 不继承它，也不共享它。
                observation = InstallationObservation(
                    state: .unknown,
                    freshness: .fresh,
                    checkedAt: configuration.now(),
                    attemptedAt: configuration.now(),
                    reasonCode: "presence_in_flight_execution",
                    reason: "正在跑完整安装检查，路径探测不继承它的结论。"
                )
                path = nil
            } else {
                let probe = await runPresenceProbe(id)
                observation = probe.observation
                path = probe.path
            }
            results.append(PresenceResult(providerID: id,
                                         label: entry.label,
                                         installation: observation,
                                         path: path))
        }
        return results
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
        entry.installInvalidated = true
        entry.installVersion += 1
        entry.authInvalidated = true
        entry.authVersion += 1
        entry.nextRetryAt = nil
        entries[providerID] = entry
    }

    /// 显式刷新：先作废再按用途补齐。给「重新检测」用。
    public func forceEnsure(providerIDs: [String]?, purpose: ReadinessPurpose) async throws -> [ReadinessSnapshot] {
        for id in try normalize(providerIDs) {
            invalidate(providerID: id)
        }
        return try await ensure(providerIDs: providerIDs, purpose: purpose)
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
    /// 并发上限由 `maxConcurrentProbes` 控制；整体上限由 deadline 控制，
    /// 超时后剩下的 provider 不再探测（记成过期而不是假装查过）。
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

        let installNeeded = needsInstall(entry, ttl: ttl, now: now)
        var installState = entry.installation?.state
        var installFailed = false

        if installNeeded {
            let outcome = await runInstallProbe(id, deadline: deadline)
            installFailed = outcome.failed
            installState = outcome.installation?.state
            applyInstall(outcome, to: id)
        }

        if installFailed {
            // 安装没查成：认证无从谈起，保持过期。
            markAuthenticationStale(id)
            return
        }

        guard includeAuthentication else { return }

        entry = entries[id] ?? entry
        let authNeeded = needsAuthentication(entry, ttl: ttl, now: configuration.now())
        switch installState {
        case .installed:
            if authNeeded {
                let outcome = await runAuthenticationProbe(id, deadline: deadline)
                applyAuthentication(outcome, to: id)
            }
        case .notInstalled:
            if authNeeded {
                applyAuthentication(CheckOutcome(installation: nil,
                                                authentication: skippedAuthentication(),
                                                failed: false),
                                    to: id)
            }
        case .unknown, .none:
            if authNeeded {
                applyAuthentication(CheckOutcome(installation: nil,
                                                authentication: inconclusiveAuthentication(),
                                                failed: false),
                                    to: id)
            }
        }
    }

    /// 安装检查要不要跑。
    private func needsInstall(_ entry: Entry, ttl: TimeInterval, now: Date) -> Bool {
        if entry.installInvalidated { return true }
        // 失败过的检查 checkedAt 为空，于是必然重查。
        guard let checkedAt = entry.installCheckedAt else { return true }
        return now.timeIntervalSince(checkedAt) > ttl
    }

    /// 认证检查要不要跑。
    private func needsAuthentication(_ entry: Entry, ttl: TimeInterval, now: Date) -> Bool {
        if entry.authInvalidated { return true }
        guard let checkedAt = entry.authCheckedAt else { return true }
        return now.timeIntervalSince(checkedAt) > ttl
    }

    private func snapshotLocked(id: String, entry: Entry, ttl: TimeInterval, now: Date) -> ReadinessSnapshot {
        let installChecking = inFlight[.installation(id)] != nil
        let authChecking = inFlight[.authentication(id)] != nil

        let installFreshness = freshness(of: entry.installCheckedAt,
                                         ttl: ttl,
                                         now: now,
                                         invalidated: entry.installInvalidated,
                                         checking: installChecking)
        let authFreshness = freshness(of: entry.authCheckedAt,
                                      ttl: ttl,
                                      now: now,
                                      invalidated: entry.authInvalidated,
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

    /// 跑一次安装探测。成功的观察带 checkedAt；失败的只带 attemptedAt。
    private func runInstallProbe(_ id: String, deadline: Date?) async -> CheckOutcome {
        let key = CheckKey.installation(id)
        if let existing = inFlight[key] {
            // 已经有一次在飞的原生探测：共享它，不重复跑。
            let outcome = await existing.value
            inFlight[key] = nil
            return outcome
        }
        let probes = self.probes
        let timeout = configuration.installTimeout
        let gate = self.gate
        let attemptedAt = configuration.now()
        let task = Task.detached(priority: .utility) { () -> CheckOutcome in
            let finished = await Self.runBounded(timeout: timeout, gate: gate) {
                probes.probeInstallation(providerID: id)
            }
            let observation: InstallationObservation
            var failed = false
            switch finished {
            case .success(.installed(let path)):
                observation = InstallationObservation(
                    state: .installed,
                    freshness: .fresh,
                    checkedAt: attemptedAt,
                    attemptedAt: attemptedAt,
                    reasonCode: ReadinessReasonCode.installed,
                    reason: "已找到 CLI：\(path)"
                )
            case .success(.notInstalled):
                observation = InstallationObservation(
                    state: .notInstalled,
                    freshness: .fresh,
                    checkedAt: attemptedAt,
                    attemptedAt: attemptedAt,
                    reasonCode: ReadinessReasonCode.notInstalled,
                    reason: "没有在本机找到这个 provider 的 CLI。"
                )
            case .success(.unsupported(let reason)):
                observation = InstallationObservation(
                    state: .unknown,
                    freshness: .fresh,
                    checkedAt: attemptedAt,
                    attemptedAt: attemptedAt,
                    reasonCode: ReadinessReasonCode.installCheckUnsupported,
                    reason: reason
                )
            case .success(.identityPending(let reason)):
                observation = InstallationObservation(
                    state: .unknown,
                    freshness: .fresh,
                    checkedAt: attemptedAt,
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
                observation = Self.failedInstallation(reasonCode: ReadinessReasonCode.installCheckTimeout,
                                                     reason: "安装检测被取消。",
                                                     attemptedAt: attemptedAt)
            }
            return CheckOutcome(installation: observation, authentication: nil, failed: failed)
        }
        inFlight[key] = task
        let outcome = await task.value
        inFlight[key] = nil
        return outcome
    }

    /// 跑一次认证探测。
    private func runAuthenticationProbe(_ id: String, deadline: Date?) async -> CheckOutcome {
        let key = CheckKey.authentication(id)
        if let existing = inFlight[key] {
            let outcome = await existing.value
            inFlight[key] = nil
            return outcome
        }
        let probes = self.probes
        let timeout = configuration.authenticationTimeout
        let gate = self.gate
        let attemptedAt = configuration.now()
        let task = Task.detached(priority: .utility) { () -> CheckOutcome in
            let finished = await Self.runBounded(timeout: timeout, gate: gate) {
                probes.probeAuthentication(providerID: id)
            }
            let observation: AuthenticationObservation
            var failed = false
            switch finished {
            case .success(.authorized):
                observation = AuthenticationObservation(
                    state: .authorized,
                    freshness: .fresh,
                    checkedAt: attemptedAt,
                    attemptedAt: attemptedAt,
                    reasonCode: ReadinessReasonCode.authorized,
                    reason: "已登录。"
                )
            case .success(.unauthorized):
                observation = AuthenticationObservation(
                    state: .unauthorized,
                    freshness: .fresh,
                    checkedAt: attemptedAt,
                    attemptedAt: attemptedAt,
                    reasonCode: ReadinessReasonCode.unauthorized,
                    reason: "未登录。"
                )
            case .success(.configured):
                observation = AuthenticationObservation(
                    state: .configured,
                    freshness: .fresh,
                    checkedAt: attemptedAt,
                    attemptedAt: attemptedAt,
                    reasonCode: ReadinessReasonCode.authConfigured,
                    reason: "本地有凭据，但没有验证过它还能用。"
                )
            case .success(.notApplicable):
                observation = AuthenticationObservation(
                    state: .notApplicable,
                    freshness: .fresh,
                    checkedAt: attemptedAt,
                    attemptedAt: attemptedAt,
                    reasonCode: ReadinessReasonCode.authNotApplicable,
                    reason: "这个 provider 不需要登录。"
                )
            case .success(.unsupported(let reason)):
                observation = AuthenticationObservation(
                    state: .unknown,
                    freshness: .fresh,
                    checkedAt: attemptedAt,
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
                observation = Self.failedAuthentication(reasonCode: ReadinessReasonCode.authCheckTimeout,
                                                      reason: "认证检测被取消。",
                                                      attemptedAt: attemptedAt)
            }
            return CheckOutcome(installation: nil, authentication: observation, failed: failed)
        }
        inFlight[key] = task
        let outcome = await task.value
        inFlight[key] = nil
        return outcome
    }

    /// 跑一次 presence 探测：只解析路径，有自己的短上限。
    private func runPresenceProbe(_ id: String) async -> (observation: InstallationObservation, path: String?) {
        let key = CheckKey.presence(id)
        if let existing = inFlight[key] {
            let outcome = await existing.value
            inFlight[key] = nil
            let observation = outcome.installation
                ?? Self.failedInstallation(reasonCode: ReadinessReasonCode.installCheckFailed,
                                           reason: "presence 探测没有结果。",
                                           attemptedAt: configuration.now())
            return (observation, outcome.path)
        }
        let probes = self.probes
        let timeout = configuration.presenceTimeout
        let gate = self.gate
        let attemptedAt = configuration.now()
        let task = Task.detached(priority: .utility) { () -> CheckOutcome in
            let finished = await Self.runBounded(timeout: timeout, gate: gate) {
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
                    checkedAt: attemptedAt,
                    attemptedAt: attemptedAt,
                    reasonCode: ReadinessReasonCode.installed,
                    reason: found
                )
            case .success(.notInstalled):
                observation = InstallationObservation(
                    state: .notInstalled,
                    freshness: .fresh,
                    checkedAt: attemptedAt,
                    attemptedAt: attemptedAt,
                    reasonCode: ReadinessReasonCode.notInstalled,
                    reason: "没有在本机找到这个 provider 的 CLI。"
                )
            case .success(.unsupported(let reason)):
                observation = InstallationObservation(
                    state: .unknown,
                    freshness: .fresh,
                    checkedAt: attemptedAt,
                    attemptedAt: attemptedAt,
                    reasonCode: ReadinessReasonCode.installCheckUnsupported,
                    reason: reason
                )
            case .success(.identityPending(let reason)):
                observation = InstallationObservation(
                    state: .unknown,
                    freshness: .fresh,
                    checkedAt: attemptedAt,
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
                                                     reason: "路径探测超时（\(Int(timeout * 1000)) 毫秒）。",
                                                     attemptedAt: attemptedAt)
            case .cancelled:
                failed = true
                observation = Self.failedInstallation(reasonCode: ReadinessReasonCode.installCheckTimeout,
                                                     reason: "路径探测被取消。",
                                                     attemptedAt: attemptedAt)
            }
            return CheckOutcome(installation: observation, authentication: nil, failed: failed, path: path)
        }
        inFlight[key] = task
        let outcome = await task.value
        inFlight[key] = nil
        let observation = outcome.installation
            ?? Self.failedInstallation(reasonCode: ReadinessReasonCode.installCheckFailed,
                                       reason: "presence 探测没有结果。",
                                       attemptedAt: attemptedAt)
        return (observation, outcome.path)
    }

    // MARK: - 结果落库

    private func applyInstall(_ outcome: CheckOutcome, to id: String) {
        guard var entry = entries[id] else { return }
        let version = entry.installVersion
        if let observation = outcome.installation {
            entry.installation = observation
            entry.installCheckedAt = observation.checkedAt
        }
        // 探测在飞时被 invalidate 的话，这次结果不算数，下次还要查。
        if entry.installVersion == version {
            entry.installInvalidated = false
        }
        entries[id] = entry
        if outcome.failed {
            recordFailure(id)
        } else {
            recordSuccess(id)
        }
    }

    private func applyAuthentication(_ outcome: CheckOutcome, to id: String) {
        guard var entry = entries[id] else { return }
        let version = entry.authVersion
        if let observation = outcome.authentication {
            entry.authentication = observation
            entry.authCheckedAt = observation.checkedAt
        }
        if entry.authVersion == version {
            entry.authInvalidated = false
        }
        entries[id] = entry
        if outcome.failed {
            recordFailure(id)
        } else {
            recordSuccess(id)
        }
    }

    /// 安装没查成时，把认证观察标成过期（保留原状态）。
    private func markAuthenticationStale(_ id: String) {
        guard var entry = entries[id] else { return }
        entry.authInvalidated = true
        entries[id] = entry
    }

    /// 失败一次：记失败次数，按退避节奏安排后台重试。
    private func recordFailure(_ id: String) {
        guard var entry = entries[id] else { return }
        entry.failures += 1
        let delays = configuration.retryDelays
        let delay = delays.isEmpty ? 0 : delays[min(entry.failures - 1, delays.count - 1)]
        entry.nextRetryAt = configuration.now().addingTimeInterval(delay)
        entry.retryGeneration += 1
        let generation = entry.retryGeneration
        entries[id] = entry
        scheduleRetry(id, generation: generation, delay: delay)
    }

    /// 成功一次：清掉失败计数与待重试。
    private func recordSuccess(_ id: String) {
        guard var entry = entries[id] else { return }
        entry.failures = 0
        entry.nextRetryAt = nil
        entry.retryGeneration += 1
        entries[id] = entry
    }

    /// 退避重试：到点后再查一次；如果这期间已经查成功了，这一轮就作废。
    private func scheduleRetry(_ id: String, generation: Int, delay: TimeInterval) {
        guard delay > 0 else { return }
        Task { [weak self] in
            try? await Task.sleep(nanoseconds: UInt64(delay * 1_000_000_000))
            await self?.runScheduledRetry(id, generation: generation)
        }
    }

    private func runScheduledRetry(_ id: String, generation: Int) async {
        guard var entry = entries[id],
              entry.retryGeneration == generation,
              entry.nextRetryAt != nil else { return }
        entry.nextRetryAt = nil
        entries[id] = entry
        _ = try? await ensure(providerIDs: [id], purpose: .display)
    }

    // MARK: - 观察构造

    /// 失败的安装观察：**stale + checkedAt 留空**，所以下次必然重查。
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

    /// 失败的认证观察：**stale + checkedAt 留空**。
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

    private static func runBounded<T: Sendable>(timeout: TimeInterval,
                                                gate: AsyncSemaphore,
                                                _ operation: @escaping @Sendable () -> T) async -> Bounded<T> {
        // 谁先到谁算数：原生探测与超时计时赛跑。
        // 这里不能用 withTaskGroup：它会等所有子任务结束，
        // 卡住的原生探测会把超时也一起拖住。
        //
        // 注意：取消停不掉同步阻塞的探针（等子进程、Thread.sleep 这类），
        // 所以探针自己必须带上限；这里的上限只是不让调用方一直等。
        let box = FirstValueBox<Bounded<T>>()
        let operationTask = Task.detached(priority: .utility) {
            await gate.acquire()
            box.set(Bounded<T>.success(operation()))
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
final class AsyncSemaphore: @unchecked Sendable {
    private let lock = NSLock()
    private var permits: Int
    private var waiters: [CheckedContinuation<Void, Never>] = []

    init(value: Int) {
        permits = max(1, value)
    }

    /// 拿一个许可。
    func acquire() async {
        await withCheckedContinuation { continuation in
            lock.lock()
            if permits > 0 {
                permits -= 1
                lock.unlock()
                continuation.resume()
                return
            }
            waiters.append(continuation)
            lock.unlock()
        }
    }

    /// 还一个许可。
    func release() {
        lock.lock()
        if waiters.isEmpty {
            permits += 1
            lock.unlock()
            return
        }
        let waiter = waiters.removeFirst()
        lock.unlock()
        waiter.resume()
    }
}
