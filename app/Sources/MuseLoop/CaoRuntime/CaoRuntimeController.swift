import Foundation
import AppKit
import Darwin

/// App 自己那个 herdr-core 会话名。CAO 默认用 "cao"，这里固定成 museloop：
/// 退出时按这个名字把 core 停掉，不会碰用户自己的任何会话。
let museLoopCoreSession = "museloop"

/// App 自带后端的启动与生命周期。
///
/// C 端产品不假设用户机器上装过 CAO / herdr-core：只用 App 自己打包的那一份运行时，
/// 自己挑端口、自己管数据目录、退出时自己收干净。
/// 不探测、不复用、不回落用户机器上已经装好或在跑的东西 —— 别人的机器上没有这些。
@MainActor
final class CaoRuntimeController: ObservableObject {
    /// 后端现在处于哪一步。
    enum Phase: Equatable {
        /// 还没开始。
        case idle
        /// 正在拉起，附带一句人话进度。
        case starting(String)
        /// 活着，附带给 WebView 用的基地址。
        case ready(URL)
        /// 起不来，附带原因（人话）+ 下一步。
        case failed(String)
    }

    @Published private(set) var phase: Phase = .idle
    /// 后端日志文件：失败时界面直接给人看。
    private(set) var logURL: URL?

    private var process: Process?
    private var startTask: Task<Void, Never>?
    private var terminateObserver: NSObjectProtocol?


    /// App 自带运行时的根目录（Contents/Resources）。
    var resourcesURL: URL { Bundle.main.resourceURL ?? Bundle.main.bundleURL }
    /// 自带启动器目录。
    var binDirectory: URL { resourcesURL.appendingPathComponent("bin", isDirectory: true) }
    /// App 自己的数据根目录：~/Library/Application Support/MuseLoop
    var supportURL: URL {
        let base = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first
            ?? URL(fileURLWithPath: NSHomeDirectory()).appendingPathComponent("Library/Application Support")
        return base.appendingPathComponent("MuseLoop", isDirectory: true)
    }

    deinit {
        if let terminateObserver {
            NotificationCenter.default.removeObserver(terminateObserver)
        }
    }

    /// 拉起自带后端；已经在跑就什么都不做。
    func start() {
        guard case .idle = phase else { return }
        startTask?.cancel()
        startTask = Task { [weak self] in
            await self?.run()
        }
    }

    /// 失败后重试：先把上一次留下的进程收干净，再重来。
    func retry() {
        Task { [weak self] in
            await self?.stop()
            self?.phase = .idle
            self?.start()
        }
    }

    /// 拉起并等到有结论（验收用：无界面跑一遍，拿到真实结果）。
    func startAndWait(timeout: TimeInterval = 120) async -> Phase {
        start()
        let deadline = Date().addingTimeInterval(timeout)
        while Date() < deadline {
            switch phase {
            case .ready, .failed: return phase
            case .idle, .starting: break
            }
            try? await Task.sleep(nanoseconds: 200_000_000)
        }
        return phase
    }

    // MARK: - 启动

    private func run() async {
        phase = .starting("正在准备运行环境")

        let launcher = binDirectory.appendingPathComponent("cao-server")
        let hc = binDirectory.appendingPathComponent("hc")
        guard FileManager.default.isExecutableFile(atPath: launcher.path),
              FileManager.default.isExecutableFile(atPath: hc.path) else {
            phase = .failed(
                "这个 App 包里没有自带后端运行时（缺 (binDirectory.path) 下的 cao-server / hc）。"
                + "正式包由 scripts/package-app.sh 打包；开发构建请跑一次 scripts/bundle-runtime.sh。"
            )
            return
        }

        let layout = RuntimeLayout(support: supportURL)
        do {
            try layout.createDirectories()
        } catch {
            phase = .failed("建不了数据目录 (layout.root.path)：\(error.localizedDescription)")
            return
        }

        let log = layout.root.appendingPathComponent("logs/cao-server.log")
        logURL = log
        FileManager.default.createFile(atPath: log.path, contents: nil)
        guard let handle = try? FileHandle(forWritingTo: log) else {
            phase = .failed("写不了日志文件 (log.path)")
            return
        }

        let port = Self.pickPort()
        phase = .starting("正在启动后端（端口 \(port)）")

        let child = Process()
        child.executableURL = launcher
        child.arguments = [
            "--host", "127.0.0.1",
            "--port", String(port),
            // herdr-app 走的是 herdr-core 的 RPC：自带 hc 就在 PATH 第一位，
            // CAO 会自己把隔离的 core 拉起来，不需要用户机器上有任何东西。
            "--terminal", "herdr-app"
        ]
        child.environment = layout.childEnvironment(bundledBin: binDirectory)
        child.standardOutput = handle
        child.standardError = handle
        do {
            try child.run()
        } catch {
            phase = .failed("起不了自带后端：\(error.localizedDescription)")
            return
        }
        process = child
        installTerminationObserver()

        let base = URL(string: "http://127.0.0.1:\(port)")!
        let deadline = Date().addingTimeInterval(90)
        while Date() < deadline {
            if Task.isCancelled { return }
            if !child.isRunning {
                phase = .failed(Self.failureText(
                    log: log,
                    reason: "后端进程自己退出了（退出码 \(child.terminationStatus)）",
                    lockFile: layout.caoHome.appendingPathComponent("server.lock")
                ))
                return
            }
            if await Self.isCaoHealthy(base: base) {
                phase = .ready(base)
                return
            }
            try? await Task.sleep(nanoseconds: 400_000_000)
        }
        phase = .failed(Self.failureText(
            log: log,
            reason: "后端 90 秒内没起来",
            lockFile: layout.caoHome.appendingPathComponent("server.lock")
        ))
    }

