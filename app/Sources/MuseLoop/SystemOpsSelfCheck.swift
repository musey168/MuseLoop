import Foundation
import SwiftUI
import AppKit
import MuseLoopKit

/// 系统页「信息、运维、fleet、shell 编排」的自检：用界面上那几个真实数据源跑一遍。
///
/// 跑的是真 `cao` 子进程：
/// 1. 信息：真读 `cao info`，解析出的 session 与数据库路径要在；
/// 2. 危险操作：点「关停」只生成待确认的计划，命令还没发；
///    确认之后才发命令，且命令与参数一字不差（用只记参数的桩脚本证明，不真关停）；
/// 3. fleet：没配 broker 时失败原因要看得见；
/// 4. shell 编排：查一个不存在的 terminal，失败原因要看得见。
@MainActor
enum SystemOpsSelfCheck {
    /// 跑一遍，返回 JSON 与是否达到预期。
    static func run() -> (json: String, passed: Bool) {
        var payload: [String: Any] = [:]
        var passed = true

        // 一、信息：真读 cao info。
        let infoModel = SystemOpsModel()
        infoModel.refreshInfo()
        waitUntilSettled(infoModel)
        let sessionID = infoModel.info?.sessionID ?? ""
        payload["infoSessionID"] = sessionID
        payload["infoDatabasePath"] = infoModel.info?.databasePath ?? ""
        payload["infoVersion"] = infoModel.info?.version ?? ""
        if sessionID.isEmpty {
            passed = false
            payload["infoFailure"] = infoModel.lastFailure ?? "读编排信息时没有解析出 CAO session"
        }

        // 二、危险操作：先要确认，确认之后才发命令（桩脚本只记参数）。
        let stub = StubCaoScript()
        defer { stub.cleanUp() }
        let opsModel = SystemOpsModel(
            operations: CAOSystemOperations(runner: stub.runner())
        )
        opsModel.shutdownTarget = .session
        opsModel.shutdownSessionName = "cao-selfcheck-41"
        opsModel.requestShutdown()
        let pendingCommand = opsModel.pendingOperation?.plan.displayCommand ?? ""
        let recordedBeforeConfirm = stub.recordedArguments()
        payload["pendingCommand"] = pendingCommand
        payload["recordedBeforeConfirm"] = recordedBeforeConfirm
        if opsModel.pendingOperation == nil {
            passed = false
            payload["confirmationFailure"] = "点关停之后没有生成待确认的操作"
        }
        if !recordedBeforeConfirm.isEmpty {
            passed = false
            payload["confirmationFailure"] = "还没确认就把命令发出去了：" + recordedBeforeConfirm.joined(separator: " ")
        }

        opsModel.confirmPending()
        waitUntilSettled(opsModel)
        let recordedAfterConfirm = stub.recordedArguments()
        payload["recordedAfterConfirm"] = recordedAfterConfirm
        if recordedAfterConfirm != ["shutdown", "--session", "cao-selfcheck-41"] {
            passed = false
            payload["confirmationFailure"] = "确认之后发的命令不对：" + recordedAfterConfirm.joined(separator: " ")
        }

        // 三、fleet：没配 broker 时失败原因看得见。
        let fleetModel = FleetWorkerModel()
        fleetModel.refreshWorkers()
        waitUntilSettled(fleetModel)
        payload["fleetFailure"] = fleetModel.lastFailure ?? ""
        if (fleetModel.lastFailure ?? "").isEmpty {
            passed = false
            payload["fleetFailure"] = "fleet 没配 broker 时没有给出失败原因"
        }

        // 四、shell 编排：查一个不存在的 terminal，失败原因看得见。
        let orchestrationModel = ShellOrchestrationModel()
        orchestrationModel.terminalID = "deadbeef"
        orchestrationModel.loadStatus()
        waitUntilSettled(orchestrationModel)
        payload["orchestrationFailure"] = orchestrationModel.lastFailure ?? ""
        if (orchestrationModel.lastFailure ?? "").isEmpty {
            passed = false
            payload["orchestrationFailure"] = "查一个不存在的 terminal 没有给出失败原因"
        }

        // 五、界面：四个新分区离屏渲染，证明界面真的画得出来（不是白图）。
        let render = SystemPaneRenderSelfCheck.run()
        payload["paneRenderBytes"] = render.renders
        payload["paneRenderColors"] = render.colors
        if !render.passed {
            passed = false
            payload["renderFailure"] = "有分区渲染出来是空图：" + render.renders.map { $0.key + "=" + String($0.value) }.joined(separator: "、")
        }

        payload["passed"] = passed
        return (jsonText(payload), passed)
    }

    /// 等一次动作跑完（最多 30 秒）。
    private static func waitUntilSettled(_ model: SystemOpsModel) {
        let deadline = Date().addingTimeInterval(30)
        while Date() < deadline, model.isBusy {
            RunLoop.current.run(until: Date().addingTimeInterval(0.05))
        }
    }

    private static func waitUntilSettled(_ model: FleetWorkerModel) {
        let deadline = Date().addingTimeInterval(30)
        while Date() < deadline, model.isBusy {
            RunLoop.current.run(until: Date().addingTimeInterval(0.05))
        }
    }

    private static func waitUntilSettled(_ model: ShellOrchestrationModel) {
        let deadline = Date().addingTimeInterval(30)
        while Date() < deadline, model.isBusy {
            RunLoop.current.run(until: Date().addingTimeInterval(0.05))
        }
    }

