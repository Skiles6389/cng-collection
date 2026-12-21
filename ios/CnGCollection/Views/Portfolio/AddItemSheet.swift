import SwiftData
import SwiftUI

struct AddItemSheet: View {
    @Environment(\.dismiss) private var dismiss
    @Environment(\.modelContext) private var modelContext

    let catalogItem: CatalogItem
    var initialVariantName: String? = nil
    var initialMarketPrice: Double? = nil
    var initialGrade: GradeOption = .raw
    var initialGraded: Bool? = nil
    var initialCompany: GradingCompany? = nil
    var initialGradeValue: String? = nil
    var initialCondition: CardCondition? = nil

    @State private var quantity: Int = 1
    @State private var isGraded: Bool = false
    @State private var gradingCompany: GradingCompany = .psa
    @State private var gradeValue: String = "10"
    @State private var certNumber: String = ""
    @State private var condition: CardCondition = .nearMint
    @State private var costBasisText: String = ""
    @State private var customMarketValueText: String = ""
    @State private var purchaseDate: Date = Date()
    @State private var notes: String = ""

    @State private var liveRawPrice: Double? = nil
    @State private var isLoadingPrice: Bool = false
    @State private var didConfigure: Bool = false
    @Environment(\.openURL) private var openURL

    private var isSealed: Bool { catalogItem.category == .sealed }

    private var estimatedGradedValue: Double? {
        guard isGraded, let raw = liveRawPrice, raw > 0 else { return nil }
        return HoldingValuation.effectiveUnitValue(
            unitMarketPrice: raw,
            customMarketValue: nil,
            isGraded: true,
            company: gradingCompany,
            grade: gradeValue,
            condition: isSealed ? .factorySealed : condition
        )
    }

    private var customValue: Double? { MoneyParser.parse(customMarketValueText) }

    private var effectiveUnit: Double {
        HoldingValuation.effectiveUnitValue(
            unitMarketPrice: liveRawPrice ?? 0,
            customMarketValue: customValue,
            isGraded: isGraded,
            company: gradingCompany,
            grade: gradeValue,
            condition: isSealed ? .factorySealed : condition
        )
    }

    private var ebayURL: URL? {
        EbaySoldURLBuilder.buildSoldCompsURL(
            name: catalogItem.name,
            setName: catalogItem.setName,
            cardNumber: catalogItem.cardNumber,
            language: catalogItem.language,
            category: catalogItem.category,
            grade: isSealed ? nil : (isGraded ? "\(gradingCompany.rawValue) \(GradeCatalog.canonicalGrade(gradeValue))" : nil)
        )
    }

