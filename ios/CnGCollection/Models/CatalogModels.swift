import Foundation

enum ItemLanguage: String, Codable, CaseIterable, Identifiable {
    case english = "en"
    case japanese = "ja"

    var id: String { rawValue }

    var label: String {
        switch self {
        case .english: return "EN"
        case .japanese: return "JP"
        }
    }

    var fullName: String {
        switch self {
        case .english: return "English"
        case .japanese: return "Japanese"
        }
    }
}

enum ItemCategory: String, Codable, CaseIterable, Identifiable {
    case single = "single"
    case sealed = "sealed"

    var id: String { rawValue }

    var label: String {
        switch self {
        case .single: return "Single"
        case .sealed: return "Sealed"
        }
    }
}

enum SearchFilterType: String, CaseIterable, Identifiable {
    case all = "all"
    case english = "english"
    case japanese = "japanese"
    case sealed = "sealed"

    var id: String { rawValue }

    var title: String {
        switch self {
        case .all: return "All"
        case .english: return "English"
        case .japanese: return "Japanese"
        case .sealed: return "Sealed"
        }
    }
}

enum GradeOption: String, CaseIterable, Identifiable {
    case raw = "Raw"
    case psa10 = "PSA 10"
    case psa9 = "PSA 9"
    case psa8 = "PSA 8"
    case cgc10 = "CGC 10"
    case bgs95 = "BGS 9.5"

    var id: String { rawValue }
}

enum CardCondition: String, Codable, CaseIterable, Identifiable {
    case nearMint = "NM"
    case lightlyPlayed = "LP"
    case moderatelyPlayed = "MP"
    case heavilyPlayed = "HP"
    case damaged = "DMG"
    case factorySealed = "Factory Sealed"

    var id: String { rawValue }
}

struct PriceVariant: Codable, Hashable, Identifiable {
    var id: String { name }
    let name: String
    let marketPrice: Double?
    let lowPrice: Double?
    let midPrice: Double?
    let highPrice: Double?
    let currency: String
}

struct PriceHistoryPoint: Codable, Hashable, Identifiable {
    var id: String { date }
    let date: String
    let marketPrice: Double

    var parsedDate: Date? {
        let formatter = DateFormatter()
        formatter.calendar = Calendar(identifier: .gregorian)
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.dateFormat = "yyyy-MM-dd"
        return formatter.date(from: date)
    }
}

struct CatalogItem: Codable, Hashable, Identifiable {
    let id: String
    let name: String
    let setName: String
    let setCode: String
    let cardNumber: String?
    let language: ItemLanguage
    let category: ItemCategory
    let imageUrl: String?
    let marketPrice: Double?
    let variants: [PriceVariant]
    let source: String
    let updatedAt: String
    let ebayQuery: String
}

struct CatalogItemDetail: Codable, Hashable, Identifiable {
    let id: String
    let name: String
    let setName: String
    let setCode: String
    let cardNumber: String?
    let language: ItemLanguage
    let category: ItemCategory
    let imageUrl: String?
    let marketPrice: Double?
    let variants: [PriceVariant]
    let source: String
    let updatedAt: String
    let ebayQuery: String
    let rarity: String?
    let priceHistory: [PriceHistoryPoint]

    func replacingPrices(marketPrice: Double?, variants: [PriceVariant], source: String) -> CatalogItemDetail {
        CatalogItemDetail(
            id: id,
            name: name,
            setName: setName,
            setCode: setCode,
            cardNumber: cardNumber,
            language: language,
            category: category,
            imageUrl: imageUrl,
            marketPrice: marketPrice,
            variants: variants,
            source: source,
            updatedAt: updatedAt,
            ebayQuery: ebayQuery,
            rarity: rarity,
            priceHistory: priceHistory
        )
    }

    func asCatalogItem() -> CatalogItem {
        CatalogItem(
            id: id,
            name: name,
            setName: setName,
            setCode: setCode,
            cardNumber: cardNumber,
            language: language,
            category: category,
            imageUrl: imageUrl,
            marketPrice: marketPrice,
            variants: variants,
            source: source,
            updatedAt: updatedAt,
            ebayQuery: ebayQuery
        )
    }
}

struct SearchResponse: Codable {
    let query: String
    let type: String
    let count: Int
    let items: [CatalogItem]
}

struct MoverItem: Codable, Hashable, Identifiable {
    let id: String
    let name: String
    let setName: String
    let setCode: String
    let cardNumber: String?
    let language: ItemLanguage
    let category: ItemCategory
    let imageUrl: String?
    let marketPrice: Double?
    let variants: [PriceVariant]
    let source: String
    let updatedAt: String
    let ebayQuery: String
    let previousPrice: Double?
    let changeAmount: Double?
    let changePercent: Double?
    let hasDailyChange: Bool

    func asCatalogItem() -> CatalogItem {
        CatalogItem(
            id: id,
            name: name,
            setName: setName,
            setCode: setCode,
            cardNumber: cardNumber,
            language: language,
            category: category,
            imageUrl: imageUrl,
            marketPrice: marketPrice,
            variants: variants,
            source: source,
            updatedAt: updatedAt,
            ebayQuery: ebayQuery
        )
    }
}

struct MoversResponse: Codable {
    let hasDailyChange: Bool
    let asOfDate: String
    let gainers: [MoverItem]
    let losers: [MoverItem]
    let trending: [MoverItem]
}
