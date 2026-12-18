import Foundation
import MuseLoopKit

/// 票 #70：就绪度领域模型 + 缓存快照 + Ensure + 新鲜度。
///
/// 检查全部跑注入的假探针：不去启动用户机器上真实的 provider CLI，
/// 假探针同时提供假输出、超时与「找不到可执行文件」三种情况。
struct ReadinessModelChecks {
    static func run(_ runner: CheckRunner) {
        runner.check("安装态三态与认证态五态都有稳定的取值") {
            try requireEqual(ProviderInstallationState.installed.rawValue, "installed", "安装态 installed 的取值")
            try requireEqual(ProviderInstallationState.notInstalled.rawValue, "not_installed", "安装态 not_installed 的取值")
            try requireEqual(ProviderInstallationState.unknown.rawValue, "unknown", "安装态 unknown 的取值")
            try requireEqual(ProviderAuthenticationState.authorized.rawValue, "authorized", "认证态 authorized 的取值")
            try requireEqual(ProviderAuthenticationState.unauthorized.rawValue, "unauthorized", "认证态 unauthorized 的取值")
            try requireEqual(ProviderAuthenticationState.configured.rawValue, "configured", "认证态 configured 的取值")
            try requireEqual(ProviderAuthenticationState.notApplicable.rawValue, "not_applicable", "认证态 not_applicable 的取值")
            try requireEqual(ProviderAuthenticationState.unknown.rawValue, "unknown", "认证态 unknown 的取值")
            try requireEqual(ProviderEffectiveReadiness.ready.rawValue, "ready", "有效就绪 ready 的取值")
            try requireEqual(ProviderEffectiveReadiness.notReady.rawValue, "not_ready", "有效就绪 not_ready 的取值")
            try requireEqual(ProviderEffectiveReadiness.unknown.rawValue, "unknown", "有效就绪 unknown 的取值")
            try requireEqual(ReadinessFreshness.fresh.rawValue, "fresh", "新鲜度 fresh 的取值")
            try requireEqual(ReadinessFreshness.stale.rawValue, "stale", "新鲜度 stale 的取值")
            try requireEqual(ReadinessFreshness.checking.rawValue, "checking", "新鲜度 checking 的取值")
            // 正反例：没装与读不到必须是两个不同的态，不能合并。
            try require(ProviderInstallationState.notInstalled != ProviderInstallationState.unknown,
                       "not_installed 与 unknown 必须区分")
            try require(ProviderAuthenticationState.configured != ProviderAuthenticationState.authorized,
                       "configured 与 authorized 必须区分")
        }

        runner.check("有效就绪按安装态与认证态推导，三种结论都覆盖到") {
            // 全表：3 种安装态 × 5 种认证态。
            let expected: [ProviderInstallationState: [ProviderAuthenticationState: ProviderEffectiveReadiness]] = [
                .installed: [
                    .authorized: .ready,
                    .notApplicable: .ready,
                    .unauthorized: .notReady,
                    .configured: .unknown,
                    .unknown: .unknown
                ],
                .notInstalled: [
                    .authorized: .notReady,
                    .notApplicable: .notReady,
                    .unauthorized: .notReady,
                    .configured: .notReady,
                    .unknown: .notReady
                ],
                .unknown: [
                    .authorized: .unknown,
                    .notApplicable: .unknown,
                    .unauthorized: .unknown,
                    .configured: .unknown,
                    .unknown: .unknown
                ]
            ]
            for (installation, byAuth) in expected {
                for (authentication, want) in byAuth {
                    let got = effectiveReadiness(installation: installation, authentication: authentication)
                    try requireEqual(got, want, "安装 \(installation.rawValue) + 认证 \(authentication.rawValue) 的有效就绪")
                }
            }
        }

        runner.check("configured 明确不算就绪，且与 unknown 分得开") {
            let configured = effectiveReadiness(installation: .installed, authentication: .configured)
            try require(configured != .ready, "configured 不得算就绪，实际 \(configured.rawValue)")
            let unknown = effectiveReadiness(installation: .installed, authentication: .unknown)
            try require(unknown != .ready, "unknown 不得算就绪，实际 \(unknown.rawValue)")
            // configured 与 unknown 在状态层就是两个值，界面能分开显示。
            try require(ProviderAuthenticationState.configured != ProviderAuthenticationState.unknown,
                       "configured 与 unknown 必须区分")
            // 没装（确定）与读不到（不确定）也不该合并。
            try require(effectiveReadiness(installation: .notInstalled, authentication: .unknown) !=
                       effectiveReadiness(installation: .unknown, authentication: .unknown),
                       "not_installed 与 unknown 的有效就绪必须区分")
        }

        runner.check("用途策略：展示五分钟、动作三十秒") {
            try requireEqual(ReadinessPurpose.display.maxAge, 300, "展示用途的时效")
            try requireEqual(ReadinessPurpose.launch.maxAge, 30, "动作用途的时效")
            try require(ReadinessPurpose.display.maxAge > ReadinessPurpose.launch.maxAge,
                       "展示用途应当比动作用途宽松")
            try requireEqual(ReadinessPurpose.allCases.count, 2, "用途的数量")
        }

        runner.checkAsync("缓存快照不做任何原生工作") {
            let probe = ScriptedReadinessProbe()
            let coordinator = ReadinessCoordinator(
                providers: [ReadinessCoordinator.ProviderDescriptor(id: "codex", label: "Codex")],
                probes: probe
            )
            let snapshot = await coordinator.snapshot()
            try requireEqual(snapshot.count, 1, "快照条数")
            try requireEqual(probe.installationCallCount, 0, "读快照时的安装探测次数")
            try requireEqual(probe.authenticationCallCount, 0, "读快照时的认证探测次数")
            // 读出来的还是没查过的样子。
            try requireEqual(snapshot[0].installation.state, .unknown, "没查过的安装态")
            try requireEqual(snapshot[0].installation.freshness, .stale, "没查过的新鲜度")
            try requireEqual(snapshot[0].installation.reasonCode, ReadinessReasonCode.notChecked, "没查过的原因码")
            try requireEqual(snapshot[0].effectiveReadiness, .unknown, "没查过的有效就绪")
        }

        runner.checkAsync("Ensure 补齐检查后给出就绪结论") {
            let probe = ScriptedReadinessProbe()
            probe.setInstallation("codex", .installed(path: "/usr/local/bin/codex"))
            probe.setAuthentication("codex", .authorized)
            let coordinator = ReadinessCoordinator(
                providers: [ReadinessCoordinator.ProviderDescriptor(id: "codex", label: "Codex")],
                probes: probe
            )
            let snapshots = await coordinator.ensure(providerIDs: nil, purpose: .display)
            try requireEqual(snapshots.count, 1, "快照条数")
            try requireEqual(snapshots[0].installation.state, .installed, "安装态")
            try requireEqual(snapshots[0].installation.freshness, .fresh, "安装观察的新鲜度")
            try requireEqual(snapshots[0].authentication.state, .authorized, "认证态")
            try requireEqual(snapshots[0].effectiveReadiness, .ready, "有效就绪")
            try requireEqual(probe.installationCallCount, 1, "安装探测次数")
            try requireEqual(probe.authenticationCallCount, 1, "认证探测次数")
            // 再读一次缓存：不会重复跑原生探测。
            _ = await coordinator.snapshot()
            try requireEqual(probe.installationCallCount, 1, "读缓存后的安装探测次数")
        }

        runner.checkAsync("共享在飞检查：并发的 Ensure 只跑一次原生探测") {
            let probe = ScriptedReadinessProbe()
            probe.setInstallation("codex", .installed(path: "/usr/local/bin/codex"))
            probe.setAuthentication("codex", .authorized)
            probe.setDelay("codex", 0.4)
            let coordinator = ReadinessCoordinator(
                providers: [ReadinessCoordinator.ProviderDescriptor(id: "codex", label: "Codex")],
                probes: probe
            )
            await withTaskGroup(of: Void.self) { group in
                for _ in 0..<5 {
                    group.addTask {
                        _ = await coordinator.ensure(providerIDs: ["codex"], purpose: .display)
                    }
                }
            }
            try requireEqual(probe.installationCallCount, 1, "共享后的安装探测次数")
            try requireEqual(probe.authenticationCallCount, 1, "共享后的认证探测次数")
        }

        runner.checkAsync("用途决定要不要重查：展示五分钟，动作三十秒") {
            let clock = FakeClock(start: Date(timeIntervalSince1970: 1_700_000_000))
            let probe = ScriptedReadinessProbe()
            probe.setInstallation("codex", .installed(path: "/usr/local/bin/codex"))
            probe.setAuthentication("codex", .authorized)
            let configuration = ReadinessCoordinator.Configuration(now: { clock.now })
            let coordinator = ReadinessCoordinator(
                providers: [ReadinessCoordinator.ProviderDescriptor(id: "codex", label: "Codex")],
                probes: probe,
                configuration: configuration
            )
            _ = await coordinator.ensure(providerIDs: nil, purpose: .display)
            try requireEqual(probe.installationCallCount, 1, "首次检测的安装探测次数")

            // 过去一分钟：展示用途仍然新鲜，动作用途已经过期。
            clock.advance(by: 60)
            let display = await coordinator.snapshot(purpose: .display)
            try requireEqual(display[0].installation.freshness, .fresh, "展示用途的新鲜度")
            let launch = await coordinator.snapshot(purpose: .launch)
            try requireEqual(launch[0].installation.freshness, .stale, "动作用途的新鲜度")

            // 展示用途不重查。
            _ = await coordinator.ensure(providerIDs: nil, purpose: .display)
            try requireEqual(probe.installationCallCount, 1, "展示用途重查后的安装探测次数")

            // 动作用途过期，必须重查。
            _ = await coordinator.ensure(providerIDs: nil, purpose: .launch)
            try requireEqual(probe.installationCallCount, 2, "动作用途重查后的安装探测次数")
            try requireEqual(probe.authenticationCallCount, 2, "动作用途重查后的认证探测次数")
        }

        runner.checkAsync("探针可注入：假输出、超时、找不到可执行文件") {
            // 假输出：探针给出的失败结论原样进状态与原因码。
            let probe = ScriptedReadinessProbe()
            probe.setInstallation("broken", .failed(reasonCode: "install_probe_failed", reason: "可执行文件跑不起来。"))
            probe.setAuthentication("broken", .failed(reasonCode: "auth_probe_failed", reason: "没有可执行文件。"))
            let coordinator = ReadinessCoordinator(
                providers: [ReadinessCoordinator.ProviderDescriptor(id: "broken", label: "Broken")],
                probes: probe
            )
            let snapshots = await coordinator.ensure(providerIDs: nil, purpose: .display)
            try requireEqual(snapshots[0].installation.state, .unknown, "失败探测后的安装态")
            try requireEqual(snapshots[0].installation.reasonCode, "install_probe_failed", "失败探测后的原因码")
            try requireEqual(snapshots[0].authentication.state, .unknown, "失败探测后的认证态")
            try requireEqual(snapshots[0].authentication.reasonCode, "auth_probe_failed", "失败探测后的认证原因码")
            try requireEqual(snapshots[0].effectiveReadiness, .unknown, "失败探测后的有效就绪")

            // 超时：探针卡住，协调器按上限收手，不拖死。
            let slow = ScriptedReadinessProbe()
            slow.setInstallation("slow", .installed(path: "/usr/local/bin/slow"))
            slow.setDelay("slow", 3)
            let timeoutCoordinator = ReadinessCoordinator(
                providers: [ReadinessCoordinator.ProviderDescriptor(id: "slow", label: "Slow")],
                probes: slow,
                configuration: ReadinessCoordinator.Configuration(installTimeout: 0.3, authenticationTimeout: 0.3)
            )
            let started = Date()
            let timedOut = await timeoutCoordinator.ensure(providerIDs: nil, purpose: .display)
            let elapsed = Date().timeIntervalSince(started)
            try require(elapsed < 2.5, "超时应当按上限收手，实际耗时 \(elapsed) 秒")
            try requireEqual(timedOut[0].installation.state, .unknown, "超时后的安装态")
            try requireEqual(timedOut[0].installation.reasonCode, ReadinessReasonCode.installProbeTimeout, "超时后的原因码")
            try requireEqual(timedOut[0].authentication.reasonCode, ReadinessReasonCode.authProbeTimeout, "超时后的认证原因码")

            // 找不到可执行文件：安装态是「确定没装」，不是 unknown。
            let missing = ScriptedReadinessProbe()
            missing.setInstallation("missing", .notInstalled)
            let missingCoordinator = ReadinessCoordinator(
                providers: [ReadinessCoordinator.ProviderDescriptor(id: "missing", label: "Missing")],
                probes: missing
            )
            let missingSnapshots = await missingCoordinator.ensure(providerIDs: nil, purpose: .display)
            try requireEqual(missingSnapshots[0].installation.state, .notInstalled, "找不到可执行文件时的安装态")
            try requireEqual(missingSnapshots[0].effectiveReadiness, .notReady, "找不到可执行文件时的有效就绪")
            // 没装就不探认证。
            try requireEqual(missing.authenticationCallCount, 0, "未安装时的认证探测次数")
            try requireEqual(missingSnapshots[0].authentication.reasonCode, ReadinessReasonCode.authSkippedNotInstalled,
                             "未安装时的认证原因码")
        }

        runner.checkAsync("检查期间在飞的那次探测，新鲜度是 checking") {
            let probe = ScriptedReadinessProbe()
            probe.setInstallation("codex", .installed(path: "/usr/local/bin/codex"))
            probe.setAuthentication("codex", .authorized)
            probe.setDelay("codex", 2)
            let coordinator = ReadinessCoordinator(
                providers: [ReadinessCoordinator.ProviderDescriptor(id: "codex", label: "Codex")],
                probes: probe
            )
            let worker = Task {
                _ = await coordinator.ensure(providerIDs: ["codex"], purpose: .display)
            }
            try await Task.sleep(nanoseconds: 300_000_000)
            let during = await coordinator.snapshot()
            try requireEqual(during[0].installation.freshness, .checking, "在飞时的安装新鲜度")
            _ = await worker.value
            let after = await coordinator.snapshot()
            try requireEqual(after[0].installation.freshness, .fresh, "查完后的安装新鲜度")
        }
    }
}

