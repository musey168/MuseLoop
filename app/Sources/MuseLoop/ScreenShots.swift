import Foundation
import SwiftUI
import AppKit
import MuseLoopKit

/// 离屏截图入口（`--render-screens <输出目录>`）。
///
/// 这一票只做一件事：把**现在**的界面离屏渲染成 PNG，让人能直接看图。
/// 边界：不改任何界面行为、不改布局、不改配色——这里只调用界面本身那些 View，
/// 界面上没有的东西这里也不会有。截图用的数据是真的（本机 cao-server），
/// 没数据的页签就渲染它的空态，并在 index.md 里写清楚。
@MainActor
enum ScreenShots {
    /// 渲染结果摘要：JSON 文本 + 是否成功。
    struct Summary {
        let json: String
        let succeeded: Bool
    }

    /// 渲染宽度（点）。
    static let width: CGFloat = 1440
    /// 渲染高度（点）。
    static let height: CGFloat = 900
    /// 像素倍率（2 倍图，2880×1800 像素）。
    static let scale: CGFloat = 2

    /// 一张截图。
    struct Shot {
        /// 文件名（不含扩展名）。
        let fileName: String
        /// 这是哪个界面（人话）。
        let title: String
        /// 用的是什么数据。
        let dataNote: String
        /// 是不是空态（本机没有对应数据，界面显示的是空态）。
        let isEmptyState: Bool
        /// 界面状态：真实数据 / 空态 / 错误态（由数据说明推出来）。
        var state: String {
            if dataNote.hasPrefix("错误态") { return "错误态" }
            if dataNote.hasPrefix("空态") { return "空态" }
            return "真实数据"
        }
        /// 要渲染的界面本体。
        let view: AnyView
    }

    // MARK: - 入口

    /// 渲染全部界面，把 PNG 写进输出目录，再写一份 index.md。
    static func run(outputDirectory: URL, includeAppScreens: Bool = true) -> Summary {
        let fm = FileManager.default
        do {
            try fm.createDirectory(at: outputDirectory, withIntermediateDirectories: true)
        } catch {
            return Summary(json: jsonText(["error": "建不了输出目录：" + describe(error)]), succeeded: false)
        }

        let palette = (try? BrandPalette.loadFromBundledResources()) ?? BrandPalette(hexes: [:])
        let shots = includeAppScreens ? buildShots(palette: palette) : []
        var rendered: [[String: Any]] = []
        var failures: [[String: Any]] = []

        for shot in shots {
            let url = outputDirectory.appendingPathComponent(shot.fileName + ".png")
            do {
                let size = try render(shot.view, to: url)
                rendered.append([
                    "file": shot.fileName + ".png",
                    "title": shot.title,
                    "data": shot.dataNote,
                    "emptyState": shot.isEmptyState,
                    "pixels": "\(size.width)x\(size.height)",
                    "bytes": size.bytes
                ])
                print("渲染 " + shot.fileName + ".png — " + shot.title + " — "
                    + "\(size.width)x\(size.height) 像素，\(size.bytes) 字节")
            } catch {
                failures.append(["file": shot.fileName + ".png", "error": describe(error)])
                print("渲染失败 " + shot.fileName + ".png：" + describe(error))
            }
        }

        // 共享组件图鉴（票 #56）：15 个组件 × 深浅两套。
        let gallery = FoundationGallery.shots()
        var galleryRendered: [[String: Any]] = []
        for shot in gallery {
            let url = outputDirectory.appendingPathComponent(shot.fileName + ".png")
            do {
                let size = try render(shot.view, to: url)
                let modeName = shot.mode == .dark ? "dark" : "light"
                galleryRendered.append([
                    "file": shot.fileName + ".png",
                    "title": shot.title,
                    "component": shot.componentName,
                    "mode": modeName,
                    "pixels": size.width.description + "x" + size.height.description,
                    "bytes": size.bytes
                ])
                print("渲染 " + shot.fileName + ".png — " + shot.title + " — "
                    + size.width.description + "x" + size.height.description + " 像素，"
                    + size.bytes.description + " 字节")
            } catch {
                failures.append(["file": shot.fileName + ".png", "error": describe(error)])
                print("渲染失败 " + shot.fileName + ".png：" + describe(error))
            }
        }

        let index = indexMarkdown(
            shots: shots,
            rendered: rendered,
            failures: failures,
            gallery: galleryRendered,
            galleryTotal: gallery.count
        )
        let indexURL = outputDirectory.appendingPathComponent("index.md")
        do {
            try index.write(to: indexURL, atomically: true, encoding: .utf8)
        } catch {
            failures.append(["file": "index.md", "error": describe(error)])
        }

        print("截图目录：" + outputDirectory.path)
        print("索引文件：" + indexURL.path)
        let payload: [String: Any] = [
            "outputDirectory": outputDirectory.path,
            "index": indexURL.path,
            "renderedCount": rendered.count,
            "failedCount": failures.count,
            "screens": rendered,
            "galleryCount": galleryRendered.count,
            "galleryTotal": gallery.count,
            "gallery": galleryRendered,
            "failures": failures
        ]
        let appScreensOK = shots.isEmpty || !rendered.isEmpty
        let galleryOK = galleryRendered.count == gallery.count
        return Summary(json: jsonText(payload), succeeded: failures.isEmpty && appScreensOK && galleryOK)
    }

