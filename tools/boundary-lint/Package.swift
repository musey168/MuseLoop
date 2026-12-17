// swift-tools-version:6.0
import PackageDescription

// 独立的工具包：模块边界 lint 不依赖 app 包能编译。
// 因为循环依赖本身会让 app 包编译失败，lint 必须能在编译失败时照样报出循环。
let package = Package(
    name: "BoundaryLint",
    platforms: [
        .macOS("13.4")
    ],
    products: [
        .executable(name: "boundary-lint", targets: ["BoundaryLint"])
    ],
    targets: [
        .executableTarget(
            name: "BoundaryLint",
            path: "Sources/BoundaryLint"
        )
    ],
    swiftLanguageModes: [.v5]
)
