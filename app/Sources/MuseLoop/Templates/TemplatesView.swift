import SwiftUI
import MuseLoopKit

/// 「模板」那一页：列 herdr-core 的模板，按模板起一个 terminal，并能给它开保活。
///
/// 模板住在 ~/.config/herdr-core/templates/<name>.md：frontmatter 逐行写
/// `command`（必填）与 `description` 等，正文写给它的第一条消息。
/// 界面只做两件事——挑一个模板、给它一件事。
struct TemplatesView: View {
    /// 数据源。
    @ObservedObject var model: TemplatesModel
    private let palette: BrandPalette

    init(model: TemplatesModel, palette: BrandPalette? = nil) {
        self.model = model
        self.palette = palette ?? (try? BrandPalette.loadFromBundledResources()) ?? BrandPalette(hexes: [:])
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            header
            content
        }
        .padding(12)
        .background(palette.color(for: .canvas))
        .onAppear { model.refresh() }
    }

    private var header: some View {
        HStack(spacing: 8) {
            Text(L10n.s("hc template"))
                .font(.system(size: 13, weight: .semibold))
                .foregroundColor(palette.color(for: .ink))
            Text(L10n.s("Templates live in ~/.config/herdr-core/templates"))
                .font(.system(size: 11))
                .foregroundColor(palette.color(for: .muted))
            Spacer()
            Button(L10n.s("Refresh")) {
                model.refresh()
            }
            .font(.system(size: 12))
            .disabled(model.isLoading)
        }
    }

    @ViewBuilder
    private var content: some View {
        switch model.state {
        case .idle:
            Text(L10n.s("The templates have not been read yet"))
                .font(.system(size: 12))
                .foregroundColor(palette.color(for: .muted))
        case .loading:
            Text(L10n.s("Reading the templates…"))
                .font(.system(size: 12))
                .foregroundColor(palette.color(for: .muted))
        case .empty:
            VStack(alignment: .leading, spacing: 4) {
                Text(L10n.s("No template yet"))
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundColor(palette.color(for: .ink))
                Text(L10n.s("Put a <name>.md in ~/.config/herdr-core/templates, put command and description in the frontmatter, and write its first message in the body."))
                    .font(.system(size: 12))
                    .foregroundColor(palette.color(for: .muted))
                    .fixedSize(horizontal: false, vertical: true)
            }
        case .failed(let message):
            VStack(alignment: .leading, spacing: 4) {
                Text(L10n.s("Cannot read the template list"))
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundColor(palette.color(for: .ink))
                Text(message)
                    .font(.system(size: 11))
                    .foregroundColor(palette.color(for: .muted))
                    .fixedSize(horizontal: false, vertical: true)
                Button(L10n.s("Retry")) {
                    model.refresh()
                }
                .font(.system(size: 12))
            }
        case .loaded:
            VStack(alignment: .leading, spacing: 10) {
                if let warning = model.errorMessage {
                    Text(L10n.s("The last refresh did not succeed (") + warning + L10n.s("), and below you still see the last read."))
                        .font(.system(size: 11))
                        .foregroundColor(palette.color(for: .muted))
                        .fixedSize(horizontal: false, vertical: true)
                }
                templateList
                launcher
                startedList
            }
        }
    }

    /// 模板清单：名字、说明、命令。点一行是选中它。
    private var templateList: some View {
        VStack(alignment: .leading, spacing: 4) {
            ForEach(model.templates) { template in
                Button {
                    model.selectedTemplateName = template.name
                } label: {
                    HStack(alignment: .top, spacing: 8) {
                        Image(systemName: model.selectedTemplateName == template.name ? "largecircle.fill.circle" : "circle")
                            .font(.system(size: 11))
                            .foregroundColor(palette.color(for: .muted))
                        Text(template.name)
                            .font(.system(size: 12, weight: .semibold, design: .monospaced))
                            .foregroundColor(palette.color(for: .ink))
                        Text(template.description)
                            .font(.system(size: 11))
                            .foregroundColor(palette.color(for: .muted))
                            .fixedSize(horizontal: false, vertical: true)
                        Spacer(minLength: 8)
                        Text(template.command)
                            .font(.system(size: 11, design: .monospaced))
                            .foregroundColor(palette.color(for: .muted))
                            .lineLimit(1)
                    }
                    .padding(.horizontal, 8)
                    .padding(.vertical, 5)
                    .background(palette.color(for: .white))
                }
                .buttonStyle(.plain)
                if let error = template.error, !error.isEmpty {
                    Text(template.name + L10n.s(" cannot be used: ") + error)
                        .font(.system(size: 11))
                        .foregroundColor(palette.color(for: .muted))
                        .padding(.leading, 8)
                }
            }
        }
    }

    /// 启动区：给模板一件事，然后起一个 terminal。
    private var launcher: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 6) {
                Text(L10n.s("What this run asks it to do"))
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundColor(palette.color(for: .ink))
                TextField(L10n.s("e.g. read-only review of app/Sources"), text: $model.task)
                    .textFieldStyle(.roundedBorder)
                    .font(.system(size: 12))
                Toggle(L10n.s("Keepalive"), isOn: $model.keepOnLaunch)
                    .toggleStyle(.checkbox)
                    .font(.system(size: 11))
                Button(L10n.s("Start")) {
                    model.start()
                }
                .font(.system(size: 12))
                .disabled(model.selectedTemplate == nil)
            }
            HStack(spacing: 6) {
                Text(L10n.s("Working directory"))
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundColor(palette.color(for: .ink))
                TextField(L10n.s("Empty = current directory"), text: $model.workingDirectory)
                    .textFieldStyle(.roundedBorder)
                    .font(.system(size: 12))
            }
            if let message = model.statusMessage {
                Text(message)
                    .font(.system(size: 11))
                    .foregroundColor(palette.color(for: .muted))
                    .fixedSize(horizontal: false, vertical: true)
            }
            if let message = model.startErrorMessage {
                Text(L10n.s("Could not start: ") + message)
                    .font(.system(size: 11))
                    .foregroundColor(palette.color(for: .muted))
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
    }

    /// 起过的模板 terminal：地址、状态、保活开关。
    @ViewBuilder
    private var startedList: some View {
        if !model.startedTerminals.isEmpty {
            VStack(alignment: .leading, spacing: 4) {
                HStack(spacing: 6) {
                    Text(L10n.s("Terminals started by this run"))
                        .font(.system(size: 12, weight: .semibold))
                        .foregroundColor(palette.color(for: .ink))
                    Button(L10n.s("Refresh status")) {
                        model.refreshStarted()
                    }
                    .font(.system(size: 11))
                }
                ForEach(model.startedTerminals, id: \.address) { terminal in
                    HStack(spacing: 8) {
                        Text(terminal.address)
                            .font(.system(size: 11, design: .monospaced))
                            .foregroundColor(palette.color(for: .ink))
                        Text(terminal.state)
                            .font(.system(size: 11))
                            .foregroundColor(palette.color(for: .muted))
                        if let template = terminal.template {
                            Text(template)
                                .font(.system(size: 11, design: .monospaced))
                                .foregroundColor(palette.color(for: .muted))
                        }
                        if let reason = terminal.reason, !reason.isEmpty {
                            Text(reason)
                                .font(.system(size: 11, design: .monospaced))
                                .foregroundColor(palette.color(for: .muted))
                        }
                        Spacer()
                        KeepSwitch(target: .hcAddress(terminal.address), initialKeep: terminal.keep, palette: palette)
                    }
                }
            }
        }
    }
}