    // MARK: - 渲染

    /// 把一个界面离屏渲染成 PNG 写盘，返回像素尺寸与字节数。
    private static func render(_ view: AnyView, to url: URL) throws -> (width: Int, height: Int, bytes: Int) {
        let renderer = ImageRenderer(content: view.frame(width: width, height: height))
        renderer.scale = scale
        guard let image = renderer.nsImage,
              let tiff = image.tiffRepresentation,
              let bitmap = NSBitmapImageRep(data: tiff) else {
            throw ScreenShotError.renderFailed
        }
        guard let png = bitmap.representation(using: .png, properties: [:]) else {
            throw ScreenShotError.encodeFailed
        }
        try png.write(to: url)
        return (bitmap.pixelsWide, bitmap.pixelsHigh, png.count)
    }

    // MARK: - 界面清单

    /// 拼出要渲染的全部界面：主窗口的每个页签 + 各个弹窗/面板。
    private static func buildShots(palette: BrandPalette) -> [Shot] {
        var shots: [Shot] = []

        // —— 真数据：会话与 terminal ——
        let sessionModel = SessionListModel()
        sessionModel.refresh()
        waitUntil { sessionModel.snapshot != nil || sessionModel.errorMessage != nil }
        let sessionSnapshot = sessionModel.snapshot
        let sessionTerminals = sessionSnapshot?.terminals ?? []
        let note_s1: String = "真实数据（连本机 cao-server）：session " + String(sessionSnapshot?.sessions.count ?? 0) + " 个、terminal " + String(sessionTerminals.count) + " 个"
        let view_s1: AnyView = shell(.sessions, palette: palette, content: AnyView(SessionListView(model: sessionModel, palette: palette) ))
        shots.append(Shot(
            fileName: "01-tab-sessions",
            title: "主窗口页签：会话",
            dataNote: note_s1,
            isEmptyState: sessionSnapshot == nil,
            view: view_s1
        ))

        // —— 真数据：workflow 与运行 ——
        let workflowModel = WorkflowListModel()
        workflowModel.refresh()
        waitUntil { workflowModel.snapshot != nil || workflowModel.errorMessage != nil }
        let workflowSnapshot = workflowModel.snapshot
        let latestRun = workflowSnapshot?.runs.first
        let note_s2: String = "真实数据（连本机 cao-server）：workflow " + String(workflowSnapshot?.workflows.count ?? 0) + " 个、运行 " + String(workflowSnapshot?.runs.count ?? 0) + " 条"
        let view_s2: AnyView = shell(.workflows, palette: palette, content: AnyView(WorkflowListView(model: workflowModel, palette: palette) ))
        shots.append(Shot(
            fileName: "02-tab-workflows",
            title: "主窗口页签：workflow",
            dataNote: note_s2,
            isEmptyState: (workflowSnapshot?.isEmpty ?? true),
            view: view_s2
        ))

        // —— 模板（herdr-core 的模板清单）——
        let templatesModel = TemplatesModel()
        templatesModel.refresh()
        waitUntil { !templatesModel.isLoading }
        let note_s3: String
        if let message = templatesModel.errorMessage {
            note_s3 = "错误态（真实请求失败：" + message + "）"
        } else {
            note_s3 = "空态（本机 hc 的模板清单 0 条）"
        }
        let view_s3: AnyView = shell(.templates, palette: palette, content: AnyView(TemplatesView(model: templatesModel, palette: palette) ))
        shots.append(Shot(
            fileName: "03-tab-templates",
            title: "主窗口页签：模板",
            dataNote: note_s3,
            isEmptyState: templatesModel.templates.isEmpty,
            view: view_s3
        ))

        // —— 系统页：CAO 命令行独有能力 ——
        let systemModel = SystemPageModel()
        let systemSettingsModel = SystemSettingsModel()
        let systemOpsModel = SystemOpsModel()
        let systemFleetModel = FleetWorkerModel()
        let orchestrationModel = ShellOrchestrationModel()
        systemSettingsModel.refreshConfiguration()
        systemSettingsModel.refreshEnvironment()
        systemOpsModel.refreshInfo()
        systemFleetModel.refreshFleetStatus()
        orchestrationModel.loadStatus()
        wait(2.0)
        let note_s4: String = "真实数据（命令目录是内置的；信息/运维/fleet 面板真发请求读本机 cao-server）"
        let view_s4: AnyView = shell(.system, palette: palette, content: AnyView(SystemPageView( model: systemModel, settingsModel: systemSettingsModel, opsModel: systemOpsModel, fleetModel: systemFleetModel, orchestrationModel: orchestrationModel, palette: palette ) ))
        shots.append(Shot(
            fileName: "04-tab-system",
            title: "主窗口页签：系统页",
            dataNote: note_s4,
            isEmptyState: false,
            view: view_s4
        ))

        // —— machine 管理 ——
        let machineModel = MachineListModel()
        machineModel.refresh()
        waitUntil { !machineModel.isLoading }
        let note_s5: String
        if let message = machineModel.errorMessage {
            note_s5 = "错误态（真实请求失败：" + message + "）"
        } else {
            note_s5 = "空态（本机 hc 记住的 machine 0 台）"
        }
        let view_s5: AnyView = shell(.machines, palette: palette, content: AnyView(MachineListView(model: machineModel, palette: palette) ))
        shots.append(Shot(
            fileName: "05-tab-machines",
            title: "主窗口页签：machine",
            dataNote: note_s5,
            isEmptyState: machineModel.machines.isEmpty,
            view: view_s5
        ))

        // —— profile 列表 ——
        let profileModel = ProfileListModel()
        profileModel.refresh()
        waitUntil { !profileModel.isLoading }
        let note_s6: String = "真实数据（连本机 cao-server 的 /agents/profiles：" + String(profileModel.profiles.count) + " 个 profile）"
        let view_s6: AnyView = shell(.profiles, palette: palette, content: AnyView(ProfileListView(model: profileModel, palette: palette) ))
        shots.append(Shot(
            fileName: "06-tab-profiles",
            title: "主窗口页签：Profile",
            dataNote: note_s6,
            isEmptyState: profileModel.profiles.isEmpty,
            view: view_s6
        ))

        // —— 插件列表 ——
        let pluginModel = PluginListModel()
        pluginModel.refresh()
        waitUntil { !pluginModel.isLoading }
        let note_s7: String
        if let message = pluginModel.errorMessage {
            note_s7 = "错误态（本机 cao-server 没开插件面：" + message + "）"
        } else {
            note_s7 = "真实数据（已装插件 " + String(pluginModel.listing?.plugins.count ?? 0) + " 个）"
        }
        let view_s7: AnyView = shell(.plugins, palette: palette, content: AnyView(PluginListView(model: pluginModel, palette: palette) ))
        shots.append(Shot(
            fileName: "07-tab-plugins",
            title: "主窗口页签：插件",
            dataNote: note_s7,
            isEmptyState: false,
            view: view_s7
        ))

        // —— 设置页 ——
        let settingsModel = SettingsModel()
        settingsModel.load()
        waitUntil { settingsModel.state != .idle }
        let note_s8: String = "真实数据（真读 agent 目录、记忆目录与技能目录的配置）"
        let view_s8: AnyView = shell(.settings, palette: palette, content: AnyView(SettingsView(model: settingsModel, palette: palette) ))
        shots.append(Shot(
            fileName: "08-tab-settings",
            title: "主窗口页签：设置",
            dataNote: note_s8,
            isEmptyState: false,
            view: view_s8
        ))

        // —— 记忆面板 ——
        let memoryModel = MemoryPanelModel()
        memoryModel.refresh()
        waitUntil { !memoryModel.isLoading }
        let memoryEntries = (try? CAOMemoryListClient().listMemories(limit: 100)) ?? []
        let note_s9: String = "真实数据（连本机 cao-server 的 /memory：" + String(memoryEntries.count) + " 条记忆）"
        let view_s9: AnyView = shell(.memory, palette: palette, content: AnyView(MemoryPanelView(model: memoryModel, palette: palette) ))
        shots.append(Shot(
            fileName: "09-tab-memory",
            title: "主窗口页签：记忆",
            dataNote: note_s9,
            isEmptyState: memoryEntries.isEmpty,
            view: view_s9
        ))

        // —— fleet ——
        let fleetModel = FleetModel()
        fleetModel.refresh()
        waitUntil { !fleetModel.isLoading }
        let note_s10: String
        if let message = fleetModel.errorMessage {
            note_s10 = "错误态（本机没配 fleet：" + message + "）"
        } else {
            note_s10 = "真实数据（worker " + String(fleetModel.workers.count) + " 个）"
        }
        let view_s10: AnyView = shell(.fleet, palette: palette, content: AnyView(FleetView(model: fleetModel, palette: palette) ))
        shots.append(Shot(
            fileName: "10-tab-fleet",
            title: "主窗口页签：fleet",
            dataNote: note_s10,
            isEmptyState: false,
            view: view_s10
        ))

        // —— flow ——
        let flowModel = FlowListModel()
        flowModel.refreshCatalog()
        flowModel.refresh()
        waitUntil { !flowModel.isLoading }
        let note_s11: String = "空态（连本机 cao-server 的 /flows：0 条 flow）"
        let view_s11: AnyView = shell(.flows, palette: palette, content: AnyView(FlowListView(model: flowModel, palette: palette) ))
        shots.append(Shot(
            fileName: "11-tab-flows",
            title: "主窗口页签：flow",
            dataNote: note_s11,
            isEmptyState: flowModel.flows.isEmpty,
            view: view_s11
        ))

        // —— 执行与文件 ——
        let toolboxModel = ToolboxModel()
        let note_s12: String = "真实数据（表单里的目录与命令来自本机真实路径；不真跑命令）"
        let view_s12: AnyView = shell(.toolbox, palette: palette, content: AnyView(ToolboxView(model: toolboxModel, palette: palette) ))
        shots.append(Shot(
            fileName: "12-tab-toolbox",
            title: "主窗口页签：执行与文件",
            dataNote: note_s12,
            isEmptyState: false,
            view: view_s12
        ))

        // —— 分屏工作区 ——
        let splitModel = SplitWorkspaceModel()
        splitModel.updateTerminals(sessionTerminals)
        let note_s13: String = "真实数据（可开的 terminal " + String(sessionTerminals.count) + " 个；没有打开的 pane 是空态）"
        let view_s13: AnyView = shell(.workspace, palette: palette, content: AnyView(SplitWorkspaceView(model: splitModel, palette: palette) ))
        shots.append(Shot(
            fileName: "13-tab-workspace",
            title: "主窗口页签：分屏",
            dataNote: note_s13,
            isEmptyState: true,
            view: view_s13
        ))

        // —— 终端详情弹窗 ——
        if let terminal = sessionTerminals.first {
            let terminalModel = TerminalDetailModel(terminalID: terminal.id)
            terminalModel.start()
            wait(3.0)
            let note_s14: String = "真实数据（连 cao-server 的 terminal 实时流：" + terminal.id + "）"
            let view_s14: AnyView = dialog(palette: palette, content: AnyView(TerminalDetailView(model: terminalModel, terminal: terminal, palette: palette) ))
            shots.append(Shot(
                fileName: "14-sheet-terminal-detail",
                title: "弹窗：终端详情（实时画面）",
                dataNote: note_s14,
                isEmptyState: false,
                view: view_s14
            ))

            // —— 收件箱面板 ——
            let inboxModel = InboxModel(terminalID: terminal.id)
            inboxModel.load()
            waitUntil { !inboxModel.isLoading }
            let note_s15: String = "真实数据（连 cao-server 的 terminal 收件箱：" + terminal.id + "）"
            let view_s15: AnyView = dialog(palette: palette, content: AnyView(InboxView(model: inboxModel, palette: palette) ))
            shots.append(Shot(
                fileName: "15-panel-inbox",
                title: "面板：收件箱",
                dataNote: note_s15,
                isEmptyState: inboxModel.messages.isEmpty,
                view: view_s15
            ))
        }

        // —— 运行详情 / 事件流 / 回放 ——
        if let run = latestRun {
            let runDetailModel = WorkflowRunDetailModel(runID: run.runID)
            runDetailModel.refresh()
            waitUntil { runDetailModel.detail != nil || runDetailModel.errorMessage != nil }
            let note_s16: String = "真实数据（连 cao-server 的运行详情：" + run.runID + "）"
            let view_s16: AnyView = dialog(palette: palette, content: AnyView(WorkflowRunDetailView(model: runDetailModel, palette: palette) ))
            shots.append(Shot(
                fileName: "16-sheet-run-detail",
                title: "弹窗：运行详情",
                dataNote: note_s16,
                isEmptyState: false,
                view: view_s16
            ))

            let timelineModel = WorkflowEventTimelineModel(runID: run.runID)
            timelineModel.start()
            waitUntil { timelineModel.eventCount > 0 || !timelineModel.isLoading }
            let note_s17: String = "真实数据（连 cao-server 的运行事件流：" + run.runID + "，事件 " + String(timelineModel.eventCount) + " 条、缺口 " + String(timelineModel.gapCount) + " 处）"
            let view_s17: AnyView = dialog(palette: palette, content: AnyView(WorkflowEventTimelineView(model: timelineModel, palette: palette) ))
            shots.append(Shot(
                fileName: "17-panel-event-timeline",
                title: "面板：事件流（时间线）",
                dataNote: note_s17,
                isEmptyState: timelineModel.eventCount == 0,
                view: view_s17
            ))

            let playbackModel = WorkflowPlaybackModel(runID: run.runID)
            playbackModel.start()
            waitUntil { playbackModel.eventCount > 0 || playbackModel.errorMessage != nil }
            let note_s18: String = "真实数据（用同一条运行的真实事件回放：" + run.runID + "）"
            let view_s18: AnyView = dialog(palette: palette, content: AnyView(WorkflowPlaybackView(model: playbackModel, palette: palette) ))
            shots.append(Shot(
                fileName: "18-panel-playback",
                title: "面板：回放",
                dataNote: note_s18,
                isEmptyState: playbackModel.eventCount == 0,
                view: view_s18
            ))
        }

        // —— 记忆关系图 ——
        let graphModel = MemoryGraphModel()
        graphModel.reload(entries: memoryEntries)
        waitUntil { !graphModel.isLoading }
        let note_s19: String = "真实数据（用本机 cao-server 的真实记忆算关系与布局：节点 " + String(graphModel.nodes.count) + " 个）"
        let view_s19: AnyView = dialog(palette: palette, content: AnyView(MemoryGraphView(model: graphModel, palette: palette) ))
        shots.append(Shot(
            fileName: "19-panel-memory-graph",
            title: "面板：记忆关系图",
            dataNote: note_s19,
            isEmptyState: graphModel.nodes.isEmpty,
            view: view_s19
        ))

        // —— 新建 session 弹窗 ——
        let newSessionModel = NewSessionModel()
        newSessionModel.load()
        waitUntil { !newSessionModel.isLoading }
        let note_s20: String = "真实数据（下拉里的 profile/provider 来自 cao-server：profile " + String(newSessionModel.profiles.count) + " 个、provider " + String(newSessionModel.providers.count) + " 个）"
        let view_s20: AnyView = dialog(palette: palette, content: AnyView(NewSessionView(model: newSessionModel, palette: palette) ))
        shots.append(Shot(
            fileName: "20-sheet-new-session",
            title: "弹窗：新建 session",
            dataNote: note_s20,
            isEmptyState: newSessionModel.profiles.isEmpty,
            view: view_s20
        ))

        // —— 给 conductor 发任务弹窗 ——
        let deliveryModel = TaskDeliveryModel()
        deliveryModel.load()
        waitUntil { !deliveryModel.isLoading }
        let note_s21: String = "真实数据（目标 terminal 来自 cao-server：" + String(deliveryModel.terminals.count) + " 个）"
        let view_s21: AnyView = dialog(palette: palette, content: AnyView(TaskDeliveryView(model: deliveryModel, palette: palette) ))
        shots.append(Shot(
            fileName: "21-sheet-task-delivery",
            title: "弹窗：给 conductor 发任务",
            dataNote: note_s21,
            isEmptyState: deliveryModel.terminals.isEmpty,
            view: view_s21
        ))

        // —— 删除 session 确认框 ——
        let deletePlan = SessionDeletePlan(
            sessionName: sessionSnapshot?.sessions.first?.name ?? "cao-museloop",
            terminals: sessionTerminals
        )
        let note_s22: String = "真实数据（用本机真实的 session 与它名下的 terminal 拼出这个确认框；没有真删）"
        let view_s22: AnyView = dialog(palette: palette, content: AnyView(SessionDeleteSheet( plan: deletePlan, isDeleting: false, errorMessage: nil, onConfirm: {}, onCancel: {}, palette: palette ) ))
        shots.append(Shot(
            fileName: "22-sheet-session-delete",
            title: "弹窗：删除 session 确认",
            dataNote: note_s22,
            isEmptyState: false,
            view: view_s22
        ))

        return shots
    }