    var body: some View {
        NavigationStack {
            Form {
                Section("Item") {
                    HStack(spacing: 12) {
                        AsyncImage(url: catalogItem.imageUrl.flatMap(URL.init(string:))) { phase in
                            if case .success(let img) = phase {
                                img.resizable().scaledToFit()
                            } else {
                                Color.gray.opacity(0.2)
                            }
                        }
                        .frame(width: 44, height: 60)
                        .clipShape(RoundedRectangle(cornerRadius: 6))

                        VStack(alignment: .leading, spacing: 3) {
                            Text(catalogItem.name)
                                .font(.headline)
                            Text("\(catalogItem.setName) • \(catalogItem.language.fullName) • \(catalogItem.category.label)")
                                .font(.caption)
                                .foregroundStyle(.secondary)
                        }
                    }
                }

                Section("Quantity & Type") {
                    Stepper("Quantity: \(quantity)", value: $quantity, in: 1...999)
                    GradeSelectionSection(
                        allowsGrading: !isSealed,
                        isSealed: isSealed,
                        isGraded: $isGraded,
                        company: $gradingCompany,
                        grade: $gradeValue,
                        condition: $condition,
                        certNumber: $certNumber
                    )
                }

                Section {
                    HStack {
                        Text("Market Value (per unit)")
                        Spacer()
                        TextField("Auto", text: $customMarketValueText)
                            .keyboardType(.decimalPad)
                            .multilineTextAlignment(.trailing)
                    }

                    HStack {
                        Text(isGraded ? "Raw market price" : "Live market price")
                            .foregroundStyle(.secondary)
                        Spacer()
                        if isLoadingPrice {
                            ProgressView().scaleEffect(0.8)
                        } else {
                            Text(liveRawPrice.map { PriceFormatter.usd($0) } ?? "Unavailable")
                                .monospacedDigit()
                                .foregroundStyle(.secondary)
                        }
                    }
                    .font(.subheadline)

                    if isGraded, let est = estimatedGradedValue {
                        HStack {
                            Text("Est. \(gradingCompany.rawValue) \(GradeCatalog.canonicalGrade(gradeValue)) value")
                                .foregroundStyle(.secondary)
                            Spacer()
                            Text(PriceFormatter.usd(est))
                                .monospacedDigit()
                                .foregroundStyle(.secondary)
                        }
                        .font(.subheadline)
                    }

                    HStack {
                        Text("Cost Paid (per unit)")
                        Spacer()
                        TextField("$0.00", text: $costBasisText)
                            .keyboardType(.decimalPad)
                            .multilineTextAlignment(.trailing)
                    }

                    if !isGraded && !isSealed && HoldingValuation.conditionMultiplier(condition) != 1.0, let raw = liveRawPrice, raw > 0 {
                        HStack {
                            Text("Est. \(condition.rawValue) value (\(Int((HoldingValuation.conditionMultiplier(condition) * 100).rounded()))% of NM)")
                                .foregroundStyle(.secondary)
                            Spacer()
                            Text(PriceFormatter.usd(HoldingValuation.effectiveUnitValue(
                                unitMarketPrice: raw, customMarketValue: nil, isGraded: false,
                                company: nil, grade: nil, condition: condition)))
                                .monospacedDigit()
                                .foregroundStyle(.secondary)
                        }
                        .font(.subheadline)
                    }

                    HStack {
                        Text("Adds to portfolio")
                            .font(.subheadline.weight(.semibold))
                        Spacer()
                        Text(PriceFormatter.usd(effectiveUnit * Double(quantity)))
                            .font(.subheadline.weight(.bold).monospacedDigit())
                    }

                    Button {
                        if let url = ebayURL { openURL(url) }
                    } label: {
                        Label(
                            isGraded
                                ? "View live eBay sold comps (\(gradingCompany.rawValue) \(GradeCatalog.canonicalGrade(gradeValue)))"
                                : "View live eBay sold comps",
                            systemImage: "arrow.up.right.square.fill"
                        )
                    }

                    DatePicker("Purchase Date", selection: $purchaseDate, displayedComponents: .date)
                } header: {
                    Text("Valuation & Cost Basis")
                } footer: {
                    Text(isGraded
                         ? "Leave Market Value on Auto to use an estimate based on the raw market price (marked Est.). Enter an exact sold comp from eBay to use your own value."
                         : "Leave Market Value on Auto to track the live Near Mint market price, adjusted by an estimate for LP/MP/HP/DMG condition (marked Est.). Enter your own value to lock it in.")
                }

                Section("Notes") {
                    TextField("Where bought, swirl, centering, etc.", text: $notes, axis: .vertical)
                        .lineLimit(2...4)
                }
            }
            .scrollContentBackground(.hidden)
            .background(CollectorTheme.background.ignoresSafeArea())
            .navigationTitle("Add to Collection")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Save") { saveItem() }
                        .bold()
                        .disabled(isLoadingPrice)
                }
            }
            .onAppear(perform: configure)
            .task { await loadLivePrice() }
        }
    }

    private func configure() {
        guard !didConfigure else { return }
        didConfigure = true
        liveRawPrice = [initialMarketPrice, catalogItem.marketPrice].compactMap { $0 }.first(where: { $0 > 0 })

        if isSealed {
            condition = .factorySealed
            isGraded = false
        } else if let initialGraded {
            if let initialCondition { condition = initialCondition }
            isGraded = initialGraded
            if let initialCompany { gradingCompany = initialCompany }
            if let initialGradeValue { gradeValue = GradeCatalog.canonicalGrade(initialGradeValue) }
        } else if let initialCondition {
            condition = initialCondition
        } else if initialGrade != .raw {
            isGraded = true
            if initialGrade.rawValue.hasPrefix("PSA") { gradingCompany = .psa }
            else if initialGrade.rawValue.hasPrefix("CGC") { gradingCompany = .cgc }
            else if initialGrade.rawValue.hasPrefix("BGS") { gradingCompany = .bgs }
            gradeValue = initialGrade.rawValue.split(separator: " ").last.map(String.init) ?? "10"
        }
    }

    private func loadLivePrice() async {
        if let p = liveRawPrice, p > 0 { return }
        isLoadingPrice = true
        defer { isLoadingPrice = false }
        if let detail = try? await PricingAPIClient.shared.fetchItemDetail(id: catalogItem.id) {
            let variantPrice = initialVariantName.flatMap { name in
                detail.variants.first(where: { $0.name.caseInsensitiveCompare(name) == .orderedSame })?.marketPrice
            }
            if let p = [variantPrice, detail.marketPrice].compactMap({ $0 }).first(where: { $0 > 0 }) {
                liveRawPrice = p
            }
        }
    }

    private func saveItem() {
        let cost = MoneyParser.parse(costBasisText) ?? 0
        let market = liveRawPrice ?? 0

        let owned = OwnedItem(
            catalogId: catalogItem.id,
            name: catalogItem.name,
            setName: catalogItem.setName,
            setCode: catalogItem.setCode,
            cardNumber: catalogItem.cardNumber,
            language: catalogItem.language,
            category: catalogItem.category,
            imageUrl: catalogItem.imageUrl,
            variantName: initialVariantName ?? catalogItem.variants.first?.name ?? (isSealed ? "Sealed" : "Normal"),
            quantity: quantity,
            condition: condition,
            isGraded: isGraded && !isSealed,
            gradingCompany: isGraded && !isSealed ? gradingCompany : nil,
            gradeValue: isGraded && !isSealed ? GradeCatalog.canonicalGrade(gradeValue) : nil,
            certNumber: isGraded && !certNumber.isEmpty ? certNumber : nil,
            unitCostBasis: cost,
            unitMarketPrice: market,
            customGradedValueOverride: customValue.flatMap { $0 > 0 ? $0 : nil },
            purchaseDate: purchaseDate,
            notes: notes
        )
        modelContext.insert(owned)
        try? modelContext.save()
        dismiss()
    }
}
