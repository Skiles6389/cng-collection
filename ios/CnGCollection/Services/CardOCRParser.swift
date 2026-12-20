import Foundation

struct OCRScanResult: Equatable {
    let probableName: String?
    let collectorNumber: String?
    let detectedLanguage: ItemLanguage
    let barcode: String?
    let searchQuery: String
    let rawLines: [String]
}

enum CardOCRParser {
    private static let noiseTokens: [String] = [
        "BASIC", "STAGE 1", "STAGE 2", "VMAX", "VSTAR", "MEGA",
        "WEAKNESS", "RESISTANCE", "RETREAT", "ILLUS", "NINTENDO",
        "CREATURES", "GAME FREAK", "POKEMON", "TRAINER", "SUPPORTER",
        "ITEM", "STADIUM", "ENERGY", "ABILITY", "RULE BOX"
    ]

    static func containsJapaneseScript(_ text: String) -> Bool {
        for scalar in text.unicodeScalars {
            let v = scalar.value
            // Hiragana (3040-309F), Katakana (30A0-30FF), CJK Unified Ideographs (4E00-9FFF)
            if (0x3040...0x309F).contains(v) ||
               (0x30A0...0x30FF).contains(v) ||
               (0x4E00...0x9FFF).contains(v) {
                return true
            }
        }
        return false
    }

    static func extractCollectorNumber(from lines: [String]) -> String? {
        let joined = lines.joined(separator: " ")

        // Pattern 1: classic fraction like 215/203, 089/080, TG15/TG30, SV107/SV122
        let slashPattern = #"\b([A-Za-z]{0,4}\d{1,4}/[A-Za-z]{0,4}\d{1,4})\b"#
        if let regex = try? NSRegularExpression(pattern: slashPattern),
           let match = regex.firstMatch(in: joined, range: NSRange(joined.startIndex..., in: joined)),
           let range = Range(match.range(at: 1), in: joined) {
            return String(joined[range])
        }

        // Pattern 2: Japanese/promo set + number like "SV2a 165" or "SWSH262" or "SM-P 123"
        let setNumPattern = #"\b((?:SV|SWSH|SM|XY|BW)[A-Za-z0-9-]{0,5}\s?\d{2,4})\b"#
        if let regex = try? NSRegularExpression(pattern: setNumPattern, options: .caseInsensitive),
           let match = regex.firstMatch(in: joined, range: NSRange(joined.startIndex..., in: joined)),
           let range = Range(match.range(at: 1), in: joined) {
            return String(joined[range]).trimmingCharacters(in: .whitespaces)
        }

        return nil
    }

    static func parse(lines: [String], barcode: String? = nil) -> OCRScanResult {
        let cleaned = lines
            .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
            .filter { !$0.isEmpty }

        let allText = cleaned.joined(separator: " ")
        let language: ItemLanguage = containsJapaneseScript(allText) ? .japanese : .english
        let collectorNumber = extractCollectorNumber(from: cleaned)

        // Pick probable card name from top candidate lines (skip HP, copyright, pure numbers, short noise)
        var probableName: String? = nil
        for line in cleaned.prefix(8) {
            let strippedHP = line.replacingOccurrences(
                of: #"(?i)\bHP\s*\d+\b|\b\d+\s*HP\b"#,
                with: "",
                options: .regularExpression
            ).trimmingCharacters(in: .whitespacesAndNewlines)

            guard strippedHP.count >= 3, strippedHP.count <= 38 else { continue }
            if strippedHP.allSatisfy({ $0.isNumber || $0 == "/" || $0 == "-" || $0 == " " }) {
                continue
            }
            let upper = strippedHP.uppercased()
            if noiseTokens.contains(where: { upper == $0 || upper.hasPrefix("©") || upper.hasPrefix("ILLUS.") }) {
                continue
            }
            probableName = strippedHP
            break
        }

        var queryParts: [String] = []
        if let name = probableName {
            queryParts.append(name)
        }
        if let num = collectorNumber {
            queryParts.append(num)
        }
        if queryParts.isEmpty, let barcode, !barcode.isEmpty {
            queryParts.append(barcode)
        }

        return OCRScanResult(
            probableName: probableName,
            collectorNumber: collectorNumber,
            detectedLanguage: language,
            barcode: barcode,
            searchQuery: queryParts.joined(separator: " "),
            rawLines: cleaned
        )
    }
}