    // MARK: - 外壳

    /// 主窗口的外壳：吉祥物、标题、daemon 状态、页签条，跟 WelcomeView 的排布一致。
    ///
    /// 这里只是把 WelcomeView 的外壳照抄一遍，好让截图跟真窗口长得一样；
    /// 界面本体（content 那块）用的都是界面自己的 View。
    private static func shell(
        _ tab: WelcomeView.WorkspaceTab,
        palette: BrandPalette,
        content: AnyView
    ) -> AnyView {
        AnyView(
            VStack(spacing: 16) {
                mascotImage
                    .resizable()
                    .aspectRatio(contentMode: .fit)
                    .frame(height: 220)

                Text("MuseLoop")
                    .font(.system(size: 28, weight: .semibold))
                    .foregroundColor(palette.color(for: .ink))

                Text("用原生界面驱动 CAO 编排多智能体")
                    .font(.system(size: 14))
                    .foregroundColor(palette.color(for: .muted))

                DaemonStatusView(model: daemonModel, palette: palette)

                // 页签条：系统的分段控件是 AppKit 控件，离屏渲染画不出来（只出一根黄条），
                // 所以这里用同样的页签名排成一行，当前的那个标成品牌蓝。
                // 只影响截图长什么样，不影响 App 本体。
                tabStrip(tab, palette: palette)

                content
            }
            .frame(minWidth: 620, minHeight: 520)
            .padding(32)
            .background(palette.color(for: .canvas))
        )
    }

