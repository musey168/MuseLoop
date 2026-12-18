import SwiftUI
import MuseLoopKit

/// 系统页「信息」分区：编排信息（`cao info`）与 CAO 版本。
struct SystemInfoPane: View {
    @ObservedObject var model: SystemOpsModel
    private let palette: BrandPalette

    init(model: SystemOpsModel, palette: BrandPalette) {
        self.model = model
        self.palette = palette
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 8) {
                Button(L10n.s("Refresh")) { model.refreshInfo() }
                if model.isBusy { Text(L10n.s("Running… #2")).font(.system(size: 11)) }
            }
            resultBar
            if let info = model.info {
                VStack(alignment: .leading, spacing: 2) {
                    infoRow(L10n.s("Database path"), info.databasePath)
                    infoRow("CAO session", info.sessionID)
                    infoRow(L10n.s("Active terminal"), info.activeTerminals.map { $0.formatted(.number) })
                    infoRow(L10n.s("CAO version"), info.version)
                }
                Text(info.raw)
                    .font(.system(size: 11, design: .monospaced))
                    .foregroundColor(palette.color(for: .muted))
                    .textSelection(.enabled)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    /// 信息分区里的一行「标签: 值」。
    private func infoRow(_ label: String, _ value: String?) -> some View {
        HStack(alignment: .top, spacing: 8) {
            Text(label)
                .font(.system(size: 11, weight: .semibold))
                .foregroundColor(palette.color(for: .ink))
                .frame(width: 100, alignment: .leading)
            Text(value ?? "—")
                .font(.system(size: 11, design: .monospaced))
                .foregroundColor(palette.color(for: .muted))
                .textSelection(.enabled)
                .fixedSize(horizontal: false, vertical: true)
        }
    }

    @ViewBuilder
    private var resultBar: some View {
        if let failure = model.lastFailure {
            failureBox(failure, palette: palette)
        } else if let message = model.lastMessage {
            Text(message)
                .font(.system(size: 11, design: .monospaced))
                .foregroundColor(palette.color(for: .ink))
                .textSelection(.enabled)
                .fixedSize(horizontal: false, vertical: true)
        }
    }
}

/// 系统页「运维」分区：关停、初始化、更新。三个都是危险操作，先确认再发命令。
struct SystemOperationsPane: View {
    @ObservedObject var model: SystemOpsModel
    private let palette: BrandPalette

    init(model: SystemOpsModel, palette: BrandPalette) {
        self.model = model
        self.palette = palette
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 8) {
                Picker(L10n.s("Shutdown scope"), selection: $model.shutdownTarget) {
                    ForEach(SystemOpsModel.ShutdownTarget.allCases) { item in
                        Text(item.title).tag(item)
                    }
                }
                .frame(width: 160)
                TextField(L10n.s("CAO session name"), text: $model.shutdownSessionName)
                    .textFieldStyle(.roundedBorder)
                    .frame(width: 200)
                Button(L10n.s("Shut down")) { model.requestShutdown() }
                Button(L10n.s("Initialize")) { model.requestInitialize() }
                Button(L10n.s("Update")) { model.requestUpdate() }
                if model.isBusy { Text(L10n.s("Running… #2")).font(.system(size: 11)) }
            }
            Text(L10n.s("Shut down, initialize and update are dangerous operations: read the warning first, they only run after you confirm."))
                .font(.system(size: 11))
                .foregroundColor(palette.color(for: .muted))
            if let failure = model.lastFailure {
                failureBox(failure, palette: palette)
            } else if let message = model.lastMessage {
                Text(message)
                    .font(.system(size: 11, design: .monospaced))
                    .foregroundColor(palette.color(for: .ink))
                    .textSelection(.enabled)
                    .fixedSize(horizontal: false, vertical: true)
            }
            if let pending = model.pendingOperation {
                SystemConfirmationBox(
                    plan: pending.plan,
                    palette: palette,
                    confirm: { model.confirmPending() },
                    cancel: { model.cancelPending() }
                )
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}

/// 系统页「fleet」分区：fleet 状态、worker 列表与单个 worker 的状态、session、日志。
struct SystemFleetPane: View {
    @ObservedObject var model: FleetWorkerModel
    private let palette: BrandPalette