    // MARK: - 收尾

    /// 关掉自带后端与我们自己那个隔离的 core。App 退出时调用，不留任何后台进程。
    func stop() async {
        if let child = process {
            if child.isRunning {
                child.terminate()
                // 给它 3 秒自己退；不退就强杀，避免退出时卡住。
                for _ in 0..<30 {
                    if !child.isRunning { break }
                    try? await Task.sleep(nanoseconds: 100_000_000)
                }
                if child.isRunning { kill(child.processIdentifier, SIGKILL) }
            }
            process = nil
        }
        // core 是 CAO 用自带 hc 拉起来的（launchd 托管），不收掉会一直留着。
        let layout = RuntimeLayout(support: supportURL)
        let hc = binDirectory.appendingPathComponent("hc")
        guard FileManager.default.isExecutableFile(atPath: hc.path) else { return }
        let stop = Process()
        stop.executableURL = hc
        stop.arguments = ["server", "stop", "--json"]
        stop.environment = layout.childEnvironment(bundledBin: binDirectory)
        stop.environment?["HC_SESSION"] = museLoopCoreSession
        stop.standardOutput = FileHandle.nullDevice
        stop.standardError = FileHandle.nullDevice
        try? stop.run()
        for _ in 0..<50 {
            if !stop.isRunning { break }
            try? await Task.sleep(nanoseconds: 100_000_000)
        }
        if stop.isRunning { kill(stop.processIdentifier, SIGKILL) }
    }

    private func installTerminationObserver() {
        guard terminateObserver == nil else { return }
        // 通知回调是 @Sendable 闭包：把需要的值先取出来，别在闭包里读主 actor 的属性。
        let support = supportURL
        let bin = binDirectory
        terminateObserver = NotificationCenter.default.addObserver(
            forName: NSApplication.willTerminateNotification,
            object: nil,
            queue: .main
        ) { [weak self] _ in
            // 退出通知是同步的：这里只做「立刻能做完」的收尾，
            // 剩下的交给同一份环境里的 hc（见 stop()）。
            MainActor.assumeIsolated {
                if let child = self?.process, child.isRunning {
                    child.terminate()
                }
            }
            let layout = RuntimeLayout(support: support)
            let hc = bin.appendingPathComponent("hc")
            guard FileManager.default.isExecutableFile(atPath: hc.path) else { return }
            let stop = Process()
            stop.executableURL = hc
            stop.arguments = ["server", "stop", "--json"]
            stop.environment = layout.childEnvironment(bundledBin: bin)
            stop.environment?["HC_SESSION"] = museLoopCoreSession
            stop.standardOutput = FileHandle.nullDevice
            stop.standardError = FileHandle.nullDevice
            try? stop.run()
            stop.waitUntilExit()
        }
    }

    // MARK: - 小工具

    /// 端口：验收/排障可以用 MUSELOOP_CAO_PORT 指定；否则让系统给一个空闲端口。
    static func pickPort() -> Int {
        if let raw = ProcessInfo.processInfo.environment["MUSELOOP_CAO_PORT"], let value = Int(raw), value > 0 {
            return value
        }
        let fd = socket(AF_INET, SOCK_STREAM, 0)
        guard fd >= 0 else { return 9889 }
        defer { close(fd) }
        var addr = sockaddr_in()
        addr.sin_family = sa_family_t(AF_INET)
        addr.sin_port = 0
        addr.sin_addr.s_addr = inet_addr("127.0.0.1")
        let bound = withUnsafePointer(to: &addr) { pointer in
            pointer.withMemoryRebound(to: sockaddr.self, capacity: 1) { socketAddress in
                bind(fd, socketAddress, socklen_t(MemoryLayout<sockaddr_in>.size))
            }
        }
        guard bound == 0 else { return 9889 }
        var actual = sockaddr_in()
        var length = socklen_t(MemoryLayout<sockaddr_in>.size)
        let named = withUnsafeMutablePointer(to: &actual) { pointer in
            pointer.withMemoryRebound(to: sockaddr.self, capacity: 1) { socketAddress in
                getsockname(fd, socketAddress, &length)
            }
        }
        guard named == 0 else { return 9889 }
        return Int(UInt16(bigEndian: actual.sin_port))
    }

    /// /health 是不是 CAO 在答（不是别的服务占了端口）。
    static func isCaoHealthy(base: URL) async -> Bool {
        var request = URLRequest(url: base.appendingPathComponent("health"))
        request.timeoutInterval = 2
        guard let (data, response) = try? await URLSession.shared.data(for: request),
              let http = response as? HTTPURLResponse, http.statusCode == 200,
              let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else {
            return false
        }
        return json["service"] as? String == "cli-agent-orchestrator"
    }

