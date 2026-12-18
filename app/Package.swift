// swift-tools-version:6.0
import PackageDescription

let package = Package(
    name: "MuseLoop",
    // 票 #81：本地化资源的默认语言。目录的 key 是英文原文，默认语言就是 en。
    defaultLocalization: "en",
    platforms: [
        .macOS("13.4")
    ],
    products: [
        .executable(name: "MuseLoop", targets: ["MuseLoop"]),
        .library(name: "MuseLoopKit", targets: ["MuseLoopKit"])
    ],
    dependencies: [
        // 终端渲染：SwiftTerm 1.99.6（票 #7 实测选定，参照快照绑定此版本）。
        .package(url: "https://github.com/migueldeicaza/SwiftTerm", exact: "1.99.6")
    ],
    targets: [
        // 纯逻辑层：品牌配色、素材读取、应用元信息。放在库 target 里，
        // 这样测试可以依赖它，而不必依赖可执行 target。
        .target(
            name: "MuseLoopKit",
            dependencies: [
                .product(name: "SwiftTerm", package: "SwiftTerm")
            ],
            resources: [
                .copy("Resources"),
                // 票 #81：Apple 的 String Catalog（.xcstrings）。process 才会把它编成
                // 各语言的 .lproj/Localizable.strings，copy 只是原样打包。
                .process("Localization")
            ]
        ),
        // App 本体：SwiftUI 界面。
        .executableTarget(
            name: "MuseLoop",
            dependencies: [
                "MuseLoopKit",
                .product(name: "SwiftTerm", package: "SwiftTerm")
            ]
        ),
        // 检查跑在自带的轻量 runner 上：本机只有 Command Line Tools，
        // 没有 XCTest 框架，swift-testing 在这套环境里也发现不到用例。
        .executableTarget(
            name: "MuseLoopChecks",
            dependencies: [
                "MuseLoopKit",
                // 票 #17：终端流性能基线要用真渲染器（SwiftTerm 头less）测
                // 「输入到画面」的延迟与渲染侧的内存，跟 App 走同一条渲染路径。
                .product(name: "SwiftTerm", package: "SwiftTerm")
            ],
            path: "Checks",
            // 票 #81：豁免表是检查运行时从源码树读的，不是编译产物。
            exclude: ["LocalizationAllowlist.txt"]
        )
    ],
    swiftLanguageModes: [.v5]
)
