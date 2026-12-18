import Foundation
import Combine
import MuseLoopKit

/// 界面上「系统页 → 健康」这一块的数据源（票 #52 B1）。
///
/// 面板是只读的：它只做一件事——把 GET /health 的结果逐组件摆出来。
/// 读不到的时候要说清「哪儿错了、接下来做什么」，不显示空白。
@MainActor
final class HealthPanelModel: ObservableObject {
    /// 面板的状态。四态都明确，不靠「什么都不画」表达。
    enum State: Equatable {
        /// 还没探过。
        case idle
        /// 正在探。
        case loading
        /// 探到了：逐组件状态都在里面。
        case loaded(CAOHealth)
        /// 探失败：带一句人话（原因 + 下一步）。
        case failed(String)

        /// 探到的健康信息（没探到就是 nil）。
        var health: CAOHealth? {
            if case .loaded(let health) = self { return health }
            return nil
        }

        /// 失败说明（没失败就是 nil）。
        var failureMessage: String? {
            if case .failed(let message) = self { return message }
            return nil
        }
    }

    /// 当前状态。
    @Published private(set) var state: State = .idle

    /// 探活用的客户端（默认按环境变量指向本机 cao-server）。
    private let client: CAOClient

    init(client: CAOClient = CAOClient.fromEnvironment()) {
        self.client = client
    }

    /// 探一次。子进程在后台线程跑，界面不会被卡住。
    func refresh() {
        state = .loading
        let client = self.client
        DispatchQueue.global(qos: .userInitiated).async { [weak self] in
            let outcome = CAOHealthProbe.fetch(client: client)
            DispatchQueue.main.async {
                guard let self else { return }
                switch outcome {
                case .success(let health):
                    self.state = .loaded(health)
                case .failure(let error):
                    let message = CAOHealthProbe.describe(error)
                    self.state = .failed(message)
                    Logger.shared.log(
                        .warn,
                        "health_panel.failed",
                        L10n.s("The health panel probe failed"),
                        fields: [
                            "subject": "cao-server",
                            "cause": message
                        ]
                    )
                }
            }
        }
    }
}
