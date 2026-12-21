import Foundation

/// Direct access to the free, public tcgcsv.com mirror of TCGplayer prices.
/// Used for Japanese singles (TCGdex usually has no TCGplayer USD price for them),
/// as a fallback when TCGdex lacks a price, and for sealed product search.
actor TcgcsvClient {
    static let shared = TcgcsvClient()
    static let englishCategory = 3
    static let japaneseCategory = 85

    struct Group: Decodable {
        let groupId: Int
        let name: String
        let abbreviation: String?
    }

    struct PriceRow {
        let productId: Int
        let subTypeName: String
        let marketPrice: Double?
        let lowPrice: Double?
        let midPrice: Double?
        let highPrice: Double?
    }

    struct Product {
        let productId: Int
        let name: String
        let imageUrl: String?
        let number: String?
        var isSealed: Bool { number == nil }
    }

    private var groupsCache: [Int: [Group]] = [:]
    private var productsCache: [String: [Product]] = [:]
    private var pricesCache: [String: [PriceRow]] = [:]

    private func fetchJSON(_ urlString: String) async -> Any? {
        guard let url = URL(string: urlString) else { return nil }
        var req = URLRequest(url: url)
        req.timeoutInterval = 20
        req.setValue("application/json", forHTTPHeaderField: "Accept")
        guard let (data, response) = try? await URLSession.shared.data(for: req),
              let http = response as? HTTPURLResponse, (200...299).contains(http.statusCode) else { return nil }
        return try? JSONSerialization.jsonObject(with: data)
    }

    private func results(_ json: Any?) -> [[String: Any]] {
        ((json as? [String: Any])?["results"] as? [[String: Any]]) ?? []
    }

    func groups(category: Int) async -> [Group] {
        if let cached = groupsCache[category] { return cached }
        let rows = results(await fetchJSON("https://tcgcsv.com/tcgplayer/\(category)/groups"))
        let groups = rows.compactMap { row -> Group? in
            guard let id = TcgDexPricingParser.int(row["groupId"]), let name = row["name"] as? String else { return nil }
            return Group(groupId: id, name: name, abbreviation: row["abbreviation"] as? String)
        }
        if !groups.isEmpty { groupsCache[category] = groups }
        return groups
    }

    func products(category: Int, groupId: Int) async -> [Product] {
        let key = "\(category)-\(groupId)"
        if let cached = productsCache[key] { return cached }
        let rows = results(await fetchJSON("https://tcgcsv.com/tcgplayer/\(category)/\(groupId)/products"))
        let products = rows.compactMap { row -> Product? in
            guard let id = TcgDexPricingParser.int(row["productId"]), let name = row["name"] as? String else { return nil }
            let ext = (row["extendedData"] as? [[String: Any]]) ?? []
            let number = ext.first(where: { ($0["name"] as? String) == "Number" })?["value"] as? String
            return Product(productId: id, name: name, imageUrl: row["imageUrl"] as? String, number: number)
        }
        if !products.isEmpty { productsCache[key] = products }
        return products
    }

    func prices(category: Int, groupId: Int) async -> [PriceRow] {
        let key = "\(category)-\(groupId)"
        if let cached = pricesCache[key] { return cached }
        let rows = results(await fetchJSON("https://tcgcsv.com/tcgplayer/\(category)/\(groupId)/prices"))
        let prices = rows.compactMap { row -> PriceRow? in
            guard let id = TcgDexPricingParser.int(row["productId"]) else { return nil }
            return PriceRow(
                productId: id,
                subTypeName: (row["subTypeName"] as? String) ?? "Normal",
                marketPrice: TcgDexPricingParser.positive(row["marketPrice"]),
                lowPrice: TcgDexPricingParser.positive(row["lowPrice"]),
                midPrice: TcgDexPricingParser.positive(row["midPrice"]),
                highPrice: TcgDexPricingParser.positive(row["highPrice"])
            )
        }
        if !prices.isEmpty { pricesCache[key] = prices }
        return prices
    }

    static func normalizeNumber(_ raw: String?) -> String {
        guard var s = raw?.trimmingCharacters(in: .whitespacesAndNewlines).lowercased(), !s.isEmpty else { return "" }
        if let slash = s.firstIndex(of: "/") { s = String(s[..<slash]) }
        while s.count > 1 && s.hasPrefix("0") { s.removeFirst() }
        return s
    }

    /// Finds the tcgcsv group matching a TCGdex set.
    func findGroup(category: Int, setId: String?, setName: String?) async -> Group? {
        let all = await groups(category: category)
        if let setId, !setId.isEmpty {
            let prefix = setId.lowercased() + ":"
            if let g = all.first(where: { $0.name.lowercased().hasPrefix(prefix) }) { return g }
        }
        if let setName, !setName.isEmpty {
            let target = setName.lowercased()
            if let g = all.first(where: { $0.name.lowercased() == target }) { return g }
            if let g = all.first(where: { $0.name.lowercased().hasSuffix(": " + target) }) { return g }
        }
        if let setId, !setId.isEmpty,
           let g = all.first(where: { ($0.abbreviation ?? "").lowercased() == setId.lowercased() }) { return g }
        return nil
    }

    /// Looks up TCGplayer USD variants for a card by product id, or by set + collector number.
    func cardVariants(
        language: ItemLanguage,
        productIds: [Int],
        setId: String?,
        setName: String?,
        localId: String?
    ) async -> [PriceVariant] {
        let categories = language == .japanese
            ? [Self.japaneseCategory, Self.englishCategory]
            : [Self.englishCategory, Self.japaneseCategory]

        for category in categories {
            guard let group = await findGroup(category: category, setId: setId, setName: setName) else { continue }
            let products = await products(category: category, groupId: group.groupId)
            guard !products.isEmpty else { continue }

            var productId: Int? = products.first(where: { productIds.contains($0.productId) })?.productId
            if productId == nil {
                let wanted = Self.normalizeNumber(localId)
                if !wanted.isEmpty {
                    productId = products.first(where: { !$0.isSealed && Self.normalizeNumber($0.number) == wanted })?.productId
                }
            }
            guard let productId else { continue }
            let rows = await prices(category: category, groupId: group.groupId).filter { $0.productId == productId }
            let variants = Self.toVariants(rows)
            if variants.contains(where: { ($0.marketPrice ?? 0) > 0 }) { return variants }
        }
        return []
    }

    static func toVariants(_ rows: [PriceRow]) -> [PriceVariant] {
        let sorted = rows.sorted {
            let l = TcgDexPricingParser.variantRank($0.subTypeName.replacingOccurrences(of: " ", with: "-"))
            let r = TcgDexPricingParser.variantRank($1.subTypeName.replacingOccurrences(of: " ", with: "-"))
            return l < r
        }
        return sorted.map {
            PriceVariant(
                name: $0.subTypeName,
                marketPrice: $0.marketPrice ?? $0.midPrice ?? $0.lowPrice,
                lowPrice: $0.lowPrice,
                midPrice: $0.midPrice,
                highPrice: $0.highPrice,
                currency: "USD"
            )
        }
    }

    /// Sealed product search without the Worker: tcgcsv groups matching any query token,
    /// then sealed products (no card number) whose name + set contains every token.
    func searchSealed(query: String, limit: Int) async -> [CatalogItem] {
        let tokens = query.lowercased()
            .split(whereSeparator: { !$0.isLetter && !$0.isNumber })
            .map(String.init)
            .filter { $0 != "sealed" && $0 != "pokemon" }
        guard !tokens.isEmpty else { return [] }

        var out: [CatalogItem] = []
        let now = ISO8601DateFormatter().string(from: Date())
        for (category, language) in [(Self.englishCategory, ItemLanguage.english), (Self.japaneseCategory, ItemLanguage.japanese)] {
            let all = await groups(category: category)
            let matchingGroups = all.filter { g in
                let name = g.name.lowercased()
                return tokens.contains(where: { name.contains($0) })
            }.prefix(4)

            for group in matchingGroups {
                let products = await products(category: category, groupId: group.groupId).filter { $0.isSealed }
                let prices = await prices(category: category, groupId: group.groupId)
                for product in products {
                    let haystack = (product.name + " " + group.name).lowercased()
                    guard tokens.allSatisfy({ haystack.contains($0) }) else { continue }
                    let rows = prices.filter { $0.productId == product.productId }
                    let variants = Self.toVariants(rows)
                    let market = variants.compactMap { $0.marketPrice }.first
                    out.append(CatalogItem(
                        id: "tcgcsv-\(category)-\(group.groupId)-\(product.productId)",
                        name: product.name,
                        setName: group.name,
                        setCode: group.abbreviation ?? "",
                        cardNumber: nil,
                        language: language,
                        category: .sealed,
                        imageUrl: product.imageUrl,
                        marketPrice: market,
                        variants: variants,
                        source: "tcgcsv",
                        updatedAt: now,
                        ebayQuery: EbaySoldURLBuilder.buildQuery(name: product.name, setName: nil, cardNumber: nil, language: language, category: .sealed)
                    ))
                    if out.count >= limit { return out }
                }
            }
        }
        return out
    }

    /// Detail for a tcgcsv item id of the form tcgcsv-{category}-{groupId}-{productId}.
    func sealedDetail(id: String) async -> CatalogItemDetail? {
        let parts = id.split(separator: "-").map(String.init)
        guard parts.count == 4, parts[0] == "tcgcsv",
              let category = Int(parts[1]), let groupId = Int(parts[2]), let productId = Int(parts[3]) else { return nil }
        let products = await products(category: category, groupId: groupId)
        guard let product = products.first(where: { $0.productId == productId }) else { return nil }
        let group = await groups(category: category).first(where: { $0.groupId == groupId })
        let rows = await prices(category: category, groupId: groupId).filter { $0.productId == productId }
        let variants = Self.toVariants(rows)
        let language: ItemLanguage = category == Self.japaneseCategory ? .japanese : .english
        let categoryKind: ItemCategory = product.isSealed ? .sealed : .single
        return CatalogItemDetail(
            id: id,
            name: product.name,
            setName: group?.name ?? "",
            setCode: group?.abbreviation ?? "",
            cardNumber: product.number,
            language: language,
            category: categoryKind,
            imageUrl: product.imageUrl,
            marketPrice: variants.compactMap { $0.marketPrice }.first,
            variants: variants,
            source: "tcgcsv",
            updatedAt: ISO8601DateFormatter().string(from: Date()),
            ebayQuery: EbaySoldURLBuilder.buildQuery(name: product.name, setName: nil, cardNumber: product.number, language: language, category: categoryKind),
            rarity: nil,
            priceHistory: []
        )
    }
}

/// EUR to USD rate from the free Frankfurter API, cached for the session.
actor FXRateProvider {
    static let shared = FXRateProvider()
    private var cached: Double?

    func eurToUsd() async -> Double {
        if let cached { return cached }
        guard let url = URL(string: "https://api.frankfurter.app/latest?from=EUR&to=USD") else {
            return TcgDexPricingParser.fallbackEurToUsd
        }
        var req = URLRequest(url: url)
        req.timeoutInterval = 8
        if let (data, _) = try? await URLSession.shared.data(for: req),
           let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
           let rates = json["rates"] as? [String: Any],
           let usd = TcgDexPricingParser.positive(rates["USD"]) {
            cached = usd
            return usd
        }
        return TcgDexPricingParser.fallbackEurToUsd
    }
}
