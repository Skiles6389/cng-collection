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
}

enum SearchQueryParser {
    /// "199/165", "TG15/TG30", "SV107/SV122"
    private static let fractionPattern = #"^[A-Za-z]{0,4}\d{1,4}[a-z]?/[A-Za-z]{0,4}\d{1,4}[a-z]?$"#
    /// TCGdex card id: set id + "-" + local id, where the local id contains a digit ("bw8-134", "swsh7-TG23").
    private static let cardIdPattern = #"^[A-Za-z0-9.]{1,12}-[A-Za-z]{0,4}\d{1,4}[a-z]?$"#

    private static func matches(_ s: String, _ pattern: String) -> Bool {
        s.range(of: pattern, options: [.regularExpression, .caseInsensitive]) != nil
    }

    static func isBarcode(_ s: String) -> Bool {
        let digits = s.filter { $0.isNumber }
        let onlyBarcodeChars = s.allSatisfy { $0.isNumber || $0 == " " || $0 == "-" }
        return onlyBarcodeChars && (8...14).contains(digits.count)
    }

    /// "199/165" -> "199", "#134" -> "134".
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

    static func parse(_ query: String) -> ParsedSearchQuery {
        let raw = query.trimmingCharacters(in: .whitespacesAndNewlines)
        if isBarcode(raw) {
            return ParsedSearchQuery(raw: raw, name: "", localId: nil, cardId: nil, barcode: raw.filter { $0.isNumber })
        }
        let tokens = raw.split(whereSeparator: { $0.isWhitespace }).map(String.init)
        if tokens.count == 1, matches(tokens[0], cardIdPattern) {
            let parts = tokens[0].split(separator: "-", maxSplits: 1).map(String.init)
            return ParsedSearchQuery(raw: raw, name: "", localId: parts.count == 2 ? parts[1] : nil, cardId: tokens[0], barcode: nil)
        }
        // Whole query is a collector number written as a fraction, e.g. "134/135".
        if tokens.count == 1, tokens[0].contains("/"), matches(tokens[0], fractionPattern) {
            return ParsedSearchQuery(raw: raw, name: "", localId: localId(from: tokens[0]), cardId: nil, barcode: nil)
        }
        // Trailing collector number, e.g. "Charizard ex 199/165" (scanner output) or "Pikachu 25".
        if tokens.count >= 2, let last = tokens.last {
            let cleaned = last.hasPrefix("#") ? String(last.dropFirst()) : last
            let isFraction = cleaned.contains("/") && matches(cleaned, fractionPattern)
            let isBare = !cleaned.isEmpty && cleaned.allSatisfy { $0.isNumber }
            if isFraction || isBare {
                let name = tokens.dropLast().joined(separator: " ")
                return ParsedSearchQuery(raw: raw, name: name, localId: localId(from: cleaned), cardId: nil, barcode: nil)
            }
        }
        return ParsedSearchQuery(raw: raw, name: raw, localId: nil, cardId: nil, barcode: nil)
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
