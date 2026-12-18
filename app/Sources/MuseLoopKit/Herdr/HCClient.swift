import Foundation

/// herdr-core 客户端基础：握手、方法调用、错误处理。
///
/// 约定：
/// - 线上协议是 JSON-RPC 2.0，由 hc connect 子进程承载（见 HCTransport）；
/// - 每次调用先握手（hello），协议代次或方法集对不上就抛 HCProtocolError；
/// - 服务端回错误时抛 HCRPCError，带稳定的 kind 与人话说明；
/// - 传输层失败抛 OperationError（错在哪/正确用法/下一步/原因四件套）；
/// - 每次调用都写日志，成功失败都带请求 ID。
public final class HCClient {
    /// 默认的 hc session。CAO 的 terminal 落在名为 cao 的 hc session 里。
    public static let defaultSession = "cao"
    /// 环境变量：直接指定 hc session 时用它。
    public static let sessionEnvironmentKey = "HC_SESSION"
    /// MuseLoop 支持的协议代次。
    public static let supportedGeneration = 1
    /// MuseLoop 需要的必需方法集（与 CAO 自己的客户端一致）。
    public static let requiredMethods: Set<String> = [
        "hello",
        "server.status",
        "terminal.run",
        "terminal.list",
        "terminal.get",
        "terminal.kill",
        "terminal.rm",
        "terminal.read",
        "terminal.send",
        "terminal.keys",
        "terminal.label",
        "doc.get",
        "doc.set",
        "events.subscribe"
    ]

    /// hc session 名。
    public let session: String
    /// 单次调用超时秒数。
    public let timeout: TimeInterval
    /// 日志去处。
    public let logger: Logger
    /// 指定的 hc 可执行文件。缺省时在 PATH 上找（见 HCTransport.locateBinary）。
    public let binaryPath: String?

    private var connection: HCConnection?
    private var nextRequestID = 1
    private let lock = NSLock()

    public init(
        session: String = HCClient.defaultSession,
        timeout: TimeInterval = 10,
        logger: Logger = .shared,
        binaryPath: String? = nil
    ) {
        self.session = session
        self.timeout = timeout
        self.logger = logger
        self.binaryPath = binaryPath
    }

    /// 按环境变量造客户端：HC_SESSION 指定 hc session，缺省用 cao。
    public static func fromEnvironment(
        environment: [String: String] = ProcessInfo.processInfo.environment,
        logger: Logger = .shared
    ) -> HCClient {
        let session = environment[sessionEnvironmentKey].flatMap { $0.isEmpty ? nil : $0 }
            ?? defaultSession
        return HCClient(session: session, timeout: 10, logger: logger)
    }

    // MARK: - 握手

    /// 握手：发 hello，校验协议代次与必需方法集。
    ///
    /// - Returns: herdr-core 的自述信息。
    public func hello() throws -> HCHello {
        let object = try call("hello")
        guard let hello = HCHello(json: object) else {
            throw OperationError(
                location: "herdr-core 握手 hello",
                usage: "hello 返回一个 JSON 对象，里面有 generation、version、core、methods",
                nextStep: "用 hc schema 核对当前 hc 版本的 hello 结果结构",
                cause: "hello 的结果里没有 generation 字段"
            )
        }
        guard hello.generation == HCClient.supportedGeneration else {
            throw HCProtocolError(
                reason: "herdr-core 说的是协议代次 " + String(hello.generation)
                    + "，MuseLoop 支持 " + String(HCClient.supportedGeneration),
                nextStep: "把两端的 herdr-core 升到同一版本后重试"
            )
        }
        let missing = HCClient.requiredMethods.subtracting(Set(hello.methods))
        if !missing.isEmpty {
            throw HCProtocolError(
                reason: "herdr-core 缺少 MuseLoop 需要的方法：" + missing.sorted().joined(separator: ","),
                nextStep: "升级 herdr-core 到支持这些方法的版本后重试"
            )
        }
        return hello
    }

    // MARK: - 方法调用

