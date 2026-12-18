import AppKit
import Foundation
import MuseLoopKit
import SwiftUI

/// 票 #56：设计底座（主题系统 + 共享组件 + 离屏渲染入口）的检查。
///
/// 跑的是真产物：主题目录与派生 token 对照旧版生成的参考文件，
/// 共享组件离屏渲染成位图逐像素看，没有 mock。
enum DesignFoundationChecks {
    /// 设计系统源码目录。
    static let designDirectory = RepositoryLayout.appPackageRoot
        .appendingPathComponent("Sources/MuseLoopKit/Design")

    /// token 的「出处」文件：这些文件里允许出现调色板原值。
    static let tokenSourceFiles: Set<String> = [
        "ThemePalette.swift",
        "ThemeColor.swift",
        "ThemeTokens.swift",
        "DesignTokens.swift",
    ]

    static func run(_ runner: CheckRunner) {
        themeCatalogChecks(runner)
        tokenDerivationChecks(runner)
        shapeAndTypographyChecks(runner)
        stateVocabularyChecks(runner)
        preferenceChecks(runner)
        componentSourceChecks(runner)
        impeccableGateChecks(runner)
        offscreenRenderChecks(runner)
    }

    // MARK: - 主题目录

    private static func themeCatalogChecks(_ runner: CheckRunner) {
        runner.check("主题目录：20 个命名主题，每个都有深浅两套调色板") {
            try require(ThemeCatalog.themes.count == 20, "主题数量是 \(ThemeCatalog.themes.count)，期望 20")
            let ids = ThemeCatalog.themes.map { $0.id }
            try require(Set(ids).count == 20, "主题 id 有重复")
            for theme in ThemeCatalog.themes {
                try require(!theme.label.isEmpty, "主题 \(theme.id) 没有标签")
                try require(theme.dark != theme.light, "主题 \(theme.id) 的深浅两套调色板相同")
            }
            try require(ThemeCatalog.defaultThemeID == "orchestrate", "默认主题不是 orchestrate")
            try require(ThemeCatalog.theme(id: "orchestrate") != nil, "找不到 orchestrate")
            try require(ThemeCatalog.theme(id: "不存在的") == nil, "不存在的 id 不该返回主题")
        }

        runner.check("主题目录：调色板 14 个角色齐全且是合法 hex") {
            let roles = ["bg", "sidebar", "panel", "element", "text", "muted", "accent",
                         "red", "orange", "yellow", "green", "blue", "purple", "cyan"]
            for theme in ThemeCatalog.themes {
                for (mode, palette) in [("dark", theme.dark), ("light", theme.light)] {
                    for role in roles {
                        let value: String
                        switch role {
                        case "bg": value = palette.bg
                        case "sidebar": value = palette.sidebar
                        case "panel": value = palette.panel
                        case "element": value = palette.element
                        case "text": value = palette.text
                        case "muted": value = palette.muted
                        case "accent": value = palette.accent
                        case "red": value = palette.red
                        case "orange": value = palette.orange
                        case "yellow": value = palette.yellow
                        case "green": value = palette.green
                        case "blue": value = palette.blue
                        case "purple": value = palette.purple
                        default: value = palette.cyan
                        }
                        try require(isHexColor(value), "\(theme.id)/\(mode) 的 \(role) 不是合法 hex：\(value)")
                    }
                }
            }
        }
    }

    // MARK: - 派生 token