/// 检查用的假探针：能给出假输出、能模拟超时、能模拟找不到可执行文件，
/// 并且记下被调了几次，用来证明「共享在飞检查只跑一次」。
final class ScriptedReadinessProbe: ReadinessProbing, @unchecked Sendable {
    private let lock = NSLock()
    private var installations: [String: InstallationProbeResult] = [:]
    private var authentications: [String: AuthenticationProbeResult] = [:]
    private var delays: [String: TimeInterval] = [:]
    private var installationCalls = 0
    private var authenticationCalls = 0

    func setInstallation(_ providerID: String, _ result: InstallationProbeResult) {
        lock.lock()
        defer { lock.unlock() }
        installations[providerID] = result
    }

    func setAuthentication(_ providerID: String, _ result: AuthenticationProbeResult) {
        lock.lock()
        defer { lock.unlock() }
        authentications[providerID] = result
    }

    /// 让这个 provider 的探测慢一点，用来制造「在飞」与超时。
    func setDelay(_ providerID: String, _ seconds: TimeInterval) {
        lock.lock()
        defer { lock.unlock() }
        delays[providerID] = seconds
    }

    var installationCallCount: Int {
        lock.lock()
        defer { lock.unlock() }
        return installationCalls
    }

    var authenticationCallCount: Int {
        lock.lock()
        defer { lock.unlock() }
        return authenticationCalls
    }

