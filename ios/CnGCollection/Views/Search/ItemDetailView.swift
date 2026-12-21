import SwiftUI

struct ItemDetailView: View {
    let initialItem: CatalogItem

    @Environment(\.openURL) private var openURL
    @State private var detail: CatalogItemDetail? = nil
    @State private var selectedVariantIndex: Int = 0
    @State private var compsGraded: Bool = false
    @State private var compsCompany: GradingCompany = .psa
    @State private var compsGrade: String = "10"
    @State private var rawCondition: CardCondition = .nearMint
    @State private var isLoadingDetail: Bool = false
    @State private var showAddSheet: Bool = false

    private var activeVariants: [PriceVariant] {
        let list = detail?.variants ?? initialItem.variants
        return list
    }

    private var selectedVariant: PriceVariant? {
        guard activeVariants.indices.contains(selectedVariantIndex) else { return activeVariants.first }
        return activeVariants[selectedVariantIndex]
    }

    /// Live Near Mint market price for the selected variant.
    private var nearMintMarketPrice: Double? {
        selectedVariant?.marketPrice ?? detail?.marketPrice ?? initialItem.marketPrice
    }

    private var showsConditionEstimate: Bool {
        initialItem.category == .single && !compsGraded && HoldingValuation.conditionMultiplier(rawCondition) != 1.0
    }

    /// Market price adjusted for the chosen raw condition (LP/MP/HP/DMG are estimates from NM).
    private var displayMarketPrice: Double? {
        guard let nm = nearMintMarketPrice else { return nil }
        guard showsConditionEstimate else { return nm }
        return HoldingValuation.effectiveUnitValue(
            unitMarketPrice: nm, customMarketValue: nil, isGraded: false,
            company: nil, grade: nil, condition: rawCondition
        )
    }

    private func scaled(_ value: Double?) -> Double? {
        guard let value else { return nil }
        guard showsConditionEstimate else { return value }
        return (value * HoldingValuation.conditionMultiplier(rawCondition) * 100).rounded() / 100
    }

    private var displaySetName: String {
        detail?.setName ?? initialItem.setName
    }

    private var ebaySoldURL: URL? {
        EbaySoldURLBuilder.buildSoldCompsURL(
            name: initialItem.name,
            setName: displaySetName,
            cardNumber: initialItem.cardNumber,
            language: initialItem.language,
            category: initialItem.category,
            grade: initialItem.category == .sealed ? nil : (compsGraded ? compsLabel : (rawCondition == .nearMint ? "Raw" : rawCondition.displayName))
        )
    }

    private var compsLabel: String {
        compsGraded ? "\(compsCompany.rawValue) \(GradeCatalog.canonicalGrade(compsGrade))" : "Raw"
    }

    private var chartPoints: [ChartPoint] {
        (detail?.priceHistory ?? []).compactMap { pt in
            guard let d = pt.parsedDate else { return nil }
            return ChartPoint(id: pt.date, date: d, value: pt.marketPrice)
        }
    }

