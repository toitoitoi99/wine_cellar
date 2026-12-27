import Foundation
import XCTest
@testable import WineCellar

final class RetailPageTests: XCTestCase {
    private let wineName = "Dom. Hatzimichalis Assyrtiko Sauvignon Blanc 2024"
    private let url = URL(string: "https://www.vinmonopolet.no/Land/Hellas/Vallee-d%27Atalanti/Dom-Hatzimichalis-Assyrtiko-Sauvignon-Blanc-2024/p/10878701")!
    private let storage = "Drikkeklar nå, men kan også lagres"

    // Excerpt of the rendered Norwegian product page, including the section boundary.
    private var fixture: String {
        """
        HVITVIN

        \(wineName)

        Hellas, Vallee d'Atalanti

        Kr 319,90
        75 cl 426,53 kr/l
        Kjøp
        Kan bestilles til alle butikker
        Tydelig og ren smak av pære og lilje, hint av mineralitet. Lang frisk avslutning.
        Alkohol 13%
        Sukker 6 g/l
        Syre 6,6 g/l
        Passer til
        Aperitiff
        Skalldyr
        Fisk
        Karakteristikk
        Fylde
        Friskhet
        Sødme
        Stil, lagring og råstoff
        Saftig og frisk
        \(storage)
        Assyrtiko 50%
        Sauvignon Blanc 50%
        Varetype
        Hvitvin
        Varenummer
        10878701
        Land, distrikt
        Hellas, Vallee d'Atalanti
        Produsent
        Hatzimichalis
        Årgang
        2024
        Vi tar forbehold om at varen som leveres kan ha en annen årgang/etikett enn oppgitt
        Produkter som ligner
        """
    }

    func testRenderedListingKeepsAdviceWithoutInventingYears() throws {
        let wine = try XCTUnwrap(RetailPage.product(url: url, title: wineName, text: fixture))
        XCTAssertEqual(wine.name, wineName)
        XCTAssertEqual(wine.id, "10878701")
        XCTAssertEqual(wine.url.absoluteString, "https://www.vinmonopolet.no/p/10878701")
        XCTAssertEqual(wine.priceNOK, "319.90")
        XCTAssertEqual(wine.volume, "75 cl")
        XCTAssertEqual(wine.vintage, "2024")
        XCTAssertEqual(wine.region, "Hellas, Vallee d'Atalanti")
        XCTAssertEqual(wine.producer, "Hatzimichalis")
        XCTAssertEqual(wine.advice, storage)
        XCTAssertNil(wine.drinkFrom)
        XCTAssertNil(wine.drinkThrough)
    }

    func testBaroloPriceWithoutGuidance() throws {
        let name = "Giovanni Rosso Barolo Vigna Rionda Ester Canale 2022"
        let listing = """
        \(name)
        Italia, Piemonte, Barolo
        kR 2 690,00
        75 CL 3586,67 kr/l
        Alkohol 14%
        Varetype
        Rødvin
        Varenummer21074201
        Årgang2022
        """
        let wine = try XCTUnwrap(RetailPage.product(url: URL(string: "https://www.vinmonopolet.no/p/21074201")!, title: name, text: listing))
        XCTAssertEqual(wine.priceNOK, "2690.00")
        XCTAssertEqual(wine.vintage, "2022")
        XCTAssertNil(wine.advice)
    }

    func testDoesNotTakeLiterPriceVintageOrNeighboringOffer() throws {
        let listing = fixture.replacingOccurrences(of: "Kr 319,90", with: "Pris ikke tilgjengelig")
            .replacingOccurrences(of: "Årgang\n2024", with: "Inneholder\nSulfitt")
            + "\nOther Wine 2017\nKr 109,00\n75 cl\nVarenummer12345678\nÅrgang2017\nDrikkevindu: 2028–2034"
        let wine = try XCTUnwrap(RetailPage.product(url: url, title: wineName, text: listing))
        XCTAssertNil(wine.priceNOK)
        XCTAssertNil(wine.vintage)
        XCTAssertEqual(wine.volume, "75 cl")
        XCTAssertEqual(wine.advice, storage)
        XCTAssertNil(wine.drinkThrough)
    }