    /// 调一个方法，返回结果对象。
    ///
    /// - Parameters:
    ///   - method: 方法名，例如 terminal.list。
    ///   - params: 参数对象。
    ///   - timeout: 本次调用超时秒数，缺省用客户端的。
    public func call(
        _ method: String,
        _ params: [String: Any] = [:],
        timeout: TimeInterval? = nil
    ) throws -> [String: Any] {
        let wait = timeout ?? self.timeout
        lock.lock()
        defer { lock.unlock() }

        let context = logger.beginRequest(
            "hc.request",
            "调用 herdr-core 方法 " + method,
            fields: ["subject": "herdr-core", "method": method]
        )

        let connection = try ensureConnection(method: method)
        let requestID = nextRequestID
        nextRequestID += 1
        let request: [String: Any] = [
            "jsonrpc": "2.0",
            "id": requestID,
            "method": method,
            "params": params
        ]

        do {
            try connection.write(request)
        } catch let error as OperationError {
            dropConnection()
            context.failure(error, event: "hc.request.failed")
            throw error
        } catch {
            dropConnection()
            let operationError = OperationError(
                location: "调用 herdr-core 方法 " + method,
                usage: "hc connect 用 stdin/stdout 说话，一行一个 JSON-RPC 对象",
                nextStep: "重试本操作；连续失败就检查 hc server status",
                cause: error.localizedDescription
            )
            context.failure(operationError, event: "hc.request.failed")
            throw operationError
        }

        // 按 id 匹配响应：期间来的通知（events.subscribe 才有）先跳过。
        while true {
            guard let message = connection.nextMessage(timeout: wait) else {
                dropConnection()
                let cause = connection.standardErrorTail.isEmpty
                    ? "herdr-core 在 " + String(Int(wait)) + " 秒内没有回应"
                    : "herdr-core 在 " + String(Int(wait)) + " 秒内没有回应："
                        + connection.standardErrorTail
                let operationError = OperationError(
                    location: "调用 herdr-core 方法 " + method,
                    usage: "plain 模式下 core 一次只处理一个请求；长时间不回应说明它被别的调用占着",
                    nextStep: "稍后重试；若一直卡住，用 hc server status 看 core 是否健康",
                    cause: cause
                )
                context.failure(operationError, event: "hc.request.failed")
                throw operationError
            }
            guard let messageID = message["id"] as? NSNumber,
                  messageID.intValue == requestID else {
                continue
            }
            // 把方法名带进错误里：not_found 的下一步要按 terminal / file 分类给。
            if let error = HCRPCError.parse(message, method: method) {
                let operationError = OperationError(
                    location: "调用 herdr-core 方法 " + method,
                    usage: "hc 的方法调用按 schema 给参数；错误体的 data.kind 是稳定的错误分类",
                    nextStep: error.nextStep,
                    cause: error.readable
                )
                context.failure(operationError, event: "hc.request.failed", fields: ["kind": error.kind])
                throw error
            }
            guard let result = message["result"] as? [String: Any] else {
                let operationError = OperationError(
                    location: "调用 herdr-core 方法 " + method,
                    usage: "hc 的成功响应里有 result 对象",
                    nextStep: "用 hc schema 核对当前 hc 版本这个方法的返回结构",
                    cause: "响应里没有 result 对象"
                )
                context.failure(operationError, event: "hc.request.failed")
                throw operationError
            }
            context.log(
                .info,
                "hc.request.done",
                "herdr-core 方法 " + method + " 返回",
                fields: ["method": method]
            )
            return result
        }
    }

    // MARK: - 只读方法

    /// 读 core 的运行状态。
    public func serverStatus() throws -> HCServerStatus {
        let object = try call("server.status")
        guard let status = HCServerStatus(json: object) else {
            throw OperationError(
                location: "读取 herdr-core 状态 server.status",
                usage: "server.status 返回 core、version、live、finished 等字段",
                nextStep: "用 hc schema 核对当前 hc 版本的结构",
                cause: "server.status 的结果里没有 core 字段"
            )
        }
        return status
    }

