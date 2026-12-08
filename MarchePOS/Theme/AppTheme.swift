import SwiftUI

enum AccentPalette: String, CaseIterable, Identifiable {
    case terracotta
    case sage
    case lavender
    case ocean
    case berry
    case slate

    var id: String { rawValue }

    var localizedName: String {
        switch self {
        case .terracotta: return String(localized: "theme.terracotta")
        case .sage: return String(localized: "theme.sage")
        case .lavender: return String(localized: "theme.lavender")
        case .ocean: return String(localized: "theme.ocean")
        case .berry: return String(localized: "theme.berry")
        case .slate: return String(localized: "theme.slate")
        }
    }

    var primaryColor: Color {
        switch self {
        case .terracotta: return Color(hex: "#CE654A")
        case .sage: return Color(hex: "#4C8565")
        case .lavender: return Color(hex: "#7C5CE6")
        case .ocean: return Color(hex: "#2B74B8")
        case .berry: return Color(hex: "#C93B72")
        case .slate: return Color(hex: "#3C4B5E")
        }
    }

    var secondaryColor: Color {
        switch self {
        case .terracotta: return Color(hex: "#E89B72")
        case .sage: return Color(hex: "#7FB094")
        case .lavender: return Color(hex: "#A88EF5")
        case .ocean: return Color(hex: "#59A0DC")
        case .berry: return Color(hex: "#E8729D")
        case .slate: return Color(hex: "#677C96")
        }
    }

    var hex: String {
        switch self {
        case .terracotta: return "#CE654A"
        case .sage: return "#4C8565"
        case .lavender: return "#7C5CE6"
        case .ocean: return "#2B74B8"
        case .berry: return "#C93B72"
        case .slate: return "#3C4B5E"
        }
    }
}

extension Color {
    init(hex: String) {
        let cleaned = hex.trimmingCharacters(in: CharacterSet.alphanumerics.inverted)
        var int: UInt64 = 0
        Scanner(string: cleaned).scanHexInt64(&int)
        let r, g, b: UInt64
        switch cleaned.count {
        case 6:
            (r, g, b) = ((int >> 16) & 0xFF, (int >> 8) & 0xFF, int & 0xFF)
        default:
            (r, g, b) = (206, 101, 74)
        }
        self.init(
            .sRGB,
            red: Double(r) / 255,
            green: Double(g) / 255,
            blue: Double(b) / 255,
            opacity: 1
        )
    }
}

enum CategoryPresetColors {
    static let all: [String] = [
        "#CE654A", "#4C8565", "#7C5CE6", "#2B74B8",
        "#C93B72", "#D98A2B", "#3C8D8C", "#5B6472"
    ]

    static let icons: [String] = [
        "tag.fill", "birthday.cake.fill", "cup.and.saucer.fill", "sparkles",
        "leaf.fill", "gift.fill", "scissors", "paintbrush.fill",
        "bag.fill", "flame.fill", "heart.fill", "star.fill"
    ]
}
