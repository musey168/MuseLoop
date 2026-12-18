import SwiftUI
import MuseLoopKit

/// 系统页：承载 CAO 命令行独有能力的那一页。
///
/// 这些能力在 cao-server 里没有 HTTP 路由，只能起 cao 子进程跑。
/// 页面分九块：只读命令、信息、健康、运维、fleet、shell 编排、环境变量、配置、本地启动决定。
/// 能写的都真落盘；失败时退出码与 stderr 原文都摆在台面上；
/// 危险操作（关停、初始化、更新、释放 worker、删 terminal）先要用户确认。
@MainActor
struct SystemPageView: View {
    /// 页面上的分区。
    private enum Tab: String, CaseIterable, Identifiable {
        /// 只读命令。
        case commands
        /// 编排信息。
        case info
        /// 只读 health 面板（票 #52 B1）。
        case health
        /// 关停、初始化、更新。
        case operations
        /// fleet 里的 worker。
        case fleet
        /// shell 编排。
        case orchestration
        /// 环境变量。
        case environment
        /// 配置。
        case configuration
        /// 本地启动决定。
        case decisions

        var id: String { self.rawValue }

        var title: String {
            switch self {
            case .commands: return L10n.s("Command")
            case .info: return L10n.s("Info")
            case .health: return L10n.s("Health")
            case .operations: return L10n.s("Operations")
            case .fleet: return "fleet"
            case .orchestration: return "shell"
            case .environment: return L10n.s("Environment variables")
            case .configuration: return L10n.s("Configuration")
            case .decisions: return L10n.s("Launch decision")
            }
        }
    }

    @ObservedObject var model: SystemPageModel
    @ObservedObject var settingsModel: SystemSettingsModel
    @ObservedObject var opsModel: SystemOpsModel
    @ObservedObject var fleetModel: FleetWorkerModel
    @ObservedObject var orchestrationModel: ShellOrchestrationModel
    /// 只读 health 面板的数据源。
    @ObservedObject var healthModel: HealthPanelModel
    @State private var tab: Tab = .commands
    private let palette: BrandPalette

