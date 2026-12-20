import XCTest
@testable import CnGCollection

final class APIDecodingTests: XCTestCase {
    func testDecodesWorkerSearchResponse() throws {
        let json = """
        {
          "query": "Charizard",
          "type": "all",
          "count": 1,
          "items": [
            {
              "id": "tcgcsv-3-23237-101",
              "name": "Charizard ex",
              "setName": "Scarlet & Violet: 151",
              "setCode": "MEW",
              "cardNumber": "199/165",
              "language": "en",
              "category": "single",
              "imageUrl": "https://example.com/zard.jpg",
              "marketPrice": 214.55,
              "variants": [
                {
                  "name": "Holofoil",
                  "marketPrice": 214.55,
                  "lowPrice": 195.0,
                  "midPrice": 218.0,
                  "highPrice": 260.0,
                  "currency": "USD"
                }
              ],
              "source": "tcgcsv",
              "updatedAt": "2026-12-20T12:00:00Z",
              "ebayQuery": "Pokemon Charizard ex 199/165"
            }
          ]
        }
        """
        let decoded = try PricingAPIClient.decodeSearchResponse(Data(json.utf8))
        XCTAssertEqual(decoded.count, 1)
        XCTAssertEqual(decoded.items.first?.name, "Charizard ex")
        XCTAssertEqual(decoded.items.first?.marketPrice, 214.55)
        XCTAssertEqual(decoded.items.first?.language, .english)
    }

    func testDecodesTcgDexFallbackPayload() throws {
        let json = """
        [
          {
            "id": "sv03.5-199",
            "localId": "199",
            "name": "Charizard ex",
            "image": "https://assets.tcgdex.net/en/sv/sv03.5/199"
          }
        ]
        """
        let items = try PricingAPIClient.decodeTcgDexBriefList(Data(json.utf8), language: .english)
        XCTAssertEqual(items.count, 1)
        XCTAssertEqual(items[0].id, "tcgdex-en-sv03.5-199")
        XCTAssertEqual(items[0].imageUrl, "https://assets.tcgdex.net/en/sv/sv03.5/199/high.webp")
    }
}
