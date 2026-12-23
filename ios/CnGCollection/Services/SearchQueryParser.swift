import Foundation

/// Breaks a free-text search (typed or produced by the scanner) into a card name,
/// collector number, full card id, or sealed-product barcode.
struct ParsedSearchQuery: Equatable {
    /// Original trimmed query.
    let raw: String
    /// Name portion with any collector number / barcode removed.
    let name: String
    /// Collector number without the set total ("199/165" -> "199", "TG15/TG30" -> "TG15").
    let localId: String?
    /// Full TCGdex card id typed by the user, e.g. "bw8-134".
    let cardId: String?
    /// UPC / EAN barcode (digits only) when the query is a barcode.
    let barcode: String?
    /// Other full TCGdex card ids worth trying when `cardId` is not found
    /// (e.g. "SVP 085" -> ["svp-085", "svp-85"]).
    var alternateCardIds: [String] = []
    /// Set-code hint from a promo number such as "173/SV-P" ("SV-P") so matches from that promo set rank first.
    var setHint: String? = nil
    /// True when the query has no letters or digits at all ("...", "???").
    var isPunctuationOnly: Bool = false
}

enum SearchQueryParser {
    /// "199/165", "TG15/TG30", "SV107/SV122", "173/SV-P", "023/ADV-P"
    private static let fractionPattern = #"^[A-Za-z]{0,4}\d{1,4}[a-z]?/[A-Za-z0-9]{1,5}(?:-[A-Za-z0-9]{1,3})?$"#
    /// TCGdex card id: set id + "-" + local id, where the local id contains a digit ("bw8-134", "swsh7-TG23").
    private static let cardIdPattern = #"^[A-Za-z0-9.]{1,12}-[A-Za-z]{0,4}\d{1,4}[a-z]?$"#
    /// Promo numbers whose printed number includes the era prefix ("SWSH050", "SM210", "XY123", "BW101", "DP50", "HGSS10").
    private static let prefixedPromoPattern = #"^(SWSH|HGSS|SM|XY|BW|DP)-?(\d{1,3}[A-Za-z]?)$"#
    /// Promo numbers printed as a set code plus a plain number ("SVP 085", "SVP085", "MEP 012").
    private static let codedPromoPattern = #"^(SVP|MEP)\s?-?\s?(\d{1,3})$"#
    /// Language words that may trail a query ("Pikachu 173/165 Japanese").
    private static let trailingLanguageWords: Set<String> = [
        "japanese", "japan", "jp", "jpn", "english", "eng", "en"
    ]
    private static let languageWordsJapanese: Set<String> = ["japanese", "japan", "jp", "jpn"]

    private static func matches(_ s: String, _ pattern: String) -> Bool {
        s.range(of: pattern, options: [.regularExpression, .caseInsensitive]) != nil
    }

    private static func groups(_ s: String, _ pattern: String) -> [String]? {
        guard let regex = try? NSRegularExpression(pattern: pattern, options: .caseInsensitive) else { return nil }
        guard let m = regex.firstMatch(in: s, range: NSRange(s.startIndex..., in: s)) else { return nil }
        var out: [String] = []
        for i in 1..<m.numberOfRanges {
            guard let r = Range(m.range(at: i), in: s) else { return nil }
            out.append(String(s[r]))
        }
        return out
    }

    static func isBarcode(_ s: String) -> Bool {
        let digits = s.filter { $0.isNumber }
        let onlyBarcodeChars = s.allSatisfy { $0.isNumber || $0 == " " || $0 == "-" }
        return onlyBarcodeChars && (8...14).contains(digits.count)
    }

    /// True when the text contains no letters or digits (punctuation / symbols only).
    static func isPunctuationOnly(_ s: String) -> Bool {
        let t = s.trimmingCharacters(in: .whitespacesAndNewlines)
        return !t.isEmpty && !t.contains { $0.isLetter || $0.isNumber }
    }

    /// "199/165" -> "199", "#134" -> "134", "173/SV-P" -> "173".
    static func localId(from token: String) -> String {
        var t = token.trimmingCharacters(in: .whitespacesAndNewlines)
        if t.hasPrefix("#") { t.removeFirst() }
        if let slash = t.firstIndex(of: "/") { t = String(t[..<slash]) }
        return t.trimmingCharacters(in: .whitespaces)
    }

    /// Normalizes collector numbers for comparison: lowercase, drop leading zeros ("025" == "25").
    static func normalizeLocalId(_ raw: String?) -> String {
        var s = localId(from: raw ?? "").lowercased()
        while s.count > 1, s.hasPrefix("0") { s.removeFirst() }
        return s
    }

