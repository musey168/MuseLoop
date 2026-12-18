import Foundation
import Combine
import MuseLoopKit

/// 「新建 CAO session」界面的数据源。
///
/// 读 profile、provider、模型清单都走 CAO；建 session 也走 CAO（POST /sessions）。
/// 一切 HTTP 都经由 MuseLoopKit 里的 CAOClient（票 #9 的唯一出口）。
@MainActor
final class NewSessionModel: ObservableObject {
    /// 可选的 profile（来自 GET /agents/profiles）。
    @Published private(set) var profiles: [CAOAgentProfile] = []
    /// 可选的 provider（来自 GET /agents/providers）。
    @Published private(set) var providers: [CAOProvider] = []
    /// 可选的模型。第一项是空串，表示「用 provider 自己的默认模型」。
    @Published private(set) var modelOptions: [String] = [""]

    /// 选中的 profile 名。
    @Published var selectedProfile: String = ""
    /// 选中的 provider 名。
    @Published var selectedProvider: String = ""
    /// 选中的模型（可以是从清单里选的，也可以是自己敲的）。
    @Published var selectedModel: String = ""
    /// 自己敲的模型名（清单外的模型）。
    @Published var customModel: String = ""
    /// session 名。空表示由 CAO 生成。
    @Published var sessionName: String = ""
    /// 工作目录。空表示沿用 CAO 的默认。
    @Published var workingDirectory: String = ""

    /// 正在读清单。
    @Published private(set) var isLoading = false
    /// 正在建。
    @Published private(set) var isCreating = false
    /// 最近一次失败的说明（人话）。有值就是错误态。
    @Published private(set) var errorMessage: String?
    /// 刚建出来的 session。
    @Published private(set) var createdSession: CAOCreatedSession?

    private let catalog: CAOAgentCatalogClient
    private let creator: CAOSessionCreator

    init(
        catalog: CAOAgentCatalogClient = CAOAgentCatalogClient(),
        creator: CAOSessionCreator = CAOSessionCreator()
    ) {
        self.catalog = catalog
        self.creator = creator
    }

    /// 清掉上次的结果与错误（关掉界面时用）。
    func reset() {
        errorMessage = nil
        createdSession = nil
    }

    /// 能不能建：profile 与 provider 都得选了。
    var canCreate: Bool {
        !isCreating && !selectedProfile.isEmpty && !selectedProvider.isEmpty
    }

    /// 读一次清单：profile、provider、模型选项。
    ///
    /// 失败时把原因留在 errorMessage，界面直接显示。
    func load() {
        isLoading = true
        DispatchQueue.global(qos: .userInitiated).async { [weak self] in
            guard let self else { return }
            do {
                let profiles = try self.catalog.fetchProfiles()
                let providers = try self.catalog.fetchProviders()
                DispatchQueue.main.async {
                    self.apply(profiles: profiles, providers: providers)
                }
            } catch {
                DispatchQueue.main.async {
                    self.apply(error: error)
                }
            }
        }
    }

    /// 选中的 profile 变了：重新取这个 profile 的模型清单。
    func refreshModelOptions() {
        let profile = selectedProfile
        guard !profile.isEmpty else {
            modelOptions = [""]
            selectedModel = ""
            return
        }
        DispatchQueue.global(qos: .userInitiated).async { [weak self] in
            guard let self else { return }
            let options = (try? self.catalog.fetchModelOptions(profileName: profile)) ?? [""]
            DispatchQueue.main.async {
                self.modelOptions = options
                if !options.contains(self.selectedModel) {
                    self.selectedModel = ""
                }
            }
        }
    }

    /// 建一个 session。成功把结果放进 createdSession。
    func create() {
        guard !isCreating else { return }
        errorMessage = nil
        isCreating = true

        // 模型优先用清单里选的；没选就用自己敲的。
        let model = selectedModel.isEmpty ? customModel : selectedModel
        let request = CAOSessionCreateRequest(
            agentProfile: selectedProfile,
            provider: selectedProvider,
            model: model.isEmpty ? nil : model,
            sessionName: sessionName.trimmingCharacters(in: .whitespacesAndNewlines),
            workingDirectory: workingDirectory.trimmingCharacters(in: .whitespacesAndNewlines)
        )

        let creator = self.creator
        DispatchQueue.global(qos: .userInitiated).async { [weak self] in
            do {
                let created = try creator.create(request)
                DispatchQueue.main.async {
                    self?.apply(created: created)
                }
            } catch {
                DispatchQueue.main.async {
                    self?.apply(error: error)
                }
            }
        }
    }

    /// 清单读到了：给出默认选择。
    private func apply(profiles: [CAOAgentProfile], providers: [CAOProvider]) {
        self.isLoading = false
        self.profiles = profiles
        self.providers = providers
        self.errorMessage = nil

        if !profiles.contains(where: { $0.name == selectedProfile }) {
            // 默认选第一个能加载的 profile。
            selectedProfile = profiles.first(where: { $0.loadable })?.name ?? ""
        }
        if !providers.contains(where: { $0.name == selectedProvider }) {
            // 默认选第一个装好的 provider；一个都没装就选第一个。
            selectedProvider = providers.first(where: { $0.installed })?.name ?? providers.first?.name ?? ""
        }
        refreshModelOptions()
    }

    /// 建成功。
    private func apply(created: CAOCreatedSession) {
        isCreating = false
        createdSession = created
        Logger.shared.log(
            .info,
            "session.create.done",
            L10n.s("CAO session created"),
            fields: [
                "subject": "cao-server",
                "session": created.sessionName,
                "terminal_id": created.terminalID,
                "profile": created.agentProfile,
                "provider": created.provider
            ]
        )
    }

    /// 出错了：把原因留在界面上。
    private func apply(error: Error) {
        isLoading = false
        isCreating = false
        let message = Self.describe(error)
        errorMessage = message
        if let operationError = error as? OperationError {
            Logger.shared.failure(
                operationError,
                event: "session.create.failed",
                fields: ["subject": "cao-server"]
            )
        } else if let caoError = error as? CAOError {
            Logger.shared.failure(
                caoError.operationError,
                event: "session.create.failed",
                fields: ["subject": "cao-server", "status_code": String(caoError.statusCode ?? -1)]
            )
        } else {
            Logger.shared.log(
                .error,
                "session.create.failed",
                L10n.s("Failed to create the CAO session: ") + message,
                fields: ["subject": "cao-server"]
            )
        }
    }

    /// 把错误翻成人话。
    nonisolated static func describe(_ error: Error) -> String {
        if let caoError = error as? CAOError { return caoError.description }
        if let operationError = error as? OperationError { return operationError.description }
        return String(describing: error)
    }
}
