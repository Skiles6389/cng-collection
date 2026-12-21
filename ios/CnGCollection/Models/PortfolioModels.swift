import Foundation
import SwiftData

@Model
final class OwnedItem {
    var id: UUID
    var catalogId: String
    var name: String
    var setName: String
    var setCode: String
    var cardNumber: String?
    var languageRaw: String
    var categoryRaw: String
    var imageUrl: String?
    var variantName: String

    // Ownership & grading
    var quantity: Int
    var conditionRaw: String
    var isGraded: Bool
    var gradingCompanyRaw: String?
    var gradeValue: String?
    var certNumber: String?

    // Financial tracking
    var unitCostBasis: Double
    var unitMarketPrice: Double
    var customGradedValueOverride: Double?
    var purchaseDate: Date
    var addedAt: Date
    var lastPriceSyncAt: Date?
    var notes: String

    init(
        id: UUID = UUID(),
        catalogId: String,
        name: String,
        setName: String,
        setCode: String = "",
        cardNumber: String? = nil,
        language: ItemLanguage = .english,
        category: ItemCategory = .single,
        imageUrl: String? = nil,
        variantName: String = "Normal",
        quantity: Int = 1,
        condition: CardCondition = .nearMint,
        isGraded: Bool = false,
        gradingCompany: GradingCompany? = nil,
        gradeValue: String? = nil,
        certNumber: String? = nil,
        unitCostBasis: Double = 0,
        unitMarketPrice: Double = 0,
        customGradedValueOverride: Double? = nil,
        purchaseDate: Date = Date(),
        addedAt: Date = Date(),
        lastPriceSyncAt: Date? = Date(),
        notes: String = ""
    ) {
        self.id = id
        self.catalogId = catalogId
        self.name = name
        self.setName = setName
        self.setCode = setCode
        self.cardNumber = cardNumber
        self.languageRaw = language.rawValue
        self.categoryRaw = category.rawValue
        self.imageUrl = imageUrl
        self.variantName = variantName
        self.quantity = max(1, quantity)
        self.conditionRaw = condition.rawValue
        self.isGraded = isGraded
        self.gradingCompanyRaw = gradingCompany?.rawValue
        self.gradeValue = gradeValue
        self.certNumber = certNumber
        self.unitCostBasis = max(0, unitCostBasis)
        self.unitMarketPrice = max(0, unitMarketPrice)
        self.customGradedValueOverride = customGradedValueOverride
        self.purchaseDate = purchaseDate
        self.addedAt = addedAt
        self.lastPriceSyncAt = lastPriceSyncAt
        self.notes = notes
    }

    var language: ItemLanguage {
        ItemLanguage(rawValue: languageRaw) ?? .english
    }

    var category: ItemCategory {
        ItemCategory(rawValue: categoryRaw) ?? .single
    }

    var gradingCompany: GradingCompany? {
        GradingCompany.parse(gradingCompanyRaw)
    }

    var condition: CardCondition {
        CardCondition(rawValue: conditionRaw) ?? .nearMint
    }

    /// Badge for the holding row: "PSA 6" for slabs, "LP" etc. for raw singles, "Sealed" for sealed.
    var statusBadge: String? {
        if let grade = gradeDisplayBadge { return grade }
        if category == .sealed { return "Sealed" }
        return condition == .factorySealed ? "NM" : condition.rawValue
    }

    /// True when the user typed their own market value (e.g. an exact eBay sold comp).
    var hasCustomMarketValue: Bool {
        (customGradedValueOverride ?? 0) > 0
    }

    /// True when the displayed value is an estimate (grade-based, or a played/damaged
    /// condition multiplier) rather than a live price or a user-entered value.
    var isEstimatedValue: Bool {
        guard !hasCustomMarketValue, unitMarketPrice > 0 else { return false }
        if isGraded { return true }
        return category == .single && HoldingValuation.conditionMultiplier(condition) != 1.0
    }

    var effectiveUnitValue: Double {
        HoldingValuation.effectiveUnitValue(
            unitMarketPrice: unitMarketPrice,
            customMarketValue: customGradedValueOverride,
            isGraded: isGraded,
            company: gradingCompany,
            grade: gradeValue,
            condition: condition
        )
    }

    var totalValue: Double {
        effectiveUnitValue * Double(quantity)
    }

    var totalCostBasis: Double {
        unitCostBasis * Double(quantity)
    }

    var unrealizedGain: Double {
        totalValue - totalCostBasis
    }

    var unrealizedGainPercent: Double {
        guard totalCostBasis > 0 else { return 0 }
        return (unrealizedGain / totalCostBasis) * 100.0
    }

    var gradeDisplayBadge: String? {
        guard isGraded, let company = gradingCompanyRaw, !company.isEmpty else { return nil }
        let grade = GradeCatalog.canonicalGrade(gradeValue)
        return grade.isEmpty ? company : "\(company) \(grade)"
    }
}

@Model
final class PortfolioSnapshot {
    var dateKey: String // YYYY-MM-DD
    var date: Date
    var totalValue: Double
    var totalCostBasis: Double

    init(dateKey: String, date: Date = Date(), totalValue: Double, totalCostBasis: Double) {
        self.dateKey = dateKey
        self.date = date
        self.totalValue = totalValue
        self.totalCostBasis = totalCostBasis
    }
}

enum PortfolioFilter: String, CaseIterable, Identifiable {
    case all = "All"
    case english = "English"
    case japanese = "Japanese"
    case slabs = "Slabs"
    case sealed = "Sealed"

    var id: String { rawValue }
}

