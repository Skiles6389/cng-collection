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
                    RoundedRectangle(cornerRadius: 8, style: .continuous)
                        .fill(CollectorTheme.surfaceElevated)
                        .overlay(
                            Image(systemName: item.category == .sealed ? "shippingbox.fill" : "rectangle.portrait.fill")
                                .foregroundStyle(CollectorTheme.textSecondary)
                        )
                @unknown default:
                    Color.clear
                }
            }
            .frame(width: 52, height: 72)
            .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))

            VStack(alignment: .leading, spacing: 4) {
                Text(item.name)
                    .font(.subheadline.weight(.semibold))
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
                        color: item.language == .japanese ? CollectorTheme.gold : CollectorTheme.emerald
                    )
                    BadgePill(
                        text: item.category.label,
                        color: item.category == .sealed ? Color.blue : CollectorTheme.textSecondary
                    )
                }
            }

            Spacer(minLength: 8)

            VStack(alignment: .trailing, spacing: 4) {
                Text(PriceFormatter.usd(item.marketPrice))
                    .font(.subheadline.weight(.bold).monospacedDigit())
                    .foregroundStyle(CollectorTheme.textPrimary)

                if let pct = changePercent {
                    Text(PriceFormatter.signedPercent(pct))
                        .font(.caption2.weight(.bold).monospacedDigit())
                        .padding(.horizontal, 7)
                        .padding(.vertical, 3)
                        .background(
                            Capsule().fill((pct >= 0 ? CollectorTheme.emerald : CollectorTheme.crimson).opacity(0.18))
                        )
                        .foregroundStyle(pct >= 0 ? CollectorTheme.emerald : CollectorTheme.crimson)
                } else if item.marketPrice == nil {
                    Text("eBay Comps")
                        .font(.caption2)
                        .foregroundStyle(CollectorTheme.textSecondary)
                }
            }
        }
        .padding(12)
        .collectorCard(cornerRadius: 14)
    }
}

struct BadgePill: View {
    let text: String
    let color: Color

    var body: some View {
        Text(text)
            .font(.caption2.weight(.semibold))
            .padding(.horizontal, 7)
            .padding(.vertical, 2)
            .background(Capsule().fill(color.opacity(0.16)))
            .foregroundStyle(color)
    }
}
