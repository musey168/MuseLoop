import Foundation
import SwiftTerm

#if canImport(Darwin)
import Darwin
#endif

/// `cao tui` 的进程层：在伪终端（pty）里跑 CAO 自带的终端界面。
///
/// 为什么自己起进程，而不是走 cao-server：
/// - `cao tui` 是 CAO 自带的 Rust 终端界面，它自己连 cao-server；
/// - 它必须有一个真实的 tty（终端尺寸、raw 模式、alt 屏幕），
///   所以只能在伪终端里跑，普通管道不行。
///
/// 约定（与命令行子进程层 CAOCLIRunner 一致）：
/// - 只跑 `cao tui` 这一条命令，参数固定，不接受界面上随手拼的字符串；
/// - 收到的字节原样交给上层（渲染层），输入字节原样写进 pty；
/// - 尺寸变化通过 pty 的窗口尺寸同步给子进程（子进程会收到 SIGWINCH）；
/// - 进程退出时把退出码交给上层，界面据此回到 App 主界面。
///
/// 线程约定：读循环在后台队列，onBytes / onExit 在那个队列上回调；
/// 状态、文件描述符与进程号用锁保护，界面线程可以随时读。
public final class CAOTUIProcess: @unchecked Sendable {
    /// 进程状态。
    public enum Status: Equatable, Sendable {
        /// 还没起。
        case idle
        /// 在跑。
        case running
        /// 已经退出，带退出码（信号结束时是 128 + 信号号）。
        case exited(Int32)
        /// 起不来或已经崩了，带一句人话说明。
        case failed(String)
    }

    /// 收到一批字节时回调（在后台队列上）。
    public var onBytes: (([UInt8]) -> Void)?
    /// 进程退出时回调（在后台队列上）。
    public var onExit: ((Int32) -> Void)?
    /// 起不来时回调（在调用线程上）。
    public var onFailure: ((String) -> Void)?

    /// `cao` 可执行文件：缺省自己在 PATH 与常见安装位置里找。
    private let executable: String?
    /// 传给 `cao` 的参数（不含可执行文件名本身）。
    private let arguments: [String]
    /// 子进程的工作目录。
    private let workingDirectory: String?
    /// 日志去处。
    private let logger: Logger

    private let lock = NSLock()
    private var masterFD: Int32 = -1
    private var childPID: pid_t = -1
    private var currentStatus: Status = .idle
    /// 写队列：输入字节在这里写，避免主线程被 pty 写阻塞住。
    private let writeQueue = DispatchQueue(label: "museloop.cao-tui.write")

    public init(
        executable: String? = nil,
        arguments: [String] = ["tui"],
        workingDirectory: String? = nil,
        logger: Logger = .shared
    ) {
        self.executable = executable
        self.arguments = arguments
        self.workingDirectory = workingDirectory
        self.logger = logger
    }

    /// 当前状态。
    public var status: Status {
        lock.lock()
        defer { lock.unlock() }
        return currentStatus
    }

    /// 找到 `cao` 可执行文件：先看显式候选，再扫 PATH 与常见安装位置。
    ///
    /// App 是从图标启动的，PATH 很短（常常没有 ~/.local/bin），
    /// 所以除了 PATH 还要看几个常见安装位置。
    public static func locateExecutable(
        explicitCandidates: [String] = [],
        environment: [String: String] = ProcessInfo.processInfo.environment
    ) -> String? {
        let runner = CAOCLIRunner(explicitCandidates: explicitCandidates)
        if let found = runner.locateExecutable() {
            return found
        }
        let fileManager = FileManager.default
        let home = environment["HOME"] ?? NSHomeDirectory()
        let candidates = [
            (home as NSString).appendingPathComponent(".local/bin/cao"),
            "/opt/homebrew/bin/cao",
            "/usr/local/bin/cao",
            "/usr/bin/cao"
        ]
        for candidate in candidates where fileManager.isExecutableFile(atPath: candidate) {
            return candidate
        }
        return nil
    }

    /// 起进程。
    ///
    /// - Parameters:
    ///   - rows: 终端行数（初始尺寸）。
    ///   - cols: 终端列数（初始尺寸）。
    /// - Throws: 找不到 `cao` 或伪终端起不来时抛 OperationError（四件套齐全）。
    public func start(rows: Int, cols: Int) throws {
        let executablePath = self.executable ?? Self.locateExecutable()
        guard let executablePath else {
            let error = OperationError(
                location: "cao tui",
                usage: "内置终端要跑 CAO 自带的终端界面，需要本机装好 CAO 命令行",
                nextStep: "先装好 CAO（which cao 能找到它），再回 App 里打开终端界面",
                cause: "PATH 与常见安装位置里都找不到 cao 可执行文件"
            )
            self.onFailure?(error.description)
            throw error
        }

        var size = winsize()
        size.ws_row = UInt16(clamping: max(rows, 1))
        size.ws_col = UInt16(clamping: max(cols, 1))
        size.ws_xpixel = 0
        size.ws_ypixel = 0

        let environment = Self.childEnvironment(executablePath: executablePath)
        let argv = [executablePath] + self.arguments

        guard let (pid, master) = PseudoTerminalHelpers.fork(
            andExec: executablePath,
            args: argv,
            env: environment,
            currentDirectory: self.workingDirectory,
            desiredWindowSize: &size
        ) else {
            let reason = String(cString: strerror(errno))
            let error = OperationError(
                location: "cao tui",
                usage: "内置终端用一个伪终端跑 cao tui，起不来说明系统不认这个伪终端",
                nextStep: "重试一次；连续失败就检查本机的终端环境是否完整",
                cause: "伪终端起不来：" + reason
            )
            self.onFailure?(error.description)
            throw error
        }

        lock.lock()
        childPID = pid
        masterFD = master
        currentStatus = .running
        lock.unlock()

        self.logger.log(
            .info,
            "cao_tui.started",
            "在内置终端里起了 cao tui",
            fields: [
                "subject": "cao-tui",
                "pid": String(pid),
                "rows": String(size.ws_row),
                "cols": String(size.ws_col)
            ]
        )

        DispatchQueue.global(qos: .userInitiated).async { [weak self] in
            self?.readLoop(master: master, pid: pid)
        }
    }