    private static func tokenDerivationChecks(_ runner: CheckRunner) {
        runner.check("派生 token：与旧版 theme-tokens.ts 逐 token 一致（20 主题 × 深浅两套）") {
            let reference = try loadReferenceTokens()
            try require(reference.count == 20, "参考文件里有 \(reference.count) 个主题")
            for theme in ThemeCatalog.themes {
                guard let modes = reference[theme.id] else {
                    throw CheckFailure("参考文件里没有主题 \(theme.id)")
                }
                for (mode, palette) in [("dark", theme.dark), ("light", theme.light)] {
                    let tokens = ThemeTokens.derive(
                        palette: palette,
                        mode: mode == "dark" ? .dark : .light,
                        themeID: theme.id
                    )
                    guard let expected = modes[mode] else {
                        throw CheckFailure("参考文件里没有 \(theme.id)/\(mode)")
                    }
                    for (name, value) in expected {
                        let actual = tokens.all[name] ?? "<缺>"
                        try require(
                            actual.lowercased() == value.lowercased(),
                            "\(theme.id)/\(mode) 的 \(name)：实际 \(actual)，旧版是 \(value)"
                        )
                    }
                }
            }
        }

        runner.check("派生 token：shadcn 基座 / 侧栏 / 图表 / 品牌 / 状态色 / 终端 ANSI 槽齐全") {
            let required = [
                "--background", "--foreground", "--card", "--card-foreground", "--popover",
                "--popover-foreground", "--primary", "--primary-foreground", "--secondary",
                "--secondary-foreground", "--muted", "--muted-foreground", "--accent",
                "--accent-foreground", "--destructive", "--destructive-foreground", "--border",
                "--input", "--ring",
                "--chart-1", "--chart-2", "--chart-3", "--chart-4", "--chart-5",
                "--sidebar", "--sidebar-foreground", "--sidebar-primary", "--sidebar-primary-foreground",
                "--sidebar-accent", "--sidebar-accent-foreground", "--sidebar-ring",
                "--color-text-passive", "--color-brand-logo", "--color-brand-logo-bright",
                "--color-brand-logo-foreground", "--color-text-markdown-link",
                "--color-text-markdown-link-hover",
                "--color-status-working", "--color-status-needs-you", "--color-status-validating",
                "--color-status-in-review", "--color-status-ready", "--color-status-merged",
                "--color-term-black", "--color-term-red", "--color-term-green", "--color-term-yellow",
                "--color-term-blue", "--color-term-magenta", "--color-term-cyan", "--color-term-white",
                "--color-term-bright-black", "--color-term-bright-red", "--color-term-bright-green",
                "--color-term-bright-yellow", "--color-term-bright-blue", "--color-term-bright-magenta",
                "--color-term-bright-cyan", "--color-term-bright-white",
                "--color-term-selection-dark", "--color-term-selection-light",
                "--color-term-selection-inactive", "--color-term-selection-inactive-light",
            ]
            for theme in ThemeCatalog.themes {
                for (mode, palette) in [("dark", theme.dark), ("light", theme.light)] {
                    let tokens = ThemeTokens.derive(
                        palette: palette,
                        mode: mode == "dark" ? .dark : .light,
                        themeID: theme.id
                    )
                    for name in required {
                        try require(tokens.all[name] != nil, "\(theme.id)/\(mode) 少了 token \(name)")
                    }
                }
            }
        }

        runner.check("派生 token：primary 缺省时取 accent；破坏色固定不随主题变") {
            for theme in ThemeCatalog.themes {
                for (mode, palette) in [("dark", theme.dark), ("light", theme.light)] {
                    let tokens = ThemeTokens.derive(
                        palette: palette,
                        mode: mode == "dark" ? .dark : .light,
                        themeID: theme.id
                    )
                    if palette.primary == nil {
                        try require(tokens.primary == palette.accent, "\(theme.id)/\(mode) 的 primary 没有回落到 accent")
                    } else {
                        try require(tokens.primary == palette.primary, "\(theme.id)/\(mode) 的 primary 没用调色板原值")
                    }
                    try require(tokens.destructive == "#fb4934", "破坏色被改了")
                }
            }
        }
    }

    // MARK: - 形状与排版

