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
        var publishedOn: String? = nil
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
        var upc: String? = nil
        /// tcgcsv "CardType" / "Card Type" (e.g. "Grass", "Trainer", "Basic Energy"); singles have it, sealed products don't.
        var cardType: String? = nil
        /// tcgcsv "HP"; only real cards have it.
        var hp: String? = nil
        var isSealed: Bool {
            TcgcsvClient.isSealedProduct(name: name, number: number, cardType: cardType, hp: hp)
        }
        /// Digital code cards bundled with sealed products are not collectibles worth listing first.
        var isCodeCard: Bool { name.lowercased().hasPrefix("code card") }
    }

    private var groupsCache: [Int: [Group]] = [:]
    private var productsCache: [String: [Product]] = [:]
    private var pricesCache: [String: [PriceRow]] = [:]
    /// Every product of a category (group + product), loaded once per session for
    /// Japanese English-name search, generic sealed search and UPC barcode lookup.
    private var categoryIndex: [Int: [(group: Group, product: Product)]] = [:]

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
            return Group(groupId: id, name: name, abbreviation: row["abbreviation"] as? String, publishedOn: row["publishedOn"] as? String)
        }
        if !groups.isEmpty { groupsCache[category] = groups }
        return groups
    }

    func products(category: Int, groupId: Int) async -> [Product] {
        (await loadProducts(category: category, groupId: groupId)) ?? []
    }

    /// Products of one group, or nil when the download/decoding failed (an empty group returns []).
    private func loadProducts(category: Int, groupId: Int) async -> [Product]? {
        let key = "\(category)-\(groupId)"
        if let cached = productsCache[key] { return cached }
        guard let json = await fetchJSON("https://tcgcsv.com/tcgplayer/\(category)/\(groupId)/products"),
              let rows = (json as? [String: Any])?["results"] as? [[String: Any]] else { return nil }
        let products = rows.compactMap { row -> Product? in
            guard let id = TcgDexPricingParser.int(row["productId"]), let name = row["name"] as? String else { return nil }
            let ext = (row["extendedData"] as? [[String: Any]]) ?? []
            func extValue(_ names: [String]) -> String? {
                ext.first(where: { entry in names.contains(((entry["name"] as? String) ?? "").lowercased()) })?["value"] as? String
            }
            let number = extValue(["number"])
            let upc = extValue(["upc"])
            let cardType = extValue(["cardtype", "card type"])
            let hp = extValue(["hp"])
            return Product(productId: id, name: name, imageUrl: row["imageUrl"] as? String, number: number, upc: upc, cardType: cardType, hp: hp)
        }
        // Successful responses (including legitimately empty groups) are cached; failures are not.
        productsCache[key] = products
        return products
    }

    /// Sealed-product name patterns, mirroring worker/src/utils/classify.ts.
    static let sealedNamePatterns: [String] = [
        #"\bbooster\s+box\b"#, #"\bbooster\s+pack\b"#, #"\bbooster\s+bundle\b"#, #"\belite\s+trainer\s+box\b"#,
        #"\betb\b"#, #"\bblister\b"#, #"\bcollection\s+box\b"#, #"\bpremium\s+collection\b"#, #"\bultra[- ]premium\b"#,
        #"\bmini\s+tin\b"#, #"\btin\b"#, #"\bbuild\s*&\s*battle\b"#, #"\bstadium\b"#, #"\bcase\b"#, #"\bdisplay\b"#,
        #"\btheme\s+deck\b"#, #"\bbattle\s+deck\b"#, #"\bleague\s+battle\b"#, #"\bstarter\s+deck\b"#, #"\bsealed\b"#,
        #"\b3[- ]pack\b"#, #"\bsleeved\s+booster\b"#, #"\bchecklane\b"#, #"\bpokeball\s+tin\b"#, #"\bpok[eé]\s*ball\s+tin\b"#
    ]

    static func matchesSealedName(_ name: String) -> Bool {
        sealedNamePatterns.contains { name.range(of: $0, options: [.regularExpression, .caseInsensitive]) != nil }
    }

    /// A product is a single when it has a collector Number, a CardType or HP (older Japanese/English
    /// singles often lack the Number field). Otherwise it is sealed only if its name matches a sealed-product pattern.
    static func isSealedProduct(name: String, number: String?, cardType: String?, hp: String?) -> Bool {
        if let number, !number.trimmingCharacters(in: .whitespaces).isEmpty { return false }
        if let cardType, !cardType.trimmingCharacters(in: .whitespaces).isEmpty { return false }
        if let hp, !hp.trimmingCharacters(in: .whitespaces).isEmpty { return false }
        // No card attributes: sealed only when the name looks like a sealed product (worker parity).
        return matchesSealedName(name)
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

    // MARK: - Catalog-wide index

    private var indexInFlight: [Int: Task<[(group: Group, product: Product)], Never>] = [:]

    /// Only a fully downloaded index (every group fetched, including legitimately empty ones) may be cached,
    /// so a transient network failure is retried on the next search instead of hiding products for the session.
    static func shouldCacheIndex(failedGroups: Int, productCount: Int) -> Bool {
        failedGroups == 0 && productCount > 0
    }

    /// Loads every product in a category with bounded concurrency (responses are cached per group).
    /// Concurrent callers share one in-flight download instead of downloading the catalog twice.
    func index(category: Int) async -> [(group: Group, product: Product)] {
        if let cached = categoryIndex[category] { return cached }
        if let running = indexInFlight[category] { return await running.value }
        let task = Task { await self.buildIndex(category: category) }
        indexInFlight[category] = task
        let result = await task.value
        indexInFlight[category] = nil
        return result
    }

    private func buildIndex(category: Int) async -> [(group: Group, product: Product)] {
        let all = await groups(category: category)
        guard !all.isEmpty else { return [] }
        var byGroup: [Int: [Product]] = [:]
        var failedGroups = 0
        await withTaskGroup(of: (Int, [Product]?).self) { taskGroup in
            var iterator = all.makeIterator()
            func addNext() {
                guard let g = iterator.next() else { return }
                taskGroup.addTask { (g.groupId, await self.loadProducts(category: category, groupId: g.groupId)) }
            }
            for _ in 0..<8 { addNext() }
            while let (gid, prods) = await taskGroup.next() {
                if let prods { byGroup[gid] = prods } else { failedGroups += 1 }
                addNext()
            }
        }
        var out: [(group: Group, product: Product)] = []
        for g in all {
            for p in byGroup[g.groupId] ?? [] { out.append((g, p)) }
        }
        if Self.shouldCacheIndex(failedGroups: failedGroups, productCount: out.count) {
            categoryIndex[category] = out
        }
        return out
    }

    static func tokens(_ query: String) -> [String] {
        query.lowercased()
            .folding(options: .diacriticInsensitive, locale: Locale(identifier: "en_US"))
            .split(whereSeparator: { !$0.isLetter && !$0.isNumber })
            .map(String.init)
    }

    private static func normalizedText(_ s: String) -> String {
        tokens(s).joined(separator: " ")
    }

    /// Normalizes UPC/EAN values: digits only, leading zeros dropped ("0-820650-807718" -> "820650807718").
    static func normalizeUPC(_ raw: String?) -> String {
        var digits = String((raw ?? "").filter { $0.isNumber })
        while digits.count > 1, digits.hasPrefix("0") { digits.removeFirst() }
        return digits
    }

    private func makeItem(
        category: Int,
        language: ItemLanguage,
        group: Group,
        product: Product,
        prices: [PriceRow],
        now: String
    ) -> CatalogItem {
        let rows = prices.filter { $0.productId == product.productId }
        let variants = Self.toVariants(rows)
        let kind: ItemCategory = product.isSealed ? .sealed : .single
        return CatalogItem(
            id: "tcgcsv-\(category)-\(group.groupId)-\(product.productId)",
            name: product.name,
            setName: group.name,
            setCode: group.abbreviation ?? "",
            cardNumber: product.number,
            language: language,
            category: kind,
            imageUrl: product.imageUrl,
            marketPrice: variants.compactMap { $0.marketPrice }.first,
            variants: variants,
            source: "tcgcsv",
            updatedAt: now,
            ebayQuery: EbaySoldURLBuilder.buildQuery(name: product.name, setName: nil, cardNumber: product.number, language: language, category: kind)
        )
    }

    private func itemsWithPrices(category: Int, language: ItemLanguage, matches: [(group: Group, product: Product)]) async -> [CatalogItem] {
        let now = ISO8601DateFormatter().string(from: Date())
        var priceMap: [Int: [PriceRow]] = [:]
        let groupIds = Array(Set(matches.map { $0.group.groupId }))
        await withTaskGroup(of: (Int, [PriceRow]).self) { tg in
            for gid in groupIds {
                tg.addTask { (gid, await self.prices(category: category, groupId: gid)) }
            }
            for await (gid, rows) in tg { priceMap[gid] = rows }
        }
        return matches.map {
            makeItem(category: category, language: language, group: $0.group, product: $0.product, prices: priceMap[$0.group.groupId] ?? [], now: now)
        }
    }

    /// Ranks name matches: exact name, then prefix, then word-prefix, then contains.
    static func rank(productName: String, query: String) -> Int {
        let n = normalizedText(productName)
        let q = normalizedText(query)
        if n == q { return 0 }
        if n.hasPrefix(q + " ") || n.hasPrefix(q) && q.count > 2 && n.dropFirst(q.count).first == " " { return 1 }
        if n.hasPrefix(q) { return 2 }
        if (" " + n).contains(" " + q) { return 3 }
        return 4
    }

    /// Japanese singles by English name (tcgcsv category 85 uses English product names and USD prices).
    /// Optionally narrows to a collector number ("Pikachu 173").
    func searchJapaneseSingles(query: String, localId: String? = nil, limit: Int, setHint: String? = nil) async -> [CatalogItem] {
        let toks = Self.tokens(query).filter { $0 != "japanese" && $0 != "pokemon" }
        let wantedNumber = SearchQueryParser.normalizeLocalId(localId)
        guard !toks.isEmpty || !wantedNumber.isEmpty else { return [] }
        let all = await index(category: Self.japaneseCategory)
        var matches = all.filter { entry in
            guard !entry.product.isSealed else { return false }
            let hay = Self.tokens(entry.product.name + " " + entry.group.name)
            let joined = hay.joined(separator: " ")
            guard toks.allSatisfy({ joined.contains($0) }) else { return false }
            if !wantedNumber.isEmpty {
                return SearchQueryParser.normalizeLocalId(entry.product.number) == wantedNumber
            }
            return true
        }
        let q = toks.joined(separator: " ")
        matches.sort { a, b in
            let ra = Self.rank(productName: a.product.name, query: q)
            let rb = Self.rank(productName: b.product.name, query: q)
            if ra != rb { return ra < rb }
            return (a.group.publishedOn ?? "") > (b.group.publishedOn ?? "")
        }
        if let setHint, !setHint.isEmpty {
            // "173/SV-P": cards from the SV-P promo set first.
            let hint = setHint.lowercased()
            func inHintedSet(_ m: (group: Group, product: Product)) -> Bool {
                let g = m.group.name.lowercased()
                return g.hasPrefix(hint) || g.contains(hint + " ") || g.contains(" " + hint)
            }
            matches = matches.filter(inHintedSet) + matches.filter { !inHintedSet($0) }
        }
        return await itemsWithPrices(category: Self.japaneseCategory, language: .japanese, matches: Array(matches.prefix(limit)))
    }

    /// Japanese singles whose collector number matches (used for bare-number searches).
    func searchJapaneseByNumber(_ localId: String, limit: Int, setHint: String? = nil) async -> [CatalogItem] {
        await searchJapaneseSingles(query: "", localId: localId, limit: limit, setHint: setHint)
    }

    /// Sealed product search without the Worker. Searches every sealed product in the
    /// English and Japanese categories, so generic queries ("booster box", "Elite Trainer Box")
    /// work even when no set name contains the query words. Sets whose name matches the
    /// query are ranked first.
    func searchSealed(query: String, limit: Int) async -> [CatalogItem] {
        let toks = Self.tokens(query).filter { $0 != "sealed" && $0 != "pokemon" }
        guard !toks.isEmpty else { return [] }
        let q = toks.joined(separator: " ")
        var collected: [(category: Int, language: ItemLanguage, group: Group, product: Product, score: Int)] = []
        for (category, language) in [(Self.englishCategory, ItemLanguage.english), (Self.japaneseCategory, ItemLanguage.japanese)] {
            let all = await index(category: category)
            for entry in all where entry.product.isSealed {
                let hayTokens = Self.tokens(entry.product.name + " " + entry.group.name)
                let hay = hayTokens.joined(separator: " ")
                guard toks.allSatisfy({ hay.contains($0) }) else { continue }
                var score = Self.rank(productName: entry.product.name, query: q)
                if entry.product.isCodeCard { score += 10 }
                collected.append((category, language, entry.group, entry.product, score))
            }
        }
        let today = Self.todayKey()
        collected.sort { a, b in
            if a.score != b.score { return a.score < b.score }
            // Already-released sets rank above unreleased, future-dated sets.
            let fa = Self.isFutureRelease(a.group.publishedOn, today: today)
            let fb = Self.isFutureRelease(b.group.publishedOn, today: today)
            if fa != fb { return !fa }
            let pa = a.group.publishedOn ?? "", pb = b.group.publishedOn ?? ""
            if pa != pb { return pa > pb }
            return a.product.name < b.product.name
        }
        let top = Array(collected.prefix(limit))
        var out: [CatalogItem] = []
        for (category, language) in [(Self.englishCategory, ItemLanguage.english), (Self.japaneseCategory, ItemLanguage.japanese)] {
            let subset = top.filter { $0.category == category }
            guard !subset.isEmpty else { continue }
            let items = await itemsWithPrices(category: category, language: language, matches: subset.map { ($0.group, $0.product) })
            out.append(contentsOf: items)
        }
        let order = top.map { "tcgcsv-\($0.category)-\($0.group.groupId)-\($0.product.productId)" }
        return out.sorted { (order.firstIndex(of: $0.id) ?? 0) < (order.firstIndex(of: $1.id) ?? 0) }
    }

    /// Today as "yyyy-MM-dd" (UTC), comparable with tcgcsv publishedOn prefixes.
    static func todayKey(_ date: Date = Date()) -> String {
        let f = DateFormatter()
        f.calendar = Calendar(identifier: .gregorian)
        f.locale = Locale(identifier: "en_US_POSIX")
        f.timeZone = TimeZone(identifier: "UTC")
        f.dateFormat = "yyyy-MM-dd"
        return f.string(from: date)
    }

    /// True when a tcgcsv publishedOn date ("2027-02-06T00:00:00") is after today.
    static func isFutureRelease(_ publishedOn: String?, today: String) -> Bool {
        guard let publishedOn, publishedOn.count >= 10 else { return false }
        return String(publishedOn.prefix(10)) > today
    }

    /// Looks up a sealed product by UPC / EAN barcode across English and Japanese products.
    func lookupBarcode(_ code: String) async -> [CatalogItem] {
        let wanted = Self.normalizeUPC(code)
        guard wanted.count >= 6 else { return [] }
        var out: [CatalogItem] = []
        for (category, language) in [(Self.englishCategory, ItemLanguage.english), (Self.japaneseCategory, ItemLanguage.japanese)] {
            let all = await index(category: category)
            let matches = all.filter { entry in
                guard let upc = entry.product.upc else { return false }
                // Some rows list several codes separated by commas.
                return upc.split(whereSeparator: { $0 == "," || $0 == ";" }).contains { Self.normalizeUPC(String($0)) == wanted }
                    || Self.normalizeUPC(upc) == wanted
            }.map { ($0.group, $0.product) }
            if !matches.isEmpty {
                out.append(contentsOf: await itemsWithPrices(category: category, language: language, matches: matches))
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