enum PortfolioSortOption: String, CaseIterable, Identifiable {
    case valueDesc = "Value"
    case gainPercentDesc = "Gain %"
    case nameAsc = "Name"
    case dateAddedDesc = "Date Added"

    var id: String { rawValue }
}

struct PortfolioLineInput {
    let quantity: Int
    let unitMarketPrice: Double
    let unitCostBasis: Double
    let isGraded: Bool
    let customGradedValueOverride: Double?
    let language: ItemLanguage
    let category: ItemCategory

    let gradingCompany: GradingCompany?
    let gradeValue: String?
    let condition: CardCondition

    init(
        quantity: Int,
        unitMarketPrice: Double,
        unitCostBasis: Double,
        isGraded: Bool,
        customGradedValueOverride: Double?,
        language: ItemLanguage,
        category: ItemCategory,
        gradingCompany: GradingCompany? = nil,
        gradeValue: String? = nil,
        condition: CardCondition = .nearMint
    ) {
        self.quantity = quantity
        self.unitMarketPrice = unitMarketPrice
        self.unitCostBasis = unitCostBasis
        self.isGraded = isGraded
        self.customGradedValueOverride = customGradedValueOverride
        self.language = language
        self.category = category
        self.gradingCompany = gradingCompany
        self.gradeValue = gradeValue
        self.condition = condition
    }

    var effectiveUnitValue: Double {
        HoldingValuation.effectiveUnitValue(
            unitMarketPrice: unitMarketPrice,
            customMarketValue: customGradedValueOverride,
            isGraded: isGraded,
            company: gradingCompany,
            grade: gradeValue,
            condition: condition
        )
    }
}

/// Single source of truth for what one unit of a holding is worth.
enum HoldingValuation {
    static func effectiveUnitValue(
        unitMarketPrice: Double,
        customMarketValue: Double?,
        isGraded: Bool,
        company: GradingCompany?,
        grade: String?,
        condition: CardCondition = .nearMint
    ) -> Double {
        if let custom = customMarketValue, custom > 0 {
            return custom
        }
        let raw = max(0, unitMarketPrice)
        if isGraded {
            guard raw > 0 else { return raw }
            let mult = GradeCatalog.estimatedMultiplier(company: company, grade: grade)
            return (raw * mult * 100).rounded() / 100
        }
        let mult = conditionMultiplier(condition)
        if mult == 1.0 { return raw }
        return (raw * mult * 100).rounded() / 100
    }

    /// Raw singles: live market prices are Near Mint. Played conditions are estimated from NM.
    static func conditionMultiplier(_ condition: CardCondition) -> Double {
        switch condition {
        case .nearMint, .factorySealed: return 1.0
        case .lightlyPlayed: return 0.82
        case .moderatelyPlayed: return 0.62
        case .heavilyPlayed: return 0.42
        case .damaged: return 0.25
        }
    }
}

struct PortfolioSummary: Equatable {
    let totalValue: Double
    let totalCostBasis: Double
    let unrealizedGain: Double
    let unrealizedGainPercent: Double
    let totalUnits: Int
    let englishValue: Double
    let japaneseValue: Double
    let slabsValue: Double
    let sealedValue: Double
}

enum PortfolioMath {
    static func summarize(_ lines: [PortfolioLineInput]) -> PortfolioSummary {
        var totalValue = 0.0
        var totalCost = 0.0
        var totalUnits = 0
        var englishValue = 0.0
        var japaneseValue = 0.0
        var slabsValue = 0.0
        var sealedValue = 0.0

        for line in lines {
            let qty = max(0, line.quantity)
            let lineVal = line.effectiveUnitValue * Double(qty)
            let lineCost = line.unitCostBasis * Double(qty)
            totalValue += lineVal
            totalCost += lineCost
            totalUnits += qty

            if line.isGraded {
                slabsValue += lineVal
            } else if line.category == .sealed {
                sealedValue += lineVal
            } else if line.language == .japanese {
                japaneseValue += lineVal
            } else {
                englishValue += lineVal
            }
        }

        let gain = totalValue - totalCost
        let gainPct = totalCost > 0 ? (gain / totalCost) * 100.0 : 0.0

        return PortfolioSummary(
            totalValue: round2(totalValue),
            totalCostBasis: round2(totalCost),
            unrealizedGain: round2(gain),
            unrealizedGainPercent: round2(gainPct),
            totalUnits: totalUnits,
            englishValue: round2(englishValue),
            japaneseValue: round2(japaneseValue),
            slabsValue: round2(slabsValue),
            sealedValue: round2(sealedValue)
        )
    }

    static func summarize(items: [OwnedItem]) -> PortfolioSummary {
        summarize(items.map {
            PortfolioLineInput(
                quantity: $0.quantity,
                unitMarketPrice: $0.unitMarketPrice,
                unitCostBasis: $0.unitCostBasis,
                isGraded: $0.isGraded,
                customGradedValueOverride: $0.customGradedValueOverride,
                language: $0.language,
                category: $0.category,
                gradingCompany: $0.gradingCompany,
                gradeValue: $0.gradeValue,
                condition: $0.condition
            )
        })
    }

    static func todayDateKey(_ date: Date = Date()) -> String {
        let f = DateFormatter()
        f.calendar = Calendar(identifier: .gregorian)
        f.locale = Locale(identifier: "en_US_POSIX")
        f.dateFormat = "yyyy-MM-dd"
        return f.string(from: date)
    }

    private static func round2(_ v: Double) -> Double {
        (v * 100.0).rounded() / 100.0
    }
}