    private static func shapeAndTypographyChecks(_ runner: CheckRunner) {
        runner.check("形状 token：圆角六档、控件高度 28/32、间距 4px 基数") {
            try require(DesignTokens.Radius.radius == 10, "radius 不是 10")
            try require(DesignTokens.Radius.radiusMd == 8, "radius-md 不是 8")
            try require(DesignTokens.Radius.radiusControl == 10, "radius-control 不是 10")
            try require(DesignTokens.Radius.radiusOverlayRow == 8, "radius-overlay-row 不是 8")
            try require(DesignTokens.Radius.radiusOverlay == 13, "radius-overlay 不是 13")
            try require(DesignTokens.Radius.radiusDialog == 14, "radius-dialog 不是 14")
            try require(DesignTokens.Radius.all.count == 6, "圆角档数不是六档")
            try require(Set(DesignTokens.Radius.all).count == 4, "圆角档位的取值不是 {8, 10, 13, 14}")
            try require(DesignTokens.ControlSize.md == 28, "行内控件高度不是 28")
            try require(DesignTokens.ControlSize.form == 32, "表单控件高度不是 32")
            let spacing = [
                DesignTokens.Spacing.s1, DesignTokens.Spacing.s2, DesignTokens.Spacing.s3,
                DesignTokens.Spacing.s4, DesignTokens.Spacing.s5, DesignTokens.Spacing.s6,
                DesignTokens.Spacing.s8, DesignTokens.Spacing.s10, DesignTokens.Spacing.s12,
            ]
            for value in spacing {
                try require(value.truncatingRemainder(dividingBy: 4) == 0, "间距 \(value) 不是 4 的倍数")
            }
            try require(DesignTokens.LineHeight.listRow == 40, "列表行高不是 40")
            try require(DesignTokens.LineHeight.listRowDouble == 52, "双行列表行高不是 52")
        }

        runner.check("排版 token：字号十档不小于 11px，正文字距 -0.5px，等宽字只给代码邻接信息") {
            let sizes = DesignTokens.Typography.allFontSizes
            try require(Set(sizes).count <= 10, "字号种类超过十种")
            try require((sizes.min() ?? 99) >= 11, "有小于 11px 的字号")
            try require(DesignTokens.Typography.bodyTracking == -0.5, "正文字距不是 -0.5px")
            try require(DesignTokens.Typography.microTracking == 0.2, "分区标签字距不是 0.2px")
            try require(DesignTokens.Typography.Style.mono.isMonospaced, "mono 不是等宽")
            try require(DesignTokens.Typography.Style.monoSmall.isMonospaced, "mono-sm 不是等宽")
            try require(!DesignTokens.Typography.Style.body.isMonospaced, "正文不该用等宽")
            try require(DesignTokens.Typography.tracking(.mono) == 0, "等宽字不该加负字距")
        }
    }

    // MARK: - 状态词表

    private static func stateVocabularyChecks(_ runner: CheckRunner) {
        runner.check("状态词表：固定六态，每态有文案与独立颜色") {
            try require(SessionState.allCases.count == 6, "状态不是六态")
            let labels = SessionState.allCases.map { $0.label }
            try require(Set(labels).count == 6, "状态文案有重复")
            for state in SessionState.allCases {
                try require(!state.label.isEmpty, "\(state.rawValue) 没有文案")
            }
            let tokens = ThemeTokens.derive(
                palette: ThemeCatalog.defaultTheme.dark,
                mode: .dark,
                themeID: ThemeCatalog.defaultThemeID
            )
            let colors = SessionState.allCases.map { $0.colorHex(in: tokens) }
            try require(Set(colors).count == 6, "状态色有重复：\(colors)")
            try require(SessionState.failed.colorHex(in: tokens) == tokens.destructive, "失败态不是危险色")
            try require(SessionState.idle.colorHex(in: tokens) == tokens.mutedForeground, "空闲态不是灰字色")
            try require(SessionState.waitingForYou.colorHex(in: tokens) == tokens.statusWorking, "等你态不是蓝色 token")
            try require(SessionState.readyToReview.colorHex(in: tokens) == tokens.statusReady, "待你看态不是绿色 token")
            try require(SessionState.running.colorHex(in: tokens) == tokens.statusNeedsYou, "运行中态不是橙色 token")
            try require(SessionState.background.colorHex(in: tokens) == tokens.statusMerged, "后台态不是紫色 token")
        }
    }

    // MARK: - 主题偏好

