import Foundation

/// Parses the live pricing block that TCGdex embeds in card detail payloads.
///
/// Real shapes observed on 2026-12-21:
/// - \`pricing.tcgplayer\` is an object whose variant keys vary per card:
///   \`holofoil\`, \`normal\`, \`reverse-holofoil\`, \`1st-edition-holofoil\`,
///   \`1st-edition\`, \`unlimited-holofoil\`, \`unlimited\`, ... each holding
///   \`marketPrice\`, \`lowPrice\`, \`midPrice\`, \`highPrice\`, \`directLowPrice\`.
///   It can be \`null\` (common for Japanese cards).
/// - \`pricing.cardmarket\` is EUR and exposes \`trend\`, \`avg\`, \`avg7\`, \`avg30\`, \`low\`
///   (plus \`-holo\` versions).
/// - \`variants_detailed[].thirdParty.tcgplayer\` is the TCGplayer product id, which
///   lets us look the card up directly on tcgcsv.com when TCGdex has no USD price.
enum TcgDexPricingParser {
    static let fallbackEurToUsd = 1.08

    struct Parsed {
        var variants: [PriceVariant] = []
        var marketPrice: Double? = nil
        /// True when marketPrice came from Cardmarket EUR converted to USD.
        var usedCardmarketFallback = false
        var tcgplayerProductIds: [Int] = []
        var setId: String? = nil
        var setName: String? = nil
        var localId: String? = nil
        var name: String? = nil
    }

    static func double(_ any: Any?) -> Double? {
        guard let any, !(any is NSNull) else { return nil }
        if let n = any as? NSNumber {
            // Booleans bridge to NSNumber too; reject them.
            if CFGetTypeID(n) == CFBooleanGetTypeID() { return nil }
            return n.doubleValue
        }
        if let s = any as? String { return Double(s) }
        return nil
    }

    static func int(_ any: Any?) -> Int? {
        guard let d = double(any) else { return nil }
        return Int(d)
    }

    static func variantDisplayName(_ key: String) -> String {
        switch key.lowercased() {
        case "normal": return "Normal"
        case "holofoil", "holo": return "Holofoil"
        case "reverse-holofoil", "reverse holofoil": return "Reverse Holofoil"
        case "1st-edition-holofoil": return "1st Edition Holofoil"
        case "1st-edition": return "1st Edition"
        case "unlimited-holofoil": return "Unlimited Holofoil"
        case "unlimited": return "Unlimited"
        default:
            return key.split(separator: "-").map { $0.prefix(1).uppercased() + $0.dropFirst() }.joined(separator: " ")
        }
    }

    /// Lower rank = preferred default variant. Unlimited / standard printings beat 1st edition.
    static func variantRank(_ key: String) -> Int {
        let k = key.lowercased()
        let first = k.contains("1st")
        if first { return 6 }
        if k == "unlimited-holofoil" { return 0 }
        if k == "holofoil" { return 1 }
        if k == "normal" { return 2 }
        if k == "unlimited" { return 3 }
        if k.contains("reverse") { return 4 }
        return 5
    }

    static func parse(_ root: [String: Any], eurToUsd: Double = fallbackEurToUsd) -> Parsed {
        var parsed = Parsed()
        parsed.name = root["name"] as? String
        if let lid = root["localId"] { parsed.localId = (lid as? String) ?? double(lid).map { String(Int($0)) } }
        if let set = root["set"] as? [String: Any] {
            parsed.setId = set["id"] as? String
            parsed.setName = set["name"] as? String
        }

        var pricingBlocks: [[String: Any]] = []
        if let p = root["pricing"] as? [String: Any] { pricingBlocks.append(p) }
        var productIds: [Int] = []
        for v in (root["variants_detailed"] as? [[String: Any]]) ?? [] {
            if let p = v["pricing"] as? [String: Any] { pricingBlocks.append(p) }
            if let tp = v["thirdParty"] as? [String: Any], let pid = int(tp["tcgplayer"]) {
                productIds.append(pid)
            }
        }

        // TCGplayer (USD), merged across the top-level block and variant blocks.
        var tcgVariants: [String: [String: Any]] = [:]
        for block in pricingBlocks {
            guard let tcg = block["tcgplayer"] as? [String: Any] else { continue }
            if let pid = int(tcg["productId"]) { productIds.append(pid) }
            for (key, value) in tcg {
                guard let v = value as? [String: Any] else { continue }
                if let pid = int(v["productId"]) { productIds.append(pid) }
                if tcgVariants[key] == nil { tcgVariants[key] = v }
            }
        }
        var seen = Set<Int>()
        parsed.tcgplayerProductIds = productIds.filter { seen.insert($0).inserted }

        let orderedKeys = tcgVariants.keys.sorted {
            let l = variantRank($0), r = variantRank($1)
            return l == r ? $0 < $1 : l < r
        }
        for key in orderedKeys {
            let v = tcgVariants[key]!
            let market = positive(v["marketPrice"]) ?? positive(v["midPrice"]) ?? positive(v["lowPrice"])
            let variant = PriceVariant(
                name: variantDisplayName(key),
                marketPrice: market,
                lowPrice: positive(v["lowPrice"]),
                midPrice: positive(v["midPrice"]),
                highPrice: positive(v["highPrice"]),
                currency: "USD"
            )
            parsed.variants.append(variant)
            if parsed.marketPrice == nil, let market { parsed.marketPrice = market }
        }

        // Cardmarket (EUR) fallback when no USD TCGplayer price exists.
        if parsed.marketPrice == nil {
            for block in pricingBlocks {
                guard let cm = block["cardmarket"] as? [String: Any] else { continue }
                let regularKeys = ["trend", "avg7", "avg", "avg30", "low"]
                let holoKeys = ["trend-holo", "avg7-holo", "avg-holo", "avg30-holo", "low-holo"]
                var eur: Double? = nil
                for key in regularKeys + holoKeys {
                    if let v = positive(cm[key]) { eur = v; break }
                }
                guard let eur else { continue }
                let rate = eurToUsd > 0 ? eurToUsd : fallbackEurToUsd
                func usd(_ key: String) -> Double? { positive(cm[key]).map { round2($0 * rate) } }
                let market = round2(eur * rate)
                parsed.marketPrice = market
                parsed.usedCardmarketFallback = true
                parsed.variants.append(PriceVariant(
                    name: "Cardmarket (EUR→USD)",
                    marketPrice: market,
                    lowPrice: usd("low"),
                    midPrice: usd("avg"),
                    highPrice: nil,
                    currency: "USD"
                ))
                break
            }
        }
        return parsed
    }

    static func positive(_ any: Any?) -> Double? {
        guard let d = double(any), d > 0, d.isFinite else { return nil }
        return d
    }

    static func round2(_ v: Double) -> Double { (v * 100).rounded() / 100 }
}
