// swift-tools-version:6.0
import PackageDescription

let package = Package(
    name: "MuseLoop",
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
                .copy("Resources")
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
            dependencies: ["MuseLoopKit"],
            path: "Checks"
        )
    ],
    swiftLanguageModes: [.v5]
)
