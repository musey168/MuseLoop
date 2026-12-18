import AppKit
import MuseLoopKit

/// 品牌素材加载器。
///
/// 旧 MuseLoop 的吉祥物只有一张图（`brand/mascot-cutout.png`），打进 Kit 的资源包后
/// 落在 `Resources/Mascot/` 子目录里——`Image("mascot-cutout", bundle:)` 按名字在根上找，
/// 取不到（现状体检第 1 条）。这里按子目录取，取不到就返回 nil，界面退回 SF Symbol。
enum BrandArt {
    /// 吉祥物（透明底，唯一姿势）。
    static func mascot() -> NSImage? {
        let bundle = MuseLoopResources.bundle
        for subdirectory in ["Resources/Mascot", "Mascot"] {
            if let url = bundle.url(
                forResource: "mascot-cutout",
                withExtension: "png",
                subdirectory: subdirectory
            ), let image = NSImage(contentsOf: url) {
                return image
            }
        }
        return nil
    }
}