    private static func preferenceChecks(_ runner: CheckRunner) {
        runner.check("主题偏好：跟随系统 / 浅色 / 深色与主题 id 都被记住") {
            let suiteName = "MuseLoopChecks.design-\(UUID().uuidString)"
            guard let defaults = UserDefaults(suiteName: suiteName) else {
                throw CheckFailure("建不了测试用的 UserDefaults")
            }
            defer { defaults.removePersistentDomain(forName: suiteName) }

            let store = ThemeStore(defaults: defaults)
            try require(store.appearancePreference == .system, "默认不是跟随系统")
            try require(store.themeID == ThemeCatalog.defaultThemeID, "默认主题不是 orchestrate")

            store.setAppearance(.light)
            try require(
                defaults.string(forKey: ThemeStore.appearanceStorageKey) == "light",
                "明暗偏好没写进 \(ThemeStore.appearanceStorageKey)"
            )
            try require(store.resolvedAppearance == .light, "显式浅色没有生效")

            store.setAppearance(.dark)
            try require(store.resolvedAppearance == .dark, "显式深色没有生效")
            store.setAppearance(.system)
            try require(store.resolvedAppearance == store.systemAppearance, "跟随系统没有按系统外观解析")

            try require(store.setTheme(id: "nord"), "换到 nord 失败")
            try require(defaults.string(forKey: ThemeStore.themeStyleStorageKey) == "nord", "主题 id 没写进 \(ThemeStore.themeStyleStorageKey)")
            try require(store.theme.id == "nord", "主题没换过去")

            let reloaded = ThemeStore(defaults: defaults)
            try require(reloaded.themeID == "nord", "主题 id 没被记住")
            try require(reloaded.appearancePreference == .system, "明暗偏好没被记住")
        }

        runner.check("主题偏好：未知主题 id 不静默兜底成别的配色") {
            let suiteName = "MuseLoopChecks.design-\(UUID().uuidString)"
            guard let defaults = UserDefaults(suiteName: suiteName) else {
                throw CheckFailure("建不了测试用的 UserDefaults")
            }
            defer { defaults.removePersistentDomain(forName: suiteName) }
            let store = ThemeStore(defaults: defaults)
            try require(!store.setTheme(id: "不存在的主题"), "不存在的 id 不该被接受")
            try require(store.themeID == ThemeCatalog.defaultThemeID, "主题被静默换掉了")
            try require(store.theme.id == ThemeCatalog.defaultThemeID, "主题定义被静默换掉了")
        }

        runner.check("主题偏好：跟随系统时读的是 macOS 的有效外观") {
            let appearance = ThemeStore.currentSystemAppearance()
            try require(appearance == .light || appearance == .dark, "系统外观不是浅色也不是深色")
            let accent = ThemeStore.systemAccentHex()
            try require(isHexColor(accent), "系统强调色不是合法 hex：\(accent)")
        }
    }

    // MARK: - 共享组件源码

    private static func componentSourceChecks(_ runner: CheckRunner) {
        runner.check("共享组件：15 个组件只有一处实现（面板不得自造同类组件）") {
            try require(SharedComponentCatalog.count == 15, "共享组件数量是 \(SharedComponentCatalog.count)，期望 15")
            try require(Set(SharedComponentCatalog.components).count == 15, "共享组件名字有重复")
            let files = try allSwiftFiles(in: RepositoryLayout.appPackageRoot.appendingPathComponent("Sources"))
            var sources: [String: String] = [:]
            for file in files {
                sources[file.lastPathComponent] = try read(file)
            }
            for name in SharedComponentCatalog.components {
                let pattern = "public struct \(name)\\b|public enum \(name)\\b"
                var count = 0
                for (_, text) in sources {
                    count += text.matches(of: pattern).count
                }
                try require(count == 1, "组件 \(name) 在整个 app/Sources 里出现了 \(count) 次")
            }
        }

        runner.check("共享组件：界面代码里没有写死的颜色") {
            let files = try componentSourceFiles()
            let hexPattern = "#[0-9a-fA-F]{6,8}\\b"
            let namedPattern = "Color\\.(white|black|red|orange|yellow|green|blue|purple|pink|gray|cyan|mint|brown)\\b"
            let literalPattern = "Color\\((red|white|hue|brightness):"
            for file in files {
                let text = try read(file)
                for (index, line) in text.split(separator: "\n", omittingEmptySubsequences: false).enumerated() {
                    let code = stripComments(String(line))
                    if code.isEmpty { continue }
                    try require(!code.matches(of: hexPattern).isEmpty == false, "\(file.lastPathComponent):\(index + 1) 写了死的颜色值：\(code.trimmingCharacters(in: .whitespaces))")
                    try require(!code.matches(of: namedPattern).isEmpty == false, "\(file.lastPathComponent):\(index + 1) 用了颜色名：\(code.trimmingCharacters(in: .whitespaces))")
                    try require(!code.matches(of: literalPattern).isEmpty == false, "\(file.lastPathComponent):\(index + 1) 用了颜色构造器：\(code.trimmingCharacters(in: .whitespaces))")
                }
            }
        }
    }

