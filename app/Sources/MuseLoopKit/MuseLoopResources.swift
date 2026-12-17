import Foundation

/// 打包进 App 的品牌素材资源包。
public enum MuseLoopResources {
    /// SwiftPM 生成的资源 bundle。放进 .app 后由 Bundle.module 定位。
    public static var bundle: Bundle { .module }
}
