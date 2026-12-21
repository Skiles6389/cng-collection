import SwiftData
import SwiftUI

struct AddItemSheet: View {
    @Environment(\.dismiss) private var dismiss
    @Environment(\.modelContext) private var modelContext

    let catalogItem: CatalogItem
    var initialVariantName: String? = nil
    var initialMarketPrice: Double? = nil
    var initialGrade: GradeOption = .raw

    @State private var quantity: Int = 1
    @State private var isGraded: Bool = false
    @State private var gradingCompany: GradingCompany = .psa
    @State private var gradeValue: String = "10"
    @State private var certNumber: String = ""
    @State private var condition: CardCondition = .nearMint
    @State private var costBasisText: String = ""
    @State private var customGradedValueText: String = ""
    @State private var purchaseDate: Date = Date()
    @State private var notes: String = ""

    private let gradeChoices = ["10", "9.5", "9", "8.5", "8", "7", "6", "Pristine 10", "Black Label 10"]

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

                    if catalogItem.category == .single {
                        Toggle("Graded Slab", isOn: $isGraded)
                    }

                    if isGraded {
                        Picker("Grading Company", selection: $gradingCompany) {
                            ForEach(GradingCompany.allCases) { company in
                                Text(company.rawValue).tag(company)
                            }
                        }
                        Picker("Grade", selection: $gradeValue) {
                            ForEach(gradeChoices, id: \.self) { g in
                                Text(g).tag(g)
                            }
                        }
                        TextField("Cert # (optional)", text: $certNumber)
                            .keyboardType(.asciiCapable)
                    } else {
                        Picker("Condition", selection: $condition) {
                            ForEach(CardCondition.allCases) { cond in
                                Text(cond.rawValue).tag(cond)
                            }
                        }
                    }
                }

                Section("Valuation & Cost Basis") {
                    HStack {
                        Text("Cost Paid (per unit)")
                        Spacer()
                        TextField("$0.00", text: $costBasisText)
                            .keyboardType(.decimalPad)
                            .multilineTextAlignment(.trailing)
                    }

                    if isGraded {
                        HStack {
                            Text("Custom Slab Value")
                            Spacer()
                            TextField("Optional USD", text: $customGradedValueText)
                                .keyboardType(.decimalPad)
                                .multilineTextAlignment(.trailing)
                        }
                    }

                    DatePicker("Purchase Date", selection: $purchaseDate, displayedComponents: .date)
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
                }
            }
            .onAppear {
                if catalogItem.category == .sealed {
                    condition = .factorySealed
                    isGraded = false
                } else if initialGrade != .raw {
                    isGraded = true
                    if initialGrade.rawValue.hasPrefix("PSA") { gradingCompany = .psa }
                    else if initialGrade.rawValue.hasPrefix("CGC") { gradingCompany = .cgc }
                    else if initialGrade.rawValue.hasPrefix("BGS") { gradingCompany = .bgs }
                    gradeValue = initialGrade.rawValue.split(separator: " ").last.map(String.init) ?? "10"
                }
                if let mkt = initialMarketPrice ?? catalogItem.marketPrice, costBasisText.isEmpty {
                    costBasisText = String(format: "%.2f", mkt)
                }
            }
        }
    }

    private func saveItem() {
        let cost = Double(costBasisText.replacingOccurrences(of: "$", with: "")) ?? 0
        let customSlabVal = Double(customGradedValueText.replacingOccurrences(of: "$", with: ""))
        let market = initialMarketPrice ?? catalogItem.marketPrice ?? cost

        let owned = OwnedItem(
            catalogId: catalogItem.id,
            name: catalogItem.name,
            setName: catalogItem.setName,
            setCode: catalogItem.setCode,
            cardNumber: catalogItem.cardNumber,
            language: catalogItem.language,
            category: catalogItem.category,
            imageUrl: catalogItem.imageUrl,
            variantName: initialVariantName ?? catalogItem.variants.first?.name ?? "Normal",
            quantity: quantity,
            condition: condition,
            isGraded: isGraded,
            gradingCompany: isGraded ? gradingCompany : nil,
            gradeValue: isGraded ? gradeValue : nil,
            certNumber: isGraded && !certNumber.isEmpty ? certNumber : nil,
            unitCostBasis: cost,
            unitMarketPrice: market,
            customGradedValueOverride: isGraded ? customSlabVal : nil,
            purchaseDate: purchaseDate,
            notes: notes
        )
        modelContext.insert(owned)
        try? modelContext.save()
        dismiss()
    }
}
