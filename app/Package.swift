// swift-tools-version:6.0
import PackageDescription

let package = Package(
    name: "MuseLoop",
    platforms: [
        .macOS("13.4")
    ],
    products: [
        .executable(name: "MuseLoop", targets: ["MuseLoop"])
    ],
    targets: [
        // 品牌配色、素材读取、应用元信息、崩溃兜底与日志。
        .target(
            name: "MuseLoopKit",
            resources: [
                .copy("Resources")
            ]
        ),
        // App 本体：原生外壳（左侧导航）+ WKWebView 承载 CAO 界面 + 自带后端的启动与生命周期。
        .executableTarget(
            name: "MuseLoop",
            dependencies: ["MuseLoopKit"]
        )
    ],
    swiftLanguageModes: [.v5]
)
