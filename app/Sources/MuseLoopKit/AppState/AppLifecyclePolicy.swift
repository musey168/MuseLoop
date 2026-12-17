import Foundation

/// App 的窗口生命周期策略（票 #21）。
///
/// 写成常量而不是散在代码里的字面量，是为了让「关窗口后 App 还在」
/// 这件事能被检查直接断言，而不是靠人读代码。
public enum AppLifecyclePolicy {
    /// 关掉最后一个窗口不退出 App：菜单栏要常驻，App 还得能开回主窗口。
    public static let terminatesAfterLastWindowClosed = false

    /// App 退出时不杀 terminal。
    ///
    /// 终端归 CAO 与 herdr-core：worker 要在 App 看不见的时候继续跑，
    /// App 只管自己的界面状态。
    public static let killsTerminalsOnExit = false

    /// 菜单栏常驻（NSStatusItem）。
    public static let keepsStatusItem = true

    /// 下次打开恢复窗口布局。
    public static let restoresWindowFrame = true

    /// 下次打开恢复最近会话与最近 terminal（画面重新去取，不落本地缓存）。
    public static let restoresRecentSession = true
}
