import SwiftUI
import MuseLoopKit

/// machine 管理页：添加、列出、连接、重命名、移除 machine。
///
/// machine 是 herdr-core 记住的另一台 core。失败时原因原样摆在台面上：
/// 连不上就写连不上（unreachable），名字不存在就写不存在（machine_unknown）。
struct MachineListView: View {
    @ObservedObject var model: MachineListModel

    // 添加表单
    @State private var target: String = ""
    @State private var name: String = ""
    @State private var session: String = ""
    @State private var via: String = ""
    @State private var isTemporary = false

    // 重命名
    @State private var renamingMachine: String?
    @State private var renameText: String = ""

    private let palette: BrandPalette

    init(model: MachineListModel, palette: BrandPalette? = nil) {
        self.model = model
        self.palette = palette ?? (try? BrandPalette.loadFromBundledResources()) ?? BrandPalette(hexes: [:])
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            header
            addForm
            actionBanner
            content
        }
        .padding(12)
        .background(palette.color(for: .canvas))
    }

    private var header: some View {
        HStack(spacing: 8) {
            Text("machine")
                .font(.system(size: 13, weight: .semibold))
                .foregroundColor(palette.color(for: .ink))
            Spacer()
            Button("刷新") {
                model.refresh()
            }
            .font(.system(size: 12))
            .disabled(model.isLoading)
        }
    }

    /// 添加表单：ssh 目标或 via 命令二选一；用 via 时必须给名字。
    private var addForm: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 6) {
                field("ssh 目标", text: $target, placeholder: "vps 或 can@10.0.0.7")
                field("名字", text: $name, placeholder: "本机怎么称呼它")
                field("对端 hc session", text: $session, placeholder: "默认即可")
            }
            HStack(spacing: 6) {
                field("via 命令（可选，替代 ssh）", text: $via, placeholder: "sh -c")
                Toggle("短命", isOn: $isTemporary)
                    .font(.system(size: 11))
                    .foregroundColor(palette.color(for: .muted))
                Button("添加 machine") {
                    model.add(
                        target: target.trimmingCharacters(in: .whitespacesAndNewlines),
                        name: name.trimmingCharacters(in: .whitespacesAndNewlines),
                        session: session.trimmingCharacters(in: .whitespacesAndNewlines),
                        via: via.trimmingCharacters(in: .whitespacesAndNewlines),
                        temporary: isTemporary
                    )
                    target = ""
                    name = ""
                    session = ""
                    via = ""
                }
                .font(.system(size: 12))
                .disabled(model.busyAction != nil || !canAdd)
            }
        }
        .padding(8)
        .background(palette.color(for: .white))
    }

    /// 表单能不能提交：有 ssh 目标或有 via 命令（via 时还要有名字）。
    private var canAdd: Bool {
        let hasTarget = !target.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
        let hasVia = !via.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
        let hasName = !name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
        if hasTarget { return true }
        return hasVia && hasName
    }

    @ViewBuilder
    private var actionBanner: some View {
        if let message = model.actionMessage {
            Text(message)
                .font(.system(size: 11))
                .foregroundColor(palette.color(for: .brandBlue))
        }
        if let error = model.actionErrorMessage {
            Text(error)
                .font(.system(size: 11))
                .foregroundColor(palette.color(for: .ink))
                .fixedSize(horizontal: false, vertical: true)
        }
    }

    @ViewBuilder
    private var content: some View {
        switch model.state {
        case .idle:
            Text("还没读列表")
                .font(.system(size: 12))
                .foregroundColor(palette.color(for: .muted))
        case .loading:
            Text("正在读 machine 列表…")
                .font(.system(size: 12))
                .foregroundColor(palette.color(for: .muted))
        case .empty:
            VStack(alignment: .leading, spacing: 4) {
                Text("还没有 machine")
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundColor(palette.color(for: .ink))
                Text("herdr-core 起来了，但没记住任何别的机器。上面填一台就能加进来。")
                    .font(.system(size: 12))
                    .foregroundColor(palette.color(for: .muted))
            }
        case .failed(let message):
            VStack(alignment: .leading, spacing: 4) {
                Text("读不到 machine 列表")
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundColor(palette.color(for: .ink))
                Text(message)
                    .font(.system(size: 11))
                    .foregroundColor(palette.color(for: .muted))
                    .fixedSize(horizontal: false, vertical: true)
                Button("重试") {
                    model.refresh()
                }
                .font(.system(size: 12))
            }
        case .loaded:
            VStack(alignment: .leading, spacing: 6) {
                ForEach(model.machines, id: \.name) { machine in
                    machineRow(machine)
                }
            }
        }
    }

    private func machineRow(_ machine: HCMachine) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack(spacing: 6) {
                Text(machine.name)
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundColor(palette.color(for: .ink))
                if machine.temporary {
                    Text("短命")
                        .font(.system(size: 10))
                        .foregroundColor(palette.color(for: .muted))
                        .padding(.horizontal, 4)
                        .background(palette.color(for: .canvas))
                }
                if !machine.state.isEmpty {
                    Text(machine.state)
                        .font(.system(size: 10))
                        .foregroundColor(palette.color(for: .muted))
                }
                Spacer()
                Button("连接") {
                    model.connect(name: machine.name)
                }
                .font(.system(size: 11))
                .disabled(model.busyAction != nil)
                Button("重命名") {
                    renamingMachine = machine.name
                    renameText = machine.name
                }
                .font(.system(size: 11))
                .disabled(model.busyAction != nil)
                Button("移除") {
                    model.remove(name: machine.name)
                }
                .font(.system(size: 11))
                .disabled(model.busyAction != nil)
            }
            Text(machine.subtitle)
                .font(.system(size: 10, design: .monospaced))
                .foregroundColor(palette.color(for: .muted))
                .textSelection(.enabled)
            if renamingMachine == machine.name {
                renameEditor(machine: machine)
            }
        }
        .padding(8)
        .background(palette.color(for: .white))
    }

    /// 重命名就地编辑：名字改完点确定就生效。
    private func renameEditor(machine: HCMachine) -> some View {
        HStack(spacing: 6) {
            TextField("新名字", text: $renameText)
                .textFieldStyle(.roundedBorder)
                .font(.system(size: 11))
            Button("确定") {
                let newName = renameText.trimmingCharacters(in: .whitespacesAndNewlines)
                renamingMachine = nil
                if !newName.isEmpty, newName != machine.name {
                    model.rename(name: machine.name, newName: newName)
                }
            }
            .font(.system(size: 11))
            .disabled(model.busyAction != nil || renameText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
            Button("取消") {
                renamingMachine = nil
            }
            .font(.system(size: 11))
        }
    }

    /// 一个带占位提示的输入框。
    private func field(_ title: String, text: Binding<String>, placeholder: String) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(title)
                .font(.system(size: 10))
                .foregroundColor(palette.color(for: .muted))
            TextField(placeholder, text: text)
                .textFieldStyle(.roundedBorder)
                .font(.system(size: 11))
        }
        .frame(maxWidth: .infinity)
    }
}