    // MARK: - Impeccable 门禁

    private static func impeccableGateChecks(_ runner: CheckRunner) {
        runner.check("Impeccable 门禁：装饰网格线 / 硬偏移阴影 / 粗边框 / 侧边彩色竖条") {
            let files = try componentSourceFiles()
            for file in files {
                let text = try read(file)
                let lines = text.split(separator: "\n", omittingEmptySubsequences: false)
                for (index, line) in lines.enumerated() {
                    let code = stripComments(String(line))
                    guard !code.isEmpty else { continue }
                    let where_ = "\(file.lastPathComponent):\(index + 1)"
                    try require(!code.contains("Divider("), "\(where_) 有装饰网格线")
                    try require(!code.contains("Gradient"), "\(where_) 用了渐变")
                    try require(!code.contains("lineLimit(0)"), "\(where_) 没有限制行数（文本会被压住）")
                    try require(!code.contains(".clipped()"), "\(where_) 用了 clipped（文本会被压住）")
                    if code.contains(".shadow(") {
                        let radius = code.matches(of: "radius: ([0-9]+)").first.flatMap { Int($0.groups[1]) } ?? 0
                        try require(radius >= 8, "\(where_) 用了硬偏移阴影（没有模糊）")
                    }
                    for match in code.matches(of: "lineWidth: ([0-9]+)") {
                        try require(Int(match.groups[1])! <= 2, "\(where_) 用了粗边框（\(match.groups[1])px）")
                    }
                    for match in code.matches(of: "\\.font\\(\\.system\\(size: ([0-9]+)") {
                        try require(Int(match.groups[1])! >= 12, "\(where_) 用了极小字号（\(match.groups[1])px）")
                    }
                    if code.contains("Rectangle()") && code.contains("tokens.status") {
                        throw CheckFailure("\(where_) 有侧边彩色竖条")
                    }
                    if code.contains("Rectangle()") && code.contains("tokens.destructive") {
                        throw CheckFailure("\(where_) 有侧边彩色竖条")
                    }
                }
            }
        }

        runner.check("Impeccable 门禁：圆角只用旧版 token 的档位") {
            let files = try componentSourceFiles()
            for file in files {
                let text = try read(file)
                for (index, line) in text.split(separator: "\n", omittingEmptySubsequences: false).enumerated() {
                    let code = stripComments(String(line))
                    guard !code.isEmpty else { continue }
                    for match in code.matches(of: "cornerRadius: ([0-9]+)") {
                        let value = Int(match.groups[1])!
                        // 9999 是胶囊档（徽章与状态胶囊），其余圆角必须走 token。
                        try require(value == 9999, "\(file.lastPathComponent):\(index + 1) 自造了圆角 \(value)px")
                    }
                }
            }
        }

        runner.check("一屏只允许一个彩色主操作：主按钮只有一处") {
            // 彩色主色只允许出现在主按钮实现与徽章（徽章是计数，不是操作）。
            let allowedTypes = ["DesignButtonCore", "Badge"]
            let files = try componentSourceFiles().filter { $0.lastPathComponent.hasPrefix("SharedComponents") }
            var counts: [String: Int] = [:]
            for file in files {
                let text = try read(file)
                var currentType = "<文件顶层>"
                for line in text.split(separator: "\n", omittingEmptySubsequences: false) {
                    let code = stripComments(String(line))
                    if let match = code.matches(of: "struct ([A-Za-z]+)").first {
                        currentType = match.groups[1]
                    }
                    guard code.contains("tokens.primary") else { continue }
                    counts[currentType, default: 0] += 1
                }
            }
            for (type, count) in counts {
                try require(allowedTypes.contains(type), "\(type) 用了彩色主色（主操作只能有一个）")
                if type == "DesignButtonCore" {
                    try require(count >= 1, "主按钮实现里没有用彩色主色")
                }
            }
            try require((counts["DesignButtonCore"] ?? 0) >= 1, "找不到主按钮实现")
        }

        runner.check("Impeccable 门禁：卡片不是幽灵卡片，也不贴边") {
            let files = try componentSourceFiles()
            guard let cardFile = files.first(where: { $0.lastPathComponent == "SharedComponents.swift" }) else {
                throw CheckFailure("找不到共享组件文件")
            }
            let text = try read(cardFile)
            guard let cardStart = text.range(of: "public struct Card") else {
                throw CheckFailure("找不到 Card")
            }
            let rest = text[cardStart.lowerBound...]
            let end = rest.range(of: "public struct StatusPill")?.lowerBound ?? rest.endIndex
            let body = String(rest[..<end])
            try require(body.contains(".background("), "卡片没有底色（幽灵卡片）")
            try require(body.contains("strokeBorder("), "卡片没有发丝线边框（幽灵卡片）")
            try require(body.contains("padding(DesignTokens.Spacing.s4)"), "卡片内边距不是 16px（贴边）")
            try require(body.contains("DesignTokens.Radius.radius"), "卡片圆角不是 radius 档")
        }
    }

