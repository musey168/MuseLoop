import Foundation
import Combine
import MuseLoopKit

/// 首次启动的 codex 检测状态机。
///
/// 检测要跑两个子进程（codex --version、codex login status），所以放到后台线程，
/// 主线程只管显示。日志按票 #5 的规范走：一次检测一个请求 ID，失败带四件套。
@MainActor
final class CodexOnboardingModel: ObservableObject {
    enum Phase: Equatable {
        /// 正在检测。
        case checking
        /// 检测完成。
        case ready(CodexStatus)
    }

    @Published private(set) var phase: Phase = .checking

    private let detector: CodexDetector

    init(detector: CodexDetector = CodexDetector()) {
        self.detector = detector
    }

    /// 跑一次检测。检测失败（codex 存在但状态未知）不算崩溃，落到排查引导。
    func detect() {
        phase = .checking
        let detector = self.detector
        Task.detached(priority: .userInitiated) {
            let status = detector.detect()
            await MainActor.run {
                self.phase = .ready(status)
                self.log(status)
            }
        }
    }

    /// 写检测日志。失败按错误四件套写，状态正常按 info 写。
    private func log(_ status: CodexStatus) {
        let context = Logger.shared.beginRequest(
            "codex.detect",
            "检测 codex CLI 安装与登录状态",
            fields: ["subject": "codex"]
        )
        switch status.install {
        case .notInstalled:
            context.log(.warn, "codex.detect.missing", "没有找到 codex 可执行文件，进入安装引导")
        case .unusable(let detail):
            context.failure(
                OperationError(
                    location: "检测 codex CLI：codex --version",
                    usage: "codex CLI 要能在 PATH 里直接跑起来，App 只读它的退出码，不碰它的配置文件",
                    nextStep: "在终端跑 codex --version 看报错，按提示修好安装后再点重新检测",
                    cause: detail
                )
            )
        case .installed(_, let version):
            switch status.login {
            case .loggedIn(let method):
                context.log(.info, "codex.detect.done", "codex \(version) 已登录（\(method.rawValue)），进入主界面")
            case .notLoggedIn:
                context.log(.warn, "codex.detect.logged_out", "codex \(version) 未登录，进入登录引导")
            case .notInstalled:
                context.log(.warn, "codex.detect.missing", "codex 不可用，无法查询登录状态")
            case .failed(let detail):
                context.failure(
                    OperationError(
                        location: "检测 codex 登录状态：codex login status",
                        usage: "退出码 0 表示已登录、1 表示未登录，其它退出码一律当异常处理",
                        nextStep: "在终端跑 codex login status 看原始输出，再点重新检测",
                        cause: detail
                    )
                )
            }
        }
    }
}
