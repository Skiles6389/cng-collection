import SwiftUI

/// Parses user-typed money like "$1,234.50" or "1234,50".
enum MoneyParser {
    static func parse(_ text: String) -> Double? {
        var s = text.trimmingCharacters(in: .whitespacesAndNewlines)
        s = s.replacingOccurrences(of: "$", with: "").replacingOccurrences(of: " ", with: "")
        guard !s.isEmpty else { return nil }
        if s.contains(",") && s.contains(".") {
            s = s.replacingOccurrences(of: ",", with: "")
        } else if s.contains(",") {
            let parts = s.split(separator: ",")
            if parts.count == 2 && parts[1].count <= 2 {
                s = s.replacingOccurrences(of: ",", with: ".")
            } else {
                s = s.replacingOccurrences(of: ",", with: "")
            }
        }
        guard let v = Double(s), v.isFinite, v >= 0 else { return nil }
        return v
    }

    static func text(_ value: Double?) -> String {
        guard let value, value > 0 else { return "" }
        return String(format: "%.2f", value)
    }
}

/// Raw vs grading company selector followed by the full grade list for that company.
struct GradeSelectionSection: View {
    let allowsGrading: Bool
    let isSealed: Bool
    @Binding var isGraded: Bool
    @Binding var company: GradingCompany
    @Binding var grade: String
    @Binding var condition: CardCondition
    @Binding var certNumber: String

    private var gradeChoices: [GradeChoice] {
        var choices = GradeCatalog.grades(for: company)
        let canonical = GradeCatalog.canonicalGrade(grade)
        if !canonical.isEmpty && !choices.contains(where: { $0.value == canonical }) {
            // Keep a legacy / unknown stored grade selectable instead of silently changing it.
            choices.append(GradeChoice(value: canonical, label: canonical))
        }
        return choices
    }

    var body: some View {
        if isSealed {
            LabeledContent("Condition", value: CardCondition.factorySealed.displayName)
        } else {
            if allowsGrading {
                Picker("Type", selection: $isGraded) {
                    Text("Raw").tag(false)
                    Text("Graded").tag(true)
                }
                .pickerStyle(.segmented)
            }

            if isGraded && allowsGrading {
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 8) {
                        ForEach(GradingCompany.allCases) { c in
                            Button {
                                company = c
                                let valid = GradeCatalog.grades(for: c).map(\.value)
                                if !valid.contains(GradeCatalog.canonicalGrade(grade)) {
                                    grade = "10"
                                }
                            } label: {
                                Text(c.rawValue)
                                    .font(.caption.weight(.bold))
                                    .padding(.horizontal, 12)
                                    .padding(.vertical, 7)
                                    .background(
                                        RoundedRectangle(cornerRadius: CollectorTheme.radius, style: .continuous)
                                            .fill(company == c ? CollectorTheme.accent : Color.clear)
                                            .overlay(
                                                RoundedRectangle(cornerRadius: CollectorTheme.radius, style: .continuous)
                                                    .stroke(company == c ? CollectorTheme.accent : CollectorTheme.border, lineWidth: 1)
                                            )
                                    )
                                    .foregroundStyle(company == c ? Color.black : CollectorTheme.textSoft)
                            }
                            .buttonStyle(.plain)
                        }
                    }
                    .padding(.vertical, 2)
                }

                Picker("Grade", selection: Binding(
                    get: { GradeCatalog.canonicalGrade(grade) },
                    set: { grade = $0 }
                )) {
                    ForEach(gradeChoices) { choice in
                        Text("\(company.rawValue) \(choice.label)").tag(choice.value)
                    }
                }
                .pickerStyle(.menu)
                .tint(CollectorTheme.textPrimary)

                TextField("Cert # (optional)", text: $certNumber)
                    .keyboardType(.asciiCapable)
            } else {
                Picker("Condition", selection: $condition) {
                    ForEach(CardCondition.rawCardConditions) { cond in
                        Text(cond.displayName).tag(cond)
                    }
                }
            }
        }
    }
}

/// Company + grade chips for choosing which graded comps to look up on eBay.
struct GradeCompsSelector: View {
    @Binding var isGraded: Bool
    @Binding var company: GradingCompany
    @Binding var grade: String

    var label: String {
        isGraded ? "\(company.rawValue) \(GradeCatalog.canonicalGrade(grade))" : "Raw"
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 8) {
                    chip(title: "Raw", active: !isGraded) { isGraded = false }
                    ForEach(GradingCompany.allCases) { c in
                        chip(title: c.rawValue, active: isGraded && company == c) {
                            isGraded = true
                            company = c
                            if !GradeCatalog.grades(for: c).map(\.value).contains(GradeCatalog.canonicalGrade(grade)) {
                                grade = "10"
                            }
                        }
                    }
                }
            }
            if isGraded {
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 8) {
                        ForEach(GradeCatalog.grades(for: company)) { choice in
                            chip(title: choice.label, active: GradeCatalog.canonicalGrade(grade) == choice.value) {
                                grade = choice.value
                            }
                        }
                    }
                }
            }
        }
    }

    private func chip(title: String, active: Bool, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Text(title)
                .font(.caption.weight(.semibold))
                .padding(.horizontal, 12)
                .padding(.vertical, 7)
                .background(
                    RoundedRectangle(cornerRadius: CollectorTheme.radius, style: .continuous)
                        .fill(active ? CollectorTheme.accent : Color.clear)
                        .overlay(
                            RoundedRectangle(cornerRadius: CollectorTheme.radius, style: .continuous)
                                .stroke(active ? CollectorTheme.accent : CollectorTheme.border, lineWidth: 1)
                        )
                )
                .foregroundStyle(active ? Color.black : CollectorTheme.textSoft)
        }
        .buttonStyle(.plain)
    }
}
