import SwiftUI

struct CatalogRowView: View {
    let item: CatalogItem
    var changePercent: Double? = nil

    var body: some View {
        HStack(spacing: 12) {
            AsyncImage(url: item.imageUrl.flatMap(URL.init(string:))) { phase in
                switch phase {
                case .success(let image):
                    image
                        .resizable()
                        .scaledToFit()
                case .failure, .empty:
                    RoundedRectangle(cornerRadius: CollectorTheme.radius, style: .continuous)
                        .fill(CollectorTheme.surfaceElevated)
                        .overlay(
                            Image(systemName: item.category == .sealed ? "shippingbox.fill" : "rectangle.portrait.fill")
                                .foregroundStyle(CollectorTheme.textSecondary)
                        )
                @unknown default:
                    Color.clear
                }
            }
            .frame(width: 54, height: 74)
            .background(CollectorTheme.surfaceElevated)
            .clipShape(RoundedRectangle(cornerRadius: CollectorTheme.radius, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: CollectorTheme.radius, style: .continuous)
                    .stroke(CollectorTheme.border, lineWidth: 1)
            )

            VStack(alignment: .leading, spacing: 5) {
                Text(item.name)
                    .font(CollectorTheme.display(17, weight: .bold))
                    .textCase(.uppercase)
                    .tracking(0.3)
                    .foregroundStyle(CollectorTheme.textPrimary)
                    .lineLimit(2)

                HStack(spacing: 6) {
                    Text(item.setName)
                        .font(.caption)
                        .foregroundStyle(CollectorTheme.textSecondary)
                        .lineLimit(1)

                    if let num = item.cardNumber, !num.isEmpty {
                        Text("#\(num)")
                            .font(.caption.monospacedDigit())
                            .foregroundStyle(CollectorTheme.textSecondary)
                    }
                }

                HStack(spacing: 6) {
                    BadgePill(
                        text: item.language.label,
                        color: item.language == .japanese ? CollectorTheme.textPrimary : CollectorTheme.textSoft
                    )
                    BadgePill(
                        text: item.category.label,
                        color: CollectorTheme.textSecondary
                    )
                }
            }

            Spacer(minLength: 8)

            VStack(alignment: .trailing, spacing: 5) {
                Text(PriceFormatter.usd(item.marketPrice))
                    .font(CollectorTheme.display(18, weight: .bold).monospacedDigit())
                    .foregroundStyle(CollectorTheme.textPrimary)

                if let pct = changePercent {
                    Text(PriceFormatter.signedPercent(pct))
                        .font(CollectorTheme.display(12, weight: .bold).monospacedDigit())
                        .padding(.horizontal, 6)
                        .padding(.vertical, 3)
                        .background(
                            RoundedRectangle(cornerRadius: CollectorTheme.radius, style: .continuous)
                                .fill(pct >= 0 ? CollectorTheme.successSoft : CollectorTheme.dangerSoft)
                        )
                        .foregroundStyle(pct >= 0 ? CollectorTheme.success : CollectorTheme.danger)
                } else if item.marketPrice == nil {
                    Text("EBAY COMPS")
                        .font(CollectorTheme.display(11, weight: .bold))
                        .tracking(0.6)
                        .foregroundStyle(CollectorTheme.textSecondary)
                }
            }
        }
        .padding(12)
        .collectorCard()
    }
}

struct BadgePill: View {
    let text: String
    let color: Color

    var body: some View {
        Text(text)
            .font(CollectorTheme.display(11, weight: .bold))
            .textCase(.uppercase)
            .tracking(0.7)
            .padding(.horizontal, 6)
            .padding(.vertical, 2)
            .background(
                RoundedRectangle(cornerRadius: CollectorTheme.radius, style: .continuous)
                    .fill(Color.white.opacity(0.06))
                    .overlay(
                        RoundedRectangle(cornerRadius: CollectorTheme.radius, style: .continuous)
                            .stroke(CollectorTheme.border, lineWidth: 1)
                    )
            )
            .foregroundStyle(color)
    }
}
