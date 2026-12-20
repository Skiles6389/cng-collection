import XCTest
@testable import CnGCollection

final class PortfolioMathTests: XCTestCase {
    func testPortfolioTotalsGainAndCategoryBreakdown() {
        let lines: [PortfolioLineInput] = [
            // English single: 2x $100 market, $80 cost => $200 val, $160 cost
            PortfolioLineInput(
                quantity: 2,
                unitMarketPrice: 100,
                unitCostBasis: 80,
                isGraded: false,
                customGradedValueOverride: nil,
                language: .english,
                category: .single
            ),
            // Japanese single: 1x $150 market, $120 cost
            PortfolioLineInput(
                quantity: 1,
                unitMarketPrice: 150,
                unitCostBasis: 120,
                isGraded: false,
                customGradedValueOverride: nil,
                language: .japanese,
                category: .single
            ),
            // Graded slab with custom override: 1x $500 override (ignores $90 raw market), $400 cost
            PortfolioLineInput(
                quantity: 1,
                unitMarketPrice: 90,
                unitCostBasis: 400,
                isGraded: true,
                customGradedValueOverride: 500,
                language: .english,
                category: .single
            ),
            // Sealed box: 2x $125 market, $100 cost => $250 val, $200 cost
            PortfolioLineInput(
                quantity: 2,
                unitMarketPrice: 125,
                unitCostBasis: 100,
                isGraded: false,
                customGradedValueOverride: nil,
                language: .english,
                category: .sealed
            )
        ]

        let summary = PortfolioMath.summarize(lines)
        XCTAssertEqual(summary.totalUnits, 6)
        XCTAssertEqual(summary.totalValue, 1100.0, accuracy: 0.01)
        XCTAssertEqual(summary.totalCostBasis, 880.0, accuracy: 0.01)
        XCTAssertEqual(summary.unrealizedGain, 220.0, accuracy: 0.01)
        XCTAssertEqual(summary.unrealizedGainPercent, 25.0, accuracy: 0.01)
        XCTAssertEqual(summary.englishValue, 200.0, accuracy: 0.01)
        XCTAssertEqual(summary.japaneseValue, 150.0, accuracy: 0.01)
        XCTAssertEqual(summary.slabsValue, 500.0, accuracy: 0.01)
        XCTAssertEqual(summary.sealedValue, 250.0, accuracy: 0.01)
    }

    func testEmptyPortfolioReturnsZeros() {
        let summary = PortfolioMath.summarize([PortfolioLineInput]())
        XCTAssertEqual(summary.totalValue, 0)
        XCTAssertEqual(summary.unrealizedGainPercent, 0)
        XCTAssertEqual(summary.totalUnits, 0)
    }
}
