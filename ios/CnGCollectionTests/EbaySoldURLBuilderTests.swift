import XCTest
@testable import CnGCollection

final class EbaySoldURLBuilderTests: XCTestCase {
    func testRawEnglishCardSoldURL() {
        let url = EbaySoldURLBuilder.buildSoldCompsURL(
            name: "Umbreon VMAX",
            setName: "Evolving Skies",
            cardNumber: "215/203",
            language: .english,
            category: .single,
            grade: "Raw"
        )
        XCTAssertNotNil(url)
        let abs = url!.absoluteString
        XCTAssertTrue(abs.contains("LH_Sold=1"))
        XCTAssertTrue(abs.contains("LH_Complete=1"))
        XCTAssertTrue(abs.contains("Umbreon"))
        XCTAssertTrue(abs.contains("215/203") || abs.contains("215%2F203"))
        XCTAssertFalse(abs.contains("Raw"))
    }

    func testGradedPSA10JapaneseSoldURL() {
        let query = EbaySoldURLBuilder.buildQuery(
            name: "Pikachu",
            setName: "Pokemon Card 151",
            cardNumber: "173/165",
            language: .japanese,
            category: .single,
            grade: "PSA 10"
        )
        XCTAssertTrue(query.contains("Japanese"))
        XCTAssertTrue(query.contains("PSA 10"))
        XCTAssertTrue(query.contains("173/165"))
    }

    func testSealedProductSoldURL() {
        let query = EbaySoldURLBuilder.buildQuery(
            name: "151 Booster Box",
            setName: "Scarlet & Violet: 151",
            cardNumber: nil,
            language: .english,
            category: .sealed,
            grade: nil
        )
        XCTAssertTrue(query.contains("Sealed"))
        XCTAssertTrue(query.contains("151 Booster Box"))
    }
}
