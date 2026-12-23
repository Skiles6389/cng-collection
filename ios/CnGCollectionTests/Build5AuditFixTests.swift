import XCTest
@testable import CnGCollection

final class Build5AuditFixTests: XCTestCase {

    private func item(_ id: String, name: String, number: String?, language: ItemLanguage = .english) -> CatalogItem {
        CatalogItem(
            id: id, name: name, setName: "", setCode: "", cardNumber: number,
            language: language, category: .single, imageUrl: nil, marketPrice: nil,
            variants: [], source: "test", updatedAt: "", ebayQuery: ""
        )
    }

    // MARK: - H1: hyphen/space-insensitive name matching

    func testNameMatchingIgnoresHyphensSpacesAndPunctuation() {
        XCTAssertTrue(SearchQueryParser.nameMatches("Mewtwo-GX", query: "Mewtwo GX"))
        XCTAssertTrue(SearchQueryParser.nameMatches("Mewtwo GX", query: "Mewtwo-GX"))
        XCTAssertTrue(SearchQueryParser.nameMatches("Charizard V", query: "Charizard"))
        XCTAssertTrue(SearchQueryParser.nameMatches("Mr. Mime", query: "mr mime"))
        XCTAssertTrue(SearchQueryParser.nameMatches("Pokémon Center", query: "pokemon center"))
        XCTAssertFalse(SearchQueryParser.nameMatches("Mew-EX", query: "Mewtwo GX"))
        XCTAssertEqual(SearchQueryParser.normalizedNameKey("Mewtwo-GX"), "mewtwogx")
        XCTAssertEqual(SearchQueryParser.normalizedNameKey("Farfetch'd"), "farfetchd")
    }

    func testLocalIdFallbackKeepsOnlyNameMatches() {
        // Simulated TCGdex `localId=SV59` response: only sma-SV59, named "Mewtwo-GX".
        let byNumber = [item("tcgdex-en-sma-SV59", name: "Mewtwo-GX", number: "SV59")]
        let parsed = SearchQueryParser.parse("Mewtwo GX SV59/SV94")
        XCTAssertEqual(parsed.name, "Mewtwo GX")
        XCTAssertEqual(parsed.localId, "SV59")
        let kept = byNumber.filter { SearchQueryParser.nameMatches($0.name, query: parsed.name) }
        XCTAssertEqual(kept.map { $0.id }, ["tcgdex-en-sma-SV59"])
    }

    // MARK: - H2: promo collector numbers

    func testPrefixedPromoNumbersAreCollectorNumbers() {
        for (q, local, cardId) in [
            ("SWSH050", "SWSH050", "swshp-SWSH050"),
            ("SM210", "SM210", "smp-SM210"),
            ("XY123", "XY123", "xyp-XY123"),
            ("BW101", "BW101", "bwp-BW101"),
            ("DP50", "DP50", "dpp-DP50"),
            ("HGSS10", "HGSS10", "hgssp-HGSS10"),
            ("SWSH-050", "SWSH050", "swshp-SWSH050"),
            ("swsh050", "SWSH050", "swshp-SWSH050")
        ] {
            let p = SearchQueryParser.parse(q)
            XCTAssertEqual(p.localId, local, q)
            XCTAssertEqual(p.cardId, cardId, q)
            XCTAssertEqual(p.name, "", q)
        }
    }

    func testCodedPromoNumbersMapToPromoCardIds() {
        for q in ["SVP085", "SVP 085", "SVP-085"] {
            let p = SearchQueryParser.parse(q)
            XCTAssertEqual(p.cardId, "svp-085", q)
            XCTAssertEqual(p.localId, "085", q)
            XCTAssertEqual(p.name, "", q)
        }
        let short = SearchQueryParser.parse("SVP 85")
        XCTAssertEqual(short.cardId, "svp-085")
        XCTAssertEqual(short.alternateCardIds, ["svp-85"])
        XCTAssertEqual(SearchQueryParser.parse("MEP 012").cardId, "mep-012")
    }

