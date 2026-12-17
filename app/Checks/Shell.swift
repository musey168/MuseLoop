import Foundation

/// 调用真实命令行的辅助。检查一律跑真实产物，不做 mock。
enum Shell {
    struct Result {
        let exitCode: Int32
        let stdout: String
        let stderr: String
    }

    static func run(
        _ path: String,
        arguments: [String],
        workingDirectory: URL,
        environment: [String: String]? = nil
    ) throws -> Result {
        let process = Process()
        process.executableURL = URL(fileURLWithPath: path)
        process.arguments = arguments
        process.currentDirectoryURL = workingDirectory
        if let environment {
            // 覆盖式环境变量：在当前环境上叠加，不丢 PATH 之类的既有变量。
            var merged = ProcessInfo.processInfo.environment
            for (key, value) in environment {
                merged[key] = value
            }
            process.environment = merged
        }

        let outPipe = Pipe()
        let errPipe = Pipe()
        process.standardOutput = outPipe
        process.standardError = errPipe
        try process.run()

        // 先读后 wait，避免管道写满导致死等
        let outData = outPipe.fileHandleForReading.readDataToEndOfFile()
        let errData = errPipe.fileHandleForReading.readDataToEndOfFile()
        process.waitUntilExit()

        return Result(
            exitCode: process.terminationStatus,
            stdout: String(decoding: outData, as: UTF8.self),
            stderr: String(decoding: errData, as: UTF8.self)
        )
    }

    /// 读 plist 里的字符串值。
    static func plistValues(_ url: URL) throws -> [String: Any] {
        let data = try Data(contentsOf: url)
        guard let plist = try PropertyListSerialization.propertyList(from: data, format: nil) as? [String: Any] else {
            throw CheckFailure(url.path + " 不是字典类型的 plist")
        }
        return plist
    }

    /// 判断文件是不是合法的 icns：看文件头是不是 icns 魔数。
    static func isICNS(_ url: URL) throws -> Bool {
        let handle = try FileHandle(forReadingFrom: url)
        defer { try? handle.close() }
        let magic = try handle.read(upToCount: 4) ?? Data()
        return magic == Data("icns".utf8)
    }

    /// 两个 PNG 的像素是否一致（转成无元数据的 BMP 后逐字节比对）。
    static func samePixels(_ lhs: URL, _ rhs: URL) throws -> Bool {
        let temp = FileManager.default.temporaryDirectory
            .appendingPathComponent("museloop-pixel-" + String(ProcessInfo.processInfo.processIdentifier))
        try FileManager.default.createDirectory(at: temp, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: temp) }

        func convert(_ source: URL, _ name: String) throws -> URL {
            let target = temp.appendingPathComponent(name + ".bmp")
            let result = try run("/usr/bin/sips", arguments: ["-s", "format", "bmp", source.path, "--out", target.path], workingDirectory: temp)
            guard result.exitCode == 0 else {
                throw CheckFailure("sips 转换失败：\(result.stderr)")
            }
            return target
        }

        let a = try convert(lhs, "lhs")
        let b = try convert(rhs, "rhs")
        return try Data(contentsOf: a) == Data(contentsOf: b)
    }

    /// 从 otool -l 的输出里取二进制声明的最低系统版本。
    static func minimumOSVersion(_ otoolOutput: String) throws -> String {
        for line in otoolOutput.split(separator: "\n") {
            let trimmed = line.trimmingCharacters(in: .whitespaces)
            if trimmed.hasPrefix("minos ") {
                return String(trimmed.dropFirst("minos ".count))
            }
        }
        throw CheckFailure("otool 输出里找不到 minos")
    }

    /// 解析 JSON 对象。
    static func jsonObject(_ json: String) throws -> [String: Any] {
        guard let data = json.data(using: .utf8),
              let object = try JSONSerialization.jsonObject(with: data) as? [String: Any] else {
            throw CheckFailure("不是合法的 JSON 对象：" + json)
        }
        return object
    }
}