    /// 列 terminal。
    ///
    /// - Parameter all: 是否把已结束的也算进来。
    public func terminalList(all: Bool = true) throws -> [HCTerminal] {
        let object = try call("terminal.list", ["all": all])
        let raw = object["terminals"] as? [[String: Any]] ?? []
        return raw.compactMap { HCTerminal(json: $0) }
    }

    /// 读一个 terminal。
    public func terminalGet(_ address: String) throws -> HCTerminal {
        let object = try call("terminal.get", ["terminal": address])
        guard let terminal = HCTerminal(json: object) else {
            throw OperationError(
                location: "读取 herdr-core terminal " + address,
                usage: "terminal.get 返回一个 terminal 对象，里面有 address、state、labels",
                nextStep: "用 hc schema 核对当前 hc 版本的结构",
                cause: "terminal.get 的结果里没有 address 字段"
            )
        }
        return terminal
    }

    /// 读一个 terminal 的屏幕内容。
    ///
    /// - Parameters:
    ///   - address: terminal 地址。
    ///   - lines: 要读多少行，缺省读一屏。
    public func terminalRead(_ address: String, lines: Int? = nil) throws -> HCReadResult {
        var params: [String: Any] = ["terminal": address]
        if let lines {
            params["lines"] = lines
        }
        let object = try call("terminal.read", params)
        guard let result = HCReadResult(json: object) else {
            throw OperationError(
                location: "读取 herdr-core terminal " + address + " 的屏幕",
                usage: "terminal.read 返回 text、complete、how",
                nextStep: "用 hc schema 核对当前 hc 版本的结构",
                cause: "terminal.read 的结果里没有 text 字段"
            )
        }
        return result
    }

    // MARK: - 模板与 keep

    /// 模板启动的等待上限（秒）。
    ///
    /// hc 起模板时要等 agent 就绪才把第一条消息送进去；程序一直不就绪时
    /// 这个调用不会自己回来，所以客户端这边自己加一道上限。
    public static let templateStartTimeout: TimeInterval = 90

    /// 列 hc 模板（`~/.config/herdr-core/templates/<name>.md`）。
    ///
    /// 模板是「起一个什么角色的 agent」的现成配置：frontmatter 是逐行的
    /// `键: 值`（`command` 必填，还有 `description` / `ready` / `submit` / `stop`），
    /// 正文是给它的第一条消息。模板名取文件名。
    public func templatesList() throws -> [HCTemplate] {
        let object = try call("templates.list")
        let raw = object["templates"] as? [[String: Any]] ?? []
        return raw.compactMap { HCTemplate(json: $0) }
    }

    /// 起一个 terminal：跑一条命令。
    ///
    /// - Parameters:
    ///   - argv: 命令与参数。argv[0] 是模板名时，herdr-core 会按模板起进程。
    ///   - cwd: 工作目录。
    ///   - name: terminal 名字（1-32 个 a-z 0-9 - _）。
    ///   - labels: 标签。
    ///   - keep: 失落后是否原地恢复。
    ///   - waitTimeout: 起进程时最多等多久（秒）。缺省用客户端的超时。
    public func terminalRun(
        argv: [String],
        cwd: String? = nil,
        name: String? = nil,
        labels: [String: String] = [:],
        keep: Bool = false,
        waitTimeout: TimeInterval? = nil
    ) throws -> HCTerminal {
        var params: [String: Any] = ["argv": argv]
        if let cwd { params["cwd"] = cwd }
        if let name { params["name"] = name }
        if !labels.isEmpty { params["labels"] = labels }
        if keep { params["keep"] = true }
        if let waitTimeout { params["timeout"] = Int(waitTimeout) }
        let object = try call("terminal.run", params, timeout: (waitTimeout ?? timeout) + 10)
        guard let terminal = HCTerminal(json: object) else {
            throw OperationError(
                location: "在 herdr-core 里起 terminal",
                usage: "terminal.run 返回一个 terminal 对象，里面有 address、state、argv",
                nextStep: "用 hc schema 核对当前 hc 版本的结构",
                cause: "terminal.run 的结果里没有 address 字段"
            )
        }
        return terminal
    }

