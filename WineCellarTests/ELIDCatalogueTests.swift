import XCTest
@testable import WineCellar

final class ELIDCatalogueTests: XCTestCase {
    private static func reply(_ request: URLRequest, _ body: String, status: Int = 200,
                              headers: [String: String] = [:]) throws -> (Data, HTTPURLResponse) {
        let response = try XCTUnwrap(HTTPURLResponse(url: XCTUnwrap(request.url), statusCode: status,
                                                     httpVersion: nil, headerFields: headers))
        return (Data(body.utf8), response)
    }

    private let selection = CatalogueWine(name: "Clos Pinot Gris", producer: "Morel", region: "", country: "",
                                          lwins: ["1000001"], elid: "FR-ALS-MORL01")

    func testMatchSendsOnlyReviewedTextAndRejectsHigherRankedConflictingGrapes() async throws {
        let query = "Morel & Fils + Clos Pinot Gris Grande Réserve 2019"
        let client = ELIDCatalogue { request in
            XCTAssertEqual(request.url?.absoluteString, "https://elid.wine/api/v1/match")
            XCTAssertEqual(request.httpMethod, "POST")
            XCTAssertEqual(request.value(forHTTPHeaderField: "Content-Type"), "application/json")
            let body = try JSONSerialization.jsonObject(with: XCTUnwrap(request.httpBody)) as? NSDictionary
            XCTAssertEqual(body, ["raw": query, "top_n": 5] as NSDictionary)
            return try Self.reply(request, """
            {"data":[
              {"elid":"FR-ALS-MORL02","wine":"Clos Pinot Blanc","score":0.9},
              {"elid":"FR-ALS-MORL01","wine":" Clos Pinot Gris ","producer_name":" Morel ",
               "display_name":"Morel, Clos Pinot Gris, Alsace","lwin":"1000001","lwins":["1000002","1000001"]},
              {"elid":"FR-ALS-MORL03","wine":"Clos Pinot Auxerrois"},
              {"elid":"FR-ALS-MORL04","wine":null,"display_name":" Morel Clos ","producer_name":null,"lwin":null},
              {"elid":"FR-ALS-MORL05","wine":"Clos Pinot Grigio","lwin":null,"lwins":["1000003","1000004"]}
            ]}
            """)
        }
        let matches = try await client.matches(for: " \(query)\n")
        XCTAssertEqual(matches, [
            CatalogueWine(name: "Clos Pinot Gris", producer: "Morel", region: "", country: "",
                          lwins: ["1000001", "1000002"], elid: "FR-ALS-MORL01"),
            CatalogueWine(name: "Morel Clos", producer: "", region: "", country: "", lwins: [], elid: "FR-ALS-MORL04"),
            CatalogueWine(name: "Clos Pinot Grigio", producer: "", region: "", country: "",
                          lwins: ["1000003", "1000004"], elid: "FR-ALS-MORL05")
        ])
    }

    func testReviewRequestsOnlySelectedIDAndDoesNotSubstituteFieldsOrVintageFacts() async throws {
        let client = ELIDCatalogue { request in
            XCTAssertEqual(request.url?.absoluteString, "https://elid.wine/api/v1/wines/FR-ALS-MORL01")
            XCTAssertEqual(request.httpMethod, "GET")
            XCTAssertNil(request.httpBody)
            return try Self.reply(request, """
            {"data":{"elid":"FR-ALS-MORL01","wine":"Updated title","producer_name":"Updated producer",
                     "lwins":["1000002"],"region":" Alsace ","country":"France",
                     "facts":[{"vintage":"2020","region":"Champagne","tasting_notes":"Not catalogue data"}]}}
            """)
        }
        let result = try await client.enriched(selection)
        XCTAssertEqual(result, CatalogueWine(name: selection.name, producer: selection.producer, region: "Alsace",
                                            country: "France", lwins: ["1000001", "1000002"], elid: selection.elid))
    }

    func testInvalidQueriesAndNonBaseIDsNeverReachTheService() async {
        let client = ELIDCatalogue { _ in
            XCTFail("Invalid input left the device")
            throw URLError(.badURL)
        }
        for query in [" \n", "Morel\nAnother line", String(repeating: "é", count: 501)] {
            do { _ = try await client.matches(for: query); XCTFail("Accepted invalid query") }
            catch { XCTAssertTrue(error is LocalizedError) }
        }
        for id in [nil, "FR-ALS-MORL01-2019", "../match?raw=other"] {
            let wine = CatalogueWine(name: "Clos", producer: "", region: "", country: "", lwins: ["1000001"], elid: id)
            do { _ = try await client.enriched(wine); XCTFail("Accepted invalid identifier") }
            catch { XCTAssertTrue(error is LocalizedError) }
        }
    }

    func testWrongWineAndMalformedMatchesAreErrorsNotEmptyResultsOrServerMessages() async throws {
        let wrong = ELIDCatalogue { try Self.reply($0, #"{"data":{"elid":"FR-ALS-MORL02","region":"Wrong"}}"#) }
        do { _ = try await wrong.enriched(selection); XCTFail("Accepted a different wine") }
        catch { XCTAssertTrue(error is LocalizedError) }

        for body in [#"{"error":"private text"}"#, #"{"data":[{"elid":"../other","wine":"private text"}]}"#,
                     #"{"data":[{"elid":"FR-ALS-MORL01","wine":"Clos","lwins":["12345672019"]}]}"#] {
            let client = ELIDCatalogue { try Self.reply($0, body) }
            do { _ = try await client.matches(for: "private text"); XCTFail("Accepted malformed matches") }
            catch {
                XCTAssertTrue(error is LocalizedError)
                XCTAssertFalse(error.localizedDescription.contains("private text"))
            }
        }
        let empty = ELIDCatalogue { try Self.reply($0, #"{"data":[]}"#) }
        let matches = try await empty.matches(for: "Morel")
        XCTAssertTrue(matches.isEmpty)
    }

    func testRateLimitBlocksReviewAfterMatchWithoutResendingOrEchoingServerText() async {
        let client = ELIDCatalogue { request in
            XCTAssertEqual(request.httpMethod, "POST", "Review must respect the match cooldown")
            return try Self.reply(request, "private text", status: 429, headers: ["Retry-After": "120"])
        }
        var message: String?
        do { _ = try await client.matches(for: "Morel"); XCTFail("Ignored rate limit") }
        catch {
            message = error.localizedDescription
            XCTAssertFalse(error.localizedDescription.contains("private text"))
        }
        do { _ = try await client.enriched(selection); XCTFail("Ignored cooldown") }
        catch { XCTAssertEqual(error.localizedDescription, message) }
    }

    func testCancelledTransportDoesNotBecomeAnOutage() async {
        let client = ELIDCatalogue { _ in throw URLError(.cancelled) }
        do { _ = try await client.matches(for: "Morel"); XCTFail("Ignored cancellation") }
        catch { XCTAssertTrue(error is CancellationError) }
    }
}
