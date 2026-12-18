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
            try require(ProviderAuthenticationState.configured != ProviderAuthenticationState.unknown,
                       "configured 与 unknown 必须区分")
            try require(effectiveReadiness(installation: .notInstalled, authentication: .unknown) !=
                       effectiveReadiness(installation: .unknown, authentication: .unknown),
                       "not_installed 与 unknown 的有效就绪必须区分")
        }

        runner.check("用途策略只有一个真源：展示五分钟、动作三十秒") {
            try requireEqual(ReadinessPurpose.display.maxAge, 300, "展示用途的时效")
            try requireEqual(ReadinessPurpose.launch.maxAge, 30, "动作用途的时效")
            try require(ReadinessPurpose.display.maxAge > ReadinessPurpose.launch.maxAge,
                       "展示用途应当比动作用途宽松")
            try requireEqual(ReadinessPurpose.allCases.count, 2, "用途的数量")
            let configuration = ReadinessCoordinator.Configuration()
            try requireEqual(configuration.displayTTL, ReadinessPurpose.display.maxAge, "协调器的展示时效默认值")
            try requireEqual(configuration.launchTTL, ReadinessPurpose.launch.maxAge, "协调器的动作时效默认值")
            try requireEqual(configuration.ttl(for: .display), ReadinessPurpose.display.maxAge, "协调器取的展示时效")
            try requireEqual(configuration.ttl(for: .launch), ReadinessPurpose.launch.maxAge, "协调器取的动作时效")
        }

        runner.check("原因码与旧版一致，不另起一套名字") {
            try requireEqual(ReadinessReasonCode.installCheckTimeout, "install_check_timeout", "安装超时原因码")
            try requireEqual(ReadinessReasonCode.installCheckFailed, "install_check_failed", "安装失败原因码")
            try requireEqual(ReadinessReasonCode.authCheckTimeout, "auth_check_timeout", "认证超时原因码")
            try requireEqual(ReadinessReasonCode.authCheckFailed, "auth_check_failed", "认证失败原因码")
            try requireEqual(ReadinessReasonCode.authCheckInconclusive, "auth_check_inconclusive", "认证无结论原因码")
            try requireEqual(ReadinessReasonCode.authConfigured, "auth_configured_unverified", "凭据未验证原因码")
            try requireEqual(ReadinessReasonCode.installCheckUnsupported, "install_check_unsupported", "不支持安装检查原因码")
            try requireEqual(ReadinessReasonCode.authCheckUnsupported, "auth_check_unsupported", "不支持认证检查原因码")
            try requireEqual(ReadinessReasonCode.installIdentityPending, "install_identity_pending", "身份待确认原因码")
            try requireEqual(ReadinessReasonCode.authSkippedNotInstalled, "auth_skipped_not_installed", "跳过认证原因码")
            try requireEqual(ReadinessReasonCode.presenceInFlightExecution, "presence_in_flight_execution", "在飞时的路径探测原因码")
            // 取消与超时是两回事：各有各的原因码。
            try require(ReadinessReasonCode.installCheckCancelled != ReadinessReasonCode.installCheckTimeout,
                       "取消与超时的原因码必须区分")
            try require(ReadinessReasonCode.authCheckCancelled != ReadinessReasonCode.authCheckTimeout,
                       "取消与超时的认证原因码必须区分")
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
            try requireEqual(probe.presenceCallCount, 0, "读快照时的路径探测次数")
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
            let snapshots = try await coordinator.ensure(providerIDs: nil, purpose: .display)
            try requireEqual(snapshots.count, 1, "快照条数")
            try requireEqual(snapshots[0].installation.state, .installed, "安装态")
            try requireEqual(snapshots[0].installation.freshness, .fresh, "安装观察的新鲜度")
            try requireEqual(snapshots[0].authentication.state, .authorized, "认证态")
            try requireEqual(snapshots[0].effectiveReadiness, .ready, "有效就绪")
            try requireEqual(probe.installationCallCount, 1, "安装探测次数")
            try requireEqual(probe.authenticationCallCount, 1, "认证探测次数")
            _ = await coordinator.snapshot()
            try requireEqual(probe.installationCallCount, 1, "读缓存后的安装探测次数")
        }

        runner.checkAsync("共享在飞检查：并发的 Ensure 只跑一次原生探测") {
            let probe = ScriptedReadinessProbe()
            probe.setInstallation("codex", .installed(path: "/usr/local/bin/codex"))
            probe.setAuthentication("codex", .authorized)
            // 窗口给足：机器慢一点也不会退化成串行；但要小于安装探测的上限。
            probe.setDelay("codex", 1.5)
            let coordinator = ReadinessCoordinator(
                providers: [ReadinessCoordinator.ProviderDescriptor(id: "codex", label: "Codex")],
                probes: probe
            )
            await withTaskGroup(of: Void.self) { group in
                for _ in 0..<5 {
                    group.addTask {
                        _ = try? await coordinator.ensure(providerIDs: ["codex"], purpose: .display)
                    }
                }
            }
            try requireEqual(probe.installationCallCount, 1, "共享后的安装探测次数")
            try requireEqual(probe.authenticationCallCount, 1, "共享后的认证探测次数")
            try requireEqual(probe.maxConcurrentInstallationCalls, 1, "同时在跑的安装探测数")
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
            _ = try await coordinator.ensure(providerIDs: nil, purpose: .display)
            try requireEqual(probe.installationCallCount, 1, "首次检测的安装探测次数")

            clock.advance(by: 60)
            let display = await coordinator.snapshot(purpose: .display)
            try requireEqual(display[0].installation.freshness, .fresh, "展示用途的新鲜度")
            let launch = await coordinator.snapshot(purpose: .launch)
            try requireEqual(launch[0].installation.freshness, .stale, "动作用途的新鲜度")

            _ = try await coordinator.ensure(providerIDs: nil, purpose: .display)
            try requireEqual(probe.installationCallCount, 1, "展示用途重查后的安装探测次数")

            _ = try await coordinator.ensure(providerIDs: nil, purpose: .launch)
            try requireEqual(probe.installationCallCount, 2, "动作用途重查后的安装探测次数")
            try requireEqual(probe.authenticationCallCount, 2, "动作用途重查后的认证探测次数")
        }

        runner.checkAsync("探测失败算没查过：观察是过期、上次的状态保留") {
            let probe = ScriptedReadinessProbe()
            // 先成功一次，再失败一次。
            probe.setInstallationScript("broken",
                                       [.installed(path: "/usr/local/bin/broken"),
                                        .failed(reasonCode: ReadinessReasonCode.installCheckFailed,
                                                reason: "可执行文件跑不起来。")])
            probe.setAuthenticationScript("broken",
                                          [.authorized,
                                           .failed(reasonCode: ReadinessReasonCode.authCheckFailed,
                                                   reason: "没有可执行文件。")])
            let coordinator = ReadinessCoordinator(
                providers: [ReadinessCoordinator.ProviderDescriptor(id: "broken", label: "Broken")],
                probes: probe
            )
            _ = try await coordinator.ensure(providerIDs: nil, purpose: .display)
            // 显式刷新：让探测再跑一次，这次失败。
            let failed = try await coordinator.forceEnsure(providerIDs: ["broken"], purpose: .display)
            let snapshot = failed[0]
            // 失败不是「刚查过」：新鲜度是过期、原因码是这次失败的原因。
            try requireEqual(snapshot.installation.freshness, .stale, "失败后的安装新鲜度")
            try requireEqual(snapshot.installation.reasonCode, ReadinessReasonCode.installCheckFailed,
                             "失败后的安装原因码")
            try requireEqual(snapshot.authentication.freshness, .stale, "失败后的认证新鲜度")
            // 安装没查成，认证压根没跑：认证保留上次成功的结论，只是过期了。
            try requireEqual(snapshot.authentication.reasonCode, ReadinessReasonCode.authorized,
                             "失败后的认证原因码（保留上次成功的结论）")
            // **旧版语义**：失败保留上次的状态与检查时间，
            // 界面不会从「已安装 / 就绪」掉回「未知」。
            try requireEqual(snapshot.installation.state, .installed, "失败后保留的安装态")
            try requireEqual(snapshot.authentication.state, .authorized, "失败后保留的认证态")
            try requireEqual(snapshot.effectiveReadiness, .ready, "失败后保留的有效就绪")
            try require(snapshot.installation.checkedAt != nil, "失败后应保留上次的检查时间")
        }

        runner.checkAsync("退避窗口内 display 用途复用缓存，动作用途照查") {
            let probe = ScriptedReadinessProbe()
            probe.setInstallationScript("flaky",
                                       [.failed(reasonCode: ReadinessReasonCode.installCheckFailed,
                                                reason: "第一次跑不起来。"),
                                        .installed(path: "/usr/local/bin/flaky")])
            let configuration = ReadinessCoordinator.Configuration(retryDelays: [30])
            let coordinator = ReadinessCoordinator(
                providers: [ReadinessCoordinator.ProviderDescriptor(id: "flaky", label: "Flaky")],
                probes: probe,
                configuration: configuration
            )
            _ = try await coordinator.ensure(providerIDs: nil, purpose: .display)
            try requireEqual(probe.installationCallCount, 1, "首次探测次数")
            // 退避安排看得见。
            let afterFailure = await coordinator.retrySchedule(providerID: "flaky")
            try requireEqual(afterFailure.installationFailures, 1, "安装失败次数")
            try require(afterFailure.installationNextRetryAt != nil, "应当有下一次重试时间")
            // 退避窗口内（30 秒）display 用途复用缓存，不再打原生探测。
            _ = try await coordinator.ensure(providerIDs: nil, purpose: .display)
            try requireEqual(probe.installationCallCount, 1, "退避窗口内的安装探测次数")
            // 动作用途不吃退避：要的是当下状态。
            _ = try await coordinator.ensure(providerIDs: nil, purpose: .launch)
            try requireEqual(probe.installationCallCount, 2, "动作用途的安装探测次数")
        }

        runner.checkAsync("连续失败后按退避节奏自动重试") {
            let probe = ScriptedReadinessProbe()
            // 第一次失败，之后成功：退避重试跑一次就收手。
            probe.setInstallation("flaky", .installed(path: "/usr/local/bin/flaky"))
            probe.setInstallationFailsFirst("flaky")
            probe.setAuthentication("flaky", .authorized)
            let configuration = ReadinessCoordinator.Configuration(retryDelays: [0.2])
            let coordinator = ReadinessCoordinator(
                providers: [ReadinessCoordinator.ProviderDescriptor(id: "flaky", label: "Flaky")],
                probes: probe,
                configuration: configuration
            )
            _ = try await coordinator.ensure(providerIDs: nil, purpose: .display)
            try requireEqual(probe.installationCallCount, 1, "首次探测次数")
            // 退避重试是后台自动发生的：等一会儿，探测次数自己涨上去。
            try await Task.sleep(nanoseconds: 1_500_000_000)
            try require(probe.installationCallCount >= 2,
                       "失败后应当有退避重试，实际探测次数 \(probe.installationCallCount)")
            let after = try await coordinator.ensure(providerIDs: nil, purpose: .display)
            try requireEqual(after[0].installation.freshness, .fresh, "重试成功后的新鲜度")
        }

        runner.checkAsync("安装与认证的退避各记各的") {
            let probe = ScriptedReadinessProbe()
            probe.setInstallationScript("both",
                                       [.failed(reasonCode: ReadinessReasonCode.installCheckFailed,
                                                reason: "安装坏了。"),
                                        .installed(path: "/usr/local/bin/both")])
            probe.setAuthenticationScript("both",
                                          [.failed(reasonCode: ReadinessReasonCode.authCheckFailed,
                                                   reason: "认证坏了。"),
                                           .authorized])
            let coordinator = ReadinessCoordinator(
                providers: [ReadinessCoordinator.ProviderDescriptor(id: "both", label: "Both")],
                probes: probe
            )
            _ = try await coordinator.ensure(providerIDs: nil, purpose: .display)
            let afterInstallFailure = await coordinator.retrySchedule(providerID: "both")
            try requireEqual(afterInstallFailure.installationFailures, 1, "安装失败次数")
            try requireEqual(afterInstallFailure.authenticationFailures, 0, "认证失败次数（不该被安装失败带着走）")
            _ = try await coordinator.ensure(providerIDs: nil, purpose: .launch)
            let afterAuthFailure = await coordinator.retrySchedule(providerID: "both")
            try requireEqual(afterAuthFailure.installationFailures, 0, "安装成功后安装失败次数应清零")
            try requireEqual(afterAuthFailure.authenticationFailures, 1, "认证失败次数（自己的第一档）")
        }

        runner.checkAsync("在飞时被 invalidate：旧结果不算数，要重查") {
            let probe = ScriptedReadinessProbe()
            probe.setInstallation("codex", .installed(path: "/usr/local/bin/codex"))
            probe.setAuthentication("codex", .authorized)
            probe.setDelay("codex", 1.5)
            let coordinator = ReadinessCoordinator(
                providers: [ReadinessCoordinator.ProviderDescriptor(id: "codex", label: "Codex")],
                probes: probe
            )
            // 先让一次探测在飞。
            let worker = Task {
                _ = try? await coordinator.ensure(providerIDs: ["codex"], purpose: .display)
            }
            try await Task.sleep(nanoseconds: 300_000_000)
            // 探测在飞时作废（不重查）：飞行中的那次结果回来时，
            // **不能**把这次作废吃掉——否则「重新检测」等于没重查。
            await coordinator.invalidate(providerID: "codex")
            _ = await worker.value
            // 下一次 ensure 必须再探一次。
            _ = try await coordinator.ensure(providerIDs: ["codex"], purpose: .display)
            try require(probe.installationCallCount >= 2,
                       "invalidate 之后应当重查，实际安装探测次数 \(probe.installationCallCount)")
        }

        runner.checkAsync("整体上限生效：到点后剩下的 provider 不再探测") {
            let probe = ScriptedReadinessProbe()
            let providers = (0..<13).map { index -> ReadinessCoordinator.ProviderDescriptor in
                let id = "provider-\(index)"
                probe.setInstallation(id, .installed(path: "/usr/local/bin/\(id)"))
                probe.setAuthentication(id, .authorized)
                probe.setDelay(id, 0.5)
                return ReadinessCoordinator.ProviderDescriptor(id: id, label: id)
            }
            let configuration = ReadinessCoordinator.Configuration(overallTimeout: 0.3)
            let coordinator = ReadinessCoordinator(providers: providers, probes: probe, configuration: configuration)
            let started = Date()
            let snapshots = try await coordinator.ensure(providerIDs: nil, purpose: .display)
            let elapsed = Date().timeIntervalSince(started)
            try requireEqual(snapshots.count, 13, "快照条数")
            try require(elapsed < 3, "整体上限没兜住，耗时 \(elapsed) 秒")
            // 到点后没探的 provider：记成过期，不是假装查过。
            let skipped = snapshots.filter { $0.installation.state == .unknown }
            try require(!skipped.isEmpty, "应当有 provider 因为整体上限没被探")
            for snapshot in skipped {
                try requireEqual(snapshot.installation.freshness, .stale, "被整体上限跳过的 provider 新鲜度")
                try requireEqual(snapshot.installation.reasonCode, ReadinessReasonCode.installCheckTimeout,
                                 "被整体上限跳过的 provider 原因码")
            }
        }

        runner.checkAsync("多 provider 并发探测，排队不计入单次上限") {
            let probe = ScriptedReadinessProbe()
            let providers = (0..<13).map { index -> ReadinessCoordinator.ProviderDescriptor in
                let id = "provider-\(index)"
                probe.setInstallation(id, .installed(path: "/usr/local/bin/\(id)"))
                probe.setAuthentication(id, .authorized)
                probe.setDelay(id, 0.5)
                return ReadinessCoordinator.ProviderDescriptor(id: id, label: id)
            }
            let coordinator = ReadinessCoordinator(providers: providers, probes: probe)
            let started = Date()
            let snapshots = try await coordinator.ensure(providerIDs: nil, purpose: .display)
            let elapsed = Date().timeIntervalSince(started)
            try requireEqual(snapshots.count, 13, "快照条数")
            try require(elapsed < 8, "13 个 provider 的探测耗时 \(elapsed) 秒，像是串行")
            try require(probe.maxConcurrentInstallationCalls >= 2,
                       "同时在跑的安装探测数 \(probe.maxConcurrentInstallationCalls)，像是在串行")
            // 排队时间不算进单次上限：排在后面的 provider 不能被误判超时。
            for snapshot in snapshots {
                try requireEqual(snapshot.installation.state, .installed,
                                 "provider \(snapshot.providerID) 的安装态（排队被误判超时）")
                try requireEqual(snapshot.effectiveReadiness, .ready,
                                 "provider \(snapshot.providerID) 的有效就绪")
            }
        }

        runner.checkAsync("presence 并发，且有自己的整体上限") {
            let probe = ScriptedReadinessProbe()
            let providers = (0..<13).map { index -> ReadinessCoordinator.ProviderDescriptor in
                let id = "provider-\(index)"
                probe.setPresence(id, .installed(path: "/usr/local/bin/\(id)"))
                probe.setPresenceDelay(id, 0.3)
                return ReadinessCoordinator.ProviderDescriptor(id: id, label: id)
            }
            let coordinator = ReadinessCoordinator(providers: providers, probes: probe)
            let started = Date()
            let presence = try await coordinator.ensurePresence(providerIDs: nil)
            let elapsed = Date().timeIntervalSince(started)
            try requireEqual(presence.count, 13, "presence 结果条数")
            // 串行的话最少 13 × 0.3 = 3.9 秒；并发应当远小于此。
            try require(elapsed < 1.5, "13 个 provider 的路径探测耗时 \(elapsed) 秒，像是串行")
            for result in presence {
                try requireEqual(result.installation.state, .installed, "provider \(result.providerID) 的路径探测结果")
            }
        }

        runner.checkAsync("presence 不排在安装探测后面，也不启动任何 agent CLI") {
            let probe = ScriptedReadinessProbe()
            // 一个 provider 的安装探测很慢，占着安装闸门。
            probe.setInstallation("slow", .installed(path: "/usr/local/bin/slow"))
            probe.setInstallationDelay("slow", 5)
            // 另一个 provider 的路径探测不该被它堵住。
            probe.setPresence("fast", .installed(path: "/usr/local/bin/fast"))
            let coordinator = ReadinessCoordinator(
                providers: [
                    ReadinessCoordinator.ProviderDescriptor(id: "slow", label: "Slow"),
                    ReadinessCoordinator.ProviderDescriptor(id: "fast", label: "Fast")
                ],
                probes: probe
            )
            let worker = Task {
                _ = try? await coordinator.ensure(providerIDs: ["slow"], purpose: .display)
            }
            try await Task.sleep(nanoseconds: 200_000_000)
            let started = Date()
            let presence = try await coordinator.ensurePresence(providerIDs: ["fast"])
            let elapsed = Date().timeIntervalSince(started)
            try requireEqual(presence[0].installation.state, .installed, "presence 的安装态")
            try require(elapsed < 1, "presence 被安装探测堵住了，耗时 \(elapsed) 秒")
            try requireEqual(probe.presenceCallCount, 1, "路径探测次数")
            _ = await worker.value
        }

        runner.checkAsync("presence 探得太久就只能说「不能断定」") {
            let probe = ScriptedReadinessProbe()
            probe.setPresence("codex", .installed(path: "/usr/local/bin/codex"))
            probe.setPresenceDelay("codex", 3)
            let coordinator = ReadinessCoordinator(
                providers: [ReadinessCoordinator.ProviderDescriptor(id: "codex", label: "Codex")],
                probes: probe
            )
            let outcome = await coordinator.findInstalled()
            try requireEqual(outcome, .unconfirmed, "路径探测超时时不能报「没装」")
        }

        runner.checkAsync("presence 结果有缓存，反复调不重复探") {
            let probe = ScriptedReadinessProbe()
            probe.setPresence("codex", .installed(path: "/usr/local/bin/codex"))
            let coordinator = ReadinessCoordinator(
                providers: [ReadinessCoordinator.ProviderDescriptor(id: "codex", label: "Codex")],
                probes: probe
            )
            _ = await coordinator.findInstalled()
            _ = await coordinator.findInstalled()
            try requireEqual(probe.presenceCallCount, 1, "两次 findInstalled 的路径探测次数")
        }

        runner.checkAsync("普通检查撞上在跑的 presence：等它结束再查") {
            let probe = ScriptedReadinessProbe()
            probe.setPresence("codex", .installed(path: "/usr/local/bin/codex"))
            probe.setPresenceDelay("codex", 0.4)
            probe.setInstallation("codex", .installed(path: "/usr/local/bin/codex"))
            probe.setAuthentication("codex", .authorized)
            let coordinator = ReadinessCoordinator(
                providers: [ReadinessCoordinator.ProviderDescriptor(id: "codex", label: "Codex")],
                probes: probe
            )
            let worker = Task {
                _ = try? await coordinator.ensurePresence(providerIDs: ["codex"])
            }
            // 等路径探测真的开跑，再发正常检查：否则两者谁先谁后全看运气。
            for _ in 0..<100 {
                if probe.presenceCallCount > 0 { break }
                try await Task.sleep(nanoseconds: 10_000_000)
            }
            try require(probe.presenceCallCount > 0, "路径探测没有开跑")
            _ = try await coordinator.ensure(providerIDs: ["codex"], purpose: .display)
            _ = await worker.value
            // presence 的结论不能满足正常检查：正常检查自己探了一次。
            try requireEqual(probe.installationCallCount, 1, "正常检查自己的安装探测次数")
            // 而且它是在 presence 结束之后才开始的。
            try require(probe.installationStartedAfterPresenceFinished,
                       "正常检查应当等 presence 结束再开始")
        }

        runner.checkAsync("presence 不继承正在跑的完整检查的结论") {
            let probe = ScriptedReadinessProbe()
            probe.setPresence("codex", .installed(path: "/usr/local/bin/codex"))
            probe.setInstallation("codex", .installed(path: "/usr/local/bin/codex"))
            probe.setAuthentication("codex", .authorized)
            probe.setDelay("codex", 2)
            let coordinator = ReadinessCoordinator(
                providers: [ReadinessCoordinator.ProviderDescriptor(id: "codex", label: "Codex")],
                probes: probe
            )
            let worker = Task {
                _ = try? await coordinator.ensure(providerIDs: ["codex"], purpose: .display)
            }
            try await Task.sleep(nanoseconds: 300_000_000)
            let presence = try await coordinator.ensurePresence(providerIDs: ["codex"])
            try requireEqual(presence[0].installation.state, .unknown, "在飞时的 presence 安装态")
            try requireEqual(presence[0].installation.reasonCode, ReadinessReasonCode.presenceInFlightExecution,
                             "在飞时的 presence 原因码")
            try requireEqual(probe.presenceCallCount, 0, "在飞时不该另起路径探测")
            _ = await worker.value
        }

        runner.checkAsync("ensure 只返回请求的 provider，未知 id 报错") {
            let probe = ScriptedReadinessProbe()
            probe.setInstallation("codex", .installed(path: "/usr/local/bin/codex"))
            probe.setAuthentication("codex", .authorized)
            let coordinator = ReadinessCoordinator(
                providers: [
                    ReadinessCoordinator.ProviderDescriptor(id: "codex", label: "Codex"),
                    ReadinessCoordinator.ProviderDescriptor(id: "claude", label: "Claude")
                ],
                probes: probe
            )
            let only = try await coordinator.ensure(providerIDs: ["codex"], purpose: .display)
            try requireEqual(only.count, 1, "只请求一个时的快照条数")
            try requireEqual(only[0].providerID, "codex", "只请求一个时的 provider")
            try requireEqual(await coordinator.snapshot().count, 2, "缓存快照的条数")
            var thrown: Error?
            do {
                _ = try await coordinator.ensure(providerIDs: ["nope"], purpose: .display)
            } catch {
                thrown = error
            }
            try requireEqual(thrown as? ReadinessCoordinatorError, .unknownProvider("nope"), "未知 provider 的错误")
        }

        runner.checkAsync("invalidate 保留上次状态，只把新鲜度标成过期") {
            let probe = ScriptedReadinessProbe()
            probe.setInstallation("codex", .installed(path: "/usr/local/bin/codex"))
            probe.setAuthentication("codex", .authorized)
            let coordinator = ReadinessCoordinator(
                providers: [ReadinessCoordinator.ProviderDescriptor(id: "codex", label: "Codex")],
                probes: probe
            )
            _ = try await coordinator.ensure(providerIDs: nil, purpose: .display)
            await coordinator.invalidate(providerID: "codex")
            let stale = await coordinator.snapshot()
            try requireEqual(stale[0].installation.state, .installed, "作废后的安装态")
            try requireEqual(stale[0].installation.freshness, .stale, "作废后的安装新鲜度")
            try requireEqual(stale[0].authentication.freshness, .stale, "作废后的认证新鲜度")
            _ = try await coordinator.ensure(providerIDs: nil, purpose: .display)
            try requireEqual(probe.installationCallCount, 2, "作废后重查的安装探测次数")
        }

        runner.checkAsync("不支持与身份待确认也有自己的语义") {
            let probe = ScriptedReadinessProbe()
            probe.setInstallation("weird", .unsupported(reason: "这个 provider 不支持安装检查。"))
            let coordinator = ReadinessCoordinator(
                providers: [ReadinessCoordinator.ProviderDescriptor(id: "weird", label: "Weird")],
                probes: probe
            )
            let snapshots = try await coordinator.ensure(providerIDs: nil, purpose: .display)
            try requireEqual(snapshots[0].installation.state, .unknown, "不支持时的安装态")
            try requireEqual(snapshots[0].installation.reasonCode, ReadinessReasonCode.installCheckUnsupported,
                             "不支持时的原因码")
            try requireEqual(snapshots[0].installation.freshness, .fresh, "不支持时的新鲜度")
            try requireEqual(snapshots[0].authentication.reasonCode, ReadinessReasonCode.authCheckInconclusive,
                             "安装说不清时的认证原因码")

            let noAuth = ScriptedReadinessProbe()
            noAuth.setInstallation("noauth", .installed(path: "/usr/local/bin/noauth"))
            noAuth.setAuthentication("noauth", .unsupported(reason: "这个 provider 不支持认证检查。"))
            let noAuthCoordinator = ReadinessCoordinator(
                providers: [ReadinessCoordinator.ProviderDescriptor(id: "noauth", label: "NoAuth")],
                probes: noAuth
            )
            let noAuthSnapshots = try await noAuthCoordinator.ensure(providerIDs: nil, purpose: .display)
            try requireEqual(noAuthSnapshots[0].authentication.reasonCode, ReadinessReasonCode.authCheckUnsupported,
                             "不支持认证检查时的原因码")

            let pending = ScriptedReadinessProbe()
            pending.setInstallation("pending", .identityPending(reason: "在，但身份还没确认。"))
            let pendingCoordinator = ReadinessCoordinator(
                providers: [ReadinessCoordinator.ProviderDescriptor(id: "pending", label: "Pending")],
                probes: pending
            )
            let pendingSnapshots = try await pendingCoordinator.ensure(providerIDs: nil, purpose: .display)
            try requireEqual(pendingSnapshots[0].installation.reasonCode, ReadinessReasonCode.installIdentityPending,
                             "身份待确认时的原因码")
        }

        runner.checkAsync("慢的 provider 可以单独放宽探测上限") {
            let probe = ScriptedReadinessProbe()
            probe.setInstallation("slowcli", .installed(path: "/usr/local/bin/slowcli"))
            probe.setDelay("slowcli", 3)
            let configuration = ReadinessCoordinator.Configuration(
                installTimeoutOverrides: ["slowcli": 5]
            )
            let coordinator = ReadinessCoordinator(
                providers: [ReadinessCoordinator.ProviderDescriptor(id: "slowcli", label: "SlowCLI")],
                probes: probe,
                configuration: configuration
            )
            let snapshots = try await coordinator.ensure(providerIDs: nil, purpose: .display)
            // 默认上限 2 秒会超时；给了 5 秒的覆盖就不超时。
            try requireEqual(snapshots[0].installation.state, .installed, "放宽上限后的安装态")
            try requireEqual(snapshots[0].installation.freshness, .fresh, "放宽上限后的新鲜度")
        }

        runner.checkAsync("探针可注入：假输出、超时、找不到可执行文件") {
            let probe = ScriptedReadinessProbe()
            probe.setInstallation("broken", .failed(reasonCode: ReadinessReasonCode.installCheckFailed,
                                                    reason: "可执行文件跑不起来。"))
            probe.setAuthentication("broken", .failed(reasonCode: ReadinessReasonCode.authCheckFailed,
                                                      reason: "没有可执行文件。"))
            let coordinator = ReadinessCoordinator(
                providers: [ReadinessCoordinator.ProviderDescriptor(id: "broken", label: "Broken")],
                probes: probe
            )
            let snapshots = try await coordinator.ensure(providerIDs: nil, purpose: .display)
            try requireEqual(snapshots[0].installation.state, .unknown, "失败探测后的安装态")
            try requireEqual(snapshots[0].installation.reasonCode, ReadinessReasonCode.installCheckFailed,
                             "失败探测后的原因码")
            try requireEqual(snapshots[0].authentication.state, .unknown, "失败探测后的认证态")
            try requireEqual(snapshots[0].effectiveReadiness, .unknown, "失败探测后的有效就绪")
            // 安装没查成，认证就没跑：认证保持「没查过」，但已经过期。
            try requireEqual(snapshots[0].authentication.reasonCode, ReadinessReasonCode.notChecked,
                             "安装失败后的认证原因码")
            try requireEqual(snapshots[0].authentication.freshness, .stale, "安装失败后的认证新鲜度")

            let authBroken = ScriptedReadinessProbe()
            authBroken.setInstallation("authbroken", .installed(path: "/usr/local/bin/authbroken"))
            authBroken.setAuthentication("authbroken", .failed(reasonCode: ReadinessReasonCode.authCheckFailed,
                                                              reason: "认证命令跑不起来。"))
            let authBrokenCoordinator = ReadinessCoordinator(
                providers: [ReadinessCoordinator.ProviderDescriptor(id: "authbroken", label: "AuthBroken")],
                probes: authBroken
            )
            let authBrokenSnapshots = try await authBrokenCoordinator.ensure(providerIDs: nil, purpose: .display)
            try requireEqual(authBrokenSnapshots[0].authentication.state, .unknown, "认证失败后的认证态")
            try requireEqual(authBrokenSnapshots[0].authentication.reasonCode, ReadinessReasonCode.authCheckFailed,
                             "认证失败后的原因码")
            try requireEqual(authBrokenSnapshots[0].authentication.freshness, .stale, "认证失败后的新鲜度")
            // 从来没成功查过认证：没有上次的检查时间可保留。
            try require(authBrokenSnapshots[0].authentication.checkedAt == nil, "首次认证失败不该有检查时间")

            // 超时：探针卡住，协调器按上限收手，不拖死。
            let slow = ScriptedReadinessProbe()
            slow.setInstallation("slow", .installed(path: "/usr/local/bin/slow"))
            slow.setDelay("slow", 30)
            let timeoutCoordinator = ReadinessCoordinator(
                providers: [ReadinessCoordinator.ProviderDescriptor(id: "slow", label: "Slow")],
                probes: slow,
                configuration: ReadinessCoordinator.Configuration(installTimeout: 0.3, authenticationTimeout: 0.3)
            )
            let timedOut = try await timeoutCoordinator.ensure(providerIDs: nil, purpose: .display)
            try requireEqual(timedOut[0].installation.state, .unknown, "超时后的安装态")
            try requireEqual(timedOut[0].installation.reasonCode, ReadinessReasonCode.installCheckTimeout,
                             "超时后的原因码")
            try requireEqual(timedOut[0].authentication.reasonCode, ReadinessReasonCode.notChecked,
                             "安装超时后的认证原因码")
            try require(!slow.installationProbeCompleted, "超时后探针不该已经跑完")

            // 认证自己超时：安装成功，认证探测超时。
            let slowAuth = ScriptedReadinessProbe()
            slowAuth.setInstallation("slowauth", .installed(path: "/usr/local/bin/slowauth"))
            slowAuth.setAuthentication("slowauth", .authorized)
            slowAuth.setAuthenticationDelay("slowauth", 30)
            let authTimeoutCoordinator = ReadinessCoordinator(
                providers: [ReadinessCoordinator.ProviderDescriptor(id: "slowauth", label: "SlowAuth")],
                probes: slowAuth,
                configuration: ReadinessCoordinator.Configuration(installTimeout: 5, authenticationTimeout: 0.3)
            )
            let authTimedOut = try await authTimeoutCoordinator.ensure(providerIDs: nil, purpose: .display)
            try requireEqual(authTimedOut[0].authentication.state, .unknown, "认证超时后的认证态")
            try requireEqual(authTimedOut[0].authentication.reasonCode, ReadinessReasonCode.authCheckTimeout,
                             "认证超时后的原因码")
            try requireEqual(authTimedOut[0].authentication.freshness, .stale, "认证超时后的新鲜度")

            // 找不到可执行文件：安装态是「确定没装」，不是 unknown。
            let missing = ScriptedReadinessProbe()
            missing.setInstallation("missing", .notInstalled)
            let missingCoordinator = ReadinessCoordinator(
                providers: [ReadinessCoordinator.ProviderDescriptor(id: "missing", label: "Missing")],
                probes: missing
            )
            let missingSnapshots = try await missingCoordinator.ensure(providerIDs: nil, purpose: .display)
            try requireEqual(missingSnapshots[0].installation.state, .notInstalled, "找不到可执行文件时的安装态")
            try requireEqual(missingSnapshots[0].effectiveReadiness, .notReady, "找不到可执行文件时的有效就绪")
            try requireEqual(missing.authenticationCallCount, 0, "未安装时的认证探测次数")
            try requireEqual(missingSnapshots[0].authentication.reasonCode, ReadinessReasonCode.authSkippedNotInstalled,
                             "未安装时的认证原因码")
        }

        runner.checkAsync("检查期间在飞的那次探测，新鲜度是 checking") {
            let probe = ScriptedReadinessProbe()
            probe.setInstallation("codex", .installed(path: "/usr/local/bin/codex"))
            probe.setAuthentication("codex", .authorized)
            // 慢，但要比安装探测的上限（2 秒）短：这里要的是「在飞」，不是「超时」。
            probe.setDelay("codex", 1.2)
            let coordinator = ReadinessCoordinator(
                providers: [ReadinessCoordinator.ProviderDescriptor(id: "codex", label: "Codex")],
                probes: probe
            )
            let worker = Task {
                _ = try? await coordinator.ensure(providerIDs: ["codex"], purpose: .display)
            }
            try await Task.sleep(nanoseconds: 300_000_000)
            let during = await coordinator.snapshot()
            try requireEqual(during[0].installation.freshness, .checking, "在飞时的安装新鲜度")
            _ = await worker.value
            let after = await coordinator.snapshot()
            try requireEqual(after[0].installation.freshness, .fresh, "查完后的安装新鲜度")
        }

        runner.checkAsync("检查时间取探测返回的时刻，尝试时间取开跑的时刻") {
            let clock = FakeClock(start: Date(timeIntervalSince1970: 1_700_000_000))
            let probe = ScriptedReadinessProbe()
            probe.setClock(clock)
            probe.setInstallation("codex", .installed(path: "/usr/local/bin/codex"))
            probe.setAuthentication("codex", .authorized)
            // 探测期间时钟往前推 5 秒。
            probe.setClockAdvance("codex", 5)
            let coordinator = ReadinessCoordinator(
                providers: [ReadinessCoordinator.ProviderDescriptor(id: "codex", label: "Codex")],
                probes: probe,
                configuration: ReadinessCoordinator.Configuration(now: { clock.now })
            )
            let snapshots = try await coordinator.ensure(providerIDs: nil, purpose: .display)
            let installation = snapshots[0].installation
            let attempted = try requireOptional(installation.attemptedAt, "尝试时间")
            let checked = try requireOptional(installation.checkedAt, "检查时间")
            // 尝试时间是开跑那一刻，检查时间是探测返回那一刻：差了 5 秒。
            try requireEqual(checked.timeIntervalSince(attempted), 5, "检查时间与尝试时间的差")
        }
    }
}