    init(model: FleetWorkerModel, palette: BrandPalette) {
        self.model = model
        self.palette = palette
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 8) {
                Button(L10n.s("Fleet status")) { model.refreshFleetStatus() }
                Button(L10n.s("Worker list")) { model.refreshWorkers() }
                Button(L10n.s("Release all workers")) { model.requestShutdownFleet() }
                if model.isBusy { Text(L10n.s("Running… #2")).font(.system(size: 11)) }
            }
            if let failure = model.lastFailure {
                failureBox(failure, palette: palette)
            } else if let message = model.lastMessage {
                Text(message)
                    .font(.system(size: 11, design: .monospaced))
                    .foregroundColor(palette.color(for: .ink))
                    .textSelection(.enabled)
                    .fixedSize(horizontal: false, vertical: true)
            }
            if !model.fleetStatusText.isEmpty {
                Text(model.fleetStatusText)
                    .font(.system(size: 11, design: .monospaced))
                    .foregroundColor(palette.color(for: .muted))
                    .textSelection(.enabled)
                    .fixedSize(horizontal: false, vertical: true)
            }
            if !model.workers.isEmpty {
                VStack(alignment: .leading, spacing: 2) {
                    ForEach(model.workers) { worker in
                        HStack(alignment: .top, spacing: 8) {
                            Text(worker.workerID)
                                .font(.system(size: 11, weight: .semibold, design: .monospaced))
                                .foregroundColor(palette.color(for: .ink))
                            Text(worker.state)
                                .font(.system(size: 11, design: .monospaced))
                                .foregroundColor(palette.color(for: .muted))
                            if let profile = worker.agentProfile {
                                Text(profile)
                                    .font(.system(size: 11, design: .monospaced))
                                    .foregroundColor(palette.color(for: .muted))
                            }
                        }
                    }
                }
            }
            HStack(spacing: 8) {
                TextField("worker ID", text: $model.workerID)
                    .textFieldStyle(.roundedBorder)
                    .frame(width: 180)
                Button(L10n.s("Status")) { model.loadWorkerStatus() }
                Button("session") { model.loadWorkerSessions() }
                Button(L10n.s("Log")) { model.loadWorkerLogs() }
                Button(L10n.s("Release")) { model.requestReleaseWorker() }
            }
            HStack(spacing: 8) {
                TextField(L10n.s("Message sent to the worker"), text: $model.message)
                    .textFieldStyle(.roundedBorder)
                    .frame(width: 320)
                Button(L10n.s("Send")) { model.sendMessage() }
            }
            if !model.detail.isEmpty {
                Text(model.detail)
                    .font(.system(size: 11, design: .monospaced))
                    .foregroundColor(palette.color(for: .ink))
                    .textSelection(.enabled)
                    .fixedSize(horizontal: false, vertical: true)
                    .padding(8)
                    .background(palette.color(for: .white))
            }
            if let pending = model.pendingOperation {
                SystemConfirmationBox(
                    plan: pending.plan,
                    palette: palette,
                    confirm: { model.confirmPending() },
                    cancel: { model.cancelPending() }
                )
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}

/// 系统页「shell 编排」分区：在终端里直接编排别的 agent。
struct SystemOrchestrationPane: View {
    @ObservedObject var model: ShellOrchestrationModel
    private let palette: BrandPalette

    init(model: ShellOrchestrationModel, palette: BrandPalette) {
        self.model = model
        self.palette = palette
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 8) {
                TextField(L10n.s("Profile name"), text: $model.profile)
                    .textFieldStyle(.roundedBorder)
                    .frame(width: 160)
                TextField(L10n.s("Task content"), text: $model.message)
                    .textFieldStyle(.roundedBorder)
                    .frame(width: 320)
                Button(L10n.s("Dispatch")) { model.assign() }
                Button(L10n.s("Handoff")) { model.handoff() }
                if model.isBusy { Text(L10n.s("Running… #2")).font(.system(size: 11)) }
            }
            HStack(spacing: 8) {
                TextField("terminal ID", text: $model.terminalID)
                    .textFieldStyle(.roundedBorder)
                    .frame(width: 160)
                Button(L10n.s("Send message")) { model.sendMessage() }
                Button(L10n.s("Status")) { model.loadStatus() }
                Button(L10n.s("Receipt")) { model.loadResult() }
                Button(L10n.s("Interrupted")) { model.cancel() }
                Button(L10n.s("Delete")) { model.requestDelete() }
            }
            if let failure = model.lastFailure {
                failureBox(failure, palette: palette)
            } else if let message = model.lastMessage {
                Text(message)
                    .font(.system(size: 11, design: .monospaced))
                    .foregroundColor(palette.color(for: .ink))
                    .textSelection(.enabled)
                    .fixedSize(horizontal: false, vertical: true)
            }
            if !model.output.isEmpty {
                Text(model.output)
                    .font(.system(size: 11, design: .monospaced))
                    .foregroundColor(palette.color(for: .ink))
                    .textSelection(.enabled)
                    .fixedSize(horizontal: false, vertical: true)
                    .padding(8)
                    .background(palette.color(for: .white))
            }
            if let pending = model.pendingOperation {
                SystemConfirmationBox(
                    plan: pending.plan,
                    palette: palette,
                    confirm: { model.confirmPending() },
                    cancel: { model.cancelPending() }
                )
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}

/// 危险操作的确认盒：命令原文与后果都在，确认之后才发命令。
struct SystemConfirmationBox: View {
    /// 要执行的操作说明。
    let plan: CAOOperationPlan
    /// 配色。
    let palette: BrandPalette
    /// 确认后执行。
    let confirm: () -> Void
    /// 取消。
    let cancel: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(L10n.s("Confirm the dangerous operation (") + plan.risk.title + L10n.s(") #2"))
                .font(.system(size: 12, weight: .semibold))
                .foregroundColor(palette.color(for: .ink))
            Text(plan.displayCommand)
                .font(.system(size: 11, design: .monospaced))
                .foregroundColor(palette.color(for: .ink))
                .textSelection(.enabled)
            if let warning = plan.warning {
                Text(warning)
                    .font(.system(size: 11))
                    .foregroundColor(palette.color(for: .ink))
                    .fixedSize(horizontal: false, vertical: true)
            }
            HStack(spacing: 8) {
                Button(L10n.s("Confirm and run"), action: self.confirm)
                Button(L10n.s("Cancel"), action: self.cancel)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(10)
        .background(palette.color(for: .white))
    }
}

/// 失败盒：退出码与 stderr 原文都在，不隐藏。
func failureBox(_ message: String, palette: BrandPalette) -> some View {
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