    /// 把终端输入字节写进伪终端。
    public func send(bytes: [UInt8]) {
        guard !bytes.isEmpty else { return }
        let master = currentMasterFD()
        guard master >= 0 else { return }
        self.writeQueue.async { [weak self] in
            var offset = 0
            while offset < bytes.count {
                let written = bytes.withUnsafeBytes { buffer -> Int in
                    guard let base = buffer.baseAddress else { return -1 }
                    return write(master, base.advanced(by: offset), bytes.count - offset)
                }
                if written > 0 {
                    offset += written
                    continue
                }
                if written < 0 && errno == EINTR {
                    continue
                }
                // 写不进去（子进程已经没了）：记一条日志，不再重试。
                self?.logger.log(
                    .warn,
                    "cao_tui.input.failed",
                    "输入没能写进 cao tui",
                    fields: ["subject": "cao-tui", "errno": String(errno)]
                )
                return
            }
        }
    }

    /// 把终端尺寸同步给子进程（pty 会因此给子进程发 SIGWINCH）。
    public func resize(rows: Int, cols: Int) {
        let master = currentMasterFD()
        guard master >= 0 else { return }
        var size = winsize()
        size.ws_row = UInt16(clamping: max(rows, 1))
        size.ws_col = UInt16(clamping: max(cols, 1))
        size.ws_xpixel = 0
        size.ws_ypixel = 0
        _ = PseudoTerminalHelpers.setWinSize(masterPtyDescriptor: master, windowSize: &size)
        self.logger.log(
            .debug,
            "cao_tui.resized",
            "把终端尺寸同步给 cao tui",
            fields: ["subject": "cao-tui", "rows": String(size.ws_row), "cols": String(size.ws_col)]
        )
    }

    /// 结束进程（界面关掉时调用）：先挂断，再关掉主端。
    public func terminate() {
        lock.lock()
        let pid = childPID
        let master = masterFD
        childPID = -1
        masterFD = -1
        lock.unlock()

        if pid > 0 {
            kill(pid, SIGHUP)
        }
        if master >= 0 {
            close(master)
        }
    }

    // MARK: - 内部实现

    /// 读循环：把伪终端里的字节交给上层；子进程结束后等它并报退出码。
    private func readLoop(master: Int32, pid: pid_t) {
        var buffer = [UInt8](repeating: 0, count: 16 * 1024)
        while true {
            let count = buffer.withUnsafeMutableBytes { pointer -> Int in
                guard let base = pointer.baseAddress else { return -1 }
                return read(master, base, pointer.count)
            }
            if count > 0 {
                self.onBytes?(Array(buffer[0..<count]))
                continue
            }
            if count == 0 {
                break // 子进程关了从端：正常收尾。
            }
            if errno == EINTR {
                continue
            }
            break // EIO 之类：子进程已经没了。
        }

        var status: Int32 = 0
        while waitpid(pid, &status, 0) == -1 && errno == EINTR {}
        let code = Self.exitCode(from: status)

        lock.lock()
        if masterFD == master {
            masterFD = -1
        }
        if childPID == pid {
            childPID = -1
        }
        currentStatus = .exited(code)
        lock.unlock()

        close(master)
        self.logger.log(
            .info,
            "cao_tui.exited",
            "cao tui 退出了",
            fields: ["subject": "cao-tui", "exit_code": String(code)]
        )
        self.onExit?(code)
    }

    /// 从 waitpid 的状态里取退出码。信号结束时是 128 + 信号号。
    static func exitCode(from status: Int32) -> Int32 {
        if status & 0x7f == 0 {
            return (status >> 8) & 0xff
        }
        return 128 + (status & 0x7f)
    }

    /// 当前的主端文件描述符。
    private func currentMasterFD() -> Int32 {
        lock.lock()
        defer { lock.unlock() }
        return masterFD
    }

    /// 子进程的环境变量。
    ///
    /// 继承 App 自己的环境（这样 CAO_API_HOST 之类的设置照旧生效），
    /// 再补上终端该有的几项，并把 `cao` 所在目录加进 PATH。
    static func childEnvironment(
        executablePath: String,
        environment: [String: String] = ProcessInfo.processInfo.environment
    ) -> [String] {
        var values = environment
        values["TERM"] = "xterm-256color"
        values["COLORTERM"] = "truecolor"
        let executableDirectory = (executablePath as NSString).deletingLastPathComponent
        let existingPath = values["PATH"] ?? "/usr/bin:/bin:/usr/sbin:/sbin"
        if !existingPath.split(separator: ":").contains(Substring(executableDirectory)) {
            values["PATH"] = executableDirectory + ":" + existingPath
        }
        return values.map { key, value in key + "=" + value }
    }
}
