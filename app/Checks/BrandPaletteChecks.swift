import Foundation
import MuseLoopKit

/// 品牌配色检查：配色必须来自品牌素材包，不允许在代码里另写一套。
enum BrandPaletteChecks {
    static let brandTokensURL = RepositoryLayout.root
        .appendingPathComponent("brand/assets/mascot-tokens.json")

    static func run(_ runner: CheckRunner) {
        runner.check("品牌色从品牌素材包读出") {
            let palette = try BrandPalette.load(from: brandTokensURL)
            try requireEqual(palette.hex(for: .brandBlue), "#3659DD", "museloop-blue")
            try requireEqual(palette.hex(for: .ink), "#202338", "ink")
            try requireEqual(palette.hex(for: .muted), "#74798D", "muted")
            try requireEqual(palette.hex(for: .canvas), "#F7F8FC", "canvas")
            try requireEqual(palette.hex(for: .white), "#FFFFFF", "white")
        }

        runner.check("缺品牌色时报错，不静默兜底") {
            let tokens = BrandTokens(
                name: "broken",
                version: "1.0",
                brandColors: ["museloop-blue": "#3659DD"]
            )
            let data = try JSONEncoder().encode(tokens)
            do {
                _ = try BrandPalette.decode(data)
                throw CheckFailure("缺颜色时应该报错，但解码成功了")
            } catch let error as BrandPaletteError {
                guard case .missingBrandColor(let role) = error else {
                    throw CheckFailure("错误类型不对：" + String(describing: error))
                }
                // 报出来的必须是素材里真的没有的那个颜色，不能是已有颜色
                try require(
                    tokens.brandColors[role.rawValue] == nil,
                    "报出来的颜色在素材里明明有：" + role.rawValue
                )
            }
        }

        runner.check("打包进 App 的配色副本与品牌素材包逐字节一致") {
            let bundled = try RepositoryLayout.bundledBrandTokensURL()
            let original = try Data(contentsOf: brandTokensURL)
            let copy = try Data(contentsOf: bundled)
            try require(
                copy == original,
                "app/Sources/MuseLoopKit/Resources/mascot-tokens.json 与 brand/assets/mascot-tokens.json 不一致，跑 scripts/sync-brand-assets.sh"
            )
        }

        runner.check("App 运行时从打包资源里读到的是同一套配色") {
            let palette = try BrandPalette.loadFromBundledResources()
            try requireEqual(palette.hex(for: .brandBlue), "#3659DD", "museloop-blue")
        }
    }
}

/// 仓库里的路径约定：检查代码要能定位到仓库根目录。
enum RepositoryLayout {
    /// 仓库根目录。Checks 目录在 Sources 之外，靠编译期的源文件路径回溯定位。
    static let root = URL(fileURLWithPath: #filePath)
        .deletingLastPathComponent()   // Checks
        .deletingLastPathComponent()   // app
        .deletingLastPathComponent()   // 仓库根

    /// SwiftPM 包根目录（app/）。模块边界 lint 在这里找各模块的源码。
    static var appPackageRoot: URL { root.appendingPathComponent("app") }

    /// App 打包时使用的品牌素材副本位置。
    static func bundledBrandTokensURL() throws -> URL {
        let url = root.appendingPathComponent("app/Sources/MuseLoopKit/Resources/mascot-tokens.json")
        guard FileManager.default.fileExists(atPath: url.path) else {
            throw CheckFailure("缺少 " + url.path)
        }
        return url
    }
}
