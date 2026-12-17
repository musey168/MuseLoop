import Foundation
import SwiftUI

/// 品牌素材包 `brand/assets/mascot-tokens.json` 的可解码视图。
/// 只取界面真正需要的字段，其余字段（角色描述、尺寸表）保持宽容解析。
public struct BrandTokens: Codable, Equatable {
    public let name: String
    public let version: String
    public let brandColors: [String: String]

    public init(name: String, version: String, brandColors: [String: String]) {
        self.name = name
        self.version = version
        self.brandColors = brandColors
    }

    private enum CodingKeys: String, CodingKey {
        case name
        case version
        case brandColors = "brandColors"
    }
}

/// 品牌色角色：与素材包 `brandColors` 里的键一一对应。
public enum BrandColorRole: String, CaseIterable {
    case brandBlue = "museloop-blue"
    case ink = "ink"
    case muted = "muted"
    case canvas = "canvas"
    case white = "white"
}

/// 品牌配色加载失败的原因。缺色必须报错，不允许静默兜底成别的颜色。
public enum BrandPaletteError: Error, Equatable {
    case unreadableFile(url: URL, underlying: String)
    case invalidTokens(String)
    case missingBrandColor(BrandColorRole)
    case invalidHex(role: BrandColorRole, value: String)
}

/// 界面用的品牌配色。值来自品牌素材包，运行时读取，不在代码里写死。
public struct BrandPalette: Equatable {
    private var hexes: [BrandColorRole: String]

    public init(hexes: [BrandColorRole: String]) {
        self.hexes = hexes
    }

    /// 从品牌素材包文件读取配色。
    public static func load(from url: URL) throws -> BrandPalette {
        let data: Data
        do {
            data = try Data(contentsOf: url)
        } catch {
            throw BrandPaletteError.unreadableFile(url: url, underlying: error.localizedDescription)
        }
        return try decode(data)
    }

    /// 从 App 打包进 Resources 的素材包副本读取配色。
    public static func loadFromBundledResources() throws -> BrandPalette {
        guard let url = Bundle.module.url(forResource: "mascot-tokens", withExtension: "json") else {
            throw BrandPaletteError.invalidTokens("打包资源里找不到 mascot-tokens.json")
        }
        return try load(from: url)
    }

    /// 解析素材包内容。缺任何一个品牌色都报错，避免界面里出现来路不明的颜色。
    public static func decode(_ data: Data) throws -> BrandPalette {
        let tokens: BrandTokens
        do {
            tokens = try JSONDecoder().decode(BrandTokens.self, from: data)
        } catch {
            throw BrandPaletteError.invalidTokens(error.localizedDescription)
        }

        var hexes: [BrandColorRole: String] = [:]
        for role in BrandColorRole.allCases {
            guard let raw = tokens.brandColors[role.rawValue] else {
                throw BrandPaletteError.missingBrandColor(role)
            }
            let normalized = raw.trimmingCharacters(in: .whitespacesAndNewlines).uppercased()
            guard normalized.count == 7, normalized.hasPrefix("#"),
                  normalized.dropFirst().allSatisfy({ $0.isHexDigit }) else {
                throw BrandPaletteError.invalidHex(role: role, value: raw)
            }
            hexes[role] = normalized
        }
        return BrandPalette(hexes: hexes)
    }

    /// 品牌色的十六进制字面量，例如 `#3659DD`。
    public func hex(for role: BrandColorRole) -> String {
        hexes[role] ?? "#000000"
    }

    /// 品牌色对应的 SwiftUI 颜色。
    public func color(for role: BrandColorRole) -> Color {
        Color(hex: hex(for: role))
    }
}

public extension Color {
    /// 用 `#RRGGBB` 构造颜色。
    init(hex: String) {
        let cleaned = hex.hasPrefix("#") ? String(hex.dropFirst()) : hex
        var value: UInt64 = 0
        Scanner(string: cleaned).scanHexInt64(&value)
        self.init(
            .sRGB,
            red: Double((value >> 16) & 0xFF) / 255,
            green: Double((value >> 8) & 0xFF) / 255,
            blue: Double(value & 0xFF) / 255,
            opacity: 1
        )
    }
}
