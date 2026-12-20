import XCTest
@testable import CnGCollection

final class CardOCRParserTests: XCTestCase {
    func testExtractsEnglishCardNameAndCollectorNumber() {
        let lines = [
            "STAGE 2",
            "Charizard ex HP 330",
            "Ability: Infernal Reign",
            "199/165",
            "©2023 Pokémon / Nintendo"
        ]
        let result = CardOCRParser.parse(lines: lines)
        XCTAssertEqual(result.probableName, "Charizard ex")
        XCTAssertEqual(result.collectorNumber, "199/165")
        XCTAssertEqual(result.detectedLanguage, .english)
        XCTAssertEqual(result.searchQuery, "Charizard ex 199/165")
    }

    func testDetectsJapaneseTextAndSetCollectorNumber() {
        let lines = [
            "ピカチュウ",
            "SV2a 173/165",
            "Illus. Mitsuhiro Arita"
        ]
        let result = CardOCRParser.parse(lines: lines)
        XCTAssertEqual(result.detectedLanguage, .japanese)
        XCTAssertEqual(result.collectorNumber, "173/165")
        XCTAssertEqual(result.probableName, "ピカチュウ")
    }

    func testFallsBackToBarcodeWhenNoTextDetected() {
        let result = CardOCRParser.parse(lines: [], barcode: "0820650853159")
        XCTAssertNil(result.probableName)
        XCTAssertEqual(result.barcode, "0820650853159")
        XCTAssertEqual(result.searchQuery, "0820650853159")
    }
}
