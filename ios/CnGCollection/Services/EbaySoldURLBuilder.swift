import Foundation

enum EbaySoldURLBuilder {
    static func buildQuery(
        name: String,
        setName: String? = nil,
        cardNumber: String? = nil,
        language: ItemLanguage = .english,
        category: ItemCategory = .single,
        grade: String? = nil
    ) -> String {
        var parts: [String] = ["Pokemon"]
        let trimmedName = name.trimmingCharacters(in: .whitespacesAndNewlines)
        if !trimmedName.isEmpty {
            parts.append(trimmedName)
        }

        if let num = cardNumber?.trimmingCharacters(in: .whitespacesAndNewlines),
           !num.isEmpty,
           !trimmedName.localizedCaseInsensitiveContains(num) {
            parts.append(num)
        }

        if let set = setName?.trimmingCharacters(in: .whitespacesAndNewlines),
           !set.isEmpty,
           !trimmedName.localizedCaseInsensitiveContains(set) {
            parts.append(set)
        }

        let joinedSoFar = parts.joined(separator: " ")
        if language == .japanese && !joinedSoFar.localizedCaseInsensitiveContains("japanese") {
            parts.append("Japanese")
        }

        if category == .sealed && !joinedSoFar.localizedCaseInsensitiveContains("sealed") {
            parts.append("Sealed")
        }

        if let grade = grade?.trimmingCharacters(in: .whitespacesAndNewlines),
           !grade.isEmpty,
           grade.caseInsensitiveCompare("Raw") != .orderedSame {
            parts.append(grade)
        }

        return parts
            .joined(separator: " ")
            .replacingOccurrences(of: "\\s+", with: " ", options: .regularExpression)
            .trimmingCharacters(in: .whitespacesAndNewlines)
    }

    static func buildSoldCompsURL(
        name: String,
        setName: String? = nil,
        cardNumber: String? = nil,
        language: ItemLanguage = .english,
        category: ItemCategory = .single,
        grade: String? = nil
    ) -> URL? {
        let query = buildQuery(
            name: name,
            setName: setName,
            cardNumber: cardNumber,
            language: language,
            category: category,
            grade: grade
        )
        var components = URLComponents(string: "https://www.ebay.com/sch/i.html")
        components?.queryItems = [
            URLQueryItem(name: "_nkw", value: query),
            URLQueryItem(name: "LH_Sold", value: "1"),
            URLQueryItem(name: "LH_Complete", value: "1"),
            URLQueryItem(name: "_sop", value: "13") // End Date: recent first
        ]
        return components?.url
    }
}
