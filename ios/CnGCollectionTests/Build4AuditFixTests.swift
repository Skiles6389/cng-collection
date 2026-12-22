import XCTest
@testable import CnGCollection

final class Build4AuditFixTests: XCTestCase {

    private func item(_ id: String, language: ItemLanguage = .english, image: String? = nil, number: String? = nil) -> CatalogItem {
        CatalogItem(
            id: id, name: id, setName: "", setCode: "", cardNumber: number,
            language: language, category: .single, imageUrl: image, marketPrice: nil,
            variants: [], source: "test", updatedAt: "", ebayQuery: ""
        )
    }

    // MARK: - Query parsing (scanner name + collector number, card ids, barcodes)

    func testScannerQuerySplitsNameAndCollectorNumber() {
        let parsed = SearchQueryParser.parse("Charizard ex 199/165")
        XCTAssertEqual(parsed.name, "Charizard ex")
        XCTAssertEqual(parsed.localId, "199")

        let lugia = SearchQueryParser.parse("Lugia-EX 134/135")
        XCTAssertEqual(lugia.name, "Lugia-EX")
        XCTAssertEqual(lugia.localId, "134")

        let jp = SearchQueryParser.parse("ピカチュウ 173/165")
        XCTAssertEqual(jp.name, "ピカチュウ")
        XCTAssertEqual(jp.localId, "173")

        let bare = SearchQueryParser.parse("Pikachu 25")
        XCTAssertEqual(bare.name, "Pikachu")
        XCTAssertEqual(bare.localId, "25")

        let tg = SearchQueryParser.parse("Umbreon VMAX TG15/TG30")
        XCTAssertEqual(tg.localId, "TG15")
    }

    func testPlainNameQueriesAreUnchanged() {
        for q in ["Charizard", "Umbreon VMAX", "Plasma Storm", "Evolving Skies"] {
            let parsed = SearchQueryParser.parse(q)
            XCTAssertEqual(parsed.name, q)
            XCTAssertNil(parsed.localId, q)
            XCTAssertNil(parsed.cardId, q)
            XCTAssertNil(parsed.barcode, q)
        }
    }

    func testCardIdCollectorNumberAndBarcodeDetection() {
        let id = SearchQueryParser.parse("bw8-134")
        XCTAssertEqual(id.cardId, "bw8-134")
        XCTAssertEqual(id.localId, "134")

        XCTAssertNil(SearchQueryParser.parse("Ho-Oh").cardId)
        XCTAssertNil(SearchQueryParser.parse("Porygon-Z").cardId)

        let fraction = SearchQueryParser.parse("134/135")
        XCTAssertEqual(fraction.localId, "134")
        XCTAssertEqual(fraction.name, "")

        // A bare number stays a normal query so set names like "151" still work.
        XCTAssertNil(SearchQueryParser.parse("151").localId)

        XCTAssertEqual(SearchQueryParser.parse("196214118782").barcode, "196214118782")
        XCTAssertEqual(SearchQueryParser.parse("0 82065 08077 1").barcode, "082065080771")
        XCTAssertNil(SearchQueryParser.parse("Charizard").barcode)
    }

    func testLocalIdNormalizationIgnoresLeadingZerosAndTotals() {
        XCTAssertEqual(SearchQueryParser.normalizeLocalId("025"), "25")
        XCTAssertEqual(SearchQueryParser.normalizeLocalId("25/102"), "25")
        XCTAssertEqual(SearchQueryParser.normalizeLocalId("TG15"), "tg15")
        XCTAssertEqual(SearchQueryParser.normalizeLocalId("000"), "0")
    }

    // MARK: - Pocket card filtering

    func testDigitalPocketCardsAreDetected() {
        XCTAssertTrue(PocketCardFilter.isPocketCard(cardId: "A2b-010", image: "https://assets.tcgdex.net/en/tcgp/A2b/010"))
        XCTAssertTrue(PocketCardFilter.isPocketCard(cardId: "A3a-001", image: "https://assets.tcgdex.net/en/tcgp/A3a/001"))
        XCTAssertTrue(PocketCardFilter.isPocketCard(cardId: "B1a-001", image: nil))
        XCTAssertTrue(PocketCardFilter.isPocketCard(cardId: "P-A-001", image: nil))
        XCTAssertTrue(PocketCardFilter.isPocketCatalogItem(item("tcgdex-en-A2b-010", image: "https://assets.tcgdex.net/en/tcgp/A2b/010/high.webp")))

        XCTAssertFalse(PocketCardFilter.isPocketCard(cardId: "bw8-134", image: "https://assets.tcgdex.net/en/bw/bw8/134"))
        XCTAssertFalse(PocketCardFilter.isPocketCard(cardId: "sv03.5-006", image: nil))
        XCTAssertFalse(PocketCardFilter.isPocketCard(cardId: "tk-hs-r-2", image: nil))
        XCTAssertFalse(PocketCardFilter.isPocketCard(cardId: "base1-4", image: nil))
        XCTAssertFalse(PocketCardFilter.isPocketCatalogItem(item("tcgcsv-85-23909-602700")))
    }

