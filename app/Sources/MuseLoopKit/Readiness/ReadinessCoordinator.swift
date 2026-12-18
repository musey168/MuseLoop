import Foundation

/// 一次安装探测的结论。
///
/// 探针只把原始输出归类成结论，原始输出不进这个类型、不进日志、不回显。
public enum InstallationProbeResult: Equatable, Sendable {
    /// 找到了 CLI。
    case installed(path: String)
    /// 确定没装。
    case notInstalled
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
    /// 判断不出来（含超时与找不到可执行文件）。
    case failed(reasonCode: String, reason: String)
}

/// 就绪探测的注入口。
///
/// 真实实现去跑本机的 provider CLI；检查里注入假实现，
/// 于是不需要在检查里真的启动用户机器上的 CLI。
public protocol ReadinessProbing: Sendable {
    /// 探测 provider 的安装态。
    func probeInstallation(providerID: String) -> InstallationProbeResult
    /// 探测 provider 的认证态。
    func probeAuthentication(providerID: String) -> AuthenticationProbeResult
}

/// 就绪协调器：缓存快照 + 按用途的 Ensure。
///
/// 三条规矩：
///   - `snapshot()` 只读缓存，不做任何原生工作；
///   - `ensure(_:purpose:)` 按用途的时效要求补齐检查，等齐了才返回；
///   - 同一个 provider 的同一个检查在飞时共享，多个调用方只跑一次原生探测。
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
        /// 展示用途的时效（秒）。默认五分钟。
        public var displayTTL: TimeInterval
        /// 动作用途的时效（秒）。默认三十秒。
        public var launchTTL: TimeInterval
        /// 单次安装探测的上限（秒）。
        public var installTimeout: TimeInterval
        /// 单次认证探测的上限（秒）。
        public var authenticationTimeout: TimeInterval
        /// 时钟。检查里可以注入假时钟来验证时效策略。
        public var now: @Sendable () -> Date

        public init(displayTTL: TimeInterval = 300,
                    launchTTL: TimeInterval = 30,
                    installTimeout: TimeInterval = 2,
                    authenticationTimeout: TimeInterval = 10,
                    now: @escaping @Sendable () -> Date = { Date() }) {
            self.displayTTL = displayTTL
            self.launchTTL = launchTTL
            self.installTimeout = installTimeout
            self.authenticationTimeout = authenticationTimeout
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
        var installation: InstallationObservation?
        var authentication: AuthenticationObservation?
        var installCheckedAt: Date?
        var authenticationCheckedAt: Date?
    }

    /// 一次原生检查的结果。共享在飞检查时，多个调用方拿到同一份结果。
    private struct CheckOutcome {
        let installation: InstallationObservation?
        let authentication: AuthenticationObservation?
    }

    private enum CheckKey: Hashable {
        case installation(String)
        case authentication(String)
    }

    private var entries: [String: Entry] = [:]
    private var order: [String] = []
    private var inFlight: [CheckKey: Task<CheckOutcome, Never>] = [:]
    private let probes: ReadinessProbing
    private let configuration: Configuration

    /// 建一个协调器。`providers` 是要跟踪的 provider 清单（通常来自 CAO）。
    public init(providers: [ProviderDescriptor],
                probes: ReadinessProbing,
                configuration: Configuration = Configuration()) {
        self.probes = probes
        self.configuration = configuration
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
    ///   - providerIDs: 要保证的 provider；nil 表示全部。
    ///   - purpose: 用途，决定时效策略：展示五分钟，动作三十秒。
    public func ensure(providerIDs: [String]?, purpose: ReadinessPurpose) async -> [ReadinessSnapshot] {
        let ids = providerIDs.map { Array(Set($0)) } ?? order
        for id in ids where entries[id] != nil {
            await runInstallationCheckIfNeeded(id, purpose: purpose)
        }
        for id in ids where entries[id] != nil {
            await runAuthenticationCheckIfNeeded(id, purpose: purpose)
        }
        return snapshot(purpose: purpose)
    }

    /// 把某个 provider 的观察标成过期，下次 ensure 会重查。
    public func invalidate(providerID: String) {
        guard var entry = entries[providerID] else { return }
        entry.installation = nil
        entry.authentication = nil
        entry.installCheckedAt = nil
        entry.authenticationCheckedAt = nil
        entries[providerID] = entry
    }

    // MARK: - 内部

    private func snapshotLocked(id: String, entry: Entry, ttl: TimeInterval, now: Date) -> ReadinessSnapshot {
        let installFreshness = freshness(of: entry.installCheckedAt,
                                         ttl: ttl,
                                         now: now,
                                         checking: inFlight[.installation(id)] != nil)
        let authFreshness = freshness(of: entry.authenticationCheckedAt,
                                      ttl: ttl,
                                      now: now,
                                      checking: inFlight[.authentication(id)] != nil)

        // 没查过的观察用占位值：状态是 unknown、原因是「还没查过」。
        let installationState = entry.installation?.state ?? .unknown
        let authenticationState = entry.authentication?.state ?? .unknown

        let installation = InstallationObservation(
            state: installationState,
            freshness: installFreshness,
            checkedAt: entry.installation?.checkedAt,
            reasonCode: entry.installation?.reasonCode ?? ReadinessReasonCode.notChecked,
            reason: entry.installation?.reason ?? "还没有检测过安装状态。"
        )
        let authentication = AuthenticationObservation(
            state: authenticationState,
            freshness: authFreshness,
            checkedAt: entry.authentication?.checkedAt,
            reasonCode: entry.authentication?.reasonCode ?? ReadinessReasonCode.notChecked,
            reason: entry.authentication?.reason ?? "还没有检测过认证状态。"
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

    private func freshness(of checkedAt: Date?, ttl: TimeInterval, now: Date, checking: Bool) -> ReadinessFreshness {
        if checking { return .checking }
        guard let checkedAt else { return .stale }
        return now.timeIntervalSince(checkedAt) > ttl ? .stale : .fresh
    }

    private func runInstallationCheckIfNeeded(_ id: String, purpose: ReadinessPurpose) async {
        guard var entry = entries[id] else { return }
        let ttl = configuration.ttl(for: purpose)
        let now = configuration.now()
        let needsCheck = entry.installCheckedAt.map { now.timeIntervalSince($0) > ttl } ?? true
        guard needsCheck else { return }

        let key = CheckKey.installation(id)
        let task: Task<CheckOutcome, Never>
        if let existing = inFlight[key] {
            // 已经有一次在飞的原生探测：共享它，不重复跑。
            task = existing
        } else {
            let probes = self.probes
            let timeout = configuration.installTimeout
            let started = configuration.now()
            let created = Task.detached(priority: .utility) { () -> CheckOutcome in
                let finished = await Self.runBounded(timeout: timeout) {
                    probes.probeInstallation(providerID: id)
                }
                let observation: InstallationObservation
                switch finished {
                case .success(.installed(let path)):
                    observation = InstallationObservation(
                        state: .installed,
                        freshness: .fresh,
                        checkedAt: started,
                        reasonCode: ReadinessReasonCode.installed,
                        reason: "已找到 CLI：\(path)"
                    )
                case .success(.notInstalled):
                    observation = InstallationObservation(
                        state: .notInstalled,
                        freshness: .fresh,
                        checkedAt: started,
                        reasonCode: ReadinessReasonCode.notInstalled,
                        reason: "没有在本机找到这个 provider 的 CLI。"
                    )
                case .success(.failed(let reasonCode, let reason)):
                    observation = InstallationObservation(
                        state: .unknown,
                        freshness: .fresh,
                        checkedAt: started,
                        reasonCode: reasonCode,
                        reason: reason
                    )
                case .timedOut:
                    observation = InstallationObservation(
                        state: .unknown,
                        freshness: .fresh,
                        checkedAt: started,
                        reasonCode: ReadinessReasonCode.installProbeTimeout,
                        reason: "安装检测超时（\(Int(timeout)) 秒）。"
                    )
                }
                return CheckOutcome(installation: observation, authentication: nil)
            }
            inFlight[key] = created
            task = created
        }
        let outcome = await task.value
        inFlight[key] = nil
        entry = entries[id] ?? entry
        entry.installation = outcome.installation
        entry.installCheckedAt = outcome.installation?.checkedAt ?? configuration.now()
        entries[id] = entry
    }

    private func runAuthenticationCheckIfNeeded(_ id: String, purpose: ReadinessPurpose) async {
        guard var entry = entries[id] else { return }
        let ttl = configuration.ttl(for: purpose)
        let now = configuration.now()
        let needsCheck = entry.authenticationCheckedAt.map { now.timeIntervalSince($0) > ttl } ?? true
        guard needsCheck else { return }

        // 确定没装就不探认证：没有可执行文件，认证检查必然无意义。
        if entry.installation?.state == .notInstalled {
            entry.authentication = AuthenticationObservation(
                state: .unknown,
                freshness: .fresh,
                checkedAt: configuration.now(),
                reasonCode: ReadinessReasonCode.authSkippedNotInstalled,
                reason: "provider 未安装，跳过认证检测。"
            )
            entry.authenticationCheckedAt = configuration.now()
            entries[id] = entry
            return
        }

        let key = CheckKey.authentication(id)
        let task: Task<CheckOutcome, Never>
        if let existing = inFlight[key] {
            task = existing
        } else {
            let probes = self.probes
            let timeout = configuration.authenticationTimeout
            let started = configuration.now()
            let created = Task.detached(priority: .utility) { () -> CheckOutcome in
                let finished = await Self.runBounded(timeout: timeout) {
                    probes.probeAuthentication(providerID: id)
                }
                let observation: AuthenticationObservation
                switch finished {
                case .success(.authorized):
                    observation = AuthenticationObservation(
                        state: .authorized,
                        freshness: .fresh,
                        checkedAt: started,
                        reasonCode: ReadinessReasonCode.authorized,
                        reason: "已登录。"
                    )
                case .success(.unauthorized):
                    observation = AuthenticationObservation(
                        state: .unauthorized,
                        freshness: .fresh,
                        checkedAt: started,
                        reasonCode: ReadinessReasonCode.unauthorized,
                        reason: "未登录。"
                    )
                case .success(.configured):
                    observation = AuthenticationObservation(
                        state: .configured,
                        freshness: .fresh,
                        checkedAt: started,
                        reasonCode: ReadinessReasonCode.authConfigured,
                        reason: "本地有凭据，但没有验证过它还能用。"
                    )
                case .success(.notApplicable):
                    observation = AuthenticationObservation(
                        state: .notApplicable,
                        freshness: .fresh,
                        checkedAt: started,
                        reasonCode: ReadinessReasonCode.authNotApplicable,
                        reason: "这个 provider 不需要登录。"
                    )
                case .success(.failed(let reasonCode, let reason)):
                    observation = AuthenticationObservation(
                        state: .unknown,
                        freshness: .fresh,
                        checkedAt: started,
                        reasonCode: reasonCode,
                        reason: reason
                    )
                case .timedOut:
                    observation = AuthenticationObservation(
                        state: .unknown,
                        freshness: .fresh,
                        checkedAt: started,
                        reasonCode: ReadinessReasonCode.authProbeTimeout,
                        reason: "认证检测超时（\(Int(timeout)) 秒）。"
                    )
                }
                return CheckOutcome(installation: nil, authentication: observation)
            }
            inFlight[key] = created
            task = created
        }
        let outcome = await task.value
        inFlight[key] = nil
        entry = entries[id] ?? entry
        entry.authentication = outcome.authentication
        entry.authenticationCheckedAt = outcome.authentication?.checkedAt ?? configuration.now()
        entries[id] = entry
    }

    /// 跑一次有上限的原生检查：超时就算超时，不无限等。
    private enum Bounded<T: Sendable>: Sendable {
        case success(T)
        case timedOut
    }

    private static func runBounded<T: Sendable>(timeout: TimeInterval,
                                                _ operation: @escaping @Sendable () -> T) async -> Bounded<T> {
        // 谁先到谁算数：原生探测与超时计时赛跑。
        // 这里不能用 withTaskGroup：它会等所有子任务结束，
        // 卡住的原生探测会把超时也一起拖住。
        let box = FirstValueBox<Bounded<T>>()
        let operationTask = Task.detached(priority: .utility) {
            box.set(Bounded<T>.success(operation()))
        }
        let timerTask = Task.detached(priority: .utility) {
            try? await Task.sleep(nanoseconds: UInt64(max(timeout, 0) * 1_000_000_000))
            box.set(Bounded<T>.timedOut)
        }
        let first = await box.value()
        operationTask.cancel()
        timerTask.cancel()
        return first
    }
}

/// 只记第一个值的盒子：探测与计时器赛跑时用。
private final class FirstValueBox<Value>: @unchecked Sendable {
    private let lock = NSLock()
    private var stored: Value?
    private var waiters: [CheckedContinuation<Value, Never>] = []

    /// 写入第一个值，后来的写入被忽略。
    func set(_ value: Value) {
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

    /// 等第一个值。
    func value() async -> Value {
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
    }
}
