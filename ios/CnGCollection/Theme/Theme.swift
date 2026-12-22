import SwiftUI

/// Design tokens extracted directly from https://cngcollect.com (src/index.css)
/// Pure black Nike-like monochrome luxury editorial aesthetic:
/// --bg: #000000 | --bg-elevated: #111111 | --bg-soft: #1a1a1a
/// --ink: #ffffff | --ink-soft: #e5e5e5 | --muted: #7e7e7e
/// --line: rgba(255,255,255,0.14) | --line-strong: rgba(255,255,255,0.28)
/// --accent: #ffffff | --accent-ink: #000000
/// --success: #7dffa3 | --danger: #ff4d4d | --radius: 2px
enum CollectorTheme {
    // Surfaces
    static let background = Color(red: 0.0, green: 0.0, blue: 0.0)                      // #000000 (--bg)
    static let surface = Color(red: 17.0 / 255.0, green: 17.0 / 255.0, blue: 17.0 / 255.0) // #111111 (--bg-elevated)
    static let surfaceElevated = Color(red: 26.0 / 255.0, green: 26.0 / 255.0, blue: 26.0 / 255.0) // #1A1A1A (--bg-soft)

    // Hairline borders
    static let border = Color.white.opacity(0.14)                                        // --line
    static let borderStrong = Color.white.opacity(0.28)                                  // --line-strong

    // Ink & Brand Accent
    static let accent = Color.white                                                      // #FFFFFF (--accent / --ink)
    static let accentInk = Color.black                                                   // #000000 (--accent-ink)
    static let textPrimary = Color.white                                                 // #FFFFFF (--ink)
    static let textSoft = Color(red: 229.0 / 255.0, green: 229.0 / 255.0, blue: 229.0 / 255.0) // #E5E5E5 (--ink-soft)
    static let textSecondary = Color(red: 126.0 / 255.0, green: 126.0 / 255.0, blue: 126.0 / 255.0) // #7E7E7E (--muted)

    // Status colors
    static let success = Color(red: 125.0 / 255.0, green: 255.0 / 255.0, blue: 163.0 / 255.0) // #7DFFA3 (--success)
    static let successSoft = Color(red: 125.0 / 255.0, green: 255.0 / 255.0, blue: 163.0 / 255.0).opacity(0.12) // --success-soft
    static let danger = Color(red: 255.0 / 255.0, green: 77.0 / 255.0, blue: 77.0 / 255.0)     // #FF4D4D (--danger)
    static let dangerSoft = Color(red: 255.0 / 255.0, green: 77.0 / 255.0, blue: 77.0 / 255.0).opacity(0.12)

    // Semantic aliases preserved for compatibility
    static let emerald = success
    static let crimson = danger
    static let gold = accent

    // Geometry (--radius: 2px)
    static let radius: CGFloat = 2
    static let cardRadius: CGFloat = 2

    // Display condensed typography (native iOS counterpart to Barlow Condensed)
    static func display(_ size: CGFloat, weight: Font.Weight = .bold) -> Font {
        .system(size: size, weight: weight).width(.condensed)
    }

    static func body(_ size: CGFloat, weight: Font.Weight = .regular) -> Font {
        .system(size: size, weight: weight)
    }
}

enum PriceFormatter {
    private static let usdFormatter: NumberFormatter = {
        let f = NumberFormatter()
        f.numberStyle = .currency
        f.currencyCode = "USD"
        f.maximumFractionDigits = 2
        f.minimumFractionDigits = 2
        return f
    }()

    static func usd(_ value: Double?) -> String {
        guard let value else { return "—" }
        return usdFormatter.string(from: NSNumber(value: value)) ?? String(format: "$%.2f", value)
    }

    static func signedUSD(_ value: Double) -> String {
        let prefix = value >= 0 ? "+" : "-"
        return prefix + usd(abs(value))
    }

    /// P&L percentage, or an em dash when there is no cost basis to compare against
    /// (a $0.00 cost basis would otherwise always read "+0.0%").
    static func gainPercent(_ value: Double, costBasis: Double) -> String {
        guard costBasis > 0 else { return "—" }
        return signedPercent(value)
    }

    static func signedPercent(_ value: Double) -> String {
        let prefix = value >= 0 ? "+" : ""
        return String(format: "%@%.1f%%", prefix, value)
    }
}

