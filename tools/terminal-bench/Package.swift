// swift-tools-version: 6.2
import PackageDescription

// 票 #7 的实测台：把真实终端流分别喂给 SwiftTerm（参照实现）与
// MuseLoopKit 里的最土纯文本渲染器，量两者的画面一致度与吞吐。
// 这是一个开发期工具包，不是 App 的依赖：App 本身不引入 SwiftTerm。
let package = Package(
    name: "TerminalBench",
    platforms: [
        .macOS("13.4")
    ],
    dependencies: [
        // 同一份被测代码放在 App 包里，实测台直接依赖它，避免两份实现。
        .package(path: "../../app"),
        // 参照实现：终端渲染库本体，用来当"替换前"的基准。
        .package(url: "https://github.com/migueldeicaza/SwiftTerm", from: "1.99.6")
    ],
    targets: [
        .executableTarget(
            name: "TerminalBench",
            dependencies: [
                .product(name: "MuseLoopKit", package: "app"),
                .product(name: "SwiftTerm", package: "SwiftTerm")
            ]
        )
    ],
    swiftLanguageModes: [.v6]
)
