import XCTest
@testable import CnGCollection

final class ConditionAndChartTests: XCTestCase {
    private func lugia(condition: CardCondition, graded: Bool = false, grade: String? = nil, custom: Double? = nil, qty: Int = 1) -> OwnedItem {
        OwnedItem(
            catalogId: "tcgdex-en-bw8-134", name: "Lugia-EX", setName: "Plasma Storm",
            quantity: qty, condition: condition, isGraded: graded,
            gradingCompany: graded ? .psa : nil, gradeValue: grade,
            unitCostBasis: 0, unitMarketPrice: 3010.39, customGradedValueOverride: custom
        )
    }

    func testConditionMultipliers() {
        XCTAssertEqual(HoldingValuation.conditionMultiplier(.nearMint), 1.00)
        XCTAssertEqual(HoldingValuation.conditionMultiplier(.lightlyPlayed), 0.82)
        XCTAssertEqual(HoldingValuation.conditionMultiplier(.moderatelyPlayed), 0.62)
        XCTAssertEqual(HoldingValuation.conditionMultiplier(.heavilyPlayed), 0.42)
        XCTAssertEqual(HoldingValuation.conditionMultiplier(.damaged), 0.25)
    }

    func testRawConditionScalesValueAndSetsEstimateFlag() {
        let nm = lugia(condition: .nearMint)
        XCTAssertEqual(nm.effectiveUnitValue, 3010.39, accuracy: 0.001)
        XCTAssertFalse(nm.isEstimatedValue)
        XCTAssertEqual(nm.statusBadge, "NM")

        let expected: [(CardCondition, Double, String)] = [
            (.lightlyPlayed, 2468.52, "LP"),
            (.moderatelyPlayed, 1866.44, "MP"),
            (.heavilyPlayed, 1264.36, "HP"),
            (.damaged, 752.60, "DMG"),
        ]
        for (cond, value, badge) in expected {
            let item = lugia(condition: cond)
            XCTAssertEqual(item.effectiveUnitValue, value, accuracy: 0.01, cond.rawValue)
            XCTAssertTrue(item.isEstimatedValue, cond.rawValue)
            XCTAssertEqual(item.statusBadge, badge)
        }
    }

    func testCustomValueIgnoresConditionAndGradedUsesGradeEstimate() {
        let custom = lugia(condition: .damaged, custom: 500)
        XCTAssertEqual(custom.effectiveUnitValue, 500)
        XCTAssertFalse(custom.isEstimatedValue)

        let psa6 = lugia(condition: .nearMint, graded: true, grade: "6")
        XCTAssertEqual(psa6.effectiveUnitValue, 1806.23, accuracy: 0.01)
        XCTAssertEqual(psa6.statusBadge, "PSA 6")
    }

    func testChangingConditionRecalculatesPortfolioTotal() {
        let item = lugia(condition: .nearMint, graded: true, grade: "6")
        XCTAssertEqual(PortfolioMath.summarize(items: [item]).totalValue, 1806.23, accuracy: 0.01)

        // Switch PSA 6 -> raw HP, as Chris did.
        item.isGraded = false
        item.gradingCompanyRaw = nil
        item.gradeValue = nil
        item.conditionRaw = CardCondition.heavilyPlayed.rawValue
        let hp = PortfolioMath.summarize(items: [item])
        XCTAssertEqual(hp.totalValue, 1264.36, accuracy: 0.01)

        item.conditionRaw = CardCondition.lightlyPlayed.rawValue
        item.quantity = 2
        XCTAssertEqual(PortfolioMath.summarize(items: [item]).totalValue, 4937.04, accuracy: 0.01)

        item.conditionRaw = CardCondition.nearMint.rawValue
        XCTAssertEqual(PortfolioMath.summarize(items: [item]).totalValue, 6020.78, accuracy: 0.01)
    }

    func testChartTimeframesProduceDistinctWindows() {
        var cal = Calendar(identifier: .gregorian)
        cal.timeZone = TimeZone(identifier: "America/New_York")!
        let now = cal.date(from: DateComponents(year: 2026, month: 12, day: 21, hour: 13, minute: 57))!
        let today = [ChartPoint(id: "a", date: now.addingTimeInterval(-120), value: 0),
                     ChartPoint(id: "b", date: now, value: 3010.39)]

        var spans: [ChartTimeRange: TimeInterval] = [:]
        for range in ChartTimeRange.allCases {
            let d = ChartWindow.domain(for: range, points: today, now: now)
            XCTAssertEqual(d.upperBound, now)
            spans[range] = d.upperBound.timeIntervalSince(d.lowerBound)
            XCTAssertGreaterThanOrEqual(spans[range]!, 7 * 86_400 - 1, range.rawValue)

            let labels = ChartWindow.ticks(for: range, domain: d, calendar: cal)
                .map { ChartWindow.tickLabel($0, range: range, domain: d, calendar: cal) }
            XCTAssertGreaterThanOrEqual(labels.count, 3, range.rawValue)
            XCTAssertEqual(Set(labels).count, labels.count, "duplicate tick labels for \(range.rawValue): \(labels)")
        }
        XCTAssertEqual(spans[.d7]!, 7 * 86_400, accuracy: 1)
        XCTAssertEqual(spans[.d30]!, 30 * 86_400, accuracy: 1)
        XCTAssertEqual(spans[.d90]!, 90 * 86_400, accuracy: 1)
        XCTAssertEqual(spans[.y1]!, 365 * 86_400, accuracy: 1)
        XCTAssertEqual(Set(spans.values).count, 4) // All collapses to the 7-day minimum here
    }

    func testSameDaySnapshotsCollapseToLatestValue() {
        let now = Date()
        let pts = [ChartPoint(id: "a", date: now.addingTimeInterval(-120), value: 0),
                   ChartPoint(id: "b", date: now, value: 3010.39)]
        let domain = ChartWindow.domain(for: .y1, points: pts, now: now)
        let plotted = ChartWindow.plotPoints(pts, domain: domain)
        XCTAssertEqual(plotted.count, 1)
        XCTAssertEqual(plotted.first?.value, 3010.39)
    }
}
