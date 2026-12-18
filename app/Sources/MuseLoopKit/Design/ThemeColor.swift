import Foundation

/// 明暗偏好。`system` 表示跟随 macOS 的有效外观。
public enum AppearanceMode: String, CaseIterable, Sendable {
    /// 跟随系统外观。
    case system
    /// 强制浅色。
    case light
    /// 强制深色。
    case dark

    /// 解析后的实际明暗（`system` 已经替成具体值）。
    public var resolved: AppearanceMode {
        self == .system ? .dark : self
    }
}

/// 颜色数学。照搬旧 MuseLoop `packages/shared/theme/color.ts`：
/// 混色一律在 OKLab 空间做线性插值（sRGB 直接混会发灰）。
public enum ThemeColor {
    /// 把 `#rgb` / `#rrggbb` 解析成 0–1 的 sRGB 三元组。
    public static func parse(_ hex: String) -> (r: Double, g: Double, b: Double) {
        var value = hex.hasPrefix("#") ? String(hex.dropFirst()) : hex
        if value.count == 3 {
            value = value.map { String(repeating: $0, count: 2) }.joined()
        }
        let clipped = String(value.prefix(6))
        let intValue = UInt64(clipped, radix: 16) ?? 0
        return (
            Double((intValue >> 16) & 0xFF) / 255,
            Double((intValue >> 8) & 0xFF) / 255,
            Double(intValue & 0xFF) / 255
        )
    }

    /// 0–1 的 sRGB 三元组转成 `#rrggbb`。
    public static func toHex(_ r: Double, _ g: Double, _ b: Double) -> String {
        func channel(_ value: Double) -> String {
            let scaled = Int((min(1, max(0, value)) * 255).rounded())
            return String(format: "%02x", scaled)
        }
        return "#" + channel(r) + channel(g) + channel(b)
    }

    /// 在 OKLab 里从 `from` 往 `to` 走 `amount`（`amount` 是 `to` 的占比，0–1）。
    public static func mix(_ from: String, _ to: String, _ amount: Double) -> String {
        let a = rgbToOklab([parse(from).r, parse(from).g, parse(from).b])
        let b = rgbToOklab([parse(to).r, parse(to).g, parse(to).b])
        let mixed = oklabToRgb([0, 1, 2].map { a[$0] + (b[$0] - a[$0]) * amount })
        return toHex(mixed[0], mixed[1], mixed[2])
    }

    /// 给 hex 颜色追加 alpha 通道（`#rrggbb` 变成 `#rrggbbaa`）。
    public static func withAlpha(_ hex: String, _ alpha: Double) -> String {
        let rgb = parse(hex)
        let base = toHex(rgb.r, rgb.g, rgb.b)
        let value = Int((min(1, max(0, alpha)) * 255).rounded())
        return base + String(format: "%02x", value)
    }

    /// WCAG 相对亮度。
    public static func relativeLuminance(_ hex: String) -> Double {
        let (r, g, b) = parse(hex)
        return 0.2126 * toLinear(r) + 0.7152 * toLinear(g) + 0.0722 * toLinear(b)
    }

    /// 两个不透明颜色之间的 WCAG 2 对比度。
    public static func contrastRatio(_ a: String, _ b: String) -> Double {
        let values = [relativeLuminance(a), relativeLuminance(b)].sorted(by: >)
        return (values[0] + 0.05) / (values[1] + 0.05)
    }

    /// OKLab 亮度（0–1），用来判断深底还是浅底。
    public static func lightness(_ hex: String) -> Double {
        rgbToOklab([parse(hex).r, parse(hex).g, parse(hex).b])[0]
    }

    /// 两个颜色在 OKLab 里的感知距离（0 = 相同）。
    public static func distance(_ a: String, _ b: String) -> Double {
        let x = rgbToOklab([parse(a).r, parse(a).g, parse(a).b])
        let y = rgbToOklab([parse(b).r, parse(b).g, parse(b).b])
        let delta = [0, 1, 2].map { x[$0] - y[$0] }
        return (delta[0] * delta[0] + delta[1] * delta[1] + delta[2] * delta[2]).squareRoot()
    }

    // MARK: - 内部数学

    private static func toLinear(_ c: Double) -> Double {
        c <= 0.04045 ? c / 12.92 : pow((c + 0.055) / 1.055, 2.4)
    }

    private static func fromLinear(_ c: Double) -> Double {
        c <= 0.0031308 ? c * 12.92 : 1.055 * pow(c, 1 / 2.4) - 0.055
    }

    /// 立方根（负数也要正确，Swift 的 `pow` 对负底数返回 NaN）。
    private static func cbrt(_ x: Double) -> Double {
        if x < 0 { -pow(-x, 1.0 / 3.0) } else { pow(x, 1.0 / 3.0) }
    }

    private static func rgbToOklab(_ rgb: [Double]) -> [Double] {
        let r = toLinear(rgb[0]), g = toLinear(rgb[1]), b = toLinear(rgb[2])
        let l = cbrt(0.4122214708 * r + 0.5363325363 * g + 0.0514459929 * b)
        let m = cbrt(0.2119034982 * r + 0.6806995451 * g + 0.1073969566 * b)
        let s = cbrt(0.0883024619 * r + 0.2817188376 * g + 0.6299787005 * b)
        return [
            0.2104542553 * l + 0.7936177850 * m - 0.0040720468 * s,
            1.9779984951 * l - 2.4285922050 * m + 0.4505937099 * s,
            0.0259040371 * l + 0.7827717662 * m - 0.8086757662 * s
        ]
    }

    private static func oklabToRgb(_ lab: [Double]) -> [Double] {
        let l = pow(lab[0] + 0.3963377774 * lab[1] + 0.2158037573 * lab[2], 3)
        let m = pow(lab[0] - 0.1055613458 * lab[1] - 0.0638541728 * lab[2], 3)
        let s = pow(lab[0] - 0.0894841775 * lab[1] - 1.2914855480 * lab[2], 3)
        return [
            fromLinear(4.0767416621 * l - 3.3077115913 * m + 0.2309699292 * s),
            fromLinear(-1.2684380046 * l + 2.6097574011 * m - 0.3413193965 * s),
            fromLinear(-0.0041960863 * l - 0.7034186147 * m + 1.7076147010 * s)
        ]
    }
}
