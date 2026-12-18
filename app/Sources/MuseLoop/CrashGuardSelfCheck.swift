import Foundation
import SwiftUI
import AppKit
import MuseLoopKit

/// App 级崩溃兜底的自检（票 #52 B7）。
///
/// 证明四件事：
/// 1. 真崩了（子进程里故意崩一次）不会静默退出：进程被信号打死，崩溃记录落盘；
/// 2. 崩溃记录带「发生了什么」与「下一步」；
/// 3. 崩溃提示页真的画出来了（离屏渲染数像素）；
/// 4. 下次启动读得出上一次崩了什么（没认领的崩溃记录还在）。
enum CrashGuardSelfCheck {
    /// 自检结果：JSON 文本 + 是否成功。
    struct Summary {
        let json: String
        let succeeded: Bool
    }

    /// 崩溃日志目录（自检时指到临时目录，不污染真的日志目录）。
    static var temporaryDirectory: URL {
        FileManager.default.temporaryDirectory
            .appendingPathComponent("museloop-crash-check-" + String(ProcessInfo.processInfo.processIdentifier), isDirectory: true)
    }

    /// 自检开始前的准备：把崩溃日志指到临时目录，再装上处理器。
    ///
    /// 必须在第一次碰 `CrashGuard.shared` 之前调用（它第一次被碰到时才会定下日志位置）。
    static func prepare() {
        let directory = temporaryDirectory
        try? FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        setenv(LogStore.logDirectoryEnvironmentKey, directory.path, 1)
        CrashGuard.shared.install()
    }

    /// 子进程专用：故意真崩一次。
    ///
    /// 数组越界是 Swift 运行时的致命错误，会走到信号处理器——这是真的崩，不是演的。
    static func triggerRealCrash() -> Never {
        let values = [1, 2, 3]
        // 下标在运行时才算出来，编译器没法把它折成常量：真越界。
        let index = 3 + (CommandLine.arguments.count % 3)
        _ = values[index]
        // 万一没崩（极端情况），也不装作没事：直接崩。
        fatalError("MuseLoop 崩溃自检：故意崩一次")
    }

    /// 跑一遍崩溃兜底自检。
    @MainActor
    static func run() -> Summary {
        let logURL = CrashGuard.logURL
        var ok = true

        // 1. 运行中的错误：被兜底接住，进程继续跑，界面上给出提示。
        let caught = CrashGuard.shared.record(
            error: OperationError(
                location: "崩溃兜底自检",
                usage: "自检故意制造一个错误",
                nextStep: "看看崩溃提示页与崩溃日志",
                cause: "自检故意制造的错误"
            ),
            context: "自检：运行中的错误"
        )

        // 2. 真崩一次：起一个子进程，让它崩。
        let child = runChildCrash()
        if child.started && (child.terminationReason == .uncaughtSignal || child.exitCode == CrashGuard.crashExitCode) {
            // 子进程是被信号打死的（或按崩溃退出码退的）：不是静默退出。
        } else {
            ok = false
        }

        // 3. 崩溃日志：两条记录都在（一条接住的，一条真崩的）。
        let lines = (try? String(contentsOf: logURL, encoding: .utf8))?
            .split(separator: "\n")
            .map(String.init) ?? []
        let caughtLines = lines.filter { $0.contains("\"kind\":\"caught\"") }
        let signalLines = lines.filter { $0.contains("\"kind\":\"uncaught_signal\"") }
        if caughtLines.isEmpty || signalLines.isEmpty { ok = false }

        // 4. 上次崩了还没认领：下次启动会提示。
        let pending = CrashGuard.readPendingNotice(from: logURL)
        let pendingOK = pending != nil
            && !(pending?.summary.isEmpty ?? true)
            && !(pending?.nextStep.isEmpty ?? true)
            && !(pending?.logPath.isEmpty ?? true)
        if !pendingOK { ok = false }

        // 5. 崩溃提示页：真的画出来了（离屏渲染数像素）。
        let palette = (try? BrandPalette.loadFromBundledResources()) ?? BrandPalette(hexes: [:])
        let noticeForUI = pending ?? caught
        let noticePixels = OffscreenRender.paintedPixels(
            CrashNoticeView(notice: noticeForUI, palette: palette) {},
            width: 560,
            height: 360
        )
        if noticePixels <= 0 { ok = false }

        let payload: [String: Any] = [
            "crashLogPath": logURL.path,
            "crashLogExists": FileManager.default.fileExists(atPath: logURL.path),
            "caughtRecord": [
                "id": caught.id,
                "summary": caught.summary,
                "nextStep": caught.nextStep,
                "context": caught.context,
                "logPath": caught.logPath
            ],
            "caughtLineCount": caughtLines.count,
            "uncaughtSignalLineCount": signalLines.count,
            "childTermination": [
                "started": child.started,
                "reason": child.terminationReason == .uncaughtSignal
                    ? "uncaught_signal"
                    : (child.exitCode == CrashGuard.crashExitCode ? "crash_exit_code" : "normal"),
                "signal": child.terminationReason == .uncaughtSignal ? child.terminationStatus : 0,
                "exitCode": child.exitCode,
                "outputTail": child.outputTail
            ],
            "pendingNotice": pending.map { notice -> [String: Any] in
                [
                    "kind": notice.kind.rawValue,
                    "summary": notice.summary,
                    "nextStep": notice.nextStep,
                    "detail": notice.detail,
                    "logPath": notice.logPath
                ]
            } ?? [:],
            "noticePixels": noticePixels,
            "processStillAlive": true,
            "allPassed": ok
        ]
        return Summary(json: jsonText(payload), succeeded: ok)
    }

    /// 起一个子进程，让它真崩一次。返回崩了没有与它的输出尾巴。
    private static func runChildCrash() -> (
        started: Bool,
        terminationReason: Process.TerminationReason,
        terminationStatus: Int32,
        exitCode: Int32,
        outputTail: String
    ) {
        let executable = Bundle.main.executablePath ?? CommandLine.arguments[0]
        let process = Process()
        process.executableURL = URL(fileURLWithPath: executable)
        process.arguments = ["--crash-guard-crash-child"]
        // 环境变量继承过去：子进程的崩溃日志要落在同一个目录。
        process.environment = ProcessInfo.processInfo.environment
        let pipe = Pipe()
        process.standardOutput = pipe
        process.standardError = pipe
        do {
            try process.run()
        } catch {
            return (false, .uncaughtSignal, 0, -1, "起不动子进程：" + error.localizedDescription)
        }
        let data = pipe.fileHandleForReading.readDataToEndOfFile()
        process.waitUntilExit()
        let text = String(data: data, encoding: .utf8) ?? ""
        let tail = text.count > 600 ? String(text.suffix(600)) : text
        return (true, process.terminationReason, process.terminationStatus, process.terminationStatus, tail)
    }

    /// JSON 序列化。
    private static func jsonText(_ payload: [String: Any]) -> String {
        guard let data = try? JSONSerialization.data(withJSONObject: payload, options: [.prettyPrinted, .sortedKeys]),
              let text = String(data: data, encoding: .utf8) else { return "{}" }
        return text
    }
}
