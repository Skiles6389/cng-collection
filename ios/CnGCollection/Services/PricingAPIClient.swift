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
                    // Fall through to direct TCGdex fallback
                }
            }
        }

        if type == .sealed {
            return await TcgcsvClient.shared.searchSealed(query: trimmed, limit: limit)
        }
        let fallback = try await searchTcgDexFallback(query: trimmed, type: type, limit: limit)
        return await Self.enrichMissingPrices(fallback)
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
        let popular = (try? await searchTcgDexFallback(query: "Charizard", type: .english, limit: 10)) ?? []
        let movers = popular.map { item in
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

    private func searchTcgDexFallback(query: String, type: SearchFilterType, limit: Int) async throws -> [CatalogItem] {
        // TCGdex covers English and Japanese singles directly with zero API key
        if type == .sealed {
            return []
        }

        var languages: [ItemLanguage] = []
        switch type {
        case .all:
            languages = [.english, .japanese]
        case .english:
            languages = [.english]
        case .japanese:
            languages = [.japanese]
        case .sealed:
            return []
        }

        var results: [CatalogItem] = []
        for lang in languages {
            var comps = URLComponents(string: "https://api.tcgdex.net/v2/\(lang.rawValue)/cards")
            comps?.queryItems = [URLQueryItem(name: "name", value: query)]
            guard let url = comps?.url else { continue }
            if let data = try? await fetchData(url: url),
               let items = try? Self.decodeTcgDexBriefList(data, language: lang) {
                results.append(contentsOf: items.prefix(limit))
            }
        }

        return Array(results.prefix(limit))
    }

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
