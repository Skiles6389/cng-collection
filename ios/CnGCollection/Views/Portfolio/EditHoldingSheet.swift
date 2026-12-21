import SwiftData
import SwiftUI

struct EditHoldingSheet: View {
    @Environment(\.dismiss) private var dismiss
    @Environment(\.modelContext) private var modelContext
    @Environment(\.openURL) private var openURL

    @Bindable var item: OwnedItem
    var onChange: () -> Void = {}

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
    @State private var loaded = false
    @State private var confirmDelete = false
    @State private var isRefreshing = false

    private var isSealed: Bool { item.category == .sealed }

    private var customValue: Double? { MoneyParser.parse(customMarketValueText) }

    private var previewUnit: Double {
        HoldingValuation.effectiveUnitValue(
            unitMarketPrice: item.unitMarketPrice,
            customMarketValue: customValue,
            isGraded: isGraded,
            company: gradingCompany,
            grade: gradeValue,
            condition: isSealed ? .factorySealed : condition
        )
    }

    private var ebayURL: URL? {
        EbaySoldURLBuilder.buildSoldCompsURL(
            name: item.name,
            setName: item.setName,
            cardNumber: item.cardNumber,
            language: item.language,
            category: item.category,
            grade: isSealed ? nil : (isGraded ? "\(gradingCompany.rawValue) \(GradeCatalog.canonicalGrade(gradeValue))" : nil)
        )
    }

    var body: some View {
        NavigationStack {
            Form {
                Section("Item") {
                    VStack(alignment: .leading, spacing: 3) {
                        Text(item.name).font(.headline)
                        Text("\(item.setName)\(item.cardNumber.map { " #\($0)" } ?? "") • \(item.language.fullName)")
                            .font(.caption)
                            .foregroundStyle(.secondary)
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
                        if isRefreshing {
                            ProgressView().scaleEffect(0.8)
                        } else {
                            Text(item.unitMarketPrice > 0 ? PriceFormatter.usd(item.unitMarketPrice) : "Unavailable")
                                .monospacedDigit()
                                .foregroundStyle(.secondary)
                        }
                    }
                    .font(.subheadline)

                    if isGraded && (customValue ?? 0) <= 0 && item.unitMarketPrice > 0 {
                        HStack {
                            Text("Est. \(gradingCompany.rawValue) \(GradeCatalog.canonicalGrade(gradeValue)) value")
                                .foregroundStyle(.secondary)
                            Spacer()
                            Text(PriceFormatter.usd(HoldingValuation.effectiveUnitValue(
                                unitMarketPrice: item.unitMarketPrice,
                                customMarketValue: nil,
                                isGraded: true,
                                company: gradingCompany,
                                grade: gradeValue
                            )))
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

                    if !isGraded && !isSealed && HoldingValuation.conditionMultiplier(condition) != 1.0 && item.unitMarketPrice > 0 {
                        HStack {
                            Text("Est. \(condition.rawValue) value (\(Int((HoldingValuation.conditionMultiplier(condition) * 100).rounded()))% of NM)")
                                .foregroundStyle(.secondary)
                            Spacer()
                            Text(PriceFormatter.usd(HoldingValuation.effectiveUnitValue(
                                unitMarketPrice: item.unitMarketPrice, customMarketValue: nil, isGraded: false,
                                company: nil, grade: nil, condition: condition)))
                                .monospacedDigit()
                                .foregroundStyle(.secondary)
                        }
                        .font(.subheadline)
                    }

                    HStack {
                        Text("Holding value")
                            .font(.subheadline.weight(.semibold))
                        Spacer()
                        Text(PriceFormatter.usd(previewUnit * Double(quantity)))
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

                    Button {
                        Task { await refreshPrice() }
                    } label: {
                        Label("Refresh live price", systemImage: "arrow.clockwise")
                    }
                    .disabled(isRefreshing)

                    DatePicker("Purchase Date", selection: $purchaseDate, displayedComponents: .date)
                } header: {
                    Text("Valuation & Cost Basis")
                } footer: {
                    Text("Leave Market Value blank (Auto) to use live pricing\(isGraded ? " or a grade-based estimate marked Est." : ""). A value you enter here is kept through price refreshes. Clear it to go back to Auto.")
                }

                Section("Notes") {
                    TextField("Notes", text: $notes, axis: .vertical)
                        .lineLimit(2...4)
                }

                Section {
                    Button(role: .destructive) {
                        confirmDelete = true
                    } label: {
                        Label("Remove from Collection", systemImage: "trash")
                    }
                }
            }
            .scrollContentBackground(.hidden)
            .background(CollectorTheme.background.ignoresSafeArea())
            .navigationTitle("Edit Holding")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Save") { save() }
                        .bold()
                }
            }
            .confirmationDialog("Remove this holding?", isPresented: $confirmDelete, titleVisibility: .visible) {
                Button("Remove", role: .destructive) {
                    modelContext.delete(item)
                    try? modelContext.save()
                    onChange()
                    dismiss()
                }
            }
            .onAppear(perform: load)
            .task {
                if item.unitMarketPrice <= 0 { await refreshPrice() }
            }
        }
    }

    private func load() {
        guard !loaded else { return }
        loaded = true
        quantity = max(1, item.quantity)
        isGraded = item.isGraded
        if let known = item.gradingCompany {
            gradingCompany = known
        } else {
            let raw = (item.gradingCompanyRaw ?? "").uppercased()
            gradingCompany = GradingCompany.allCases.first(where: { raw.hasPrefix($0.rawValue) }) ?? .psa
        }
        let stored = GradeCatalog.canonicalGrade(item.gradeValue)
        gradeValue = stored.isEmpty ? "10" : stored
        certNumber = item.certNumber ?? ""
        condition = CardCondition(rawValue: item.conditionRaw) ?? .nearMint
        costBasisText = MoneyParser.text(item.unitCostBasis)
        customMarketValueText = MoneyParser.text(item.customGradedValueOverride)
        purchaseDate = item.purchaseDate
        notes = item.notes
    }

    private func refreshPrice() async {
        isRefreshing = true
        defer { isRefreshing = false }
        if let detail = try? await PricingAPIClient.shared.fetchItemDetail(id: item.catalogId) {
            let variantPrice = detail.variants.first(where: { $0.name.caseInsensitiveCompare(item.variantName) == .orderedSame })?.marketPrice
            if let p = [variantPrice, detail.marketPrice].compactMap({ $0 }).first(where: { $0 > 0 }) {
                item.unitMarketPrice = p
                item.lastPriceSyncAt = Date()
                try? modelContext.save()
                onChange()
            }
        }
    }

    private func save() {
        item.quantity = max(1, quantity)
        item.isGraded = isGraded && !isSealed
        item.gradingCompanyRaw = item.isGraded ? gradingCompany.rawValue : nil
        item.gradeValue = item.isGraded ? GradeCatalog.canonicalGrade(gradeValue) : nil
        item.certNumber = item.isGraded && !certNumber.isEmpty ? certNumber : nil
        item.conditionRaw = (isSealed ? CardCondition.factorySealed : condition).rawValue
        item.unitCostBasis = MoneyParser.parse(costBasisText) ?? 0
        item.customGradedValueOverride = customValue.flatMap { $0 > 0 ? $0 : nil }
        item.purchaseDate = purchaseDate
        item.notes = notes
        try? modelContext.save()
        onChange()
        dismiss()
    }
}
