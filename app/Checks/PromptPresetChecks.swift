import Foundation
import MuseLoopKit

/// 票 #38 的检查：提示词预设。
///
/// 跑的是真东西：真的 App 状态文件 + 真的 UserDefaults 镜像（隔离的一份，
/// 不动用户自己的状态），不 mock 存储。
///
/// 三条验收标准对应的检查：
/// - 预设能存进 App 状态并读回来（能填进任务输入框的前提）；
/// - 预设可增删；
/// - 填进去的内容不被改写（多行、引号、中文逐字节相同）。
///
/// 夹具自己建自己删：目录名与 suite 名都带进程号。
struct PromptPresetChecks {
    /// 造一份隔离的 App 状态（文件 + UserDefaults 镜像），跑完删掉。
    struct Fixture {
        /// 状态存储。
        var store: AppStateStore
        /// 预设存取。
        var presets: PromptPresetStore
        /// 临时目录（跑完删）。
        var directory: URL
        /// UserDefaults suite 名（跑完删）。
        var suiteName: String

        /// 删掉夹具。
        func cleanup() {
            try? FileManager.default.removeItem(at: directory)
            UserDefaults.standard.removePersistentDomain(forName: suiteName)
        }
    }

    /// 跑一遍。
    static func run(_ runner: CheckRunner) {
        let fixture = makeFixture()
        defer { fixture.cleanup() }

        // 验收标准：内容不被改写。
        runner.check("提示词预设：存进 App 状态再读回来，内容逐字节原样") {
            let text = Self.sampleText
            guard let preset = fixture.presets.save(label: "多行中文", text: text) else {
                throw CheckFailure("预设存不进去")
            }
            let reloaded = fixture.store.promptPresets()
            try requireEqual(reloaded.count, 1, "App 状态里的预设条数")
            let stored = reloaded[0]
            try requireEqual(stored.text, text, "读回来的预设文字")
            try requireEqual(stored.text.utf8.count, text.utf8.count, "读回来的预设文字字节数")
            try requireEqual(stored.label, "多行中文", "预设名字")
            try requireEqual(stored.id, preset.id, "预设标识")
            print("      · 存回 App 状态的预设与原文逐字节相同（" + String(text.utf8.count) + " 字节）")
        }

        // 验收标准：预设可增。
        runner.check("提示词预设：可以新增（同名覆盖）") {
            try requireEqual(fixture.presets.load().count, 1, "起点条数")
            fixture.presets.save(label: "第二条", text: "第二条的内容")
            try requireEqual(fixture.presets.load().count, 2, "新增后的条数")
            // 同名覆盖：条数不变，文字换成新的。
            fixture.presets.save(label: "第二条", text: "第二条的内容（改过）")
            let list = fixture.presets.load()
            try requireEqual(list.count, 2, "同名覆盖后的条数")
            let same = list.filter { $0.label == "第二条" }
            try requireEqual(same.count, 1, "同名预设的条数")
            try requireEqual(same[0].text, "第二条的内容（改过）", "同名覆盖后的文字")
            print("      · 预设能新增，同名覆盖后条数不变")
        }

        // 验收标准：预设可删。
        runner.check("提示词预设：可以删除（App 状态里也跟着没了）") {
            let list = fixture.presets.load()
            guard let target = list.first(where: { $0.label == "第二条" }) else {
                throw CheckFailure("列表里没有「第二条」预设")
            }
            try require(fixture.presets.delete(id: target.id), "删除没有生效")
            try requireEqual(fixture.presets.load().count, 1, "删除后的条数")
            try require(
                fixture.store.promptPresets().allSatisfy { $0.id != target.id },
                "App 状态里还留着删掉的预设"
            )
            // 删不存在的预设不算成功。
            try require(!fixture.presets.delete(id: "根本没有这条"), "删不存在的预设却报告成功")
            print("      · 预设能删除，App 状态里同步没了")
        }

        // 空名字 / 空文字不存：不能塞一堆没用的预设进去。
        runner.check("提示词预设：空名字与空文字都不存") {
            try require(fixture.presets.save(label: "  ", text: "有文字") == nil, "空名字竟然存进去了")
            try require(fixture.presets.save(label: "有名字", text: "   \n  ") == nil, "空文字竟然存进去了")
            try requireEqual(fixture.presets.load().count, 1, "空预设不该改变条数")
        }

        // 老版本的状态文件没有这个字段，读的时候不能崩，也不能凭空造出预设。
        runner.check("提示词预设：老版本的状态文件照常读") {
            let legacy = #"{"windowFrame":null,"selectedTab":null,"recentSessionName":null,"recentTerminal":null,"readInboxMessageIDs":null}"#
            let data = legacy.data(using: .utf8)!
            let state = try JSONDecoder().decode(AppState.self, from: data)
            try requireEqual(state.promptPresetList.count, 0, "老状态里的预设条数")
        }
    }

    /// 一段「难搞」的任务原文：多行、双引号、中文、符号与结尾空白。
    static let sampleText = """
    第一行：请读一下 README
    第二行：带 "双引号" 和 '单引号'
    第三行：中文标点，括号（）与反斜杠 \\(escaped)
    第四行：符号 & < > | $ # @ %
    末行带空格
    """

    /// 造一份隔离的 App 状态：临时目录 + 临时 UserDefaults suite，名字带进程号。
    private static func makeFixture() -> Fixture {
        let pid = ProcessInfo.processInfo.processIdentifier
        let directory = URL(fileURLWithPath: NSTemporaryDirectory())
            .appendingPathComponent("museloop-prompt-presets-\(pid)", isDirectory: true)
        try? FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        let fileURL = directory.appendingPathComponent(AppStateStore.fileName)
        let suiteName = "museloop.checks.promptpresets.\(pid)"
        let defaults = UserDefaults(suiteName: suiteName) ?? .standard
        let store = AppStateStore(fileURL: fileURL, defaults: defaults)
        return Fixture(
            store: store,
            presets: PromptPresetStore(stateStore: store),
            directory: directory,
            suiteName: suiteName
        )
    }
}