/// 取一个非空的可选值，没有就报错。
func requireOptional<T>(_ value: T?, _ label: String) throws -> T {
    guard let value else {
        throw CheckFailure("\(label)为空")
    }
    return value
}

/// 检查用的假探针：能给出假输出、能模拟超时、能模拟找不到可执行文件，
/// 并且记下被调了几次、有几个同时在跑，
/// 用来证明「共享在飞检查只跑一次」与「多 provider 是并发的」。
final class ScriptedReadinessProbe: ReadinessProbing, @unchecked Sendable {
    private let lock = NSLock()
    private var installationScripts: [String: [InstallationProbeResult]] = [:]
    private var authenticationScripts: [String: [AuthenticationProbeResult]] = [:]
    private var presenceScripts: [String: [InstallationProbeResult]] = [:]
    private var installationCursors: [String: Int] = [:]
    private var authenticationCursors: [String: Int] = [:]
    private var presenceCursors: [String: Int] = [:]
    private var commonDelays: [String: TimeInterval] = [:]
    private var installationDelays: [String: TimeInterval] = [:]
    private var authenticationDelays: [String: TimeInterval] = [:]
    private var presenceDelays: [String: TimeInterval] = [:]
    private var clockAdvances: [String: TimeInterval] = [:]
    private var failsFirst: Set<String> = []
    private var installationCalls = 0
    private var authenticationCalls = 0
    private var presenceCalls = 0
    private var concurrentInstallationCalls = 0
    private var peakConcurrentInstallations = 0
    private var installProbeCompleted = false
    private var presenceFinished = false
    private var installationStartedAfterPresence = false
    private var clock: FakeClock?