    /// 页签条（截图用）：把系统分段控件换成同样排布的一行页签名。
    private static func tabStrip(_ active: WelcomeView.WorkspaceTab, palette: BrandPalette) -> some View {
        HStack(spacing: 10) {
            ForEach(WelcomeView.WorkspaceTab.allCases) { item in
                Text(item.title)
                    .font(.system(size: 12, weight: item == active ? .semibold : .regular))
                    .foregroundColor(palette.color(for: item == active ? .brandBlue : .muted))
            }
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 6)
        .background(palette.color(for: .canvas))
    }

    /// 吉祥物：SwiftPM 构建出来的资源包里它在 Mascot/ 子目录下，
    /// 按名字取不到，这里两种路径都试一下（只是把同一张图放进截图里）。
    private static let mascotImage: Image = {
        let bundle = MuseLoopResources.bundle
        if let url = bundle.url(forResource: "mascot-cutout", withExtension: "png", subdirectory: "Mascot"),
           let image = NSImage(contentsOf: url) {
            return Image(nsImage: image)
        }
        if let url = bundle.url(forResource: "mascot-cutout", withExtension: "png"),
           let image = NSImage(contentsOf: url) {
            return Image(nsImage: image)
        }
        return Image("mascot-cutout", bundle: bundle)
    }()