    /// Hyphen/space/punctuation-insensitive name key: "Mewtwo GX" and "Mewtwo-GX" both become "mewtwogx".
    static func normalizedNameKey(_ s: String) -> String {
        let folded = s.folding(options: [.diacriticInsensitive, .caseInsensitive, .widthInsensitive], locale: Locale(identifier: "en_US"))
        return String(folded.lowercased().filter { $0.isLetter || $0.isNumber })
    }

    /// True when a card name matches the query name ignoring hyphens, spaces, punctuation and case.
    static func nameMatches(_ cardName: String, query: String) -> Bool {
        let q = normalizedNameKey(query)
        guard !q.isEmpty else { return true }
        return normalizedNameKey(cardName).contains(q)
    }

    /// Promo number -> (localId, card ids to try). Returns nil when the text is not a promo number.
    static func promoNumber(_ text: String) -> (localId: String, cardIds: [String])? {
        let t = text.trimmingCharacters(in: .whitespaces)
        if let g = groups(t, prefixedPromoPattern) {
            let prefix = g[0].uppercased()
            let digits = g[1].uppercased()
            let local = prefix + digits
            let setId: String
            switch prefix {
            case "SWSH": setId = "swshp"
            case "SM": setId = "smp"
            case "XY": setId = "xyp"
            case "BW": setId = "bwp"
            case "DP": setId = "dpp"
            default: setId = "hgssp"
            }
            return (local, ["\(setId)-\(local)"])
        }
        if let g = groups(t, codedPromoPattern) {
            let setId = g[0].lowercased()
            let digits = g[1]
            var padded = digits
            while padded.count < 3 { padded = "0" + padded }
            var unpadded = digits
            while unpadded.count > 1, unpadded.hasPrefix("0") { unpadded.removeFirst() }
            var ids = ["\(setId)-\(padded)"]
            if unpadded != padded { ids.append("\(setId)-\(unpadded)") }
            return (padded, ids)
        }
        return nil
    }

    private static func promoResult(raw: String, name: String, promo: (localId: String, cardIds: [String])) -> ParsedSearchQuery {
        ParsedSearchQuery(
            raw: raw, name: name, localId: promo.localId,
            cardId: promo.cardIds.first, barcode: nil,
            alternateCardIds: Array(promo.cardIds.dropFirst())
        )
    }

    private static func setHint(fromFraction token: String) -> String? {
        guard let slash = token.firstIndex(of: "/") else { return nil }
        let denom = String(token[token.index(after: slash)...]).trimmingCharacters(in: .whitespaces)
        // Japanese promo denominators carry letters ("SV-P", "ADV-P", "P"); plain totals ("165") do not.
        guard denom.contains(where: { $0.isLetter }) else { return nil }
        return denom.uppercased()
    }

