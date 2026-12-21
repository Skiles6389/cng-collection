import XCTest
@testable import CnGCollection

final class PricingAndGradingTests: XCTestCase {
    // Real TCGdex payloads captured 2026-12-21 (trimmed to pricing-relevant fields).
    static let lugiaEXPlasmaStorm = #"""
    {"id":"bw8-134","localId":"134","name":"Lugia-EX","image":"https://assets.tcgdex.net/en/bw/bw8/134","rarity":"Ultra Rare","set":{"id":"bw8","name":"Plasma Storm"},"pricing":{"cardmarket":{"updated":"2026-12-21T14:33:54.235Z","unit":"EUR","idProduct":280874,"avg":275.1,"low":60,"trend":516.31,"avg1":212.75,"avg7":220.05,"avg30":476.98,"avg-holo":null,"low-holo":null,"trend-holo":87.55,"avg1-holo":109,"avg7-holo":47.86,"avg30-holo":28.89},"tcgplayer":{"unit":"USD","updated":"2026-12-21T14:34:01.506Z","holofoil":{"productId":86916,"lowPrice":2499.94,"midPrice":2889.99,"highPrice":12999.99,"marketPrice":3010.39,"directLowPrice":null}}},"variants_detailed":[{"type":"holo","size":"standard","thirdParty":{"cardmarket":280874,"tcgplayer":86916},"variantId":"jr7oetx1mqug9","pricing":{"cardmarket":{"unit":"EUR","idProduct":280874,"avg":275.1,"low":60,"trend":516.31},"tcgplayer":{"unit":"USD","holofoil":{"productId":86916,"lowPrice":2499.94,"midPrice":2889.99,"highPrice":12999.99,"marketPrice":3010.39,"directLowPrice":null}}}}]}
    """#

    static let japaneseCharizardSV2a = #"""
    {"id":"SV2a-201","localId":"201","name":"リザードンex","image":"https://assets.tcgdex.net/ja/SV/SV2a/201","rarity":"Special illustration rare","set":{"id":"SV2a","name":"ポケモンカード151"},"pricing":{"cardmarket":{"updated":"2026-12-21T14:33:54.214Z","unit":"EUR","idProduct":719654,"avg":339.21,"low":190,"trend":353.48,"avg1":579,"avg7":370.1,"avg30":342.28,"avg-holo":null,"low-holo":null,"trend-holo":0,"avg1-holo":null,"avg7-holo":null,"avg30-holo":null},"tcgplayer":null},"variants_detailed":[{"type":"holo","size":"standard","thirdParty":{"cardmarket":719654},"variantId":"jr7oetx1mqug9","pricing":{"cardmarket":{"unit":"EUR","trend":353.48},"tcgplayer":null}}]}
    """#

    static let lugiaNeoGenesis = #"""
    {"id":"neo1-9","localId":"9","name":"Lugia","image":"https://assets.tcgdex.net/en/neo/neo1/9","set":{"id":"neo1","name":"Neo Genesis"},"pricing":{"cardmarket":{"unit":"EUR","avg":295.76,"low":45,"trend":305.86},"tcgplayer":{"unit":"USD","1st-edition-holofoil":{"productId":86903,"lowPrice":1500,"midPrice":5800,"highPrice":10000,"marketPrice":1300,"directLowPrice":null},"unlimited-holofoil":{"productId":86903,"lowPrice":520,"midPrice":899.99,"highPrice":1500,"marketPrice":513.49,"directLowPrice":null}}}}
    """#

    static let furretDarknessAblaze = #"""
    {"id":"swsh3-136","localId":"136","name":"Furret","set":{"id":"swsh3","name":"Darkness Ablaze"},"pricing":{"cardmarket":{"unit":"EUR","trend":0.09},"tcgplayer":{"unit":"USD","normal":{"productId":219333,"lowPrice":0.03,"midPrice":0.25,"highPrice":19.56,"marketPrice":0.25},"reverse-holofoil":{"productId":219333,"lowPrice":0.17,"midPrice":0.4,"highPrice":19.56,"marketPrice":0.4}}}}
    """#

    func testLugiaEXPlasmaStormDecodesLiveTcgplayerPrice() throws {
        let detail = try PricingAPIClient.decodeTcgDexDetail(Data(Self.lugiaEXPlasmaStorm.utf8), language: .english)
        XCTAssertEqual(detail.id, "tcgdex-en-bw8-134")
        XCTAssertEqual(detail.setName, "Plasma Storm")
        XCTAssertEqual(detail.marketPrice ?? 0, 3010.39, accuracy: 0.001)
        XCTAssertEqual(detail.variants.first?.name, "Holofoil")
        XCTAssertEqual(detail.variants.first?.lowPrice ?? 0, 2499.94, accuracy: 0.001)
        XCTAssertEqual(detail.variants.first?.midPrice ?? 0, 2889.99, accuracy: 0.001)
        XCTAssertEqual(detail.variants.first?.highPrice ?? 0, 12999.99, accuracy: 0.001)
        let parsed = try XCTUnwrap(PricingAPIClient.parseTcgDexPricing(Data(Self.lugiaEXPlasmaStorm.utf8)))
        XCTAssertEqual(parsed.tcgplayerProductIds, [86916])
        XCTAssertFalse(parsed.usedCardmarketFallback)
    }

    func testJapaneseCardFallsBackToCardmarketConvertedToUSD() throws {
        let detail = try PricingAPIClient.decodeTcgDexDetail(Data(Self.japaneseCharizardSV2a.utf8), language: .japanese, eurToUsd: 1.0707)
        XCTAssertEqual(detail.marketPrice ?? 0, 378.47, accuracy: 0.01) // 353.48 EUR trend * 1.0707
        XCTAssertEqual(detail.variants.first?.name, "Cardmarket (EUR→USD)")
        let parsed = try XCTUnwrap(PricingAPIClient.parseTcgDexPricing(Data(Self.japaneseCharizardSV2a.utf8)))
        XCTAssertTrue(parsed.usedCardmarketFallback)
        XCTAssertEqual(parsed.setId, "SV2a")
    }

    func testVintageEditionVariantsPreferUnlimitedAsDefault() throws {
        let detail = try PricingAPIClient.decodeTcgDexDetail(Data(Self.lugiaNeoGenesis.utf8), language: .english)
        XCTAssertEqual(detail.variants.map(\.name), ["Unlimited Holofoil", "1st Edition Holofoil"])
        XCTAssertEqual(detail.marketPrice ?? 0, 513.49, accuracy: 0.001)
    }

    func testNormalAndReverseHolofoilVariants() throws {
        let detail = try PricingAPIClient.decodeTcgDexDetail(Data(Self.furretDarknessAblaze.utf8), language: .english)
        XCTAssertEqual(detail.variants.map(\.name), ["Normal", "Reverse Holofoil"])
        XCTAssertEqual(detail.marketPrice ?? 0, 0.25, accuracy: 0.0001)
    }

    func testGradedSlabNeverSilentlyZeroWhenRawPriceExists() {
        // Lugia-EX PSA 6 with raw market $3,010.39 and no custom value -> estimate, not $0.
        let psa6 = OwnedItem(
            catalogId: "tcgdex-en-bw8-134", name: "Lugia-EX", setName: "Plasma Storm",
            isGraded: true, gradingCompany: .psa, gradeValue: "6",
            unitCostBasis: 0, unitMarketPrice: 3010.39
        )
        XCTAssertGreaterThan(psa6.effectiveUnitValue, 0)
        XCTAssertEqual(psa6.effectiveUnitValue, 1806.23, accuracy: 0.01) // 0.60x raw
        XCTAssertTrue(psa6.isEstimatedValue)
        XCTAssertEqual(psa6.gradeDisplayBadge, "PSA 6")

        let psa10 = HoldingValuation.effectiveUnitValue(unitMarketPrice: 100, customMarketValue: nil, isGraded: true, company: .psa, grade: "10")
        let psa9 = HoldingValuation.effectiveUnitValue(unitMarketPrice: 100, customMarketValue: nil, isGraded: true, company: .psa, grade: "9")
        let psa8 = HoldingValuation.effectiveUnitValue(unitMarketPrice: 100, customMarketValue: nil, isGraded: true, company: .psa, grade: "8")
        let psa6v = HoldingValuation.effectiveUnitValue(unitMarketPrice: 100, customMarketValue: nil, isGraded: true, company: .psa, grade: "6")
        XCTAssertGreaterThan(psa10, psa9)
        XCTAssertGreaterThan(psa9, psa8)
        XCTAssertGreaterThan(psa8, 100)
        XCTAssertLessThan(psa6v, 100)
    }

    func testCustomMarketValueOverridesAndIsPreservedAcrossRefresh() {
        let slab = OwnedItem(
            catalogId: "tcgdex-en-bw8-134", name: "Lugia-EX", setName: "Plasma Storm",
            quantity: 2, isGraded: true, gradingCompany: .psa, gradeValue: "6",
            unitCostBasis: 900, unitMarketPrice: 0, customGradedValueOverride: 1500
        )
        XCTAssertEqual(slab.effectiveUnitValue, 1500)
        XCTAssertFalse(slab.isEstimatedValue)

        // Simulate a price refresh updating the live raw price.
        slab.unitMarketPrice = 3010.39
        XCTAssertEqual(slab.customGradedValueOverride, 1500)
        XCTAssertEqual(slab.effectiveUnitValue, 1500)
        XCTAssertEqual(slab.totalValue, 3000)

        // Custom value also works for raw cards.
        let raw = OwnedItem(catalogId: "x", name: "Raw", setName: "S", unitMarketPrice: 10, customGradedValueOverride: 25)
        XCTAssertEqual(raw.effectiveUnitValue, 25)
    }

    func testPortfolioAccumulatesAcrossRawGradedSealedAndQuantities() {
        let items = [
            OwnedItem(catalogId: "tcgdex-en-bw8-134", name: "Lugia-EX", setName: "Plasma Storm", quantity: 1,
                      isGraded: true, gradingCompany: .psa, gradeValue: "6", unitCostBasis: 1000, unitMarketPrice: 3010.39),
            OwnedItem(catalogId: "a", name: "Raw EN", setName: "S", quantity: 3, unitCostBasis: 10, unitMarketPrice: 20),
            OwnedItem(catalogId: "b", name: "JP", setName: "S", language: .japanese, quantity: 2, unitCostBasis: 50, unitMarketPrice: 80),
            OwnedItem(catalogId: "c", name: "Sealed", setName: "S", category: .sealed, quantity: 1, unitCostBasis: 100, unitMarketPrice: 150),
        ]
        let summary = PortfolioMath.summarize(items: items)
        XCTAssertEqual(summary.totalUnits, 7)
        XCTAssertEqual(summary.totalValue, 1806.23 + 60 + 160 + 150, accuracy: 0.01)
        XCTAssertEqual(summary.totalCostBasis, 1000 + 30 + 100 + 100, accuracy: 0.01)
        XCTAssertEqual(summary.unrealizedGain, summary.totalValue - summary.totalCostBasis, accuracy: 0.01)
        XCTAssertEqual(summary.unrealizedGainPercent, (summary.unrealizedGain / 1230) * 100, accuracy: 0.01)
        XCTAssertGreaterThan(summary.totalValue, 0)
    }

    func testCompleteGradingScales() {
        XCTAssertEqual(GradingCompany.allCases.map(\.rawValue), ["PSA", "BGS", "CGC", "SGC", "TAG", "ACE"])
        let halves = ["1", "1.5", "2", "2.5", "3", "3.5", "4", "4.5", "5", "5.5", "6", "6.5", "7", "7.5", "8", "8.5", "9"]

        let psa = GradeCatalog.grades(for: .psa).map(\.value)
        XCTAssertEqual(Set(psa), Set(halves + ["10", "Authentic"]))
        XCTAssertFalse(psa.contains("9.5"))

        for company in [GradingCompany.cgc, .sgc, .tag] {
            let values = GradeCatalog.grades(for: company).map(\.value)
            XCTAssertEqual(Set(values), Set(halves + ["9.5", "10", "Authentic", "10 Pristine"]), "\(company)")
        }
        // BGS tops out at 10 Pristine (no plain "10").
        XCTAssertEqual(Set(GradeCatalog.grades(for: .bgs).map(\.value)), Set(halves + ["9.5", "Authentic", "10 Pristine", "10 Black Label"]))
        XCTAssertEqual(Set(psa), Set(halves + ["10", "Authentic"]))
        XCTAssertTrue(GradeCatalog.grades(for: .bgs).map(\.value).contains("10 Black Label"))

        let ace = GradeCatalog.grades(for: .ace).map(\.value)
        XCTAssertEqual(Set(ace), Set(["1", "2", "3", "4", "5", "6", "7", "8", "9", "10"]))

        XCTAssertEqual(CardCondition.rawCardConditions.map(\.rawValue), ["NM", "LP", "MP", "HP", "DMG"])
    }

    func testBuild1GradeStringsRemainCompatible() {
        XCTAssertEqual(GradeCatalog.canonicalGrade("Pristine 10"), "10 Pristine")
        XCTAssertEqual(GradeCatalog.canonicalGrade("Black Label 10"), "10 Black Label")
        XCTAssertEqual(GradeCatalog.canonicalGrade("6"), "6")
        XCTAssertEqual(GradingCompany.parse("PSA"), .psa)
        XCTAssertEqual(GradingCompany.parse("BGS"), .bgs)
    }

    func testMoneyParser() {
        XCTAssertEqual(MoneyParser.parse("$1,234.50"), 1234.50)
        XCTAssertEqual(MoneyParser.parse("42"), 42)
        XCTAssertNil(MoneyParser.parse(""))
        XCTAssertNil(MoneyParser.parse("abc"))
    }
}
