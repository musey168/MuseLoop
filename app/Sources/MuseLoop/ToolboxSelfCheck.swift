import Foundation
import MuseLoopKit

/// 执行与文件页的自检：真跑命令、真读写真改文件，真造一次大输出看截断提示。
///
/// 界面看不到（worker 终端里 GUI 进程接不到窗口服务），所以用 App 进程自己跑：
/// 走界面上的那个数据源（ToolboxModel）。
///
/// 夹具自己建自己删：临时文件放在 /tmp，名字带进程号，用完删掉。
enum ToolboxSelfCheck {
    /// 自检结果：JSON 文本 + 是否成功。
    struct Summary {
        let json: String
        let succeeded: Bool
    }

    /// 走界面上的那个数据源跑一遍。
    @MainActor
    static func runThroughModel() -> Summary {
        let model = ToolboxModel()
        var payload: [String: Any] = [:]

        // 夹具：临时文件，自己建自己删。
        let path = "/tmp/museeloop-toolbox-" + String(ProcessInfo.processInfo.processIdentifier) + ".txt"
        defer {
            try? FileManager.default.removeItem(atPath: path)
        }

        // 1. 跑命令：拿到输出与退出码。
        model.runCommand(
            commandLine: "printf 'hello museloop'",
            workingDirectory: "/tmp",
            machine: "",
            timeout: 30
        )
        wait(until: { !model.isRunningCommand }, timeout: 60)
        guard model.execErrorMessage == nil, let result = model.lastResult else {
            return failure("跑命令失败：" + (model.execErrorMessage ?? "没有结果"))
        }
        payload["stdout"] = result.standardOutput
        payload["exitCode"] = result.exitCode ?? -1
        payload["durationMs"] = result.durationMilliseconds
        guard result.standardOutput.contains("hello museloop") else {
            return failure("命令输出不对：" + result.standardOutput)
        }
        guard result.exitCode == 0 else {
            return failure("退出码不对：" + String(result.exitCode ?? -1))
        }

        // 2. 退出码非零也是结果，不是错误。
        model.runCommand(
            commandLine: "exit 7",
            workingDirectory: "/tmp",
            machine: "",
            timeout: 30
        )
        wait(until: { !model.isRunningCommand }, timeout: 60)
        guard model.execErrorMessage == nil, let failed = model.lastResult else {
            return failure("跑 exit 7 失败：" + (model.execErrorMessage ?? "没有结果"))
        }
        payload["nonZeroExitCode"] = failed.exitCode ?? -1
        guard failed.exitCode == 7 else {
            return failure("非零退出码不对：" + String(failed.exitCode ?? -1))
        }

        // 3. 写文件、读回来、改一处。
        model.writeFile(path: path, content: "alpha\nbeta\n")
        wait(until: { !model.isWorkingWithFile }, timeout: 60)
        guard model.fileErrorMessage == nil else {
            return failure("写文件失败：" + (model.fileErrorMessage ?? ""))
        }
        payload["writeMessage"] = model.fileMessage ?? ""

        model.readFile(path: path)
        wait(until: { !model.isWorkingWithFile }, timeout: 60)
        guard model.fileErrorMessage == nil else {
            return failure("读文件失败：" + (model.fileErrorMessage ?? ""))
        }
        payload["readMessage"] = model.fileMessage ?? ""
        payload["readContent"] = model.fileContent
        payload["readLineCount"] = model.fileLineCount
        guard model.fileContent.contains("alpha") && model.fileContent.contains("beta") else {
            return failure("读回来的内容不对：" + model.fileContent)
        }

        model.editFile(path: path, old: "beta", new: "gamma")
        wait(until: { !model.isWorkingWithFile }, timeout: 60)
        guard model.fileErrorMessage == nil else {
            return failure("改文件失败：" + (model.fileErrorMessage ?? ""))
        }
        payload["editMessage"] = model.fileMessage ?? ""

        model.readFile(path: path)
        wait(until: { !model.isWorkingWithFile }, timeout: 60)
        guard model.fileErrorMessage == nil else {
            return failure("改完再读失败：" + (model.fileErrorMessage ?? ""))
        }
        payload["contentAfterEdit"] = model.fileContent
        guard model.fileContent.contains("gamma") else {
            return failure("改完的内容不对：" + model.fileContent)
        }

        // 4. 大输出：服务端截断与界面截断都要有提示。
        model.runCommand(
            commandLine: "yes abcdefghij | head -c 9000000",
            workingDirectory: "/tmp",
            machine: "",
            timeout: 60
        )
        wait(until: { !model.isRunningCommand }, timeout: 120)
        guard model.execErrorMessage == nil, let big = model.lastResult else {
            return failure("跑大输出命令失败：" + (model.execErrorMessage ?? ""))
        }
        payload["bigOutputTruncated"] = big.truncated
        payload["bigOutputBytes"] = big.standardOutput.utf8.count
        payload["serverTruncationNotice"] = big.truncationNotice ?? ""
        guard big.truncated, big.truncationNotice != nil else {
            return failure("大输出没有给出截断提示")
        }
        let clipped = HCOutputPolicy(maximumCharacters: 1000).clip(big.standardOutput)
        payload["displayTruncationNotice"] = clipped.notice ?? ""
        guard clipped.notice != nil else {
            return failure("界面层没有给出截断提示")
        }

        // 5. 夹具清理：文件真的删掉了。
        let removed = (try? FileManager.default.removeItem(atPath: path)) != nil
        payload["fixtureRemoved"] = removed
        payload["fixturePath"] = path

        return Summary(json: jsonText(payload), succeeded: true)
    }

    /// 等一个条件成立（最多 timeout 秒）。
    @MainActor
    private static func wait(until condition: () -> Bool, timeout: TimeInterval) {
        let deadline = Date().addingTimeInterval(timeout)
        while Date() < deadline {
            if condition() { return }
            RunLoop.current.run(until: Date().addingTimeInterval(0.2))
        }
    }

    /// 失败结果。
    private static func failure(_ message: String) -> Summary {
        Summary(json: jsonText(["error": message]), succeeded: false)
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