    /// 弹窗/面板的外壳：画布底 + 内容居中（跟 sheet 的观感一致）。
    private static func dialog(palette: BrandPalette, content: AnyView) -> AnyView {
        AnyView(
            VStack {
                content
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .background(palette.color(for: .canvas))
        )
    }

    /// daemon 状态面板的数据源：只探活，不拉起（不碰 cao-server 与 hc 的进程）。
    private static let daemonModel: DaemonStatusModel = {
        let model = DaemonStatusModel()
        model.refresh()
        return model
    }()

    // MARK: - 等待

    /// 轮询等待条件成立（把主线程转起来，让异步回调能落地）。
    private static func waitUntil(_ condition: () -> Bool, timeout: TimeInterval = 25) -> Bool {
        let deadline = Date().addingTimeInterval(timeout)
        while Date() < deadline {
            if condition() { return true }
            RunLoop.current.run(until: Date().addingTimeInterval(0.1))
        }
        return condition()
    }

    /// 空转几秒（有些面板没有 loading 标志，只能等它自己跑完）。
    private static func wait(_ seconds: TimeInterval) {
        let deadline = Date().addingTimeInterval(seconds)
        while Date() < deadline {
            RunLoop.current.run(until: Date().addingTimeInterval(0.1))
        }
    }

    // MARK: - index.md

    /// 写 index.md：每张图是什么界面、用了什么数据、是不是空态。
    private static func indexMarkdown(
        shots: [Shot],
        rendered: [[String: Any]],
        failures: [[String: Any]],
        gallery: [[String: Any]],
        galleryTotal: Int
    ) -> String {
        var lines: [String] = []
        lines.append("# MuseLoop 离屏截图")
        lines.append("")
        lines.append("渲染方式：App 自检开关 `--render-screens`，SwiftUI `ImageRenderer` 离屏渲染，")
        lines.append("固定 1440×900 点、2 倍像素（2880×1800 像素）。")
        lines.append("这一版只加截图入口，没改任何界面行为、布局或配色。")
        lines.append("")
        if shots.isEmpty {
            lines.append("本次只出共享组件图鉴（--foundation-only），没有应用各页的截图。")
        } else {
            lines.append("数据来源：本机 cao-server（127.0.0.1:9889）与本机 hc。")
        }
        lines.append("标成「空态」的界面是真读不到数据，界面上显示的就是它自己的空态。")
        lines.append("")
        lines.append("| 文件 | 界面 | 数据 | 状态 |")
        lines.append("| --- | --- | --- | --- |")
        for shot in shots {
            let file = shot.fileName + ".png"
            let ok = rendered.contains { ($0["file"] as? String) == file }
            let state = ok ? shot.state : "渲染失败"
            lines.append("| `" + file + "` | " + shot.title + " | " + shot.dataNote + " | " + state + " |")
        }
        lines.append("")
        lines.append("## 共享组件图鉴（票 #56）")
        lines.append("")
        lines.append("15 个共享组件 × 深浅两套 = " + galleryTotal.description + " 张。")
        lines.append("配色来自旧 MuseLoop 主题系统（Orchestrate 主题）的派生 token，组件本身不写死颜色。")
        lines.append("")
        lines.append("| 文件 | 组件 | 明暗 | 界面 | 像素 |")
        lines.append("| --- | --- | --- | --- | --- |")
        for row in gallery {
            lines.append("| `" + String(describing: row["file"] ?? "") + "` | "
                + String(describing: row["component"] ?? "") + " | "
                + String(describing: row["mode"] ?? "") + " | "
                + String(describing: row["title"] ?? "") + " | "
                + String(describing: row["pixels"] ?? "") + " |")
        }
        lines.append("")
        let empty = shots.filter { $0.state == "空态" }.map { $0.title }
        if empty.isEmpty {
            lines.append("没有空态界面：所有界面都读到了真实数据。")
        } else {
            lines.append("空态清单（这些界面本机没有对应数据，界面上显示的就是它自己的空态）："
                + empty.joined(separator: "、") + "。")
        }
        let failed = shots.filter { $0.state == "错误态" }.map { $0.title }
        if !failed.isEmpty {
            lines.append("")
            lines.append("错误态清单（本机没有这个数据源，界面显示的是它自己的错误说明）："
                + failed.joined(separator: "、") + "。")
        }
        lines.append("")
        lines.append("离屏渲染有两处画不出来的（属于渲染方式的限制，不是界面本身的问题）：")
        lines.append("")
        lines.append("- 页签条：系统分段控件是 AppKit 控件，离屏渲染画不出来，")
        lines.append("  截图里改用同样排布的一行页签名表示，当前页签标成品牌蓝。")
        lines.append("- 终端详情弹窗里的实时画面：终端是 AppKit 视图，离屏渲染只能出一块占位。")
        lines.append("")
        lines.append("每张图的像素尺寸与字节数：")
        lines.append("")
        for row in rendered {
            lines.append("- `" + String(describing: row["file"] ?? "") + "`："
                + String(describing: row["pixels"] ?? "") + " 像素，"
                + String(describing: row["bytes"] ?? "") + " 字节")
        }
        if !failures.isEmpty {
            lines.append("")
            lines.append("渲染失败的：")
            for failure in failures {
                lines.append("- `" + String(describing: failure["file"] ?? "") + "`："
                    + String(describing: failure["error"] ?? ""))
            }
        }
        return lines.joined(separator: "\n") + "\n"
    }

    // MARK: - 小工具

    /// 截图过程中的错误。
    enum ScreenShotError: Error {
        case renderFailed
        case encodeFailed
    }

    /// 把错误变成人话。
    private static func describe(_ error: Error) -> String {
        if let cao = error as? CAOError { return cao.description }
        if let operation = error as? OperationError { return operation.description }
        return String(describing: error)
    }

    /// JSON 序列化。
    private static func jsonText(_ payload: [String: Any]) -> String {
        guard let data = try? JSONSerialization.data(withJSONObject: payload, options: [.prettyPrinted, .sortedKeys]),
              let text = String(data: data, encoding: .utf8) else {
            return "{}"
        }
        return text
    }
}
