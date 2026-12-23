import Foundation

enum PricingAPIError: LocalizedError {
    case invalidURL
    case httpError(Int)
    case decodingFailed

    var errorDescription: String? {
        switch self {
        case .invalidURL: return "Invalid API URL."
        case .httpError(let code): return "Server returned HTTP \(code)."
        case .decodingFailed: return "Could not read pricing response."
        }
    }
}

struct TcgDexBriefDTO: Codable {
    let id: String
    let localId: String?
    let name: String
    let image: String?
}

struct TcgDexSetDTO: Codable {
    let id: String?
    let name: String?
}

struct TcgDexDetailDTO: Codable {
    let id: String
    let localId: String?
    let name: String
    let image: String?
    let rarity: String?
    let set: TcgDexSetDTO?
}

final class PricingAPIClient {
    static let shared = PricingAPIClient()
    static let baseURLDefaultsKey = "cng_collection_api_base_url"

    private let session: URLSession
    private let decoder: JSONDecoder

    init(session: URLSession = .shared) {
        self.session = session
        self.decoder = JSONDecoder()
    }

    var workerBaseURLString: String {
        get {
            UserDefaults.standard.string(forKey: Self.baseURLDefaultsKey)?
                .trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        }
        set {
            UserDefaults.standard.set(newValue.trimmingCharacters(in: .whitespacesAndNewlines), forKey: Self.baseURLDefaultsKey)
        }
    }

    // MARK: - Public API (Worker first, automatic TCGdex fallback)

    func search(query: String, type: SearchFilterType = .all, limit: Int = 30) async throws -> [CatalogItem] {
        let trimmed = query.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return [] }
        // Punctuation-only queries ("...", "???") can never match: skip the network entirely.
        guard !SearchQueryParser.isPunctuationOnly(trimmed) else { return [] }

        if let workerBase = normalizedWorkerBaseURL() {
            var comps = URLComponents(url: workerBase.appendingPathComponent("api/search"), resolvingAgainstBaseURL: false)
            comps?.queryItems = [
                URLQueryItem(name: "q", value: trimmed),
                URLQueryItem(name: "type", value: type.rawValue),
                URLQueryItem(name: "limit", value: String(limit))
            ]
            if let url = comps?.url {
                do {
                    let data = try await fetchData(url: url)
                    let decoded = try Self.decodeSearchResponse(data)
                    if !decoded.items.isEmpty {
                        return decoded.items
                    }
                } catch {
                    // Fall through to direct TCGdex / tcgcsv fallback
                }
            }
        }

        let parsed = SearchQueryParser.parse(trimmed)

        // Barcode typed or scanned: UPC lookup first, then sealed text search.
        if let barcode = parsed.barcode {
            let hits = await TcgcsvClient.shared.lookupBarcode(barcode)
            if !hits.isEmpty { return Array(hits.prefix(limit)) }
            if type == .sealed { return [] }
        }

        if type == .sealed {
            return await TcgcsvClient.shared.searchSealed(query: trimmed, limit: limit)
        }

        let tracker = FetchTracker()
        var english: [CatalogItem] = []
        var japanese: [CatalogItem] = []

        if type == .all || type == .english {
            english = await searchEnglish(parsed, limit: limit, tracker: tracker)
        }
        if type == .all || type == .japanese {
            japanese = await searchJapanese(parsed, limit: limit, tracker: tracker)
        }

        var combined: [CatalogItem]
        if type == .all {
            combined = Self.interleave(english, japanese, limit: limit)
        } else {
            combined = Array((type == .japanese ? japanese : english).prefix(limit))
        }
        combined = combined.filter { !PocketCardFilter.isPocketCatalogItem($0) }