    // MARK: - 离屏渲染

    private static func offscreenRenderChecks(_ runner: CheckRunner) {
        runner.check("离屏渲染：15 个组件 × 深浅两套都能出图（非空、关键元素存在）") {
            let shots = FoundationGallery.shots()
            try require(shots.count == 30, "图鉴有 \(shots.count) 张，期望 30（15 个组件 × 深浅两套）")
            let names = Set(shots.map { $0.componentName })
            try require(names.count == 15, "图鉴覆盖了 \(names.count) 个组件")
            for shot in shots {
                guard let image = DesignRenderer.render(
                    shot.view,
                    size: CGSize(width: 640, height: 400),
                    scale: 1
                ) else {
                    throw CheckFailure("\(shot.fileName) 渲染不出来")
                }
                guard let summary = DesignRenderer.summarize(image) else {
                    throw CheckFailure("\(shot.fileName) 读不出像素")
                }
                try require(summary.opaquePixelCount > 1000, "\(shot.fileName) 是空图（不透明像素 \(summary.opaquePixelCount)）")
                try require(summary.distinctColorCount >= 3, "\(shot.fileName) 只有一种颜色，没画出来")
                if let key = shot.keyColorHex {
                    try require(
                        summary.contains(colorHex: key),
                        "\(shot.fileName) 里找不到关键元素颜色 \(key)（真的画出来了吗）"
                    )
                }
            }
        }

        runner.check("离屏渲染：深浅两套像素不一样（换主题整体换色）") {
            let shots = FoundationGallery.shots()
            try require(shots.count == 30, "图鉴有 \(shots.count) 张，期望 30")
            var byComponent: [String: [AppearanceMode: DesignShot]] = [:]
            for shot in shots {
                byComponent[shot.componentName, default: [:]][shot.mode] = shot
            }
            for (component, pair) in byComponent {
                guard let dark = pair[.dark], let light = pair[.light] else {
                    throw CheckFailure("\(component) 少了深色或浅色那张图")
                }
                guard let darkImage = DesignRenderer.render(dark.view, size: CGSize(width: 320, height: 200), scale: 1),
                      let lightImage = DesignRenderer.render(light.view, size: CGSize(width: 320, height: 200), scale: 1),
                      let darkSummary = DesignRenderer.summarize(darkImage),
                      let lightSummary = DesignRenderer.summarize(lightImage) else {
                    throw CheckFailure("\(component) 的深浅两套渲染不出来")
                }
                try require(
                    darkSummary.dominantColorHex != lightSummary.dominantColorHex,
                    "\(component) 的深浅两套主色一样（\(darkSummary.dominantColorHex)），说明换主题没生效"
                )
            }
        }
    }

