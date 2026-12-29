import SwiftUI
import UIKit

enum AppTheme {
    enum Radius {
        static let small: CGFloat = 10
        static let card: CGFloat = 16
        static let largeCard: CGFloat = 20
    }

    enum Spacing {
        static let xs: CGFloat = 4
        static let sm: CGFloat = 8
        static let md: CGFloat = 12
        static let lg: CGFloat = 16
    }

    static let canvas = Color(uiColor: adaptive(light: 0xF4F6FB, dark: 0x0E111B))
    static let card = Color(uiColor: adaptive(light: 0xFFFFFF, dark: 0x161B2A))
    static let elevated = Color(uiColor: adaptive(light: 0xF9FAFE, dark: 0x1F2538))
    static let border = Color(uiColor: adaptive(light: 0xDFE4F2, dark: 0x2A324A))
    static let textPrimary = Color(uiColor: adaptive(light: 0x151826, dark: 0xF1F4FB))
    static let textSecondary = Color(uiColor: adaptive(light: 0x5E647B, dark: 0x919BB5))
    static let pillBackground = Color(uiColor: adaptive(light: 0xE9ECF5, dark: 0x242B42))

    static let primary = Color(uiColor: adaptive(light: 0x4238D1, dark: 0x737EEB))
    static let primarySoft = Color(uiColor: adaptive(light: 0x4238D1, dark: 0x737EEB, lightAlpha: 0.10, darkAlpha: 0.18))
    static let secondary = Color(uiColor: adaptive(light: 0x0D9488, dark: 0x2DD4BF))
    static let secondarySoft = Color(uiColor: adaptive(light: 0x0D9488, dark: 0x2DD4BF, lightAlpha: 0.12, darkAlpha: 0.15))
    static let warning = Color(uiColor: adaptive(light: 0xD97706, dark: 0xF59E0B))
    static let warningSoft = Color(uiColor: adaptive(light: 0xD97706, dark: 0xF59E0B, lightAlpha: 0.12, darkAlpha: 0.16))

    static let highlight = Color(uiColor: highlightUIColor)
    static let highlightUIColor = adaptive(light: 0xFDE047, dark: 0xF59E0B, lightAlpha: 0.55, darkAlpha: 0.30)
    static let originUnderlineUIColor = adaptive(light: 0x4238D1, dark: 0x737EEB)
    static let captionTextUIColor = adaptive(light: 0x111827, dark: 0xF1F4FB)
    static let captionSecondaryUIColor = adaptive(light: 0x374151, dark: 0xCBD5E1)
    static let captionHighlightTextUIColor = adaptive(light: 0x000000, dark: 0xFFFFFF)

    static let ipaWiktionaryText = Color(uiColor: adaptive(light: 0x8A5A1E, dark: 0xE2B978))
    static let ipaWiktionaryBg = Color(uiColor: adaptive(light: 0xB4782A, dark: 0xD9A962, lightAlpha: 0.10, darkAlpha: 0.14))
    static let ipaWiktionaryBorder = Color(uiColor: adaptive(light: 0xB4782A, dark: 0xD9A962, lightAlpha: 0.26, darkAlpha: 0.30))

    static let ipaCMUdictText = Color(uiColor: adaptive(light: 0x115E59, dark: 0x7DD3C8))
    static let ipaCMUdictBg = Color(uiColor: adaptive(light: 0x0D9488, dark: 0x2DD4BF, lightAlpha: 0.09, darkAlpha: 0.12))
    static let ipaCMUdictBorder = Color(uiColor: adaptive(light: 0x0D9488, dark: 0x2DD4BF, lightAlpha: 0.24, darkAlpha: 0.26))

    static let primaryShadow = Color(uiColor: adaptive(light: 0x4238D1, dark: 0x5456DC, lightAlpha: 0.28, darkAlpha: 0.40))
    static let heroShadow = Color(uiColor: adaptive(light: 0x0EA5E9, dark: 0x0284C7, lightAlpha: 0.32, darkAlpha: 0.38))

    static var primaryGradient: LinearGradient {
        LinearGradient(
            colors: [
                Color(uiColor: adaptive(light: 0x4238D1, dark: 0x5456DC)),
                Color(uiColor: adaptive(light: 0x6A32D6, dark: 0x784CE8))
            ],
            startPoint: .topLeading,
            endPoint: .bottomTrailing
        )
    }

    static var heroGradient: LinearGradient {
        LinearGradient(
            colors: [
                Color(uiColor: adaptive(light: 0x4F46E5, dark: 0x4338CA)),
                Color(uiColor: adaptive(light: 0x0EA5E9, dark: 0x0284C7))
            ],
            startPoint: .topLeading,
            endPoint: .bottomTrailing
        )
    }

    static func statusPill(_ title: String, foreground: Color, background: Color) -> some View {
        Text(title)
            .font(.caption.weight(.semibold))
            .foregroundStyle(foreground)
            .padding(.horizontal, 8)
            .padding(.vertical, 3)
            .background(background, in: Capsule())
    }

    static func ipaBadge(_ text: String, local: Bool) -> some View {
        Text(text)
            .font(.subheadline.weight(.semibold))
            .foregroundStyle(local ? ipaCMUdictText : ipaWiktionaryText)
            .padding(.horizontal, 9)
            .padding(.vertical, 4)
            .background(local ? ipaCMUdictBg : ipaWiktionaryBg, in: RoundedRectangle(cornerRadius: 8, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: 8, style: .continuous)
                    .strokeBorder(local ? ipaCMUdictBorder : ipaWiktionaryBorder, lineWidth: 0.8)
            )
            .textSelection(.enabled)
    }

    private static func adaptive(light: UInt32, dark: UInt32, lightAlpha: CGFloat = 1, darkAlpha: CGFloat = 1) -> UIColor {
        UIColor { traits in
            traits.userInterfaceStyle == .dark ? uiColor(dark, alpha: darkAlpha) : uiColor(light, alpha: lightAlpha)
        }
    }

    private static func uiColor(_ hex: UInt32, alpha: CGFloat) -> UIColor {
        UIColor(
            red: CGFloat((hex >> 16) & 0xFF) / 255,
            green: CGFloat((hex >> 8) & 0xFF) / 255,
            blue: CGFloat(hex & 0xFF) / 255,
            alpha: alpha
        )
    }
}

enum AppAppearance: String, CaseIterable, Identifiable {
    case system
    case light
    case dark

    static let storageKey = "appAppearance"
    var id: String { rawValue }

    var title: String {
        switch self {
        case .system: return "跟随系统"
        case .light: return "浅色"
        case .dark: return "深色"
        }
    }

    var userInterfaceStyle: UIUserInterfaceStyle {
        switch self {
        case .system: return .unspecified
        case .light: return .light
        case .dark: return .dark
        }
    }

    @MainActor
    func applyToWindows() {
        let style = userInterfaceStyle
        UIView.performWithoutAnimation {
            for scene in UIApplication.shared.connectedScenes {
                guard let windowScene = scene as? UIWindowScene else { continue }
                for window in windowScene.windows where window.overrideUserInterfaceStyle != style {
                    window.overrideUserInterfaceStyle = style
                }
            }
        }
    }
}
