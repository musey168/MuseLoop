import Foundation

/// 一个隔离的 herdr-core（沙箱），用来在本机真实验证 machine 管理。
///
/// 为什么需要它：
/// - machine.add 会拒绝连回本 core（错误 "is this core"），所以验证「添加」必须有另一台 core；
/// - 另一台 core 不必是远端机器：给 hc 一套自己的 XDG 目录，它会在那里起一个独立 core，
///   core id 与本 session 的不同，machine.add 就能把它当成另一台机器。
///
/// 用途仅限本机验证与自动化检查，不参与 App 的日常路径。
public final class HCScratchCore {
    /// 沙箱根目录（自己的 state/runtime/config/data）。
    public let root: URL
    /// 进程号（沙箱 core 的）。
    public private(set) var pid: Int?

    /// 造一个沙箱。默认放在临时目录里。
    public init(root: URL? = nil) {
        if let root {
            self.root = root
        } else {
            // 路径要短：herdr-core 的 socket 路径有长度上限（这台机器 103 字节），
            // NSTemporaryDirectory() 太长，所以用 /tmp 下的短目录。
            self.root = URL(fileURLWithPath: "/tmp")
                .appendingPathComponent(
                    "museeloop-hc-" + String(ProcessInfo.processInfo.processIdentifier),
                    isDirectory: true
                )
        }
    }

    /// 沙箱 core 的环境变量：XDG 四个目录都指到沙箱里，HC_SESSION 固定成 default。
    public var environment: [String: String] {
        var env = ProcessInfo.processInfo.environment
        for key in HCTransport.callerCoreEnvironmentKeys {
            env.removeValue(forKey: key)
        }
        env["XDG_STATE_HOME"] = root.appendingPathComponent("state").path
        env["XDG_RUNTIME_DIR"] = root.appendingPathComponent("run").path
        env["XDG_CONFIG_HOME"] = root.appendingPathComponent("config").path
        env["XDG_DATA_HOME"] = root.appendingPathComponent("data").path
        env["HC_SESSION"] = "default"
        return env
    }

    /// machine.add 的 via 命令：连过去时在那套沙箱环境里跑 hc connect，
    /// 于是连到的是沙箱 core，不是本 core。
    public var viaCommand: String {
        "env"
            + " XDG_STATE_HOME=" + environment["XDG_STATE_HOME"]!
            + " XDG_RUNTIME_DIR=" + environment["XDG_RUNTIME_DIR"]!
            + " XDG_CONFIG_HOME=" + environment["XDG_CONFIG_HOME"]!
            + " XDG_DATA_HOME=" + environment["XDG_DATA_HOME"]!
            + " HC_SESSION=" + environment["HC_SESSION"]!
            + " sh -c"
    }

    /// 起沙箱 core（真的起一个 core 进程）。
    @discardableResult
    public func start() throws -> Int {
        for directory in ["state", "run", "config", "data"] {
            try FileManager.default.createDirectory(
                at: root.appendingPathComponent(directory),
                withIntermediateDirectories: true
            )
        }
        // server status 会把 core 拉起来；从它的输出里取进程号。
        let status = try run(hc: ["server", "status", "--json"])
        pid = Self.pid(inStatusJSON: status)
        return pid ?? 0
    }

    /// 停沙箱 core。只停沙箱里的那个：环境变量指着沙箱目录，不会碰到本 session 的 core。
    public func stop() {
        _ = try? run(hc: ["server", "stop", "--json"])
    }

    /// 删掉沙箱目录。
    public func destroy() {
        try? FileManager.default.removeItem(at: root)
    }

    /// 跑一次 hc 子进程，返回标准输出。
    private func run(hc arguments: [String]) throws -> String {
        guard let binary = HCTransport.locateBinary() else {
            throw OperationError(
                location: "起沙箱 core（" + arguments.joined(separator: " ") + "）",
                usage: "沙箱要靠本机的 hc 起一个独立 core",
                nextStep: "先在终端跑 hc --version 确认 herdr-core 装好了，再重试",
                cause: "PATH 上找不到 hc，也找不到 herdr-core"
            )
        }
        let process = Process()
        process.executableURL = URL(fileURLWithPath: binary)
        process.arguments = arguments
        process.environment = environment
        let output = Pipe()
        let errorPipe = Pipe()
        process.standardOutput = output
        process.standardError = errorPipe
        try process.run()
        let data = output.fileHandleForReading.readDataToEndOfFile()
        let errorData = errorPipe.fileHandleForReading.readDataToEndOfFile()
        process.waitUntilExit()
        guard process.terminationStatus == 0 else {
            let stderr = String(data: errorData, encoding: .utf8) ?? ""
            throw OperationError(
                location: "起沙箱 core（" + arguments.joined(separator: " ") + "）",
                usage: "hc 在沙箱环境里跑，XDG 目录都指到沙箱根目录",
                nextStep: "看沙箱目录下的 core.log；确认本机 hc 版本支持沙箱用法",
                cause: stderr.isEmpty ? "hc 退出码 " + String(process.terminationStatus) : stderr
            )
        }
        return String(data: data, encoding: .utf8) ?? ""
    }

    /// 从 server status 的 JSON 里读进程号。
    private static func pid(inStatusJSON text: String) -> Int? {
        guard let data = text.data(using: .utf8),
              let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let pid = (json["pid"] as? NSNumber)?.intValue else {
            return nil
        }
        return pid
    }
}