    // MARK: - 小工具

    /// 参考 token 文件（由旧版主题源码生成，脚本见 scripts/theme-token-reference.mjs）。
    static func referenceTokensURL() -> URL {
        RepositoryLayout.appPackageRoot.appendingPathComponent("Fixtures/theme/theme-tokens-reference.json")
    }

    /// 读参考 token：主题 id → 明暗 → token 名 → 值。
    static func loadReferenceTokens() throws -> [String: [String: [String: String]]] {
        let url = referenceTokensURL()
        guard FileManager.default.fileExists(atPath: url.path) else {
            throw CheckFailure("缺少参考 token 文件 " + url.path)
        }
        let data = try Data(contentsOf: url)
        guard let raw = try JSONSerialization.jsonObject(with: data) as? [String: Any] else {
            throw CheckFailure("参考 token 文件不是 JSON 对象")
        }
        var output: [String: [String: [String: String]]] = [:]
        for (themeID, value) in raw {
            guard let modes = value as? [String: Any] else { continue }
            var modeMap: [String: [String: String]] = [:]
            for (mode, tokens) in modes {
                guard mode == "dark" || mode == "light" else { continue }
                guard let map = tokens as? [String: String] else { continue }
                modeMap[mode] = map
            }
            output[themeID] = modeMap
        }
        return output
    }

    /// 是不是合法的 `#rrggbb` / `#rrggbbaa`。
    static func isHexColor(_ value: String) -> Bool {
        guard value.hasPrefix("#") else { return false }
        let body = String(value.dropFirst())
        guard body.count == 6 || body.count == 8 else { return false }
        return body.allSatisfy { $0.isHexDigit }
    }

    /// 设计系统里的「组件代码」文件（token 出处文件除外）。
    static func componentSourceFiles() throws -> [URL] {
        try allSwiftFiles(in: designDirectory).filter { !tokenSourceFiles.contains($0.lastPathComponent) }
    }

    /// 目录下的全部 Swift 文件。
    static func allSwiftFiles(in directory: URL) throws -> [URL] {
        guard FileManager.default.fileExists(atPath: directory.path) else {
            throw CheckFailure("目录不存在：" + directory.path)
        }
        var files: [URL] = []
        let enumerator = FileManager.default.enumerator(atPath: directory.path)
        while let relative = enumerator?.nextObject() as? String {
            if relative.hasSuffix(".swift") {
                files.append(directory.appendingPathComponent(relative))
            }
        }
        return files.sorted { $0.path < $1.path }
    }

    /// 读文件。
    static func read(_ url: URL) throws -> String {
        try String(contentsOf: url, encoding: .utf8)
    }

    /// 去掉行内注释（只做粗略处理：注释行与 `//` 之后的部分）。
    static func stripComments(_ line: String) -> String {
        let trimmed = line.trimmingCharacters(in: .whitespaces)
        if trimmed.hasPrefix("//") { return "" }
        guard let range = line.range(of: "//") else { return line }
        return String(line[..<range.lowerBound])
    }
}

/// 正则匹配结果。
struct RegexMatch {
    /// 整个匹配。
    let full: String
    /// 捕获组（1 是第一个组）。
    let groups: [String]
}

extension String {
    /// 正则匹配（`\b` 这类转义在 Swift 字符串里要写双反斜杠）。
    func matches(of pattern: String) -> [RegexMatch] {
        guard let regex = try? NSRegularExpression(pattern: pattern) else { return [] }
        let range = NSRange(startIndex..<endIndex, in: self)
        return regex.matches(in: self, range: range).map { result in
            let full = substring(in: result.range)
            // groups[0] 是整个匹配，groups[1] 是第一个捕获组（与正则习惯一致）。
            let groups = (0..<result.numberOfRanges).map { index in
                let groupRange = result.range(at: index)
                return groupRange.location == NSNotFound ? "" : substring(in: groupRange)
            }
            return RegexMatch(full: full, groups: groups)
        }
    }

    /// 取子串。
    private func substring(in range: NSRange) -> String {
        guard let swiftRange = Range(range, in: self) else { return "" }
        return String(self[swiftRange])
    }
}
