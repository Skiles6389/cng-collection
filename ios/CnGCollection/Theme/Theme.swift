import SwiftUI

enum CollectorTheme {
    static let background = Color(red: 0.04, green: 0.06, blue: 0.10)
    static let surface = Color(red: 0.08, green: 0.11, blue: 0.17)
    static let surfaceElevated = Color(red: 0.12, green: 0.16, blue: 0.24)
    static let border = Color.white.opacity(0.08)

    static let emerald = Color(red: 0.06, green: 0.73, blue: 0.51)
    static let crimson = Color(red: 0.94, green: 0.27, blue: 0.27)
    static let gold = Color(red: 0.96, green: 0.77, blue: 0.26)
    static let textPrimary = Color.white
    static let textSecondary = Color(red: 0.62, green: 0.69, blue: 0.78)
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

    static func signedPercent(_ value: Double) -> String {
        let prefix = value >= 0 ? "+" : ""
        return String(format: "%@%.1f%%", prefix, value)
    }
}

struct GlassCardModifier: ViewModifier {
    var cornerRadius: CGFloat = 16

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

extension View {
    func collectorCard(cornerRadius: CGFloat = 16) -> some View {
        modifier(GlassCardModifier(cornerRadius: cornerRadius))
    }
}