    var body: some View {
        ScrollView {
            VStack(spacing: 16) {
                artworkHeader
                pricingPanel
                gradeAndEbayPanel
                PriceHistoryChartView(
                    title: "Market Price History",
                    points: chartPoints,
                    emptyMessage: "Price history builds daily once snapshots are recorded by your pricing Worker. Tap eBay Sold Comps above for live recent sales."
                )
            }
            .padding(.horizontal, 16)
            .padding(.bottom, 96)
        }
        .background(CollectorTheme.background.ignoresSafeArea())
        .navigationTitle(initialItem.name)
        .navigationBarTitleDisplayMode(.inline)
        .safeAreaInset(edge: .bottom) {
            Button {
                showAddSheet = true
            } label: {
                Label("Add to Collection", systemImage: "plus.circle.fill")
                    .font(.headline)
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 14)
                    .background(
                        RoundedRectangle(cornerRadius: CollectorTheme.radius, style: .continuous)
                            .fill(CollectorTheme.accent)
                    )
                    .foregroundStyle(Color.black)
            }
            .padding(.horizontal, 16)
            .padding(.vertical, 10)
            .background(.ultraThinMaterial)
        }
        .sheet(isPresented: $showAddSheet) {
            AddItemSheet(
                catalogItem: detail?.asCatalogItem() ?? initialItem,
                initialVariantName: selectedVariant?.name,
                initialMarketPrice: nearMintMarketPrice,
                initialGraded: initialItem.category == .sealed ? false : compsGraded,
                initialCompany: compsCompany,
                initialGradeValue: compsGrade,
                initialCondition: initialItem.category == .single && !compsGraded ? rawCondition : nil
            )
        }
        .task {
            isLoadingDetail = true
            detail = try? await PricingAPIClient.shared.fetchItemDetail(id: initialItem.id)
            isLoadingDetail = false
        }
    }

    private var artworkHeader: some View {
        VStack(spacing: 12) {
            AsyncImage(url: (detail?.imageUrl ?? initialItem.imageUrl).flatMap(URL.init(string:))) { phase in
                switch phase {
                case .success(let img):
                    img.resizable().scaledToFit()
                case .empty:
                    ProgressView().tint(CollectorTheme.accent)
                case .failure:
                    Image(systemName: initialItem.category == .sealed ? "shippingbox.fill" : "rectangle.portrait.fill")
                        .font(.system(size: 56))
                        .foregroundStyle(CollectorTheme.textSecondary)
                @unknown default:
                    EmptyView()
                }
            }
            .frame(height: 260)
            .clipShape(RoundedRectangle(cornerRadius: CollectorTheme.radius, style: .continuous))
            .shadow(color: .black.opacity(0.45), radius: 14, y: 8)

            VStack(spacing: 6) {
                Text(initialItem.name)
                    .font(.title3.bold())
                    .foregroundStyle(CollectorTheme.textPrimary)
                    .multilineTextAlignment(.center)

                HStack(spacing: 8) {
                    Text(displaySetName)
                        .font(.subheadline)
                        .foregroundStyle(CollectorTheme.textSecondary)
                    if let num = initialItem.cardNumber, !num.isEmpty {
                        Text("• #\(num)")
                            .font(.subheadline.monospacedDigit())
                            .foregroundStyle(CollectorTheme.textSecondary)
                    }
                }

                HStack(spacing: 8) {
                    BadgePill(
                        text: initialItem.language.fullName,
                        color: initialItem.language == .japanese ? CollectorTheme.gold : CollectorTheme.emerald
                    )
                    BadgePill(
                        text: initialItem.category.label,
                        color: initialItem.category == .sealed ? .blue : CollectorTheme.textSecondary
                    )
                    if let rarity = detail?.rarity, !rarity.isEmpty {
                        BadgePill(text: rarity, color: .purple)
                    }
                }
            }
        }
        .padding(16)
        .frame(maxWidth: .infinity)
        .collectorCard()
    }

    private var pricingPanel: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                Text("Market Pricing")
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(CollectorTheme.textSecondary)
                Spacer()
                if isLoadingDetail {
                    ProgressView().scaleEffect(0.8).tint(CollectorTheme.accent)
                }
            }

            if activeVariants.count > 1 {
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 8) {
                        ForEach(Array(activeVariants.enumerated()), id: \.offset) { idx, variant in
                            Button {
                                selectedVariantIndex = idx
                            } label: {
                                Text(variant.name)
                                    .font(.caption.weight(.semibold))
                                    .padding(.horizontal, 10)
                                    .padding(.vertical, 6)
                                    .background(
                                        RoundedRectangle(cornerRadius: CollectorTheme.radius, style: .continuous).fill(selectedVariantIndex == idx ? CollectorTheme.accent : Color.clear).overlay(RoundedRectangle(cornerRadius: CollectorTheme.radius, style: .continuous).stroke(selectedVariantIndex == idx ? CollectorTheme.accent : CollectorTheme.border, lineWidth: 1))
                                    )
                                    .foregroundStyle(
                                        selectedVariantIndex == idx ? CollectorTheme.accentInk : CollectorTheme.textSoft
                                    )
                            }
                            .buttonStyle(.plain)
                        }
                    }
                }
            }

            HStack(spacing: 10) {
                priceStatBox(title: showsConditionEstimate ? "MARKET · EST. \(rawCondition.rawValue)" : "MARKET", value: displayMarketPrice, accent: CollectorTheme.success)
                priceStatBox(title: "LOW", value: scaled(selectedVariant?.lowPrice), accent: CollectorTheme.textPrimary)
                priceStatBox(title: "MID", value: scaled(selectedVariant?.midPrice), accent: CollectorTheme.textPrimary)
                priceStatBox(title: "HIGH", value: scaled(selectedVariant?.highPrice), accent: CollectorTheme.textSoft)
            }

            if showsConditionEstimate, let nm = nearMintMarketPrice {
                Text("Near Mint market \(PriceFormatter.usd(nm)) × \(String(format: "%.2f", HoldingValuation.conditionMultiplier(rawCondition))) = estimated \(rawCondition.displayName) value.")
                    .font(.caption2)
                    .foregroundStyle(CollectorTheme.textSecondary)
            }
        }
        .padding(14)
        .collectorCard()
    }

    private func priceStatBox(title: String, value: Double?, accent: Color) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(title)
                .font(.caption2)
                .foregroundStyle(CollectorTheme.textSecondary)
            Text(PriceFormatter.usd(value))
                .font(.subheadline.weight(.bold).monospacedDigit())
                .foregroundStyle(accent)
                .minimumScaleFactor(0.75)
                .lineLimit(1)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(10)
        .background(
            RoundedRectangle(cornerRadius: CollectorTheme.radius, style: .continuous)
                .fill(CollectorTheme.surfaceElevated)
        )
    }

    private var gradeAndEbayPanel: some View {
        VStack(alignment: .leading, spacing: 12) {
            if initialItem.category == .single {
                Text("Check Sold Comps by Grade")
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(CollectorTheme.textSecondary)

                GradeCompsSelector(isGraded: $compsGraded, company: $compsCompany, grade: $compsGrade)

                if !compsGraded {
                    Text("Raw Condition")
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(CollectorTheme.textSecondary)
                    ScrollView(.horizontal, showsIndicators: false) {
                        HStack(spacing: 8) {
                            ForEach(CardCondition.rawCardConditions) { cond in
                                Button {
                                    rawCondition = cond
                                } label: {
                                    Text(cond.rawValue)
                                        .font(.caption.weight(.semibold))
                                        .padding(.horizontal, 12)
                                        .padding(.vertical, 7)
                                        .background(
                                            RoundedRectangle(cornerRadius: CollectorTheme.radius, style: .continuous)
                                                .fill(rawCondition == cond ? CollectorTheme.accent : Color.clear)
                                                .overlay(
                                                    RoundedRectangle(cornerRadius: CollectorTheme.radius, style: .continuous)
                                                        .stroke(rawCondition == cond ? CollectorTheme.accent : CollectorTheme.border, lineWidth: 1)
                                                )
                                        )
                                        .foregroundStyle(rawCondition == cond ? Color.black : CollectorTheme.textSoft)
                                }
                                .buttonStyle(.plain)
                                .accessibilityLabel(cond.displayName)
                            }
                        }
                    }
                }
            }

            Button {
                if let url = ebaySoldURL {
                    openURL(url)
                }
            } label: {
                HStack {
                    Image(systemName: "arrow.up.right.square.fill")
                    Text(
                        initialItem.category == .sealed
                            ? "View live eBay sold comps (Sealed)"
                            : "View live eBay sold comps (\(compsLabel))"
                    )
                    .font(.subheadline.weight(.bold))
                    Spacer()
                    Image(systemName: "chevron.right")
                        .font(.caption)
                }
                .padding(14)
                .background(
                    RoundedRectangle(cornerRadius: CollectorTheme.radius, style: .continuous)
                        .fill(Color.white.opacity(0.06))
                        .overlay(
                            RoundedRectangle(cornerRadius: CollectorTheme.radius, style: .continuous)
                                .stroke(CollectorTheme.borderStrong, lineWidth: 1)
                        )
                )
                .foregroundStyle(CollectorTheme.accent)
            }
            .buttonStyle(.plain)
        }
        .padding(14)
        .collectorCard()
    }
}
