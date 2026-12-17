import Foundation

/// App 状态的持久化：一份轻量 JSON 文件 + UserDefaults 里的同一份镜像。
///
/// 为什么两份：
/// - JSON 文件是权威来源（人可看、可备份），放在应用支持目录里；
/// - UserDefaults 里存一份镜像，文件读不出来（被删、被权限挡住）时用它兜底，
///   菜单栏这类只想快速读一眼的场景也不必每次碰磁盘。
///
/// 写失败不抛错：App 状态丢了不该让界面崩，只记一条日志。
public final class AppStateStore {
    /// JSON 文件名。
    public static let fileName = "app-state.json"
    /// UserDefaults 里的镜像键名。
    public static let defaultsKey = "museloop.app.state.v1"

    /// 状态文件的位置。
    public let fileURL: URL

    private let defaults: UserDefaults
    private let encoder: JSONEncoder
    private let decoder: JSONDecoder
    private let lock = NSLock()

    /// 造一个存储。
    ///
    /// - Parameters:
    ///   - fileURL: 状态文件位置，缺省是应用支持目录下的 app-state.json。
    ///   - defaults: 镜像用的 UserDefaults，缺省是标准库。
    public init(fileURL: URL? = nil, defaults: UserDefaults? = nil) {
        self.fileURL = fileURL ?? AppStateStore.defaultFileURL()
        if let defaults {
            self.defaults = defaults
        } else if let suite = ProcessInfo.processInfo.environment["MUSELOOP_APP_STATE_SUITE"],
                  !suite.isEmpty,
                  let isolated = UserDefaults(suiteName: suite) {
            // 验收与探针要能跑一份隔离的状态，不动用户自己的。
            self.defaults = isolated
        } else {
            self.defaults = .standard
        }
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        self.encoder = encoder
        self.decoder = JSONDecoder()
    }

    /// 默认的状态文件位置：~/Library/Application Support/MuseLoop/app-state.json。
    public static func defaultFileURL() -> URL {
        // 环境变量可以指到别处：验收与探针要能跑一份隔离的状态，不动用户自己的。
        if let path = ProcessInfo.processInfo.environment["MUSELOOP_APP_STATE_FILE"], !path.isEmpty {
            return URL(fileURLWithPath: path)
        }
        let base = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first
            ?? URL(fileURLWithPath: NSTemporaryDirectory())
        return base.appendingPathComponent("MuseLoop", isDirectory: true).appendingPathComponent(fileName)
    }

    /// 读状态：文件优先，读不出来再用 UserDefaults 里的镜像，都没有就是空状态。
    public func load() -> AppState {
        lock.lock()
        defer { lock.unlock() }
        if let data = try? Data(contentsOf: fileURL),
           let state = try? decoder.decode(AppState.self, from: data) {
            return state
        }
        if let raw = defaults.string(forKey: AppStateStore.defaultsKey),
           let data = raw.data(using: .utf8),
           let state = try? decoder.decode(AppState.self, from: data) {
            return state
        }
        return .empty
    }

    /// 存状态：写文件 + 更新 UserDefaults 镜像。返回是否写成功。
    @discardableResult
    public func save(_ state: AppState) -> Bool {
        lock.lock()
        defer { lock.unlock() }
        guard let data = try? encoder.encode(state) else { return false }
        // 镜像先写：文件写失败时至少还有一份。
        defaults.set(String(data: data, encoding: .utf8), forKey: AppStateStore.defaultsKey)
        do {
            let directory = fileURL.deletingLastPathComponent()
            try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
            try data.write(to: fileURL, options: [.atomic])
            return true
        } catch {
            Logger.shared.log(
                .warn,
                "app.state.save_failed",
                "App 状态写不进文件，只留了 UserDefaults 镜像：" + error.localizedDescription,
                fields: ["subject": "app-state", "path": fileURL.path]
            )
            return false
        }
    }

    /// 读出来改一改再存回去。
    @discardableResult
    public func update(_ mutate: (inout AppState) -> Void) -> AppState {
        var state = load()
        mutate(&state)
        save(state)
        return state
    }

    /// 记下最近打开过的 CAO session。
    public func recordRecentSession(_ name: String) {
        update { state in
            state.recentSessionName = name
        }
    }

    /// 记下这些 inbox 消息读过了（去重后写回 App 状态）。
    public func recordInboxRead(messageIDs: [String]) {
        guard !messageIDs.isEmpty else { return }
        update { state in
            var ids = state.readInboxMessageIDSet
            ids.formUnion(messageIDs)
            state.readInboxMessageIDs = ids.sorted()
        }
    }

    /// 记下最近打开过的 terminal。
    public func recordRecentTerminal(_ ref: RecentTerminalRef) {
        update { state in
            state.recentTerminal = ref
            state.recentSessionName = ref.sessionName
        }
    }

    /// 记下这批提示词预设（票 #38）。
    ///
    /// 整体覆盖：预设列表由界面维护，存的时候给的是完整列表。
    public func recordPromptPresets(_ presets: [PromptPreset]) {
        update { state in
            state.promptPresets = presets
        }
    }

    /// 读出现在存的提示词预设（没有就是空）。
    public func promptPresets() -> [PromptPreset] {
        load().promptPresetList
    }
}