    func setInstallation(_ providerID: String, _ result: InstallationProbeResult) {
        setInstallationScript(providerID, [result])
    }

    /// 按顺序给安装探测排队结果：用完以后重复最后一个。
    func setInstallationScript(_ providerID: String, _ results: [InstallationProbeResult]) {
        lock.lock()
        defer { lock.unlock() }
        installationScripts[providerID] = results
        installationCursors[providerID] = 0
    }

    func setAuthentication(_ providerID: String, _ result: AuthenticationProbeResult) {
        setAuthenticationScript(providerID, [result])
    }

    func setAuthenticationScript(_ providerID: String, _ results: [AuthenticationProbeResult]) {
        lock.lock()
        defer { lock.unlock() }
        authenticationScripts[providerID] = results
        authenticationCursors[providerID] = 0
    }

    /// 只探路径的结论：路径探测用它。
    func setPresence(_ providerID: String, _ result: InstallationProbeResult) {
        lock.lock()
        defer { lock.unlock() }
        presenceScripts[providerID] = [result]
        presenceCursors[providerID] = 0
    }

    /// 让这个 provider 的安装探测第一次失败、之后按正常结果返回。
    func setInstallationFailsFirst(_ providerID: String) {
        lock.lock()
        defer { lock.unlock() }
        failsFirst.insert(providerID)
    }