    /// 按模板起一个 terminal。
    ///
    /// 模板名放在 argv[0]，任务作为 argv[1]：herdr-core 会起模板的命令，
    /// 等 agent 准备好后把「模板正文 + 任务」作为第一条消息发进去。
    ///
    /// - Parameters:
    ///   - name: 模板名（文件名去掉 .md）。
    ///   - task: 这次要它做的事。可空。
    ///   - cwd: 工作目录。
    ///   - terminalName: 给这个 terminal 起的名字。
    ///   - keep: 失落后是否原地恢复。
    ///   - startTimeout: 等 agent 就绪的上限（秒）。
    /// - Returns: 起好的 terminal（含地址、模板名，以及第一条消息有没有送出去）。
    /// - Throws: 超过上限时抛 OperationError：terminal 可能已经起来了，只是 agent 一直没就绪。
    public func runTemplate(
        name: String,
        task: String? = nil,
        cwd: String? = nil,
        terminalName: String? = nil,
        keep: Bool = false,
        startTimeout: TimeInterval = HCClient.templateStartTimeout
    ) throws -> HCTerminal {
        var argv = [name]
        if let task, !task.isEmpty {
            argv.append(task)
        }
        do {
            return try terminalRun(
                argv: argv,
                cwd: cwd,
                name: terminalName,
                keep: keep,
                waitTimeout: startTimeout
            )
        } catch let error as OperationError {
            // 起模板有可能已经起来了，只是 agent 一直没就绪：把话说清楚，别让人以为没起。
            throw OperationError(
                location: "按模板 " + name + " 起 terminal",
                usage: "模板要先等 agent 就绪，hc 才会把第一条消息送进去",
                nextStep: "看 hc 的 terminal 列表：terminal 可能已经起来了，只是没等到就绪",
                cause: error.cause
            )
        }
    }

    /// 设置某个 terminal 的 keep：失落后在原地恢复。
    ///
    /// keep 的语义（hc 0.1.23 的 terminal.keep 说明）：
    /// - 进程被信号打死（没有退出码）这类「丢失」，会在同一个 terminal 里重启一个 shell；
    /// - 正常退出或显式 kill 是终态，不会恢复。
    public func setKeep(_ address: String, keep: Bool) throws -> HCTerminal {
        let object = try call("terminal.keep", ["terminal": address, "keep": keep])
        guard let terminal = HCTerminal(json: object) else {
            throw OperationError(
                location: "设置 herdr-core terminal " + address + " 的 keep",
                usage: "terminal.keep 返回一个 terminal 对象，里面的 keep 字段是设置结果",
                nextStep: "用 hc schema 核对当前 hc 版本的结构",
                cause: "terminal.keep 的结果里没有 address 字段"
            )
        }
        return terminal
    }

    // MARK: - machine 管理

    /// 列 machine：本 core 记住的那些机器。
    public func machineList() throws -> [HCMachine] {
        let object = try call("machine.list")
        let raw = object["machines"] as? [[String: Any]] ?? []
        return raw.compactMap { HCMachine(json: $0) }
    }

    /// 添加 machine：按 ssh 目标或 via 命令连过去，验证那头有 hc 应答，再存下名字。
    ///
    /// - Parameter request: 目标、名字、对端 session、via 命令、是否短命。
    public func machineAdd(_ request: HCMachineAddRequest) throws -> HCMachine {
        let object = try call("machine.add", request.parameters)
        guard let machine = HCMachine(json: object) else {
            throw OperationError(
                location: "添加 machine",
                usage: "machine.add 返回一个 machine 对象，里面有 name、target、id、host、version",
                nextStep: "用 hc schema 核对当前 hc 版本这个方法的返回结构",
                cause: "machine.add 的结果里没有 name 字段"
            )
        }
        return machine
    }