    /// JSON 序列化。
    private static func jsonText(_ payload: [String: Any]) -> String {
        guard let data = try? JSONSerialization.data(withJSONObject: payload, options: [.prettyPrinted, .sortedKeys]),
              let text = String(data: data, encoding: .utf8) else {
            return "{}"
        }
        return text
    }
}

/// 只记录参数、不做任何真事的假 `cao`（App 自检用）。
///
/// 自检里要证明「危险操作确认之后命令照发」，但绝不能真关停本机：
/// 桩脚本只把参数写进日志文件。夹具自己建自己删，名字带进程号。
struct StubCaoScript {
    /// 记录文件路径。
    let logPath: String
    /// 桩脚本路径。
    let scriptPath: String
    /// 临时目录。
    let directory: URL

    init() {
        let root = FileManager.default.temporaryDirectory
            .appendingPathComponent("museloop-selfcheck-41-stub-" + String(ProcessInfo.processInfo.processIdentifier))
        try? FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        self.directory = root
        self.logPath = root.appendingPathComponent("argv.log").path
        self.scriptPath = root.appendingPathComponent("cao").path
        let script = """
        #!/bin/sh
        # 每次调用先写一行分隔符，再把每个参数单独写一行：参数边界不丢。
        printf '%s\n' '--' >> "\(self.logPath)"
        for arg in "$@"; do
          printf '%s\n' "$arg" >> "\(self.logPath)"
        done
        echo "stub cao: $*"
        """
        try? script.write(toFile: self.scriptPath, atomically: true, encoding: .utf8)
        try? FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: self.scriptPath)
    }

    /// 指向桩脚本的运行器。
    func runner() -> CAOCLIRunner {
        CAOCLIRunner(
            explicitCandidates: [self.scriptPath],
            pathEntries: [],
            environmentOverrides: [:],
            timeout: 20
        )
    }

    /// 桩脚本记下来的参数：最后一次调用的一组参数。
    func recordedArguments() -> [String] {
        self.recordedCalls().last ?? []
    }

    /// 桩脚本记下来的每一次调用（一组参数）。
    func recordedCalls() -> [[String]] {
        guard let contents = try? String(contentsOfFile: self.logPath, encoding: .utf8) else {
            return []
        }
        var calls: [[String]] = []
        for line in contents.split(separator: "\n", omittingEmptySubsequences: false) {
            let text = line.trimmingCharacters(in: .whitespaces)
            if text == "--" {
                calls.append([])
                continue
            }
            if text.isEmpty { continue }
            if calls.isEmpty { calls.append([]) }
            calls[calls.count - 1].append(text)
        }
        return calls
    }

    /// 删掉夹具。
    func cleanUp() {
        try? FileManager.default.removeItem(at: self.directory)
    }
}

/// 系统页四个新分区的离屏渲染自检。
///
/// 从 worker 终端起的 GUI 进程接不到窗口服务（0 个窗口、截屏全黑），
/// 所以人眼看界面做不了。这里改用 ImageRenderer 离屏渲染：
/// 每个分区渲染成 PNG，看它真的画出了东西（不是一张白图）。
/// 夹具自己建自己删，名字带进程号。
@MainActor
enum SystemPaneRenderSelfCheck {
    /// 跑一遍：返回每个分区渲染出来的字节数与取到的颜色数。
    static func run() -> (renders: [String: Int], colors: [String: Int], passed: Bool) {
        let directory = FileManager.default.temporaryDirectory
            .appendingPathComponent("museloop-pane-render-41-" + String(ProcessInfo.processInfo.processIdentifier))
        try? FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: directory) }

        let palette = (try? BrandPalette.loadFromBundledResources()) ?? BrandPalette(hexes: [:])
        var renders: [String: Int] = [:]
        var colors: [String: Int] = [:]
        var passed = true

        let panes: [(String, AnyView)] = [
            ("信息", AnyView(SystemInfoPane(model: SystemOpsModel(), palette: palette))),
            ("运维", AnyView(SystemOperationsPane(model: SystemOpsModel(), palette: palette))),
            ("fleet", AnyView(SystemFleetPane(model: FleetWorkerModel(), palette: palette))),
            ("shell", AnyView(SystemOrchestrationPane(model: ShellOrchestrationModel(), palette: palette)))
        ]

        for (name, pane) in panes {
            let outcome = render(pane, name: name, directory: directory)
            renders[name] = outcome.bytes
            colors[name] = outcome.colorCount
            // 一张白图（画不出东西）不算渲染成功。
            if outcome.bytes < 512 || outcome.colorCount < 2 {
                passed = false
            }
        }
        return (renders, colors, passed)
    }

    /// 渲染一个分区，返回 PNG 字节数与图里出现的颜色种数。
    private static func render(_ view: AnyView, name: String, directory: URL) -> (bytes: Int, colorCount: Int) {
        let renderer = ImageRenderer(content: view.frame(width: 900, height: 320))
        renderer.scale = 1
        guard let image = renderer.nsImage,
              let tiff = image.tiffRepresentation,
              let rep = NSBitmapImageRep(data: tiff) else {
            return (0, 0)
        }
        let png = rep.representation(using: .png, properties: [:])
        if let png {
            try? png.write(to: directory.appendingPathComponent(name + ".png"))
        }
        var seen = Set<Int>()
        for x in stride(from: 0, to: rep.pixelsWide, by: 5) {
            for y in stride(from: 0, to: rep.pixelsHigh, by: 5) {
                if let color = rep.colorAt(x: x, y: y) {
                    seen.insert(color.hashValue)
                }
            }
        }
        return (png?.count ?? 0, seen.count)
    }
}
