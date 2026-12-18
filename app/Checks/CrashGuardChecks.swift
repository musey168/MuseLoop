import Foundation
import MuseLoopKit

/// App 级崩溃兜底的检查（票 #52 B7）。
///
/// 跑的是真的：真的写一条崩溃记录、真的读回来、真的认领一次。
/// 崩溃日志指到临时文件，不污染真的日志目录。
enum CrashGuardChecks {
    static func run(_ runner: CheckRunner) {
        runner.check("崩溃记录按 JSON Lines 落盘，字段齐全") {
            let (crashGuard, url) = makeGuard()
            let notice = crashGuard.record(
                error: OperationError(
                    location: "崩溃兜底检查",
                    usage: "检查故意制造一个错误",
                    nextStep: "看崩溃日志的最后一条记录",
                    cause: "检查故意制造的错误"
                ),
                context: "检查：运行中的错误"
            )
            let text = try readText(url)
            let lines = text.split(separator: "\n").map(String.init)
            try requireEqual(lines.count, 1, "崩溃日志的行数")
            let object = try parseObject(lines[0])
            try requireEqual(object["kind"] ?? "", "caught", "kind 字段")
            try requireEqual(object["id"] ?? "", notice.id, "id 字段")
            try requireEqual(object["summary"] ?? "", notice.summary, "summary 字段")
            try requireEqual(object["next_step"] ?? "", notice.nextStep, "next_step 字段")
            try requireEqual(object["log_path"] ?? "", url.path, "log_path 字段")
            try require(object["ts"]?.isEmpty == false, "崩溃记录没有时间戳")
        }

        runner.check("崩溃记录说清「发生了什么」与「下一步」") {
            let (crashGuard, _) = makeGuard()
            let notice = crashGuard.record(
                error: OperationError(
                    location: "崩溃兜底检查",
                    usage: "检查故意制造一个错误",
                    nextStep: "看崩溃日志的最后一条记录",
                    cause: "检查故意制造的错误"
                ),
                context: "检查：运行中的错误"
            )
            try require(!notice.summary.isEmpty, "崩溃记录没有说清发生了什么")
            try require(!notice.nextStep.isEmpty, "崩溃记录没有说清下一步")
            try require(
                notice.nextStep.contains(notice.logPath),
                "崩溃记录的下一步里没有日志位置：" + notice.nextStep
            )
            try requireEqual(notice.context, "检查：运行中的错误", "崩溃记录记的是哪一块")
        }

        runner.check("上次崩溃下次启动读得出来，认领之后不再提示") {
            let (crashGuard, url) = makeGuard()
            crashGuard.record(
                error: OperationError(
                    location: "崩溃兜底检查",
                    usage: "检查故意制造一个错误",
                    nextStep: "看崩溃日志的最后一条记录",
                    cause: "检查故意制造的错误"
                ),
                context: "检查：运行中的错误"
            )
            // 下次启动：新的 CrashGuard 读同一个文件。
            let pending = CrashGuard.readPendingNotice(from: url)
            try require(pending != nil, "下次启动读不出上次的崩溃")
            try requireEqual(pending?.id ?? "", crashGuard.currentNotice?.id ?? "", "待认领的崩溃记录")
            // 认领之后：不该再提示。
            crashGuard.dismiss()
            let afterAcknowledge = CrashGuard.readPendingNotice(from: url)
            try require(afterAcknowledge == nil, "认领之后还在提示")
            // 重复认领：不出错、不多写一条、还是不再提示。
            crashGuard.dismiss()
            try require(
                CrashGuard.readPendingNotice(from: url) == nil,
                "重复认领之后又提示了"
            )
            let lines = (try? String(contentsOf: url, encoding: .utf8))?
                .split(separator: "\n")
                .map(String.init) ?? []
            try requireEqual(lines.count, 2, "崩溃日志的行数（1 条崩溃 + 1 条认领）")
        }

        runner.check("日志里躺着更早的崩溃时，认领最新那条也不该再提示") {
            let (crashGuard, url) = makeGuard()
            crashGuard.record(
                error: OperationError(
                    location: "崩溃兜底检查",
                    usage: "检查故意制造一个错误",
                    nextStep: "看崩溃日志的最后一条记录",
                    cause: "检查故意制造的错误（早的那条）"
                ),
                context: "检查：早的一次崩溃"
            )
            crashGuard.record(
                error: OperationError(
                    location: "崩溃兜底检查",
                    usage: "检查故意制造一个错误",
                    nextStep: "看崩溃日志的最后一条记录",
                    cause: "检查故意制造的错误（晚的那条）"
                ),
                context: "检查：晚的一次崩溃"
            )
            let pending = CrashGuard.readPendingNotice(from: url)
            try require(pending != nil, "读不出最近一次崩溃")
            try requireEqual(pending?.context ?? "", "检查：晚的一次崩溃", "提示的是最近一次崩溃")
            // 认领最近那一条：更早的那条不该再冒出来打扰人。
            crashGuard.dismiss()
            try require(
                CrashGuard.readPendingNotice(from: url) == nil,
                "认领之后还在提示"
            )
        }

        runner.check("崩溃处理器装上了：真崩了不会静默退出") {
            let (crashGuard, _) = makeGuard()
            crashGuard.install()
            try require(crashGuard.isInstalled, "崩溃处理器没有装上")
            // 再装一次也不能装两遍。
            crashGuard.install()
            try require(crashGuard.isInstalled, "崩溃处理器重复安装后状态不对")
        }
    }

    /// 造一份独立的崩溃兜底：日志落在临时文件里。
    private static func makeGuard() -> (CrashGuard, URL) {
        let directory = FileManager.default.temporaryDirectory
            .appendingPathComponent("museloop-crash-checks-" + String(ProcessInfo.processInfo.processIdentifier), isDirectory: true)
        try? FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        // 每条检查用自己的文件：检查之间不共享状态。
        let url = directory.appendingPathComponent("crash-" + UUID().uuidString + ".log")
        return (CrashGuard(logURL: url), url)
    }

    /// 读文件。
    private static func readText(_ url: URL) throws -> String {
        guard let text = try? String(contentsOf: url, encoding: .utf8) else {
            throw CheckFailure("读不到崩溃日志：" + url.path)
        }
        return text
    }

    /// 解析一行 JSON。
    private static func parseObject(_ line: String) throws -> [String: String] {
        guard let data = line.data(using: .utf8),
              let object = try? JSONSerialization.jsonObject(with: data),
              let dictionary = object as? [String: Any] else {
            throw CheckFailure("崩溃日志这一行不是 JSON：" + line)
        }
        var result: [String: String] = [:]
        for (key, value) in dictionary {
            if let text = value as? String {
                result[key] = text
            } else if let number = value as? NSNumber {
                result[key] = number.stringValue
            }
        }
        return result
    }
}