    /// 立刻连一次 machine（不等它下次重试），报出当前状况。
    public func machineConnect(_ name: String) throws -> HCMachine {
        let object = try call("machine.connect", ["machine": name])
        guard let machine = HCMachine(json: object) else {
            throw OperationError(
                location: "连接 machine " + name,
                usage: "machine.connect 返回一个 machine 对象",
                nextStep: "用 hc schema 核对当前 hc 版本这个方法的返回结构",
                cause: "machine.connect 的结果里没有 name 字段"
            )
        }
        return machine
    }

    /// 给 machine 换个名字（只改本 core 里的名字）。
    public func machineRename(_ name: String, newName: String) throws -> HCMachine {
        let object = try call("machine.rename", ["machine": name, "new_name": newName])
        guard let machine = HCMachine(json: object) else {
            throw OperationError(
                location: "重命名 machine " + name,
                usage: "machine.rename 返回一个 machine 对象",
                nextStep: "用 hc schema 核对当前 hc 版本这个方法的返回结构",
                cause: "machine.rename 的结果里没有 name 字段"
            )
        }
        return machine
    }

    /// 移除 machine（对端的 terminal 继续跑着）。
    ///
    /// - Returns: 被移除的机器名。
    public func machineRemove(_ name: String) throws -> String {
        let object = try call("machine.rm", ["machine": name])
        let removed = object["removed"] as? String ?? name
        return removed
    }

    // MARK: - 执行命令与文件读写

    /// 跑一条命令（machine.exec）。
    ///
    /// 命令没跑起来才抛错；跑起来了但退出码非零是结果，不是错误（看 HCExecResult.exitCode）。
    ///
    /// - Parameter request: 命令怎么跑：在哪台机器、什么目录、多久算超时。
    public func exec(_ request: HCExecRequest) throws -> HCExecResult {
        // 客户端的等待时间要比 hc 自己的超时长一点，否则命令还在跑，客户端先放弃了。
        let hcTimeout = request.timeout ?? 60
        let wait = max(self.timeout, hcTimeout + 5)
        let object = try call("machine.exec", request.parameters, timeout: wait)
        guard let result = HCExecResult(json: object) else {
            throw OperationError(
                location: "执行命令",
                usage: "machine.exec 返回 stdout、stderr、code、truncated、timed_out",
                nextStep: "用 hc schema 核对当前 hc 版本这个方法的返回结构",
                cause: "machine.exec 的结果里没有 stdout 字段"
            )
        }
        return result
    }

    /// 读文件（file.read）。
    ///
    /// - Parameters:
    ///   - path: 文件路径（绝对路径，或相对 cwd）。
    ///   - cwd: 相对路径从哪开始。
    ///   - offset: 从第几行开始（从 1 起）。
    ///   - limit: 最多给几行。
    ///   - machine: 在哪台 machine 上读。
    public func fileRead(
        path: String,
        cwd: String? = nil,
        offset: Int? = nil,
        limit: Int? = nil,
        machine: String? = nil
    ) throws -> HCFileReadResult {
        var params: [String: Any] = ["path": path]
        if let cwd, !cwd.isEmpty { params["cwd"] = cwd }
        if let offset { params["offset"] = offset }
        if let limit { params["limit"] = limit }
        if let machine, !machine.isEmpty { params["on"] = machine }
        let object = try call("file.read", params)
        guard let result = HCFileReadResult(json: object) else {
            throw OperationError(
                location: "读取文件 " + path,
                usage: "file.read 返回 text、first、last、lines",
                nextStep: "用 hc schema 核对当前 hc 版本这个方法的返回结构",
                cause: "file.read 的结果里没有 text 字段"
            )
        }
        return result
    }

