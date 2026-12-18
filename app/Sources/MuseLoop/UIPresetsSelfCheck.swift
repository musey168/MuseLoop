import Foundation
import AppKit
import MuseLoopKit

/// 票 #52 B12 的无界面自检：站点只读预设（ui-presets.json）。
///
/// 跑三段：
/// 1. 真的 cao-server：它没有 ui-presets.json 时，界面照常工作（当没有）；
/// 2. 一个真的临时 HTTP 服务器提供 ui-presets.json：提示词预设区出现只读项，
///    装 profile 区出现安装 chip；
/// 3. 站点 chip 真的能发起安装并拿到服务端的回执。
enum UIPresetsSelfCheck {
    /// 自检结果。
    struct Outcome {
        /// 打印用的 JSON。
        var json: String
        /// 有没有全过。
        var passed: Bool
    }

    /// 跑一遍。
    @MainActor
    static func run() -> Outcome {
        var payload: [String: Any] = ["ok": false]
        var succeeded = true

        // 1. 真的 cao-server：这个文件平时不在，界面要照常工作。
        let liveClient = CAOClient.fromEnvironment()
        let livePresets = CAOUIPresetsClient(client: liveClient).fetch()
        payload["liveEndpoint"] = liveClient.url(for: "/ui-presets.json").absoluteString
        payload["livePromptCount"] = livePresets.prompts.count
        payload["liveInstallCount"] = livePresets.installs.count
        payload["liveIsEmpty"] = livePresets.isEmpty

        // 断言：读到的条数与来源要和期望一致。
        //
        // 服务端有没有这个文件由部署方决定，所以期望值不是写死的条数，而是
        // 「服务端原文里合规的条目」：
        // - 服务端给了这个文件：读出来的条数、名字、来源必须和原文一一对应；
        // - 服务端没给：读出来必须是空的（当没有，不报错）。
        let liveBody = (try? liveClient.get("/ui-presets.json"))?.jsonObject
        if let body = liveBody {
            let rawPrompts: [[String: Any]] = (body["prompts"] as? [Any] ?? []).compactMap { item -> [String: Any]? in
                guard let dict = item as? [String: Any],
                      let label = dict["label"] as? String, !label.isEmpty,
                      dict["text"] is String else { return nil }
                return dict
            }
            let rawInstalls: [[String: Any]] = (body["installs"] as? [Any] ?? []).compactMap { item -> [String: Any]? in
                guard let dict = item as? [String: Any],
                      let label = dict["label"] as? String, !label.isEmpty,
                      let source = dict["source"] as? String, !source.isEmpty else { return nil }
                return dict
            }
            payload["liveServedFile"] = true
            payload["liveExpectedPromptCount"] = rawPrompts.count
            payload["liveExpectedInstallCount"] = rawInstalls.count
            if livePresets.prompts.count != rawPrompts.count {
                succeeded = false
                payload["stage"] = "live-prompts"
                payload["error"] = "提示词条数与服务端原文对不上：读到 "
                    + String(livePresets.prompts.count) + "，原文里合规的有 "
                    + String(rawPrompts.count)
                return Outcome(json: SelfCheckReport.terminalJSON(payload), passed: false)
            }
            if livePresets.installs.count != rawInstalls.count {
                succeeded = false
                payload["stage"] = "live-installs"
                payload["error"] = "安装项条数与服务端原文对不上：读到 "
                    + String(livePresets.installs.count) + "，原文里合规的有 "
                    + String(rawInstalls.count)
                return Outcome(json: SelfCheckReport.terminalJSON(payload), passed: false)
            }
            // 名字与来源逐条对得上。
            for (index, preset) in livePresets.prompts.enumerated() {
                let expected = rawPrompts[index]["label"] as? String ?? ""
                if preset.label != expected {
                    succeeded = false
                    payload["stage"] = "live-prompt-label"
                    payload["error"] = "第 " + String(index) + " 条提示词名字对不上：读到 "
                        + preset.label + "，原文是 " + expected
                    return Outcome(json: SelfCheckReport.terminalJSON(payload), passed: false)
                }
            }
            for (index, preset) in livePresets.installs.enumerated() {
                let expected = rawInstalls[index]["source"] as? String ?? ""
                if preset.source != expected {
                    succeeded = false
                    payload["stage"] = "live-install-source"
                    payload["error"] = "第 " + String(index) + " 条安装项来源对不上：读到 "
                        + preset.source + "，原文是 " + expected
                    return Outcome(json: SelfCheckReport.terminalJSON(payload), passed: false)
                }
            }
        } else {
            // 服务端没有这个文件：读出来必须是空的。
            payload["liveServedFile"] = false
            if !livePresets.isEmpty {
                succeeded = false
                payload["stage"] = "live-absent"
                payload["error"] = "服务端没有 ui-presets.json，却读出了 "
                    + String(livePresets.prompts.count + livePresets.installs.count) + " 条"
                return Outcome(json: SelfCheckReport.terminalJSON(payload), passed: false)
            }
        }

        // 2. 临时服务器提供 ui-presets.json。
        let server = LoopbackJSONServer(routes: [
            "/ui-presets.json": .json(Self.presetsJSON),
            "/agents/profiles/install": .json(
                "{\"success\": true, \"message\": \"Installed 'reviewer'\", \"agent_name\": \"reviewer\"}"
            )
        ])
        let serverURL: URL
        do {
            serverURL = try server.start()
        } catch {
            payload["stage"] = "server"
            payload["error"] = String(describing: error)
            return Outcome(json: SelfCheckReport.terminalJSON(payload), passed: false)
        }
        defer { server.stop() }
        payload["serverURL"] = serverURL.absoluteString

        let stubClient = CAOClient(baseURL: serverURL, timeout: 10)
        let stubPresets = CAOUIPresetsClient(client: stubClient).fetch()
        payload["promptCount"] = stubPresets.prompts.count
        payload["installCount"] = stubPresets.installs.count
        payload["promptLabel"] = stubPresets.prompts.first?.label ?? ""
        payload["installSource"] = stubPresets.installs.first?.source ?? ""
        if stubPresets.prompts.count != 1 || stubPresets.installs.count != 1 {
            succeeded = false
            payload["stage"] = "parse"
            payload["error"] = "临时服务器给的 ui-presets.json 没有解析出 1 条提示词与 1 条安装项"
        }

        // 3. 界面上的两个数据源真的读到了站点预设。
        let deliveryModel = TaskDeliveryModel(presetsClient: CAOUIPresetsClient(client: stubClient))
        deliveryModel.loadPresets()
        wait(timeout: 20) { deliveryModel.isLoadingSitePresets }
        payload["taskSitePromptCount"] = deliveryModel.sitePresets.count
        if deliveryModel.sitePresets.count != 1 {
            succeeded = false
            payload["stage"] = "task-presets"
            payload["error"] = "提示词预设区没有出现站点只读项"
        } else {
            // 站点只读项能一键填进输入框，内容原样不改写。
            deliveryModel.taskText = "原来的字"
            deliveryModel.insertSitePreset(deliveryModel.sitePresets[0])
            payload["insertedUnchanged"] = deliveryModel.taskText == stubPresets.prompts[0].text
            if payload["insertedUnchanged"] as? Bool != true {
                succeeded = false
                payload["stage"] = "task-insert"
                payload["error"] = "站点只读预设填进输入框后内容被改写了"
            }
        }

        let installModel = ProfileTemplateInstallModel(
            store: CAOProfileStoreClient(client: stubClient),
            presetsClient: CAOUIPresetsClient(client: stubClient)
        )
        installModel.loadSiteInstalls()
        wait(timeout: 20) { installModel.isLoadingSiteInstalls }
        payload["siteInstallCount"] = installModel.siteInstalls.count
        if installModel.siteInstalls.count != 1 {
            succeeded = false
            payload["stage"] = "install-chips"
            payload["error"] = "装 profile 区没有出现站点安装 chip"
        } else {
            // 点 chip 是写操作：先出确认，不发请求。
            installModel.requestSiteInstall(installModel.siteInstalls[0])
            payload["pendingInstallLabel"] = installModel.pendingSiteInstall?.label ?? ""
            if installModel.pendingSiteInstall == nil {
                succeeded = false
                payload["stage"] = "site-confirm"
                payload["error"] = "点站点安装 chip 没有出待确认项"
            } else {
                // 确认之后才真的发安装请求，并把服务端回执摆出来。
                installModel.confirmSiteInstall()
                wait(timeout: 20) { installModel.isBusy }
                payload["siteInstallMessage"] = installModel.siteInstallMessage ?? ""
                if (installModel.siteInstallMessage ?? "").contains("装好了") == false {
                    succeeded = false
                    payload["stage"] = "site-install"
                    payload["error"] = "站点安装 chip 没有拿到成功回执：" + (installModel.siteInstallMessage ?? "")
                }
            }
        }

        // 4. 装不上的时候也要说清原因。
        let failingServer = LoopbackJSONServer(routes: [
            "/agents/profiles/install": .json(
                """
                {"success": false, "message": "profile 'reviewer' 不存在"}
                """
            )
        ])
        let failingURL: URL
        do {
            failingURL = try failingServer.start()
        } catch {
            succeeded = false
            payload["stage"] = "site-install-failed"
            payload["error"] = "起不了失败分支的临时服务器：" + String(describing: error)
            payload["ok"] = succeeded
            return Outcome(json: SelfCheckReport.terminalJSON(payload), passed: false)
        }
        defer { failingServer.stop() }
        let failingModel = ProfileTemplateInstallModel(
            store: CAOProfileStoreClient(client: CAOClient(baseURL: failingURL, timeout: 10)),
            presetsClient: CAOUIPresetsClient(client: stubClient)
        )
        failingModel.loadSiteInstalls()
        wait(timeout: 20) { failingModel.isLoadingSiteInstalls }
        if let preset = failingModel.siteInstalls.first {
            failingModel.requestSiteInstall(preset)
            failingModel.confirmSiteInstall()
            wait(timeout: 20) { failingModel.isBusy }
            payload["siteInstallFailureMessage"] = failingModel.siteInstallMessage ?? ""
            if (failingModel.siteInstallMessage ?? "").contains("没装成") == false {
                succeeded = false
                payload["stage"] = "site-install-failed"
                payload["error"] = "站点安装失败时没有给出原因：" + (failingModel.siteInstallMessage ?? "")
            }
        } else {
            succeeded = false
            payload["stage"] = "site-install-failed"
            payload["error"] = "失败分支没有读到站点安装项"
        }

        payload["ok"] = succeeded
        return Outcome(json: SelfCheckReport.terminalJSON(payload), passed: succeeded)
    }

    /// 临时服务器提供的 ui-presets.json：一条提示词 + 一条安装项。
    static let presetsJSON = """
    {
      "prompts": [
        {"label": "站点标准评审", "text": "请按站点的评审口径检查这次改动。"}
      ],
      "installs": [
        {"label": "团队评审 profile", "source": "reviewer", "provider": "claude"}
      ]
    }
    """

    /// 等条件成立（跑主线程队列里的异步结果）。
    private static func wait(timeout: TimeInterval, until condition: () -> Bool) {
        let deadline = Date().addingTimeInterval(timeout)
        while Date() < deadline, condition() {
            RunLoop.current.run(until: Date().addingTimeInterval(0.05))
        }
    }
}
