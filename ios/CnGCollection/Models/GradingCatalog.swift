import Foundation

/// Every grading company the app supports, with its full published grade scale.
/// Raw values are persisted in SwiftData (\`OwnedItem.gradingCompanyRaw\`), so the
/// Build 1 values ("PSA", "CGC", "BGS", "SGC", "TAG") stay exactly the same.
enum GradingCompany: String, Codable, CaseIterable, Identifiable {
    case psa = "PSA"
    case bgs = "BGS"
    case cgc = "CGC"
    case sgc = "SGC"
    case tag = "TAG"
    case ace = "ACE"

    var id: String { rawValue }

    /// Lenient lookup so legacy / differently-cased values still resolve.
    static func parse(_ raw: String?) -> GradingCompany? {
        guard let raw else { return nil }
        let key = raw.trimmingCharacters(in: .whitespacesAndNewlines).uppercased()
        if let exact = GradingCompany(rawValue: key) { return exact }
        if key.contains("BECKETT") || key == "BVG" { return .bgs }
        return nil
    }
}

/// One selectable grade on a company's scale.
struct GradeChoice: Hashable, Identifiable {
    /// Value persisted in \`OwnedItem.gradeValue\` (e.g. "6", "9.5", "10 Black Label", "Authentic").
    let value: String
    /// Label shown in pickers (e.g. "10 (Gem Mint)").
    let label: String

    var id: String { value }
}

enum GradeCatalog {
    private static func steps(includeHalves: Bool, top: [GradeChoice], ninePointFiveLabel: String?) -> [GradeChoice] {
        var out = top
        if let ninePointFiveLabel {
            out.append(GradeChoice(value: "9.5", label: ninePointFiveLabel))
        }
        let rest: [String] = includeHalves
            ? ["9", "8.5", "8", "7.5", "7", "6.5", "6", "5.5", "5", "4.5", "4", "3.5", "3", "2.5", "2", "1.5", "1"]
            : ["9", "8", "7", "6", "5", "4", "3", "2", "1"]
        out.append(contentsOf: rest.map { GradeChoice(value: $0, label: $0) })
        return out
    }

    /// Full grade list for a company, highest first.
    static func grades(for company: GradingCompany) -> [GradeChoice] {
        let authentic = GradeChoice(value: "Authentic", label: "Authentic")
        switch company {
        case .psa:
            // PSA: Authentic, 1–9 incl. halves, 10 (Gem Mint). PSA does not issue 9.5.
            return steps(includeHalves: true, top: [GradeChoice(value: "10", label: "10 (Gem Mint)")], ninePointFiveLabel: nil) + [authentic]
        case .bgs:
            return [
                GradeChoice(value: "10 Black Label", label: "10 Black Label"),
                GradeChoice(value: "10 Pristine", label: "10 (Pristine)"),
                GradeChoice(value: "9.5", label: "9.5 (Gem Mint)"),
            ] + steps(includeHalves: true, top: [], ninePointFiveLabel: nil) + [authentic]
        case .cgc, .sgc:
            return [
                GradeChoice(value: "10 Pristine", label: "10 Pristine"),
                GradeChoice(value: "10", label: "10 (Gem Mint)"),
            ] + steps(includeHalves: true, top: [], ninePointFiveLabel: "9.5 (Mint+)") + [authentic]
        case .tag:
            return [
                GradeChoice(value: "10 Pristine", label: "10 Pristine"),
                GradeChoice(value: "10", label: "10 (Gem Mint)"),
            ] + steps(includeHalves: true, top: [], ninePointFiveLabel: "9.5") + [authentic]
        case .ace:
            return steps(includeHalves: false, top: [GradeChoice(value: "10", label: "10 (Gem Mint)")], ninePointFiveLabel: nil)
        }
    }

    /// Normalizes legacy Build 1 grade strings ("Pristine 10", "Black Label 10") to canonical values.
    static func canonicalGrade(_ raw: String?) -> String {
        let t = (raw ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        switch t.lowercased() {
        case "pristine 10", "10 pristine", "pristine": return "10 Pristine"
        case "black label 10", "10 black label", "black label": return "10 Black Label"
        case "authentic", "auth": return "Authentic"
        case "gem mint 10", "10 gem mint": return "10"
        default:
            if let d = Double(t) {
                return d == d.rounded() ? String(Int(d)) : String(d)
            }
            return t
        }
    }

    /// Human label for a stored grade, falling back to the raw stored text.
    static func label(for storedGrade: String?, company: GradingCompany?) -> String {
        let canonical = canonicalGrade(storedGrade)
        if let company, let match = grades(for: company).first(where: { $0.value == canonical }) {
            return match.label
        }
        return canonical.isEmpty ? (storedGrade ?? "") : canonical
    }

    /// Rough multiplier applied to the raw market price to estimate a slab's value.
    /// These are estimates only and are always labelled "Est." in the UI.
    static func estimatedMultiplier(company: GradingCompany?, grade: String?) -> Double {
        let g = canonicalGrade(grade)
        if g == "10 Black Label" { return 8.0 }
        if g == "10 Pristine" { return company == .bgs ? 5.5 : 5.0 }
        if g == "Authentic" { return 0.5 }
        guard let n = Double(g) else { return 1.0 }
        if n >= 10 { return company == .bgs ? 5.0 : 4.0 }
        let table: [(Double, Double)] = [
            (9.5, 2.2), (9, 1.6), (8.5, 1.25), (8, 1.05), (7.5, 0.9), (7, 0.8),
            (6.5, 0.7), (6, 0.6), (5.5, 0.52), (5, 0.45), (4.5, 0.4), (4, 0.35),
            (3.5, 0.31), (3, 0.28), (2.5, 0.25), (2, 0.22), (1.5, 0.2), (1, 0.18),
        ]
        for (grade, mult) in table where n >= grade { return mult }
        return 0.18
    }
}

/// Raw card conditions offered for ungraded singles.
extension CardCondition {
    var displayName: String {
        switch self {
        case .nearMint: return "Near Mint (NM)"
        case .lightlyPlayed: return "Lightly Played (LP)"
        case .moderatelyPlayed: return "Moderately Played (MP)"
        case .heavilyPlayed: return "Heavily Played (HP)"
        case .damaged: return "Damaged (DMG)"
        case .factorySealed: return "Factory Sealed"
        }
    }

    static var rawCardConditions: [CardCondition] {
        [.nearMint, .lightlyPlayed, .moderatelyPlayed, .heavilyPlayed, .damaged]
    }
}
