import SwiftUI

extension Color {
    init(hex: UInt32, opacity: Double = 1) {
        let red = Double((hex >> 16) & 0xFF) / 255.0
        let green = Double((hex >> 8) & 0xFF) / 255.0
        let blue = Double(hex & 0xFF) / 255.0
        self.init(.sRGB, red: red, green: green, blue: blue, opacity: opacity)
    }
}

enum WCTheme {
    static let background = Color(hex: 0x080C11)
    static let backgroundLift = Color(hex: 0x0D131B)
    static let panel = Color(hex: 0x111923)
    static let panelRaised = Color(hex: 0x192432)
    static let panelHigh = Color(hex: 0x213042)
    static let stroke = Color(hex: 0x273548)
    static let strokeSoft = Color(hex: 0x1B2635)
    static let textPrimary = Color(hex: 0xF2F6FA)
    static let textSecondary = Color(hex: 0x93A2B5)
    static let textFaint = Color(hex: 0x5F6F83)
    static let accent = Color(hex: 0x30E3C4)
    static let accentDeep = Color(hex: 0x0E8F80)
    static let amber = Color(hex: 0xFFC65C)
    static let danger = Color(hex: 0xFF5E73)

    static let clipColors: [Color] = [
        Color(hex: 0x30E3C4),
        Color(hex: 0xFFB454),
        Color(hex: 0xA78BFA),
        Color(hex: 0xFF7AA8),
        Color(hex: 0x7CE38B),
        Color(hex: 0x69B7FF)
    ]

    static func clipColor(_ index: Int) -> Color {
        guard !clipColors.isEmpty else { return accent }
        let wrapped = ((index % clipColors.count) + clipColors.count) % clipColors.count
        return clipColors[wrapped]
    }
}
