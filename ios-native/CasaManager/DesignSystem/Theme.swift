import SwiftUI
import UIKit

/// Bảng màu, khoảng cách, bo góc – bám theo bản web (tím TPBank #5B2D90, xanh tăng, đỏ giảm).
enum Theme {
    // MARK: Màu
    static let brand = Color(hex: 0x5B2D90)
    static let brandLight = Color(hex: 0xB79BDB)
    /// Nền nhạt của thương hiệu (chip, ô thống kê).
    static let brandSoft = Color(light: 0xEFE7F8, dark: 0x2C2140)
    /// Chữ màu thương hiệu, đọc được ở cả nền sáng lẫn tối.
    static let brandText = Color(light: 0x5B2D90, dark: 0xC7A8EE)
    static let up = Color(light: 0x15803D, dark: 0x4ADE80)
    static let upSoft = Color(light: 0xE7F6EC, dark: 0x14301F)
    static let down = Color(light: 0xDC2626, dark: 0xF87171)
    static let downSoft = Color(light: 0xFDECEC, dark: 0x3A1A1A)
    static let gold = Color(hex: 0xF2A900)
    static let warnSoft = Color(light: 0xFFF6DB, dark: 0x3A2E10)
    static let warnText = Color(light: 0x8A5A00, dark: 0xF5C451)
    static let background = Color(light: 0xF5F2F9, dark: 0x120E17)
    static let card = Color(light: 0xFFFFFF, dark: 0x1D1724)

    static func trend(_ v: Double) -> Color {
        guard v.isFinite else { return .secondary }
        return v > 0 ? up : (v < 0 ? down : .secondary)
    }

    // MARK: Khoảng cách & bo góc
    enum Space {
        static let xs: CGFloat = 4
        static let s: CGFloat = 8
        static let m: CGFloat = 12
        static let l: CGFloat = 16
        static let xl: CGFloat = 24
    }
    enum Radius {
        static let chip: CGFloat = 8
        static let card: CGFloat = 16
        static let hero: CGFloat = 20
    }
}

extension Color {
    init(hex: UInt32) {
        self.init(.sRGB,
                  red: Double((hex >> 16) & 0xFF) / 255,
                  green: Double((hex >> 8) & 0xFF) / 255,
                  blue: Double(hex & 0xFF) / 255,
                  opacity: 1)
    }

    /// Màu tự đổi theo chế độ sáng/tối.
    init(light: UInt32, dark: UInt32) {
        self.init(uiColor: UIColor { traits in
            UIColor(hex: traits.userInterfaceStyle == .dark ? dark : light)
        })
    }
}

extension UIColor {
    convenience init(hex: UInt32) {
        self.init(red: CGFloat((hex >> 16) & 0xFF) / 255,
                  green: CGFloat((hex >> 8) & 0xFF) / 255,
                  blue: CGFloat(hex & 0xFF) / 255,
                  alpha: 1)
    }
}

/// Kiểu chữ: dùng font hệ thống (hỗ trợ đầy đủ tiếng Việt và Dynamic Type).
enum Typo {
    static let hero = Font.system(.largeTitle, design: .rounded).weight(.heavy)
    static let title = Font.title2.weight(.bold)
    static let section = Font.headline
    static let kpiValue = Font.system(.title3, design: .rounded).weight(.bold).monospacedDigit()
    static let money = Font.body.monospacedDigit()
    static let caption = Font.caption
}