/// Official CnG Collectibles navbar lockup matching .site-header .brand on cngcollect.com
struct CnGBrandTitleView: View {
    var subtitle: String = "COLLECTION"

    var body: some View {
        HStack(spacing: 8) {
            Image("CnGBrandMark")
                .resizable()
                .scaledToFit()
                .frame(width: 26, height: 26)
                .clipShape(RoundedRectangle(cornerRadius: CollectorTheme.radius, style: .continuous))
            HStack(alignment: .firstTextBaseline, spacing: 4) {
                Text("CNG")
                    .font(CollectorTheme.display(18, weight: .heavy))
                    .foregroundStyle(CollectorTheme.textPrimary)
                    .tracking(0.6)
                Text(subtitle.uppercased())
                    .font(CollectorTheme.display(18, weight: .semibold))
                    .foregroundStyle(CollectorTheme.textSoft)
                    .tracking(0.6)
            }
        }
    }
}

/// Sharp elevated dark card matching cngcollect.com (--bg-elevated, 1px --line, 2px radius)
struct GlassCardModifier: ViewModifier {
    var cornerRadius: CGFloat = CollectorTheme.cardRadius

    func body(content: Content) -> some View {
        content
            .background(
                RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
                    .fill(CollectorTheme.surface)
                    .overlay(
                        RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
                            .stroke(CollectorTheme.border, lineWidth: 1)
                    )
            )
    }
}

/// Sharp filter chip matching .filter-chip and .filter-chip.is-active on cngcollect.com
struct CnGFilterChipModifier: ViewModifier {
    let isActive: Bool

    func body(content: Content) -> some View {
        content
            .font(CollectorTheme.display(13, weight: .bold))
            .textCase(.uppercase)
            .tracking(0.7)
            .padding(.horizontal, 12)
            .padding(.vertical, 7)
            .background(
                RoundedRectangle(cornerRadius: CollectorTheme.radius, style: .continuous)
                    .fill(isActive ? CollectorTheme.accent : Color.clear)
                    .overlay(
                        RoundedRectangle(cornerRadius: CollectorTheme.radius, style: .continuous)
                            .stroke(isActive ? CollectorTheme.accent : CollectorTheme.border, lineWidth: 1)
                    )
            )
            .foregroundStyle(isActive ? CollectorTheme.accentInk : CollectorTheme.textSoft)
    }
}

/// Primary solid white CTA button matching .btn-primary on cngcollect.com
struct CnGPrimaryButtonStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(CollectorTheme.display(15, weight: .bold))
            .textCase(.uppercase)
            .tracking(0.9)
            .foregroundStyle(CollectorTheme.accentInk)
            .frame(maxWidth: .infinity)
            .padding(.vertical, 13)
            .padding(.horizontal, 16)
            .background(
                RoundedRectangle(cornerRadius: CollectorTheme.radius, style: .continuous)
                    .fill(configuration.isPressed ? CollectorTheme.textSoft : CollectorTheme.accent)
            )
            .opacity(configuration.isPressed ? 0.92 : 1.0)
    }
}

/// Outlined ghost button matching .btn-ghost on cngcollect.com
struct CnGGhostButtonStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(CollectorTheme.display(15, weight: .bold))
            .textCase(.uppercase)
            .tracking(0.9)
            .foregroundStyle(CollectorTheme.textPrimary)
            .frame(maxWidth: .infinity)
            .padding(.vertical, 13)
            .padding(.horizontal, 16)
            .background(
                RoundedRectangle(cornerRadius: CollectorTheme.radius, style: .continuous)
                    .fill(configuration.isPressed ? Color.white.opacity(0.08) : Color.clear)
                    .overlay(
                        RoundedRectangle(cornerRadius: CollectorTheme.radius, style: .continuous)
                            .stroke(configuration.isPressed ? CollectorTheme.accent : CollectorTheme.borderStrong, lineWidth: 1)
                    )
            )
    }
}

extension View {
    func collectorCard(cornerRadius: CGFloat = CollectorTheme.cardRadius) -> some View {
        modifier(GlassCardModifier(cornerRadius: cornerRadius))
    }

    func cngFilterChip(isActive: Bool) -> some View {
        modifier(CnGFilterChipModifier(isActive: isActive))
    }
}