    init(
        model: SystemPageModel,
        settingsModel: SystemSettingsModel,
        opsModel: SystemOpsModel? = nil,
        fleetModel: FleetWorkerModel? = nil,
        orchestrationModel: ShellOrchestrationModel? = nil,
        healthModel: HealthPanelModel? = nil,
        palette: BrandPalette? = nil
    ) {
        self.model = model
        self.settingsModel = settingsModel
        self.opsModel = opsModel ?? SystemOpsModel()
        self.fleetModel = fleetModel ?? FleetWorkerModel()
        self.orchestrationModel = orchestrationModel ?? ShellOrchestrationModel()
        self.healthModel = healthModel ?? HealthPanelModel()
        self.palette = palette ?? (try? BrandPalette.loadFromBundledResources()) ?? BrandPalette(hexes: [:])
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            header
            Picker("", selection: $tab) {
                ForEach(Tab.allCases) { item in
                    Text(item.title).tag(item)
                }
            }
            .pickerStyle(.segmented)
            .labelsHidden()

            switch tab {
            case .commands:
                HStack(alignment: .top, spacing: 12) {
                    commandList
                    outputPane
                }
            case .info:
                SystemInfoPane(model: opsModel, palette: palette)
            case .health:
                HealthPanelView(model: healthModel, palette: palette)
                    .onAppear {
                        // 进这一页先探一次：面板不能空着等人点。
                        healthModel.refresh()
                    }
            case .operations:
                SystemOperationsPane(model: opsModel, palette: palette)
            case .fleet:
                SystemFleetPane(model: fleetModel, palette: palette)
            case .orchestration:
                SystemOrchestrationPane(model: orchestrationModel, palette: palette)
            case .environment:
                environmentPane
            case .configuration:
                configurationPane
            case .decisions:
                decisionsPane
            }
        }
        .padding(12)
        .background(palette.color(for: .canvas))
    }

    private var header: some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(L10n.s("System"))
                .font(.system(size: 13, weight: .semibold))
                .foregroundColor(palette.color(for: .ink))
            Text(L10n.s("CAO command-line only capability: the server has no matching API, so this runs a cao subprocess and the output is plain text."))
                .font(.system(size: 11))
                .foregroundColor(palette.color(for: .muted))
        }
    }

    // MARK: - 只读命令

    private var commandList: some View {
        VStack(alignment: .leading, spacing: 4) {
            ForEach(model.commands) { command in
                Button {
                    model.select(command)
                } label: {
                    VStack(alignment: .leading, spacing: 2) {
                        Text(command.title)
                            .font(.system(size: 12, weight: .semibold))
                            .foregroundColor(palette.color(for: .ink))
                        Text(command.displayCommand)
                            .font(.system(size: 11, design: .monospaced))
                            .foregroundColor(palette.color(for: .muted))
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(.horizontal, 10)
                    .padding(.vertical, 6)
                    .background(
                        model.selectedCommandID == command.id
                            ? palette.color(for: .brandBlue).opacity(0.12)
                            : palette.color(for: .white)
                    )
                }
                .buttonStyle(.plain)
            }
        }
        .frame(width: 220)
    }

    @ViewBuilder
    private var outputPane: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 8) {
                if let command = model.selectedCommand {
                    Text(command.subtitle)
                        .font(.system(size: 11))
                        .foregroundColor(palette.color(for: .muted))
                }
                Spacer()
                Button(model.state == .running ? L10n.s("Running… #2") : L10n.s("Run #2")) {
                    model.runSelected()
                }
                .font(.system(size: 12))
                .disabled(model.state == .running)
            }

            if let message = model.state.failureMessage {
                failureBox(message)
            } else if model.state == .running {
                Text(L10n.s("Running the cao subprocess…"))
                    .font(.system(size: 11))
                    .foregroundColor(palette.color(for: .muted))
            } else if let parsed = model.parsed {
                outputBody(parsed)
            } else {
                Text(L10n.s("No command has been run yet."))
                    .font(.system(size: 11))
                    .foregroundColor(palette.color(for: .muted))
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    @ViewBuilder
    private func outputBody(_ parsed: CAOCLIOutputParser.Parsed) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            if let result = model.result {
                HStack(spacing: 10) {
                    Text(L10n.s("Exit code ") + String(result.exitCode))
                        .font(.system(size: 11, weight: .semibold))
                        .foregroundColor(palette.color(for: result.succeeded ? .brandBlue : .ink))
                    Text(String(format: "%.0f ms", result.duration * 1000))
                        .font(.system(size: 11))
                        .foregroundColor(palette.color(for: .muted))
                    Text(L10n.s("Parsed shape: ") + parsed.format.rawValue)
                        .font(.system(size: 11))
                        .foregroundColor(palette.color(for: .muted))
                }
            }
            if let note = parsed.parseNote {
                Text(note)
                    .font(.system(size: 11))
                    .foregroundColor(palette.color(for: .muted))
            }
            if parsed.isStructured {
                VStack(alignment: .leading, spacing: 2) {
                    ForEach(Array(parsed.entries.enumerated()), id: \.offset) { pair in
                        HStack(alignment: .top, spacing: 8) {
                            Text(pair.element.key)
                                .font(.system(size: 11, weight: .semibold, design: .monospaced))
                                .foregroundColor(palette.color(for: .ink))
                            Text(pair.element.value)
                                .font(.system(size: 11, design: .monospaced))
                                .foregroundColor(palette.color(for: .muted))
                                .textSelection(.enabled)
                        }
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
            }
            if !parsed.raw.isEmpty {
                Text(parsed.raw)
                    .font(.system(size: 11, design: .monospaced))
                    .foregroundColor(palette.color(for: .ink))
                    .textSelection(.enabled)
                    .fixedSize(horizontal: false, vertical: true)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(8)
                    .background(palette.color(for: .white))
            }
        }
    }

    // MARK: - 环境变量

    private var environmentPane: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 8) {
                TextField(L10n.s("Variable name"), text: $settingsModel.environmentKey)
                    .textFieldStyle(.roundedBorder)
                    .frame(width: 200)
                TextField(L10n.s("Value"), text: $settingsModel.environmentValue)
                    .textFieldStyle(.roundedBorder)
                    .frame(width: 220)
                Button(L10n.s("Write")) { settingsModel.setEnvironmentVariable() }
                Button(L10n.s("Refresh")) { settingsModel.refreshEnvironment() }
                if settingsModel.isBusy { Text(L10n.s("Running… #2")).font(.system(size: 11)) }
            }
            settingsResultBar
            VStack(alignment: .leading, spacing: 2) {
                ForEach(settingsModel.environmentVariables) { item in
                    HStack(alignment: .top, spacing: 8) {
                        Text(item.key)
                            .font(.system(size: 11, weight: .semibold, design: .monospaced))
                            .foregroundColor(palette.color(for: .ink))
                        Text(item.value)
                            .font(.system(size: 11, design: .monospaced))
                            .foregroundColor(palette.color(for: .muted))
                            .textSelection(.enabled)
                        Spacer()
                        Button(L10n.s("Delete #2")) { settingsModel.unsetEnvironmentVariable(key: item.key) }
                            .font(.system(size: 11))
                    }
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
    }

    // MARK: - 配置

    private var configurationPane: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 8) {
                TextField(L10n.s("Configuration key, for example logging.level"), text: $settingsModel.configurationKey)
                    .textFieldStyle(.roundedBorder)
                    .frame(width: 240)
                TextField(L10n.s("Value"), text: $settingsModel.configurationValue)
                    .textFieldStyle(.roundedBorder)
                    .frame(width: 200)
                Button(L10n.s("Write")) { settingsModel.setConfiguration() }
                Button(L10n.s("Refresh")) { settingsModel.refreshConfiguration() }
                if settingsModel.isBusy { Text(L10n.s("Running… #2")).font(.system(size: 11)) }
            }
            Text(L10n.s("Protected key settings (terminal backend, agents directory, memory settings, skills directory) have no write entry."))
                .font(.system(size: 11))
                .foregroundColor(palette.color(for: .muted))
            settingsResultBar
            VStack(alignment: .leading, spacing: 2) {
                ForEach(settingsModel.configurationEntries) { item in
                    HStack(alignment: .top, spacing: 8) {
                        Text(item.key)
                            .font(.system(size: 11, weight: .semibold, design: .monospaced))
                            .foregroundColor(palette.color(for: .ink))
                        Text(item.value)
                            .font(.system(size: 11, design: .monospaced))
                            .foregroundColor(palette.color(for: .muted))
                            .textSelection(.enabled)
                    }
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
    }

    // MARK: - 本地启动决定

    private var decisionsPane: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 8) {
                Picker(L10n.s("Decision point"), selection: $settingsModel.decisionPoint) {
                    ForEach(CAODecisionOperations.points, id: \.self) { point in
                        Text(point).tag(point)
                    }
                }
                .frame(width: 180)
                Picker(L10n.s("Status"), selection: $settingsModel.decisionState) {
                    ForEach(CAODecisionOperations.states, id: \.self) { state in
                        Text(state).tag(state)
                    }
                }
                .frame(width: 140)
                Button(L10n.s("Write")) { settingsModel.applyDecision() }
                Button(L10n.s("Refresh")) { settingsModel.refreshDecisions() }
                if settingsModel.isBusy { Text(L10n.s("Running… #2")).font(.system(size: 11)) }
            }
            settingsResultBar
            VStack(alignment: .leading, spacing: 2) {
                ForEach(settingsModel.decisionStatus?.points ?? []) { point in
                    HStack(alignment: .top, spacing: 8) {
                        Text(point.point)
                            .font(.system(size: 11, weight: .semibold, design: .monospaced))
                            .foregroundColor(palette.color(for: .ink))
                        Text(point.state)
                            .font(.system(size: 11, design: .monospaced))
                            .foregroundColor(palette.color(for: .muted))
                        if let decider = point.decider {
                            Text(decider)
                                .font(.system(size: 11, design: .monospaced))
                                .foregroundColor(palette.color(for: .muted))
                        }
                    }
                }
                if let halted = settingsModel.decisionStatus?.halted, halted {
                    Text(L10n.s("The global stop state is active."))
                        .font(.system(size: 11))
                        .foregroundColor(palette.color(for: .ink))
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
    }

    // MARK: - 共用零件

    /// 写操作的结果条：成功说结果，失败摆退出码与 stderr。
    @ViewBuilder
    private var settingsResultBar: some View {
        if let failure = settingsModel.lastFailure {
            failureBox(failure)
        } else if let message = settingsModel.lastMessage {
            Text(message)
                .font(.system(size: 11, design: .monospaced))
                .foregroundColor(palette.color(for: .ink))
                .textSelection(.enabled)
                .fixedSize(horizontal: false, vertical: true)
        }
    }

    /// 失败盒：退出码与 stderr 原文都在，不隐藏。
    private func failureBox(_ message: String) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(L10n.s("Operation failed"))
                .font(.system(size: 12, weight: .semibold))
                .foregroundColor(palette.color(for: .ink))
            Text(message)
                .font(.system(size: 11, design: .monospaced))
                .foregroundColor(palette.color(for: .ink))
                .textSelection(.enabled)
                .fixedSize(horizontal: false, vertical: true)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(10)
        .background(palette.color(for: .white))
    }
}