        // Nothing found and at least one request failed: surface the failure instead of "No matches".
        if combined.isEmpty, tracker.failures > 0, tracker.successes == 0 {
            throw tracker.lastError ?? PricingAPIError.decodingFailed
        }
        return await Self.enrichMissingPrices(combined)
    }

    /// Alternates English and Japanese results so a long English list can't crowd out Japanese cards.
    static func interleave(_ a: [CatalogItem], _ b: [CatalogItem], limit: Int) -> [CatalogItem] {
        var out: [CatalogItem] = []
        var seen = Set<String>()
        var i = 0
        while out.count < limit, i < a.count || i < b.count {
            if i < a.count, seen.insert(a[i].id).inserted { out.append(a[i]) }
            if out.count < limit, i < b.count, seen.insert(b[i].id).inserted { out.append(b[i]) }
            i += 1
        }
        return out
    }

    final class FetchTracker {
        var successes = 0
        var failures = 0
        var lastError: Error?
    }

    /// True for errors caused by cancelling the request (a newer search replaced this one, the view went away).
    static func isCancellation(_ error: Error) -> Bool {
        if error is CancellationError { return true }
        if let urlError = error as? URLError, urlError.code == .cancelled { return true }
        let ns = error as NSError
        return ns.domain == NSURLErrorDomain && ns.code == NSURLErrorCancelled
    }

    /// GET returning decoded brief cards; records success/failure so callers can distinguish
    /// "no matches" from "network failed".
    private func fetchBrief(language: ItemLanguage, queryItems: [URLQueryItem], tracker: FetchTracker) async -> [CatalogItem] {
        var comps = URLComponents(string: "https://api.tcgdex.net/v2/\(language.rawValue)/cards")
        comps?.queryItems = queryItems
        guard let url = comps?.url else { return [] }
        do {
            let data = try await fetchData(url: url)
            let items = try Self.decodeTcgDexBriefList(data, language: language)
            tracker.successes += 1
            return items.filter { !PocketCardFilter.isPocketCatalogItem($0) }
        } catch {
            // A cancelled request is not a network failure.
            if !Self.isCancellation(error) {
                tracker.failures += 1
                tracker.lastError = error
            }
            return []
        }
    }

    private static func exactLocalId(_ items: [CatalogItem], _ localId: String) -> [CatalogItem] {
        let wanted = SearchQueryParser.normalizeLocalId(localId)
        return items.filter { SearchQueryParser.normalizeLocalId($0.cardNumber) == wanted }
    }

    /// Looks up a full TCGdex card id ("bw8-134"). Tries the preferred language first, then the other.
    /// `alternates` are tried (in order) when the primary id is not found, e.g. "svp-085" then "svp-85".
    private func lookupCardId(_ cardId: String, languages: [ItemLanguage], tracker: FetchTracker, alternates: [String] = []) async -> [CatalogItem] {
        for candidate in [cardId] + alternates {
            let found = await lookupSingleCardId(candidate, languages: languages, tracker: tracker)
            if !found.isEmpty { return found }
        }
        return []
    }

    private func lookupSingleCardId(_ cardId: String, languages: [ItemLanguage], tracker: FetchTracker) async -> [CatalogItem] {
        for lang in languages {
            do {
                if let detail = try await fetchTcgDexDetail(cardId: cardId, language: lang) {
                    tracker.successes += 1
                    if PocketCardFilter.isPocketCard(cardId: cardId, image: detail.imageUrl) { continue }
                    return [detail.asCatalogItem()]
                }
            } catch PricingAPIError.httpError(let code) where code == 404 {
                tracker.successes += 1
            } catch {
                tracker.failures += 1
                tracker.lastError = error
            }
        }
        return []
    }

    /// Cards of every set whose name matches the query ("Plasma Storm", "151", "Evolving Skies").
    private func searchBySetName(_ name: String, language: ItemLanguage, limit: Int, tracker: FetchTracker) async -> [CatalogItem] {
        var comps = URLComponents(string: "https://api.tcgdex.net/v2/\(language.rawValue)/sets")
        comps?.queryItems = [URLQueryItem(name: "name", value: name)]
        guard let url = comps?.url else { return [] }
        struct SetBrief: Decodable { let id: String; let name: String }
        let sets: [SetBrief]
        do {
            let data = try await fetchData(url: url)
            sets = try JSONDecoder().decode([SetBrief].self, from: data)
            tracker.successes += 1
        } catch {
            tracker.failures += 1
            tracker.lastError = error
            return []
        }
        var out: [CatalogItem] = []
        for set in sets.prefix(3) {
            if language == .english, PocketCardFilter.isPocketSetId(set.id) { continue }
            guard let setURL = URL(string: "https://api.tcgdex.net/v2/\(language.rawValue)/sets/\(set.id.addingPercentEncoding(withAllowedCharacters: .urlPathAllowed) ?? set.id)") else { continue }
            do {
                let data = try await fetchData(url: setURL)
                tracker.successes += 1
                guard let root = try JSONSerialization.jsonObject(with: data) as? [String: Any],
                      let cards = root["cards"] as? [[String: Any]] else { continue }
                let cardsData = try JSONSerialization.data(withJSONObject: cards)
                let items = try Self.decodeTcgDexBriefList(cardsData, language: language)
                out.append(contentsOf: items.map { Self.withSetName($0, setName: set.name, setCode: set.id.uppercased()) })
            } catch {
                tracker.failures += 1
                tracker.lastError = error
            }
            if out.count >= limit { break }
        }
        return Array(out.prefix(limit))
    }

    static func withSetName(_ item: CatalogItem, setName: String, setCode: String) -> CatalogItem {
        CatalogItem(
            id: item.id, name: item.name, setName: setName, setCode: setCode,
            cardNumber: item.cardNumber, language: item.language, category: item.category,
            imageUrl: item.imageUrl, marketPrice: item.marketPrice, variants: item.variants,
            source: item.source, updatedAt: item.updatedAt,
            ebayQuery: EbaySoldURLBuilder.buildQuery(name: item.name, setName: setName, cardNumber: item.cardNumber, language: item.language, category: item.category)
        )
    }

    /// Name + collector number with a hyphen/space-insensitive fallback:
    /// 1. TCGdex name + localId, 2. localId only, filtered by normalized name ("Mewtwo GX" == "Mewtwo-GX"),
    /// 3. name only (when `allowNameOnlyFallback`).
    private func searchByNameAndNumber(
        name: String,
        localId: String,
        language: ItemLanguage,
        limit: Int,
        tracker: FetchTracker,
        allowNameOnlyFallback: Bool
    ) async -> [CatalogItem] {
        let narrowed = Self.exactLocalId(
            await fetchBrief(language: language, queryItems: [URLQueryItem(name: "name", value: name), URLQueryItem(name: "localId", value: localId)], tracker: tracker),
            localId
        )
        if !narrowed.isEmpty { return Array(narrowed.prefix(limit)) }
        let byNumber = Self.exactLocalId(
            await fetchBrief(language: language, queryItems: [URLQueryItem(name: "localId", value: localId)], tracker: tracker),
            localId
        ).filter { SearchQueryParser.nameMatches($0.name, query: name) }
        if !byNumber.isEmpty { return Array(byNumber.prefix(limit)) }
        if allowNameOnlyFallback {
            let byName = await fetchBrief(language: language, queryItems: [URLQueryItem(name: "name", value: name)], tracker: tracker)
            return Array(byName.prefix(limit))
        }
        return []
    }

    /// Promo card ids ("svp-085") are looked up directly; when a name was given too, keep the card only if the name matches.
    private func lookupPromo(_ parsed: ParsedSearchQuery, cardId: String, languages: [ItemLanguage], tracker: FetchTracker) async -> [CatalogItem] {
        let found = await lookupCardId(cardId, languages: languages, tracker: tracker, alternates: parsed.alternateCardIds)
        guard !parsed.name.isEmpty else { return found }
        let matching = found.filter { SearchQueryParser.nameMatches($0.name, query: parsed.name) }
        return matching.isEmpty ? found : matching
    }

    private static let promoSetPrefixes = ["svp-", "mep-", "swshp-", "smp-", "xyp-", "bwp-", "dpp-", "hgssp-"]

    static func isPromoCardId(_ cardId: String) -> Bool {
        let lower = cardId.lowercased()
        return promoSetPrefixes.contains { lower.hasPrefix($0) }
    }

    /// Card-id query ("bw8-134", or a promo number like "SWSH050" / "SVP 085" which maps to a promo card id).
    private func searchByCardId(_ parsed: ParsedSearchQuery, cardId: String, languages: [ItemLanguage], limit: Int, tracker: FetchTracker) async -> [CatalogItem] {
        var found = await lookupPromo(parsed, cardId: cardId, languages: languages, tracker: tracker)
        if languages == [.japanese, .english] { found = found.filter { $0.language == .japanese } }
        if !found.isEmpty { return found }
        // A promo id that doesn't exist: fall back to the collector number.
        if Self.isPromoCardId(cardId), let localId = parsed.localId {
            let lang: ItemLanguage = languages.first ?? .english
            var byNumber = Self.exactLocalId(await fetchBrief(language: lang, queryItems: [URLQueryItem(name: "localId", value: localId)], tracker: tracker), localId)
            if !parsed.name.isEmpty {
                let matching = byNumber.filter { SearchQueryParser.nameMatches($0.name, query: parsed.name) }
                if !matching.isEmpty { byNumber = matching }
            }
            return Array(byNumber.prefix(limit))
        }
        return []
    }

    private func searchEnglish(_ parsed: ParsedSearchQuery, limit: Int, tracker: FetchTracker) async -> [CatalogItem] {
        if let cardId = parsed.cardId {
            return await searchByCardId(parsed, cardId: cardId, languages: [.english, .japanese], limit: limit, tracker: tracker)
        }
        // Bare collector number: "134", "134/135", "#134", "173/SV-P".
        if parsed.name.isEmpty, let localId = parsed.localId {
            let byNumber = Self.exactLocalId(await fetchBrief(language: .english, queryItems: [URLQueryItem(name: "localId", value: localId)], tracker: tracker), localId)
            return Array(Self.rankBySetHint(byNumber, hint: parsed.setHint).prefix(limit))
        }
        // Bare number without a slash ("134") is also a possible set name ("151").
        let rawIsNumber = !parsed.raw.isEmpty && parsed.raw.allSatisfy { $0.isNumber }
        if rawIsNumber {
            let byNumber = Self.exactLocalId(await fetchBrief(language: .english, queryItems: [URLQueryItem(name: "localId", value: parsed.raw)], tracker: tracker), parsed.raw)
            let bySet = await searchBySetName(parsed.raw, language: .english, limit: limit, tracker: tracker)
            return Array((bySet + byNumber).prefix(limit))
        }

        let name = parsed.name.isEmpty ? parsed.raw : parsed.name
        if let localId = parsed.localId {
            // Name + collector number, e.g. scanner output "Charizard ex 199/165" or "Mewtwo GX SV59/SV94".
            let narrowed = await searchByNameAndNumber(name: name, localId: localId, language: .english, limit: limit, tracker: tracker, allowNameOnlyFallback: true)
            if !narrowed.isEmpty { return narrowed }
        }
        let byName = await fetchBrief(language: .english, queryItems: [URLQueryItem(name: "name", value: name)], tracker: tracker)
        if !byName.isEmpty { return Array(byName.prefix(limit)) }
        // Set-name search ("Plasma Storm", "Evolving Skies").
        if parsed.localId == nil {
            return await searchBySetName(name, language: .english, limit: limit, tracker: tracker)
        }
        return []
    }

    /// Moves cards from the hinted promo set ("173/SV-P" -> set "SV-P") ahead of other cards with the same number.
    static func rankBySetHint(_ items: [CatalogItem], hint: String?) -> [CatalogItem] {
        guard let hint, !hint.isEmpty else { return items }
        let h = hint.lowercased()
        func inSet(_ item: CatalogItem) -> Bool {
            let parts = item.id.split(separator: "-", maxSplits: 2).map(String.init)
            guard parts.count == 3 else { return false }
            let cardId = parts[2].lowercased()
            return cardId.hasPrefix(h + "-")
        }
        return items.filter(inSet) + items.filter { !inSet($0) }
    }

    private func searchJapanese(_ parsed: ParsedSearchQuery, limit: Int, tracker: FetchTracker) async -> [CatalogItem] {
        if let cardId = parsed.cardId {
            return await searchByCardId(parsed, cardId: cardId, languages: [.japanese, .english], limit: limit, tracker: tracker)
        }
        let japaneseScript = CardOCRParser.containsJapaneseScript(parsed.raw)

        if parsed.name.isEmpty, let localId = parsed.localId {
            let byNumber = Self.rankBySetHint(
                Self.exactLocalId(await fetchBrief(language: .japanese, queryItems: [URLQueryItem(name: "localId", value: localId)], tracker: tracker), localId),
                hint: parsed.setHint
            )
            if !byNumber.isEmpty { return Array(byNumber.prefix(limit)) }
            return await TcgcsvClient.shared.searchJapaneseByNumber(localId, limit: limit, setHint: parsed.setHint)
        }
        let rawIsNumber = !parsed.raw.isEmpty && parsed.raw.allSatisfy { $0.isNumber }
        if rawIsNumber {
            let byNumber = Self.exactLocalId(await fetchBrief(language: .japanese, queryItems: [URLQueryItem(name: "localId", value: parsed.raw)], tracker: tracker), parsed.raw)
            let tcg = byNumber.isEmpty ? await TcgcsvClient.shared.searchJapaneseByNumber(parsed.raw, limit: limit) : byNumber
            return Array(tcg.prefix(limit))
        }

        let name = parsed.name.isEmpty ? parsed.raw : parsed.name

        if japaneseScript {
            // TCGdex Japanese catalog uses Japanese card names.
            if let localId = parsed.localId {
                let narrowed = await searchByNameAndNumber(name: name, localId: localId, language: .japanese, limit: limit, tracker: tracker, allowNameOnlyFallback: true)
                if !narrowed.isEmpty { return Self.rankBySetHint(narrowed, hint: parsed.setHint) }
                return []
            }
            let byName = await fetchBrief(language: .japanese, queryItems: [URLQueryItem(name: "name", value: name)], tracker: tracker)
            if !byName.isEmpty { return Array(byName.prefix(limit)) }
            if parsed.localId == nil {
                return await searchBySetName(name, language: .japanese, limit: limit, tracker: tracker)
            }
            return []
        }

        // English query on the Japanese filter: tcgcsv category 85 has English names and USD prices.
        if let localId = parsed.localId {
            let narrowed = await TcgcsvClient.shared.searchJapaneseSingles(query: name, localId: localId, limit: limit)
            if !narrowed.isEmpty { return narrowed }
        }
        let tcgcsv = await TcgcsvClient.shared.searchJapaneseSingles(query: name, localId: nil, limit: limit)
        if !tcgcsv.isEmpty { return tcgcsv }
        // Some Japanese TCGdex cards do have English names (e.g. "Lugia", "Umbreon").
        return Array((await fetchBrief(language: .japanese, queryItems: [URLQueryItem(name: "name", value: name)], tracker: tracker)).prefix(limit))
    }

    /// TCGdex search results are brief (no prices). Fill in live market prices by
    /// fetching each card's detail (bounded concurrency) so Search, Scan and Movers show real numbers.
    static func enrichMissingPrices(_ items: [CatalogItem]) async -> [CatalogItem] {
        let targets = items.enumerated().filter { $0.element.marketPrice == nil && $0.element.id.hasPrefix("tcgdex-") }
        guard !targets.isEmpty else { return items }
        var out = items
        await withTaskGroup(of: (Int, CatalogItemDetail?).self) { group in
            var iterator = targets.makeIterator()
            var inFlight = 0
            func addNext() {
                guard let (idx, item) = iterator.next() else { return }
                inFlight += 1
                group.addTask {
                    let detail = try? await PricingAPIClient.shared.fetchItemDetail(id: item.id)
                    return (idx, detail ?? nil)
                }
            }
            for _ in 0..<6 { addNext() }
            while inFlight > 0, let (idx, detail) = await group.next() {
                inFlight -= 1
                if let detail, let price = detail.marketPrice, price > 0 {
                    let base = out[idx]
                    out[idx] = CatalogItem(
                        id: base.id,
                        name: detail.name.isEmpty ? base.name : detail.name,
                        setName: detail.setName.isEmpty ? base.setName : detail.setName,
                        setCode: detail.setCode.isEmpty ? base.setCode : detail.setCode,
                        cardNumber: base.cardNumber ?? detail.cardNumber,
                        language: base.language,
                        category: base.category,
                        imageUrl: base.imageUrl ?? detail.imageUrl,
                        marketPrice: price,
                        variants: detail.variants,
                        source: base.source,
                        updatedAt: detail.updatedAt,
                        ebayQuery: base.ebayQuery
                    )
                }
                addNext()
            }
        }
        return out
    }

    func fetchItemDetail(id: String) async throws -> CatalogItemDetail? {
        if let workerBase = normalizedWorkerBaseURL() {
            let encodedId = id.addingPercentEncoding(withAllowedCharacters: .urlPathAllowed) ?? id
            let url = workerBase.appendingPathComponent("api/item/\(encodedId)")
            do {
                let data = try await fetchData(url: url)
                return try Self.decodeItemDetail(data)
            } catch {
                // Fall through to TCGdex fallback if applicable
            }
        }

        if id.hasPrefix("tcgcsv-") {
            return await TcgcsvClient.shared.sealedDetail(id: id)
        }

        if id.hasPrefix("tcgdex-") {
            let parts = id.split(separator: "-", maxSplits: 2)
            if parts.count == 3 {
                let lang: ItemLanguage = parts[1] == "ja" ? .japanese : .english
                let cardId = String(parts[2])
                return try await fetchTcgDexDetail(cardId: cardId, language: lang)
            }
        }

        return nil
    }

    func fetchMovers() async throws -> MoversResponse {
        if let workerBase = normalizedWorkerBaseURL() {
            let url = workerBase.appendingPathComponent("api/movers")
            do {
                let data = try await fetchData(url: url)
                return try Self.decodeMoversResponse(data)
            } catch {
                // Fall through to curated TCGdex day-1 fallback
            }
        }

        // Day-1 fallback when Worker isn't configured yet: fetch popular chase cards from TCGdex
        let tracker = FetchTracker()
        let popular = await fetchBrief(language: .english, queryItems: [URLQueryItem(name: "name", value: "Charizard")], tracker: tracker)
        if popular.isEmpty, tracker.failures > 0 {
            throw tracker.lastError ?? PricingAPIError.decodingFailed
        }
        let enriched = await Self.enrichMissingPrices(Array(popular.prefix(10)))
        let movers = enriched.map { item in
            MoverItem(
                id: item.id,
                name: item.name,
                setName: item.setName,
                setCode: item.setCode,
                cardNumber: item.cardNumber,
                language: item.language,
                category: item.category,
                imageUrl: item.imageUrl,
                marketPrice: item.marketPrice,
                variants: item.variants,
                source: item.source,
                updatedAt: item.updatedAt,
                ebayQuery: item.ebayQuery,
                previousPrice: nil,
                changeAmount: nil,
                changePercent: nil,
                hasDailyChange: false
            )
        }
        return MoversResponse(
            hasDailyChange: false,
            asOfDate: PortfolioMath.todayDateKey(),
            gainers: [],
            losers: [],
            trending: movers
        )
    }

    // MARK: - Direct TCGdex Fallback

    private func fetchTcgDexDetail(cardId: String, language: ItemLanguage) async throws -> CatalogItemDetail? {
        let encoded = cardId.addingPercentEncoding(withAllowedCharacters: .urlPathAllowed) ?? cardId
        guard let url = URL(string: "https://api.tcgdex.net/v2/\(language.rawValue)/cards/\(encoded)") else {
            return nil
        }
        let data = try await fetchData(url: url)
        let rate = await FXRateProvider.shared.eurToUsd()
        var detail = try Self.decodeTcgDexDetail(data, language: language, eurToUsd: rate)

        // Prefer TCGplayer USD from tcgcsv when TCGdex has no USD price (typical for Japanese cards)
        // or no price at all.
        let parsed = Self.parseTcgDexPricing(data, eurToUsd: rate)
        let needsUsd = (detail.marketPrice ?? 0) <= 0 || parsed?.usedCardmarketFallback == true
        if needsUsd, let parsed {
            let variants = await TcgcsvClient.shared.cardVariants(
                language: language,
                productIds: parsed.tcgplayerProductIds,
                setId: parsed.setId,
                setName: parsed.setName,
                localId: parsed.localId ?? detail.cardNumber
            )
            if let best = variants.compactMap({ $0.marketPrice }).first(where: { $0 > 0 }) {
                detail = detail.replacingPrices(marketPrice: best, variants: variants, source: "tcgcsv")
            }
        }
        return detail
    }

    static func parseTcgDexPricing(_ data: Data, eurToUsd: Double = TcgDexPricingParser.fallbackEurToUsd) -> TcgDexPricingParser.Parsed? {
        guard let root = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else { return nil }
        return TcgDexPricingParser.parse(root, eurToUsd: eurToUsd)
    }

    // MARK: - Pure Decoding Helpers (Unit Tested)

    static func decodeSearchResponse(_ data: Data) throws -> SearchResponse {
        try JSONDecoder().decode(SearchResponse.self, from: data)
    }

    static func decodeItemDetail(_ data: Data) throws -> CatalogItemDetail {
        try JSONDecoder().decode(CatalogItemDetail.self, from: data)
    }

    static func decodeMoversResponse(_ data: Data) throws -> MoversResponse {
        try JSONDecoder().decode(MoversResponse.self, from: data)
    }

    static func decodeTcgDexBriefList(_ data: Data, language: ItemLanguage) throws -> [CatalogItem] {
        let cards = try JSONDecoder().decode([TcgDexBriefDTO].self, from: data)
        let now = ISO8601DateFormatter().string(from: Date())
        return cards.map { card in
            let setCode = card.id.split(separator: "-").first.map(String.init)?.uppercased() ?? ""
            let imageUrl = card.image.map { "\($0)/high.webp" }
            return CatalogItem(
                id: "tcgdex-\(language.rawValue)-\(card.id)",
                name: card.name,
                setName: setCode,
                setCode: setCode,
                cardNumber: card.localId,
                language: language,
                category: .single,
                imageUrl: imageUrl,
                marketPrice: nil,
                variants: [],
                source: "tcgdex",
                updatedAt: now,
                ebayQuery: EbaySoldURLBuilder.buildQuery(
                    name: card.name,
                    setName: setCode,
                    cardNumber: card.localId,
                    language: language,
                    category: .single
                )
            )
        }
    }

    static func decodeTcgDexDetail(_ data: Data, language: ItemLanguage, eurToUsd: Double = TcgDexPricingParser.fallbackEurToUsd) throws -> CatalogItemDetail {
        let dto = try JSONDecoder().decode(TcgDexDetailDTO.self, from: data)
        let pricing = parseTcgDexPricing(data, eurToUsd: eurToUsd)
        let setCode = (dto.set?.id ?? dto.id.split(separator: "-").first.map(String.init) ?? "").uppercased()
        let setName = dto.set?.name ?? setCode
        let imageUrl = dto.image.map { "\($0)/high.webp" }
        return CatalogItemDetail(
            id: "tcgdex-\(language.rawValue)-\(dto.id)",
            name: dto.name,
            setName: setName,
            setCode: setCode,
            cardNumber: dto.localId,
            language: language,
            category: .single,
            imageUrl: imageUrl,
            marketPrice: pricing?.marketPrice,
            variants: pricing?.variants ?? [],
            source: (pricing?.usedCardmarketFallback ?? false) ? "tcgdex-cardmarket" : "tcgdex",
            updatedAt: ISO8601DateFormatter().string(from: Date()),
            ebayQuery: EbaySoldURLBuilder.buildQuery(
                name: dto.name,
                setName: setName,
                cardNumber: dto.localId,
                language: language,
                category: .single
            ),
            rarity: dto.rarity,
            priceHistory: []
        )
    }

    // MARK: - Helpers

    private func normalizedWorkerBaseURL() -> URL? {
        let raw = workerBaseURLString
        guard !raw.isEmpty else { return nil }
        let normalized = raw.hasSuffix("/") ? String(raw.dropLast()) : raw
        return URL(string: normalized)
    }

    private func fetchData(url: URL) async throws -> Data {
        var req = URLRequest(url: url)
        req.timeoutInterval = 15
        req.setValue("application/json", forHTTPHeaderField: "Accept")
        let (data, response) = try await session.data(for: req)
        if let http = response as? HTTPURLResponse, !(200...299).contains(http.statusCode) {
            throw PricingAPIError.httpError(http.statusCode)
        }
        return data
    }
}
