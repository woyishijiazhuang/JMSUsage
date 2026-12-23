import AppKit

// MARK: - Theme

enum Theme: String, CaseIterable {
    case dark
    case light
    case glass

    var title: String {
        switch self {
        case .dark: return "极夜（深色）"
        case .light: return "晨雾（浅色）"
        case .glass: return "透明玻璃（Liquid Glass）"
        }
    }
}

struct Palette {
    let drawsCard: Bool
    let cardTop: NSColor
    let cardBottom: NSColor
    let cardStroke: NSColor
    let primaryText: NSColor
    let secondaryText: NSColor
    let tertiaryText: NSColor
    let accent: NSColor
    let warn: NSColor
    let danger: NSColor
    let okDot: NSColor
    let track: NSColor
    let divider: NSColor
    let textShadow: NSShadow?
}

func palette(for theme: Theme) -> Palette {
    switch theme {
    case .dark, .glass:
        let shadow: NSShadow? = {
            guard theme == .glass else { return nil }
            let s = NSShadow()
            s.shadowColor = NSColor(calibratedWhite: 0, alpha: 0.35)
            s.shadowBlurRadius = 5
            s.shadowOffset = .zero
            return s
        }()
        return Palette(
            drawsCard: theme == .dark,
            cardTop: NSColor(calibratedRed: 0.14, green: 0.16, blue: 0.24, alpha: 0.93),
            cardBottom: NSColor(calibratedRed: 0.07, green: 0.08, blue: 0.13, alpha: 0.93),
            cardStroke: NSColor(calibratedWhite: 1, alpha: 0.10),
            primaryText: NSColor(calibratedWhite: 1, alpha: 0.97),
            secondaryText: NSColor(calibratedWhite: 1, alpha: theme == .glass ? 0.82 : 0.66),
            tertiaryText: NSColor(calibratedWhite: 1, alpha: theme == .glass ? 0.62 : 0.44),
            accent: NSColor(calibratedRed: 0.42, green: 0.56, blue: 1.00, alpha: 1),
            warn: NSColor(calibratedRed: 1.00, green: 0.66, blue: 0.26, alpha: 1),
            danger: NSColor(calibratedRed: 1.00, green: 0.38, blue: 0.38, alpha: 1),
            okDot: NSColor(calibratedRed: 0.30, green: 0.85, blue: 0.56, alpha: 1),
            track: NSColor(calibratedWhite: 1, alpha: theme == .glass ? 0.24 : 0.12),
            divider: NSColor(calibratedWhite: 1, alpha: theme == .glass ? 0.18 : 0.08),
            textShadow: shadow
        )
    case .light:
        return Palette(
            drawsCard: true,
            cardTop: NSColor(calibratedRed: 0.985, green: 0.988, blue: 1.00, alpha: 0.96),
            cardBottom: NSColor(calibratedRed: 0.935, green: 0.945, blue: 0.98, alpha: 0.95),
            cardStroke: NSColor(calibratedWhite: 0, alpha: 0.08),
            primaryText: NSColor(calibratedRed: 0.10, green: 0.11, blue: 0.16, alpha: 0.95),
            secondaryText: NSColor(calibratedRed: 0.10, green: 0.11, blue: 0.16, alpha: 0.62),
            tertiaryText: NSColor(calibratedRed: 0.10, green: 0.11, blue: 0.16, alpha: 0.42),
            accent: NSColor(calibratedRed: 0.30, green: 0.44, blue: 0.96, alpha: 1),
            warn: NSColor(calibratedRed: 0.85, green: 0.46, blue: 0.04, alpha: 1),
            danger: NSColor(calibratedRed: 0.86, green: 0.22, blue: 0.22, alpha: 1),
            okDot: NSColor(calibratedRed: 0.12, green: 0.66, blue: 0.40, alpha: 1),
            track: NSColor(calibratedWhite: 0, alpha: 0.10),
            divider: NSColor(calibratedWhite: 0, alpha: 0.08),
            textShadow: nil
        )
    }
}