    /// 写文件（file.write）：整个文件换新内容，缺目录会建，已有文件保留权限。
    ///
    /// - Parameters:
    ///   - path: 文件路径（绝对路径，或相对 cwd）。
    ///   - data: 新内容。
    ///   - cwd: 相对路径从哪开始。
    ///   - machine: 在哪台 machine 上写。
    public func fileWrite(
        path: String,
        data: Data,
        cwd: String? = nil,
        machine: String? = nil
    ) throws -> HCFileResult {
        var params: [String: Any] = [
            "path": path,
            "data": data.base64EncodedString()
        ]
        if let cwd, !cwd.isEmpty { params["cwd"] = cwd }
        if let machine, !machine.isEmpty { params["on"] = machine }
        let object = try call("file.write", params)
        guard let result = HCFileResult(json: object) else {
            throw OperationError(
                location: "写文件 " + path,
                usage: "file.write 返回 path 与 bytes",
                nextStep: "用 hc schema 核对当前 hc 版本这个方法的返回结构",
                cause: "file.write 的结果里没有 path 字段"
            )
        }
        return result
    }

    /// 写文件（file.write）：写一段文本。
    public func fileWrite(
        path: String,
        content: String,
        cwd: String? = nil,
        machine: String? = nil
    ) throws -> HCFileResult {
        try fileWrite(path: path, data: Data(content.utf8), cwd: cwd, machine: machine)
    }

    /// 改文件（file.edit）：每一处 old 必须在文件里唯一命中，全部改成功或全不改。
    ///
    /// - Parameters:
    ///   - path: 文件路径（绝对路径，或相对 cwd）。
    ///   - edits: 要替换的地方。
    ///   - cwd: 相对路径从哪开始。
    ///   - machine: 在哪台 machine 上改。
    public func fileEdit(
        path: String,
        edits: [HCFileEdit],
        cwd: String? = nil,
        machine: String? = nil
    ) throws -> HCFileResult {
        var params: [String: Any] = [
            "path": path,
            "edits": edits.map { $0.parameters }
        ]
        if let cwd, !cwd.isEmpty { params["cwd"] = cwd }
        if let machine, !machine.isEmpty { params["on"] = machine }
        let object = try call("file.edit", params)
        guard let result = HCFileResult(json: object) else {
            throw OperationError(
                location: "改文件 " + path,
                usage: "file.edit 返回 path 与 bytes",
                nextStep: "用 hc schema 核对当前 hc 版本这个方法的返回结构",
                cause: "file.edit 的结果里没有 path 字段"
            )
        }
        return result
    }

    // MARK: - 连接管理

    /// 客户端被释放时结束 hc connect 子进程，不留孤儿进程。
    deinit {
        connection?.close()
    }

    /// 关掉连接，结束 hc connect 子进程。
    public func close() {
        lock.lock()
        dropConnection()
        lock.unlock()
    }

    // MARK: - 内部实现

    /// 拿到可用连接；没有或者已经断开了就起一个新的。
    private func ensureConnection(method: String) throws -> HCConnection {
        if let existing = connection, existing.isAlive {
            return existing
        }
        dropConnection()
        guard let binary = binaryPath ?? HCTransport.locateBinary() else {
            throw OperationError(
                location: "起 hc connect 子进程（准备调用 " + method + "）",
                usage: "MuseLoop 通过 hc connect 与 herdr-core 说话，hc 必须装在本机且在 PATH 上",
                nextStep: "先在终端跑 hc --version 确认 herdr-core 装好了，再重试本操作",
                cause: "PATH 上找不到 hc，也找不到 herdr-core"
            )
        }
        let environment = HCTransport.makeEnvironment(session: session)
        do {
            let created = try HCConnection(
                binary: binary,
                session: session,
                environment: environment
            )
            connection = created
            return created
        } catch let error as OperationError {
            throw error
        } catch {
            throw OperationError(
                location: "起 hc connect 子进程（准备调用 " + method + "）",
                usage: "MuseLoop 通过 hc connect 与 herdr-core 说话",
                nextStep: "先在终端跑 hc --version 确认 herdr-core 装好了，再重试本操作",
                cause: error.localizedDescription
            )
        }
    }

    /// 丢掉当前连接。
    private func dropConnection() {
        connection?.close()
        connection = nil
    }
}
