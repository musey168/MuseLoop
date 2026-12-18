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
            L10n.s("Detect the codex CLI installation and sign-in state"),
            fields: ["subject": "codex"]
        )
        switch status.install {
        case .notInstalled:
            context.log(.warn, "codex.detect.missing", L10n.s("The codex executable was not found — entering the installation guide"))
        case .unusable(let detail):
            context.failure(
                OperationError(
                    location: L10n.s("Detecting the codex CLI: codex --version"),
                    usage: L10n.s("The codex CLI must be runnable from PATH; the app only reads its exit code and never touches its config files"),
                    nextStep: L10n.s("Run codex --version in the terminal to read the error, fix the installation, then press Re-check"),
                    cause: detail
                )
            )
        case .installed(_, let version):
            switch status.login {
            case .loggedIn(let method):
                context.log(.info, "codex.detect.done", L10n.f("codex %@ is signed in (%@), entering the main interface", version, method.rawValue))
            case .notLoggedIn:
                context.log(.warn, "codex.detect.logged_out", L10n.f("codex %@ is not signed in, entering the sign-in guide", version))
            case .notInstalled:
                context.log(.warn, "codex.detect.missing", L10n.s("codex is unavailable, so the sign-in state cannot be queried"))
            case .failed(let detail):
                context.failure(
                    OperationError(
                        location: L10n.s("Detecting the codex sign-in state: codex login status"),
                        usage: L10n.s("Exit code 0 means signed in, 1 means not signed in; any other exit code is treated as an error"),
                        nextStep: L10n.s("Run codex login status in the terminal to read the raw output, then press Re-check"),
                        cause: detail
                    )
                )
            }
        }
    }
}