    /// 失败文案：原因 + 日志尾巴 + 日志路径，不写「应该没问题」。
    static func failureText(log: URL, reason: String, lockFile: URL? = nil) -> String {
        let tail = (try? String(contentsOf: log, encoding: .utf8))?
            .split(separator: "\n", omittingEmptySubsequences: false)
            .suffix(12)
            .joined(separator: "\n") ?? ""
        // 同一个数据目录只允许一个后端：这是「已经有一个实例在跑」，不是崩溃。
        if tail.contains("another server") || tail.contains("server_lock") {
            var who = ""
            if let lockFile,
               let data = try? Data(contentsOf: lockFile),
               let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
               let pid = json["pid"] as? Int {
                who = "（PID \(pid)，端口 \(json["port"] as? Int ?? 0)）"
            }
            return "已经有一个 MuseLoop 实例在运行\(who)。先退出那个实例，再点重试。"
        }
        var text = reason
        if !tail.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            text += "\n\n日志末尾：\n" + tail
        }
        text += "\n\n完整日志：" + log.path
        return text
    }
}

/// 自带后端的数据目录与环境变量。
///
/// 全部落在 App 自己的 Application Support 下，不读用户机器上 CAO / herdr-core 的既有数据，
/// 也不往 ~/.aws、~/.local 里写东西。
struct RuntimeLayout {
    let root: URL

    init(support: URL) {
        // Unix 套接字路径有长度上限（约 104 字节）：目录太深就换到 /tmp 下的短路径。
        if support.path.count > 70 {
            let uid = getuid()
            root = URL(fileURLWithPath: "/tmp/museloop-\(uid)", isDirectory: true)
        } else {
            root = support
        }
    }

    var caoHome: URL { root.appendingPathComponent("cao", isDirectory: true) }
    var runtimeDir: URL { root.appendingPathComponent("herdr/run", isDirectory: true) }
    var stateDir: URL { root.appendingPathComponent("herdr/state", isDirectory: true) }
    var configDir: URL { root.appendingPathComponent("herdr/config", isDirectory: true) }
    var dataDir: URL { root.appendingPathComponent("herdr/data", isDirectory: true) }

    func createDirectories() throws {
        for dir in [root, caoHome, runtimeDir, stateDir, configDir, dataDir,
                    root.appendingPathComponent("logs", isDirectory: true)] {
            try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        }
        // 套接字目录只给本人用。
        try? FileManager.default.setAttributes([.posixPermissions: 0o700], ofItemAtPath: runtimeDir.path)
    }

    /// 传给自带后端的环境。
    ///
    /// - PATH：自带启动器排第一；后面接用户自己的 PATH 与常见安装目录，
    ///   那是给用户自己装的 AI 命令行（codex / claude / kiro…）用的 —— 那是唯一必须由用户准备的东西。
    /// - 父进程里所有 CAO_* / HC_* 一律不继承：App 可能正好跑在某个 CAO 终端里，
    ///   继承 HC_TERMINAL_ID / HC_SOCKET 会把自带后端指到调用方那个 core 上。
    func childEnvironment(bundledBin: URL) -> [String: String] {
        var env: [String: String] = [:]
        let inherited = ProcessInfo.processInfo.environment
        for (key, value) in inherited where !key.hasPrefix("CAO_") && !key.hasPrefix("HC_") && !key.hasPrefix("MUSELOOP_") {
            env[key] = value
        }

        var pathEntries: [String] = [bundledBin.path]
        let inheritedPath = inherited["PATH"]?.split(separator: ":").map(String.init) ?? []
        pathEntries.append(contentsOf: inheritedPath)
        // GUI 起来的 App 拿到的 PATH 很短，用户装的 AI 命令行常常不在里面。
        pathEntries.append(contentsOf: [
            NSHomeDirectory() + "/.local/bin",
            "/opt/homebrew/bin",
            "/usr/local/bin",
            "/usr/bin",
            "/bin",
            "/usr/sbin",
            "/sbin"
        ])
        var seen = Set<String>()
        env["PATH"] = pathEntries.filter { seen.insert($0).inserted }.joined(separator: ":")

        env["HOME"] = NSHomeDirectory()
        env["CAO_HOME_DIR"] = caoHome.path
        // 看门狗用：App 没了就把自己和 core 一起收掉（见 scripts/bundle-runtime.sh 的启动器）。
        env["MUSELOOP_PARENT_PID"] = String(ProcessInfo.processInfo.processIdentifier)
        // 终端后端用 herdr-core（herdr-app），会话名固定成 App 自己的，退出时按名字收掉。
        env["CAO_HERDR_APP_SESSION"] = museLoopCoreSession
        env["XDG_RUNTIME_DIR"] = runtimeDir.path
        env["XDG_STATE_HOME"] = stateDir.path
        env["XDG_CONFIG_HOME"] = configDir.path
        env["XDG_DATA_HOME"] = dataDir.path
        return env
    }
}