    func testBriefListDecodingKeepsPocketFlagDetectable() throws {
        let json = """
        [
          {"id": "sv03.5-006", "localId": "006", "name": "Charizard ex", "image": "https://assets.tcgdex.net/en/sv/sv03.5/006"},
          {"id": "A2b-010", "localId": "010", "name": "Charizard ex", "image": "https://assets.tcgdex.net/en/tcgp/A2b/010"}
        ]
        """
        let items = try PricingAPIClient.decodeTcgDexBriefList(Data(json.utf8), language: .english)
        XCTAssertEqual(items.map { PocketCardFilter.isPocketCatalogItem($0) }, [false, true])
    }

    // MARK: - All filter interleaves Japanese results

    func testInterleaveKeepsJapaneseResultsVisible() {
        let en = (1...30).map { item("tcgdex-en-\($0)") }
        let ja = (1...5).map { item("tcgdex-ja-\($0)", language: .japanese) }
        let merged = PricingAPIClient.interleave(en, ja, limit: 30)
        XCTAssertEqual(merged.count, 30)
        XCTAssertEqual(merged.filter { $0.language == .japanese }.count, 5)
        XCTAssertEqual(merged[1].language, .japanese)

        let onlyEn = PricingAPIClient.interleave(en, [], limit: 30)
        XCTAssertEqual(onlyEn.count, 30)
        let onlyJa = PricingAPIClient.interleave([], ja, limit: 30)
        XCTAssertEqual(onlyJa.count, 5)
    }

    // MARK: - tcgcsv helpers (Japanese English-name search, sealed, UPC)

    func testUPCNormalization() {
        XCTAssertEqual(TcgcsvClient.normalizeUPC("0-820650-807718"), "820650807718")
        XCTAssertEqual(TcgcsvClient.normalizeUPC("0820650 827488"), "820650827488")
        XCTAssertEqual(TcgcsvClient.normalizeUPC("196214118782"), "196214118782")
        XCTAssertEqual(TcgcsvClient.normalizeUPC("0196214118782"), "196214118782")
        XCTAssertEqual(TcgcsvClient.normalizeUPC(nil), "")
    }

    func testTokenizationHandlesAccentsAndPunctuation() {
        XCTAssertEqual(TcgcsvClient.tokens("Pokémon Center Elite Trainer Box"), ["pokemon", "center", "elite", "trainer", "box"])
        XCTAssertEqual(TcgcsvClient.tokens("Charizard ex - 199/165"), ["charizard", "ex", "199", "165"])
    }

    func testNameRankingPrefersExactThenPrefix() {
        XCTAssertEqual(TcgcsvClient.rank(productName: "Pikachu", query: "pikachu"), 0)
        XCTAssertLessThan(TcgcsvClient.rank(productName: "Pikachu ex", query: "pikachu"),
                          TcgcsvClient.rank(productName: "Detective Pikachu", query: "pikachu"))
    }

    // MARK: - $0 cost basis P&L %

    func testZeroCostBasisShowsDashInsteadOfZeroPercent() {
        XCTAssertEqual(PriceFormatter.gainPercent(0, costBasis: 0), "—")
        XCTAssertEqual(PriceFormatter.gainPercent(12.34, costBasis: 0), "—")
        XCTAssertEqual(PriceFormatter.gainPercent(25, costBasis: 100), "+25.0%")
        XCTAssertEqual(PriceFormatter.gainPercent(-5, costBasis: 100), "-5.0%")

        let psa6 = OwnedItem(
            catalogId: "tcgdex-en-bw8-134", name: "Lugia-EX", setName: "Plasma Storm",
            isGraded: true, gradingCompany: .psa, gradeValue: "6",
            unitCostBasis: 0, unitMarketPrice: 3010.39
        )
        let summary = PortfolioMath.summarize(items: [psa6])
        XCTAssertEqual(summary.totalCostBasis, 0)
        XCTAssertEqual(PriceFormatter.gainPercent(summary.unrealizedGainPercent, costBasis: summary.totalCostBasis), "—")
    }

    // MARK: - Chart carry-forward

    func testWindowWithOnlyOlderHistoryHasNoPlottedPointsButPriorValueExists() {
        let now = Date()
        let old = ChartPoint(id: "old", date: now.addingTimeInterval(-20 * 86_400), value: 1234.5)
        let domain = ChartWindow.domain(for: .d7, points: [old], now: now)
        XCTAssertTrue(ChartWindow.plotPoints([old], domain: domain).isEmpty)
        let prior = [old].filter { $0.date < domain.lowerBound }.max(by: { $0.date < $1.date })
        XCTAssertEqual(prior?.value, 1234.5)
    }
}