    /// 让这个 provider 的探测慢一点（三种探测都慢）。
    func setDelay(_ providerID: String, _ seconds: TimeInterval) {
        lock.lock()
        defer { lock.unlock() }
        commonDelays[providerID] = seconds
    }

    func setInstallationDelay(_ providerID: String, _ seconds: TimeInterval) {
        lock.lock()
        defer { lock.unlock() }
        installationDelays[providerID] = seconds
    }

    func setAuthenticationDelay(_ providerID: String, _ seconds: TimeInterval) {
        lock.lock()
        defer { lock.unlock() }
        authenticationDelays[providerID] = seconds
    }

    func setPresenceDelay(_ providerID: String, _ seconds: TimeInterval) {
        lock.lock()
        defer { lock.unlock() }
        presenceDelays[providerID] = seconds
    }

    /// 探测期间把假时钟往前推：用来验证 checkedAt 取的是「探测返回的时刻」。
    func setClockAdvance(_ providerID: String, _ seconds: TimeInterval) {
        lock.lock()
        defer { lock.unlock() }
        clockAdvances[providerID] = seconds
    }

    func setClock(_ clock: FakeClock) {
        lock.lock()
        defer { lock.unlock() }
        self.clock = clock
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

    var presenceCallCount: Int {
        lock.lock()
        defer { lock.unlock() }
        return presenceCalls
    }

    /// 同一时刻最多有几个安装探测在跑。
    var maxConcurrentInstallationCalls: Int {
        lock.lock()
        defer { lock.unlock() }
        return peakConcurrentInstallations
    }

    /// 安装探测有没有跑完过（超时用例用它证明是协调器先收的手）。
    var installationProbeCompleted: Bool {
        lock.lock()
        defer { lock.unlock() }
        return installProbeCompleted
    }

    /// 正常检查是不是在 presence 结束之后才开始的。
    var installationStartedAfterPresenceFinished: Bool {
        lock.lock()
        defer { lock.unlock() }
        return installationStartedAfterPresence
    }

    func probePresence(providerID: String) -> InstallationProbeResult {
        lock.lock()
        presenceCalls += 1
        let delay = presenceDelays[providerID] ?? (commonDelays[providerID] ?? 0)
        let result = next(presenceScripts[providerID], cursors: &presenceCursors, key: providerID)
            ?? .failed(reasonCode: ReadinessReasonCode.installCheckFailed,
                       reason: "没有配置这个 provider 的假探测。")
        lock.unlock()
        if delay > 0 {
            Thread.sleep(forTimeInterval: delay)
        }
        lock.lock()
        presenceFinished = true
        lock.unlock()
        return result
    }

    func probeInstallation(providerID: String) -> InstallationProbeResult {
        lock.lock()
        installationCalls += 1
        concurrentInstallationCalls += 1
        peakConcurrentInstallations = max(peakConcurrentInstallations, concurrentInstallationCalls)
        if presenceFinished {
            installationStartedAfterPresence = true
        }
        let delay = installationDelays[providerID] ?? (commonDelays[providerID] ?? 0)
        let failFirst = failsFirst.remove(providerID) != nil
        let scripted = next(installationScripts[providerID],
                            cursors: &installationCursors,
                            key: providerID)
            ?? .failed(reasonCode: ReadinessReasonCode.installCheckFailed,
                       reason: "没有配置这个 provider 的假探测。")
        let advance = clockAdvances[providerID] ?? 0
        let clock = self.clock
        lock.unlock()
        if delay > 0 {
            Thread.sleep(forTimeInterval: delay)
        }
        if advance > 0 {
            clock?.advance(by: advance)
        }
        lock.lock()
        concurrentInstallationCalls -= 1
        installProbeCompleted = true
        lock.unlock()
        if failFirst {
            return .failed(reasonCode: ReadinessReasonCode.installCheckFailed, reason: "第一次跑不起来。")
        }
        return scripted
    }

    func probeAuthentication(providerID: String) -> AuthenticationProbeResult {
        lock.lock()
        authenticationCalls += 1
        let delay = authenticationDelays[providerID] ?? (commonDelays[providerID] ?? 0)
        let result = next(authenticationScripts[providerID],
                          cursors: &authenticationCursors,
                          key: providerID)
            ?? .failed(reasonCode: ReadinessReasonCode.authCheckFailed,
                       reason: "没有配置这个 provider 的假探测。")
        lock.unlock()
        if delay > 0 {
            Thread.sleep(forTimeInterval: delay)
        }
        return result
    }

    /// 取脚本里的下一个结果；脚本用完以后重复最后一个。
    private func next<T>(_ script: [T]?,
                         cursors: inout [String: Int],
                         key: String) -> T? {
        guard let script, !script.isEmpty else { return nil }
        let index = cursors[key] ?? 0
        cursors[key] = index + 1
        return script[min(index, script.count - 1)]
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
