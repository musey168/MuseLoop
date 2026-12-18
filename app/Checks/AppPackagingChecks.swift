import Foundation

/// 打包检查：真的跑打包脚本，真的检查 .app 产物。
/// 不 mock、不桩：脚本失败就是失败，签名不对就是不对。
enum AppPackagingChecks {
    static func run(_ runner: CheckRunner) {
        let root = RepositoryLayout.root
        let script = root.appendingPathComponent("scripts/package-app.sh")
        let workDir = FileManager.default.temporaryDirectory
            .appendingPathComponent("museloop-package-check-" + String(ProcessInfo.processInfo.processIdentifier))
        let outputDir = workDir.appendingPathComponent("dist")
        try? FileManager.default.createDirectory(at: outputDir, withIntermediateDirectories: true)

        runner.check("打包脚本能产出 .app") {
            let configuration = ProcessInfo.processInfo.environment["MUSELOOP_CHECK_CONFIGURATION"] ?? "release"
            let result = try Shell.run(
                script.path,
                arguments: ["--output-dir", outputDir.path, "--configuration", configuration],
                workingDirectory: root
            )
            try require(
                result.exitCode == 0,
                "打包脚本退出码 \(result.exitCode)：\(result.stderr)"
            )
        }

        let appBundle = outputDir.appendingPathComponent("MuseLoop.app")

        runner.check("Info.plist 里是完整的 App 信息") {
            let plist = appBundle.appendingPathComponent("Contents/Info.plist")
            try require(FileManager.default.fileExists(atPath: plist.path), "缺少 Info.plist")
            let values = try Shell.plistValues(plist)
            func value(_ key: String) -> String { values[key] as? String ?? "" }
            try requireEqual(value("CFBundleIdentifier"), "com.musey.museloop", "CFBundleIdentifier")
            try requireEqual(value("CFBundleName"), "MuseLoop", "CFBundleName")
            try requireEqual(value("CFBundleExecutable"), "MuseLoop", "CFBundleExecutable")
            try requireEqual(value("CFBundlePackageType"), "APPL", "CFBundlePackageType")
            try requireEqual(value("CFBundleIconFile"), "AppIcon", "CFBundleIconFile")
            try requireEqual(value("LSMinimumSystemVersion"), "13.4", "LSMinimumSystemVersion")
            try requireEqual(value("CFBundleShortVersionString"), "0.1.0", "CFBundleShortVersionString")
            try requireEqual((values["NSHighResolutionCapable"] as? Bool == true ? "true" : ""), "true", "NSHighResolutionCapable")
        }

        runner.check("可执行文件在 Contents/MacOS 下且最低支持 macOS 13.4") {
            let binary = appBundle.appendingPathComponent("Contents/MacOS/MuseLoop")
            try require(FileManager.default.fileExists(atPath: binary.path), "缺少 Contents/MacOS/MuseLoop")
            let loadCommands = try Shell.run("/usr/bin/otool", arguments: ["-l", binary.path], workingDirectory: root)
            try require(loadCommands.exitCode == 0, "otool -l 失败")
            let minos = try Shell.minimumOSVersion(loadCommands.stdout)
            try requireEqual(minos, "13.4", "二进制最低系统版本")
        }

        runner.check("打包后的 App 自带 cao-server 与 hc") {
            let binDir = appBundle.appendingPathComponent("Contents/Resources/bin")
            for name in ["cao-server", "hc"] {
                let binary = binDir.appendingPathComponent(name)
                try require(FileManager.default.fileExists(atPath: binary.path), "App 里缺少自带的 \(name)")
                try require(FileManager.default.isExecutableFile(atPath: binary.path), "自带的 \(name) 不可执行")
            }
            // 自带的 hc 真的能跑起来（不是摆在那儿的文件）
            let version = try Shell.run(binDir.appendingPathComponent("hc").path, arguments: ["--version"], workingDirectory: root)
            try require(version.exitCode == 0, "自带的 hc 跑不起来：\(version.stderr)")
            try require(version.stdout.contains("hc "), "自带的 hc 版本输出不对：\(version.stdout)")
        }

        runner.check("应用图标来自品牌素材包") {
            let icns = appBundle.appendingPathComponent("Contents/Resources/AppIcon.icns")
            try require(FileManager.default.fileExists(atPath: icns.path), "缺少 AppIcon.icns")
            try require(try Shell.isICNS(icns), "AppIcon.icns 不是合法的 icns 文件")
            // 把 icns 解回 1024 图，与品牌素材逐像素比对，确认图标不是随便凑的
            let extracted = workDir.appendingPathComponent("extracted.iconset")
            let iconutil = try Shell.run("/usr/bin/iconutil", arguments: ["-c", "iconset", icns.path, "-o", extracted.path], workingDirectory: root)
            try require(iconutil.exitCode == 0, "iconutil 解包失败：\(iconutil.stderr)")
            let icon1024 = extracted.appendingPathComponent("icon_512x512@2x.png")
            try require(FileManager.default.fileExists(atPath: icon1024.path), "解包里没有 1024 图")
            let brandIcon = root.appendingPathComponent("brand/assets/icons/museloop-app-icon-1024.png")
            try require(
                try Shell.samePixels(icon1024, brandIcon),
                "打包出来的图标和 brand/assets/icons/museloop-app-icon-1024.png 像素不一致"
            )
        }

        runner.check("吉祥物素材打进 App 且与品牌素材一致") {
            let mascot = appBundle.appendingPathComponent("Contents/Resources/MuseLoop_MuseLoopKit.bundle/Resources/Mascot/mascot-cutout.png")
            try require(FileManager.default.fileExists(atPath: mascot.path), "缺少吉祥物素材")
            let brandMascot = root.appendingPathComponent("brand/mascot-cutout.png")
            let mascotData = try Data(contentsOf: mascot)
            let brandData = try Data(contentsOf: brandMascot)
            try require(mascotData == brandData, "App 里的吉祥物与 brand/mascot-cutout.png 不一致")
        }

        runner.check("ad-hoc 签名有效") {
            let signature = try Shell.run("/usr/bin/codesign", arguments: ["-dv", "--verbose=2", appBundle.path], workingDirectory: root)
            try require(signature.stdout.contains("Signature=adhoc") || signature.stderr.contains("Signature=adhoc"), "不是 ad-hoc 签名：\(signature.stdout)\(signature.stderr)")
            let verify = try Shell.run("/usr/bin/codesign", arguments: ["--verify", "--strict", "--deep", appBundle.path], workingDirectory: root)
            try require(verify.exitCode == 0, "codesign --verify 失败：\(verify.stderr)")
        }

        runner.check("App 自检输出与 Info.plist 一致") {
            let binary = appBundle.appendingPathComponent("Contents/MacOS/MuseLoop")
            let selfCheck = try Shell.run(binary.path, arguments: ["--self-check"], workingDirectory: root)
            try require(selfCheck.exitCode == 0, "自检退出码 \(selfCheck.exitCode)：\(selfCheck.stderr)")
            let report = try Shell.jsonObject(selfCheck.stdout)
            try requireEqual(report["bundleIdentifier"] as? String ?? "", "com.musey.museloop", "自检里的 bundleIdentifier")
            try requireEqual(report["shortVersion"] as? String ?? "", "0.1.0", "自检里的版本")
            try requireEqual(report["minimumSystemVersion"] as? String ?? "", "13.4", "自检里的最低系统版本")
            let colors = report["brandColors"] as? [String: String] ?? [:]
            try requireEqual(colors["museloop-blue"] ?? "", "#3659DD", "自检里的品牌色")
        }

        runner.check("产物可溯源：Info.plist 里有 commit 与构建时间，--version 与之一致") {
            let plist = appBundle.appendingPathComponent("Contents/Info.plist")
            let values = try Shell.plistValues(plist)
            let commit = values["MUSELOOPGitCommit"] as? String ?? ""
            let buildTime = values["MUSELOOPBuildTime"] as? String ?? ""
            try require(
                commit.range(of: #"^[0-9a-f]{40}$"#, options: .regularExpression) != nil,
                "Info.plist 里的 commit 不是 40 位十六进制：" + commit
            )
            try require(!buildTime.isEmpty, "Info.plist 里没有构建时间（MUSELOOPBuildTime）")
            // App 自己报出来的溯源信息必须跟 Info.plist 一致。
            let binary = appBundle.appendingPathComponent("Contents/MacOS/MuseLoop")
            let version = try Shell.run(binary.path, arguments: ["--version"], workingDirectory: root)
            try require(version.exitCode == 0, "--version 退出码 " + String(version.exitCode) + "：" + version.stderr)
            try require(version.stdout.contains(commit), "--version 里没有 commit " + commit + "：" + version.stdout)
            try require(version.stdout.contains(buildTime), "--version 里没有构建时间 " + buildTime + "：" + version.stdout)
        }

        runner.check("自动更新：Sparkle.framework 已嵌入，App 自检能报出更新通道状态") {
            let framework = appBundle.appendingPathComponent("Contents/Frameworks/Sparkle.framework/Versions/Current/Sparkle")
            try require(
                FileManager.default.fileExists(atPath: framework.path),
                "App 里没有 Sparkle.framework（打包脚本没复制进去？）"
            )
            let binary = appBundle.appendingPathComponent("Contents/MacOS/MuseLoop")
            let report = try Shell.run(binary.path, arguments: ["--updater-check"], workingDirectory: root)
            try require(report.exitCode == 0, "--updater-check 退出码 " + String(report.exitCode) + "：" + report.stderr)
            let json = try Shell.jsonObject(report.stdout)
            try require(
                (json["frameworkEmbedded"] as? Bool ?? false) == true,
                "App 自检说 Sparkle.framework 没嵌进去：" + report.stdout
            )
            try require(
                (json["hasPublicKey"] as? Bool ?? false) == true,
                "Info.plist 里没有 SUPublicEDKey，Sparkle 2 会拒绝更新：" + report.stdout
            )
        }

        // 同机并行跑多个 worktree 的检查时，各家打的 .app 用同一个 bundle id，
        // macOS 会把后启动的那个当成重复实例，窗口就不会开出来（实测 windowCount=0）。
        // 窗口自检前把这份打包产物换成一次性 bundle id 并重签，避开这层冲突。
        try? useUniqueBundleIdentifier(appBundle)

        runner.check("打包后的 App 启动后真的开出窗口，且主窗口标题是 MuseLoop") {
            let binary = appBundle.appendingPathComponent("Contents/MacOS/MuseLoop")
            let windowCheck = try Shell.run(binary.path, arguments: ["--window-check"], workingDirectory: root)
            try require(
                windowCheck.exitCode == 0,
                "窗口自检退出码 " + String(windowCheck.exitCode) + "：" + windowCheck.stdout + windowCheck.stderr
            )
            let report = try Shell.jsonObject(windowCheck.stdout)
            // 断言的是主窗口（SwiftUI 场景 id 是 main），不是「某个叫 MuseLoop 的窗口」：
            // 菜单栏状态项的窗口也在列表里，只看标题会把状态栏窗口当成主窗口。
            try requireEqual(report["mainWindowTitle"] as? String ?? "", "MuseLoop", "主窗口标题")
            try require((report["titleOk"] as? Bool ?? false), "主窗口标题断言没通过：" + windowCheck.stdout)
            try requireEqual(report["windowIdentifier"] as? String ?? "", "main", "主窗口标识")
        }

        try? FileManager.default.removeItem(at: workDir)
    }

    /// 把打包产物的 bundle id 换成一次性 id，并重新 ad-hoc 签名。
    /// 正式 App 的 id 由 app/packaging/Info.plist 决定，这里只动检查用的这份拷贝。
    private static func useUniqueBundleIdentifier(_ appBundle: URL) throws {
        let plist = appBundle.appendingPathComponent("Contents/Info.plist")
        let unique = "com.musey.museloop.checks.\(ProcessInfo.processInfo.processIdentifier)"
        let set = try Shell.run(
            "/usr/libexec/PlistBuddy",
            arguments: ["-c", "Set :CFBundleIdentifier \(unique)", plist.path],
            workingDirectory: RepositoryLayout.root
        )
        try require(set.exitCode == 0, "改 bundle id 失败：\(set.stderr)")
        let sign = try Shell.run(
            "/usr/bin/codesign",
            arguments: ["--force", "--sign", "-", "--timestamp=none", "--deep", appBundle.path],
            workingDirectory: RepositoryLayout.root
        )
        try require(sign.exitCode == 0, "重签失败：\(sign.stderr)")
    }
}
