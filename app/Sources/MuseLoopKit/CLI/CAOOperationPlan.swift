import Foundation

/// 一次 CAO 操作的风险级别。
///
/// 级别决定界面要不要先跟用户确认：
/// - 只读：不动任何状态，直接跑。
/// - 改状态：会改变编排状态（例如释放一个 worker），跑完把结果摆出来。
/// - 危险：会杀掉本机的编排进程，或者改本机的 CAO 安装，必须先确认。
public enum CAOOperationRisk: String, Sendable, Equatable {
    /// 只读。
    case readOnly
    /// 会改状态。
    case mutating
    /// 危险：会终止进程或改本机安装。
    case destructive

    /// 中文名，界面上直接用。
    public var title: String {
        switch self {
        case .readOnly: return "只读"
        case .mutating: return "改状态"
        case .destructive: return "危险"
        }
    }
}

/// 执行前给用户看的操作说明。
///
/// 危险操作先由界面生成计划、给用户确认，确认后才拿去执行：
/// 没有确认就不发命令（`CAOOperationError.confirmationRequired`）。
public struct CAOOperationPlan: Sendable, Equatable {
    /// 要跑的命令。
    public let command: CAOCLICommand
    /// 风险级别。
    public let risk: CAOOperationRisk
    /// 危险时给用户看的一句话后果。
    public let warning: String?

    public init(command: CAOCLICommand, risk: CAOOperationRisk, warning: String? = nil) {
        self.command = command
        self.risk = risk
        self.warning = warning
    }

    /// 这个操作要不要先确认。
    public var requiresConfirmation: Bool {
        self.risk == .destructive
    }

    /// 给用户看的完整命令。
    public var displayCommand: String {
        self.command.displayCommand
    }
}

/// 操作层自己出的错：不是命令失败，是「这个操作不该发出去」。
///
/// 与 `CAOCLIError` 分开：命令跑了但 CAO 拒绝，是 `CAOCLIError`（带退出码与 stderr）；
/// 命令压根不该发（没确认、参数不合法），是这里这两种。
public enum CAOOperationError: Error, CustomStringConvertible, Sendable {
    /// 危险操作没有确认。
    case confirmationRequired(String)
    /// 参数不合法。
    case invalidArgument(String)

    public var description: String {
        switch self {
        case .confirmationRequired(let reason):
            return reason
        case .invalidArgument(let reason):
            return reason
        }
    }
}