    func testPromoNumberAfterANameKeepsTheName() {
        let p = SearchQueryParser.parse("Charizard SWSH050")
        XCTAssertEqual(p.name, "Charizard")
        XCTAssertEqual(p.localId, "SWSH050")
        XCTAssertEqual(p.cardId, "swshp-SWSH050")

        let svp = SearchQueryParser.parse("Pikachu SVP 085")
        XCTAssertEqual(svp.name, "Pikachu")
        XCTAssertEqual(svp.cardId, "svp-085")
    }

    func testCardIdsAndHyphenatedNamesAreUnchanged() {
        XCTAssertEqual(SearchQueryParser.parse("bw8-134").cardId, "bw8-134")
        XCTAssertNil(SearchQueryParser.parse("Ho-Oh").cardId)
        XCTAssertNil(SearchQueryParser.parse("Porygon-Z").cardId)
        XCTAssertNil(SearchQueryParser.parse("Ho-Oh").localId)
        // Shiny Vault numbers are fractions, not promos.
        XCTAssertEqual(SearchQueryParser.parse("Mewtwo GX SV59/SV94").localId, "SV59")
        XCTAssertNil(SearchQueryParser.parse("Mewtwo GX SV59/SV94").cardId)
    }

    // MARK: - Low: query parsing edge cases

    func testHashPrefixedCollectorNumber() {
        let p = SearchQueryParser.parse("#134")
        XCTAssertEqual(p.localId, "134")
        XCTAssertEqual(p.name, "")
        XCTAssertEqual(SearchQueryParser.parse("Pikachu #25").localId, "25")
    }

    func testSpacesAroundSlashAreIgnored() {
        let p = SearchQueryParser.parse("Charizard ex 199 / 165")
        XCTAssertEqual(p.name, "Charizard ex")
        XCTAssertEqual(p.localId, "199")
        XCTAssertEqual(SearchQueryParser.parse("134 / 135").localId, "134")
    }

    func testJapanesePromoFractionFormat() {
        let p = SearchQueryParser.parse("173/SV-P")
        XCTAssertEqual(p.localId, "173")
        XCTAssertEqual(p.name, "")
        XCTAssertEqual(p.setHint, "SV-P")

        let named = SearchQueryParser.parse("Pikachu 023/ADV-P")
        XCTAssertEqual(named.name, "Pikachu")
        XCTAssertEqual(named.localId, "023")
        XCTAssertEqual(named.setHint, "ADV-P")

        XCTAssertNil(SearchQueryParser.parse("199/165").setHint)
    }

    func testTrailingLanguageWordsAreDropped() {
        let p = SearchQueryParser.parse("Pikachu 173/165 Japanese")
        XCTAssertEqual(p.name, "Pikachu")
        XCTAssertEqual(p.localId, "173")

        let nameOnly = SearchQueryParser.parse("Pikachu Japanese")
        XCTAssertEqual(nameOnly.name, "Pikachu")
        XCTAssertNil(nameOnly.localId)

        // A query that is only a language word is left alone.
        XCTAssertEqual(SearchQueryParser.parse("Japanese").name, "Japanese")
    }

    func testPunctuationOnlyQueriesAreDetected() {
        XCTAssertTrue(SearchQueryParser.isPunctuationOnly("..."))
        XCTAssertTrue(SearchQueryParser.isPunctuationOnly(" ??? "))
        XCTAssertFalse(SearchQueryParser.isPunctuationOnly("151"))
        XCTAssertFalse(SearchQueryParser.isPunctuationOnly("ピカチュウ"))
        XCTAssertTrue(SearchQueryParser.parse("...").isPunctuationOnly)
        XCTAssertFalse(SearchQueryParser.parse("Charizard").isPunctuationOnly)
    }

    func testExistingQueriesStillParseTheSameWay() {
        let cz = SearchQueryParser.parse("Charizard ex 199/165")
        XCTAssertEqual(cz.name, "Charizard ex")
        XCTAssertEqual(cz.localId, "199")
        XCTAssertNil(SearchQueryParser.parse("151").localId)
        XCTAssertEqual(SearchQueryParser.parse("196214118782").barcode, "196214118782")
        XCTAssertEqual(SearchQueryParser.parse("Plasma Storm").name, "Plasma Storm")
        let jp = SearchQueryParser.parse("ピカチュウ 173/165")
        XCTAssertEqual(jp.name, "ピカチュウ")
        XCTAssertEqual(jp.localId, "173")
    }