    func probeInstallation(providerID: String) -> InstallationProbeResult {
        let delay: TimeInterval
        let result: InstallationProbeResult
        lock.lock()
        installationCalls += 1
        delay = delays[providerID] ?? 0
        result = installations[providerID] ?? .failed(reasonCode: "install_probe_failed",
                                                     reason: "没有配置这个 provider 的假探测。")
        lock.unlock()
        if delay > 0 {
            Thread.sleep(forTimeInterval: delay)
        }
        return result
    }

    func probeAuthentication(providerID: String) -> AuthenticationProbeResult {
        let delay: TimeInterval
        let result: AuthenticationProbeResult
        lock.lock()
        authenticationCalls += 1
        delay = delays[providerID] ?? 0
        result = authentications[providerID] ?? .failed(reasonCode: "auth_probe_failed",
                                                       reason: "没有配置这个 provider 的假探测。")
        lock.unlock()
        if delay > 0 {
            Thread.sleep(forTimeInterval: delay)
        }
        return result
    }
}

/// 检查用的假时钟：只往前推，不看真实时间。
final class FakeClock: @unchecked Sendable {
    private let lock = NSLock()
    private var current: Date

    init(start: Date) {
        current = start
    }

    var now: Date {
        lock.lock()
        defer { lock.unlock() }
        return current
    }

    func advance(by seconds: TimeInterval) {
        lock.lock()
        defer { lock.unlock() }
        current = current.addingTimeInterval(seconds)
    }
}