    static func parse(_ query: String) -> ParsedSearchQuery {
        let raw = query.trimmingCharacters(in: .whitespacesAndNewlines)
        if isPunctuationOnly(raw) {
            return ParsedSearchQuery(raw: raw, name: "", localId: nil, cardId: nil, barcode: nil, isPunctuationOnly: true)
        }
        if isBarcode(raw) {
            return ParsedSearchQuery(raw: raw, name: "", localId: nil, cardId: nil, barcode: raw.filter { $0.isNumber })
        }
        // Collapse spaces around "/" ("199 / 165" -> "199/165").
        var normalized = raw.replacingOccurrences(of: #"\s*/\s*"#, with: "/", options: .regularExpression)
        var tokens = normalized.split(whereSeparator: { $0.isWhitespace }).map(String.init)
        // Drop trailing language words ("Pikachu 173/165 Japanese").
        while tokens.count >= 2, let last = tokens.last, trailingLanguageWords.contains(last.lowercased()) {
            tokens.removeLast()
        }
        normalized = tokens.joined(separator: " ")

        if tokens.count == 1 {
            var t = tokens[0]
            if t.hasPrefix("#") { t.removeFirst() }
            if let promo = promoNumber(t) {
                return promoResult(raw: raw, name: "", promo: promo)
            }
            if t != tokens[0], !t.isEmpty, t.allSatisfy({ $0.isNumber }) {
                // "#134"
                return ParsedSearchQuery(raw: raw, name: "", localId: t, cardId: nil, barcode: nil)
            }
        }
        // "SVP 085" / "MEP 12": set code + plain number.
        if tokens.count == 2, tokens[0].allSatisfy({ $0.isLetter }),
           tokens[1].allSatisfy({ $0.isNumber }), let promo = promoNumber(tokens.joined(separator: " ")) {
            return promoResult(raw: raw, name: "", promo: promo)
        }
        if tokens.count == 1, matches(tokens[0], cardIdPattern) {
            let parts = tokens[0].split(separator: "-", maxSplits: 1).map(String.init)
            return ParsedSearchQuery(raw: raw, name: "", localId: parts.count == 2 ? parts[1] : nil, cardId: tokens[0], barcode: nil)
        }
        // Whole query is a collector number written as a fraction, e.g. "134/135", "173/SV-P".
        if tokens.count == 1, tokens[0].contains("/"), matches(tokens[0].hasPrefix("#") ? String(tokens[0].dropFirst()) : tokens[0], fractionPattern) {
            let t = tokens[0].hasPrefix("#") ? String(tokens[0].dropFirst()) : tokens[0]
            return ParsedSearchQuery(raw: raw, name: "", localId: localId(from: t), cardId: nil, barcode: nil, setHint: setHint(fromFraction: t))
        }
        // Trailing collector number, e.g. "Charizard ex 199/165" (scanner output), "Pikachu 25", "Charizard SWSH050".
        if tokens.count >= 2, let last = tokens.last {
            let cleaned = last.hasPrefix("#") ? String(last.dropFirst()) : last
            let isFraction = cleaned.contains("/") && matches(cleaned, fractionPattern)
            let isBare = !cleaned.isEmpty && cleaned.allSatisfy { $0.isNumber }
            if isFraction || isBare {
                var nameTokens = Array(tokens.dropLast())
                // "Pikachu SVP 085" -> promo number "SVP 085" with name "Pikachu".
                if isBare, nameTokens.count >= 2, let prev = nameTokens.last,
                   let promo = promoNumber("\(prev) \(cleaned)"), prev.allSatisfy({ $0.isLetter }) {
                    let name = nameTokens.dropLast().joined(separator: " ")
                    return promoResult(raw: raw, name: name, promo: promo)
                }
                let name = nameTokens.joined(separator: " ")
                return ParsedSearchQuery(
                    raw: raw, name: name, localId: localId(from: cleaned), cardId: nil, barcode: nil,
                    setHint: isFraction ? setHint(fromFraction: cleaned) : nil
                )
            }
            // Trailing prefixed promo number, e.g. "Charizard SWSH050", "Charizard SWSH-050".
            if let promo = promoNumber(cleaned), cleaned.rangeOfCharacter(from: .decimalDigits) != nil {
                let name = tokens.dropLast().joined(separator: " ")
                return promoResult(raw: raw, name: name, promo: promo)
            }
        }
        return ParsedSearchQuery(raw: raw, name: normalized, localId: nil, cardId: nil, barcode: nil)
    }

    /// True when the query explicitly asked for Japanese cards ("Pikachu Japanese").
    static func mentionsJapanese(_ query: String) -> Bool {
        query.lowercased().split(whereSeparator: { $0.isWhitespace }).contains { languageWordsJapanese.contains(String($0)) }
    }
}

/// Identifies digital-only Pokémon TCG Pocket cards so physical-card search can hide them.
enum PocketCardFilter {
    /// Pocket sets: P-A, A1, A1a ... A4a, B1, B1a, B2, B2a (verified against TCGdex /en/sets on 2026-12-21).
    private static let pocketSetPattern = #"^(P-A|[AB]\d{1,2}[a-z]?)$"#

    static func isPocketSetId(_ setId: String) -> Bool {
        setId.range(of: pocketSetPattern, options: [.regularExpression, .caseInsensitive]) != nil
    }

    /// image is a TCGdex image URL; Pocket images live under "/tcgp/".
    static func isPocketCard(cardId: String, image: String?) -> Bool {
        if let image, image.lowercased().contains("/tcgp/") { return true }
        // Card ids are "<setId>-<localId>"; set ids can contain "-" (e.g. "tk-hs-r-2"), so test prefixes.
        let parts = cardId.split(separator: "-").map(String.init)
        guard parts.count >= 2 else { return false }
        for end in 1..<parts.count where isPocketSetId(parts[0..<end].joined(separator: "-")) {
            return true
        }
        return false
    }

    static func isPocketCatalogItem(_ item: CatalogItem) -> Bool {
        guard item.id.hasPrefix("tcgdex-") else { return false }
        if let img = item.imageUrl, img.lowercased().contains("/tcgp/") { return true }
        let parts = item.id.split(separator: "-", maxSplits: 2).map(String.init)
        guard parts.count == 3 else { return false }
        return isPocketCard(cardId: parts[2], image: item.imageUrl)
    }
}
