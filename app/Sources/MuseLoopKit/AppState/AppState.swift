import Foundation

/// 窗口的位置与大小。
///
/// 属于 App 状态（界面偏好），不是编排状态：编排状态归 CAO，这里不存。
public struct WindowFrame: Codable, Equatable, Sendable {
    /// 左边到屏幕左边的距离。
    public var x: Double
    /// 底边到屏幕底边的距离（AppKit 的坐标系原点在左下角）。
    public var y: Double
    /// 宽度。
    public var width: Double
    /// 高度。
    public var height: Double

    public init(x: Double, y: Double, width: Double, height: Double) {
        self.x = x
        self.y = y
        self.width = width
        self.height = height
    }
}

/// 最近打开过的 terminal。
///
/// 只记身份（CAO 的 terminal 标识与所属 CAO session），不记画面内容：
/// 画面要重开时重新去取（见 TerminalSnapshotRestorer），不落本地缓存。
public struct RecentTerminalRef: Codable, Equatable, Sendable {
    /// CAO 的 terminal 标识。
    public var id: String
    /// 所属 CAO session 名。
    public var sessionName: String
    /// profile 名。
    public var profile: String
    /// provider 名。
    public var provider: String

    public init(id: String, sessionName: String, profile: String, provider: String) {
        self.id = id
        self.sessionName = sessionName
        self.profile = profile
        self.provider = provider
    }
}

/// App 状态：窗口布局、当前页签、最近会话与最近 terminal。
///
/// 约定（GLOSSARY 的「App 状态」）：这里只放界面偏好，编排状态不落本地。
public struct AppState: Codable, Equatable, Sendable {
    /// 上次关窗时窗口的位置与大小。
    public var windowFrame: WindowFrame?
    /// 上次停留的页签（会话 / workflow / 系统页 / Profile）。
    public var selectedTab: String?
    /// 最近打开过的 CAO session 名。
    public var recentSessionName: String?
    /// 最近打开过的 terminal。
    public var recentTerminal: RecentTerminalRef?
    /// 待打开的 terminal（从通知跳回来时写进来，界面打开后就清掉）。
    public var pendingTerminalID: String?
    /// 已经读过的 inbox 消息标识。
    ///
    /// CAO 的 inbox 里没有「已读」这个字段（后端只记投递状态），
    /// 所以「读过」这件事记在 App 状态里：看过收件箱就记下消息标识。
    /// nil 表示还没读过任何消息（老版本的状态文件没有这个字段）。
    public var readInboxMessageIDs: [String]?
    /// 提示词预设（票 #38）：常用的任务原文，一键填进任务输入框。
    ///
    /// 存在 App 状态里而不是 CAO：预设是界面偏好，不是编排状态。
    /// nil 表示还没有预设（老版本的状态文件没有这个字段）。
    public var promptPresets: [PromptPreset]?

    public init(
        windowFrame: WindowFrame? = nil,
        selectedTab: String? = nil,
        recentSessionName: String? = nil,
        recentTerminal: RecentTerminalRef? = nil,
        pendingTerminalID: String? = nil,
        readInboxMessageIDs: [String]? = nil,
        promptPresets: [PromptPreset]? = nil
    ) {
        self.windowFrame = windowFrame
        self.selectedTab = selectedTab
        self.recentSessionName = recentSessionName
        self.recentTerminal = recentTerminal
        self.pendingTerminalID = pendingTerminalID
        self.readInboxMessageIDs = readInboxMessageIDs
        self.promptPresets = promptPresets
    }

    /// 读过的 inbox 消息标识集合。
    public var readInboxMessageIDSet: Set<String> {
        Set(readInboxMessageIDs ?? [])
    }

    /// 提示词预设列表（没有就是空）。
    public var promptPresetList: [PromptPreset] {
        promptPresets ?? []
    }

    /// 空状态：第一次启动时用这个。
    public static let empty = AppState()
}