    func testSetHintRanksPromoSetFirst() {
        let items = [
            item("tcgdex-ja-SV2a-173", name: "ピカチュウ", number: "173", language: .japanese),
            item("tcgdex-ja-SV-P-173", name: "ヨルノズク", number: "173", language: .japanese)
        ]
        XCTAssertEqual(PricingAPIClient.rankBySetHint(items, hint: "SV-P").first?.id, "tcgdex-ja-SV-P-173")
        XCTAssertEqual(PricingAPIClient.rankBySetHint(items, hint: nil).first?.id, "tcgdex-ja-SV2a-173")
    }

    // MARK: - M2: sealed vs single classification

    func testUnnumberedCardsWithCardAttributesAreSingles() {
        // Older Japanese single without a Number field but with CardType / HP.
        XCTAssertFalse(TcgcsvClient.isSealedProduct(name: "Lugia", number: nil, cardType: "Colorless", hp: "90"))
        XCTAssertFalse(TcgcsvClient.isSealedProduct(name: "Metal Energy", number: nil, cardType: "Special Energy", hp: nil))
        XCTAssertFalse(TcgcsvClient.isSealedProduct(name: "_____'s Pikachu", number: nil, cardType: nil, hp: "50"))
        // Number present always means single.
        XCTAssertFalse(TcgcsvClient.isSealedProduct(name: "Booster Box Promo", number: "SVP 044", cardType: nil, hp: nil))
    }

    func testUnnumberedProductsWithoutCardAttributesFollowSealedNamePatterns() {
        XCTAssertTrue(TcgcsvClient.isSealedProduct(name: "Surging Sparks Booster Box", number: nil, cardType: nil, hp: nil))
        XCTAssertTrue(TcgcsvClient.isSealedProduct(name: "151 Elite Trainer Box", number: nil, cardType: nil, hp: nil))
        XCTAssertTrue(TcgcsvClient.isSealedProduct(name: "Crown Zenith Mini Tin [Marnie]", number: nil, cardType: nil, hp: nil))
        XCTAssertTrue(TcgcsvClient.isSealedProduct(name: "Prismatic Evolutions Booster Bundle", number: nil, cardType: nil, hp: nil))
        // No card attributes and no sealed wording: treated as a single (worker parity).
        XCTAssertFalse(TcgcsvClient.isSealedProduct(name: "Shadow Lugia (Nintendo World Promo)", number: nil, cardType: nil, hp: nil))
    }

    // MARK: - M3: catalog index cache

    func testPartialIndexIsNeverCached() {
        XCTAssertTrue(TcgcsvClient.shouldCacheIndex(failedGroups: 0, productCount: 1200))
        XCTAssertFalse(TcgcsvClient.shouldCacheIndex(failedGroups: 1, productCount: 1200))
        XCTAssertFalse(TcgcsvClient.shouldCacheIndex(failedGroups: 0, productCount: 0))
    }

    // MARK: - Low: sealed search release ordering

    func testFutureDatedSetsAreDetected() {
        XCTAssertTrue(TcgcsvClient.isFutureRelease("2027-02-06T00:00:00", today: "2026-12-23"))
        XCTAssertFalse(TcgcsvClient.isFutureRelease("2026-12-23T00:00:00", today: "2026-12-23"))
        XCTAssertFalse(TcgcsvClient.isFutureRelease("2023-09-22T00:00:00", today: "2026-12-23"))
        XCTAssertFalse(TcgcsvClient.isFutureRelease(nil, today: "2026-12-23"))
        XCTAssertEqual(TcgcsvClient.todayKey().count, 10)
    }

    // MARK: - Low: cancelled searches

    func testCancellationErrorsAreRecognized() {
        XCTAssertTrue(PricingAPIClient.isCancellation(CancellationError()))
        XCTAssertTrue(PricingAPIClient.isCancellation(URLError(.cancelled)))
        XCTAssertFalse(PricingAPIClient.isCancellation(URLError(.notConnectedToInternet)))
        XCTAssertFalse(PricingAPIClient.isCancellation(PricingAPIError.decodingFailed))
    }
}