    func testOnlyExplicitDrinkingDatesAreImported() throws {
        let examples: [(String, String?, String?)] = [
            ("DRIKKEVINDU: 2027–2034", "2027", "2034"),
            ("Drikk 2026–2032", "2026", "2032"),
            ("Bør lagres", nil, nil),
            ("Bør drikkes mellom 2027 og 2034.", "2027", "2034"),
            ("Drikk fra 2031", "2031", nil),
            ("Drikk innen 2034", nil, "2034"),
            ("Kan drikkes nå, blir bedre ved lagring", nil, nil),
            ("Drikkeklar, ikke egnet for lagring", nil, nil),
            ("Drikkeklar nå, særlig årgangene 2017–2020", nil, nil),
            ("Drikkevindu: 2035–2030", nil, nil)
        ]
        for (advice, from, through) in examples {
            let listing = fixture.replacingOccurrences(of: storage, with: advice)
            let wine = try XCTUnwrap(RetailPage.product(url: url, title: wineName, text: listing))
            XCTAssertEqual(wine.advice, advice)
            XCTAssertEqual(wine.drinkFrom, from, advice)
            XCTAssertEqual(wine.drinkThrough, through, advice)
        }
    }

    func testRejectsWrongStoreProductAndUnknownLayout() {
        for address in ["http://www.vinmonopolet.no/p/10878701", "https://foo.vinmonopolet.no/p/10878701",
                        "https://www.vinmonopolet.no.example.org/p/10878701", "https://www.vinmonopolet.no:8443/p/10878701",
                        "https://guest@www.vinmonopolet.no/p/10878701", "https://www.vinmonopolet.no/p/10878701.jpg",
                        "https://www.vinmonopolet.no/p/10878701/related", "https://www.vinmonopolet.no/search?q=/p/10878701",
                        "https://www.vinmonopolet.no/Land/a%2Fb/p/10878701", "https://www.vinmonopolet.no/p/99999999"] {
            XCTAssertNil(RetailPage.product(url: URL(string: address)!, title: wineName, text: fixture), address)
        }
        XCTAssertNil(RetailPage.product(url: url, title: "Not the heading", text: fixture))
        XCTAssertNil(RetailPage.product(url: url, title: wineName, text: "\(wineName)\nKr 99,90\n75 cl"))
        // The only remaining price/advice appear AFTER the product details.
        let body = fixture.replacingOccurrences(of: "Kr 319,90", with: "")
            .replacingOccurrences(of: storage, with: "").replacingOccurrences(of: "Produsent", with: "Drikkeklar nå\nKr 12,00\n75 cl\nProdusent")
        let identity = RetailPage.product(url: url, title: wineName, text: body)
        XCTAssertNil(identity?.priceNOK)
        XCTAssertNil(identity?.advice)
        XCTAssertEqual(identity?.producer, "Hatzimichalis")
    }

    func testSearchIncludesOneVintageAndPreservesNamePunctuation() throws {
        func query(_ name: String, _ producer: String) throws -> String? {
            var draft = BottleDraft()
            draft.name = name
            draft.producer = producer
            draft.vintage = "2024"
            let url = try XCTUnwrap(WineSearch(draft)?.url)
            XCTAssertEqual(url.host, "www.vinmonopolet.no")
            XCTAssertEqual(url.path, "/search")
            return URLComponents(url: url, resolvingAgainstBaseURL: false)?.queryItems?.first { $0.name == "q" }?.value
        }
        XCTAssertEqual(try query(wineName, "HATZIMICHALIS"), "HATZIMICHALIS 2024")
        XCTAssertEqual(try query("  Cuvée + 1 & 2  ", "Émile"), "Cuvée + 1 & 2 2024")
        XCTAssertEqual(try query("", "Hatzimichalis"), "Hatzimichalis 2024")
        var draft = BottleDraft()
        draft.name = "2024"
        XCTAssertNil(WineSearch(draft))
    }
}
