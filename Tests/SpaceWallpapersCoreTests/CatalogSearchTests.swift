import Foundation
import Testing
@testable import SpaceWallpapersCore

@Suite("Catalog Search & Deep Links")
struct CatalogSearchTests {
    @Test("Parses spacewall://, spacewall.app/w/, and esahubble.org deep links and bare IDs")
    func parsesDeepLinks() throws {
        #expect(SpaceWallDeepLink.wallpaperID(from: URL(string: "spacewall://w/heic2007a")!) == "heic2007a")
        #expect(SpaceWallDeepLink.wallpaperID(from: URL(string: "spacewall://wallpaper/heic1501a?utm_source=x")!) == "heic1501a")
        #expect(SpaceWallDeepLink.wallpaperID(from: URL(string: "https://spacewall.app/w/heic2007a?utm_source=x")!) == "heic2007a")
        #expect(SpaceWallDeepLink.wallpaperID(from: URL(string: "https://esahubble.org/images/potw2115a/")!) == "potw2115a")
        #expect(SpaceWallDeepLink.wallpaperID(from: URL(string: "https://example.com/w/heic2007a")!) == nil)

        #expect(SpaceWallDeepLink.extractDirectID(from: "heic2007a") == "heic2007a")
        #expect(SpaceWallDeepLink.extractDirectID(from: "https://spacewall.app/w/heic2007a") == "heic2007a")
        #expect(SpaceWallDeepLink.extractDirectID(from: "cosmic reef") == nil)
    }

    @Test("Scores local catalog matches across ID, objects, title, constellation, and category")
    func localCatalogScoring() {
        let nebula = CatalogWallpaper(
            id: "heic2007a",
            title: "Tapestry of Blazing Starbirth",
            description: "Giant nebula NGC 2014 in the Large Magellanic Cloud.",
            credit: "NASA, ESA, and STScI",
            year: "2020",
            width: 4000,
            height: 2748,
            objects: ["NGC 2014", "NGC 2020"],
            objectType: "Local Universe : Nebula",
            constellation: "Dorado",
            categories: ["Anniversary", "Nebulae"]
        )
        let galaxy = CatalogWallpaper(
            id: "heic0604a",
            title: "The magnificent starburst galaxy Messier 82",
            description: "Starburst galaxy M82.",
            credit: "NASA, ESA",
            year: "2006",
            width: 9500,
            height: 7400,
            objects: ["M82", "NGC 3034"],
            objectType: "Local Universe : Galaxy",
            constellation: "Ursa Major",
            categories: ["Galaxies"]
        )
        let list = [nebula, galaxy]

        #expect(CatalogService.searchLocally(in: list, query: "NGC 2014").first?.id == "heic2007a")
        #expect(CatalogService.searchLocally(in: list, query: "2014").map(\.id) == ["heic2007a"])
        #expect(CatalogService.searchLocally(in: list, query: "Dorado").map(\.id) == ["heic2007a"])
        #expect(CatalogService.searchLocally(in: list, query: "heic0604a").map(\.id) == ["heic0604a"])
        #expect(CatalogService.searchLocally(in: list, query: "star", category: "Galaxies").map(\.id) == ["heic0604a"])
        #expect(CatalogService.searchLocally(in: list, query: "", category: "Nebulae").map(\.id) == ["heic2007a"])
    }

    @Test("Direct detail parser resolves mega-mosaic publicationjpg and title")
    func directDetailParser() throws {
        let html = """
        <h1>Tapestry of Blazing Starbirth</h1>
        <div class="credit"><p>NASA, ESA, and STScI</p></div>
        <table>
          <tr><th class="title">Release date:</th><td>24 April 2020, 13:00</td></tr>
          <tr><th class="title">Size:</th><td>17043 x 11710 px</td></tr>
        </table>
        <a href="https://cdn.esahubble.org/archives/images/publicationjpg/heic2007a.jpg">Pub</a>
        <a href="https://cdn.esahubble.org/archives/images/wallpaper5/heic2007a.jpg">WP</a>
        """
        let image = try HubbleAPIClient.parseDirectImageDetail(
            html: html,
            id: "heic2007a",
            detailsURL: URL(string: "https://esahubble.org/images/heic2007a/")!
        )
        #expect(image.id == "heic2007a")
        #expect(image.title == "Tapestry of Blazing Starbirth")
        #expect(image.credit == "NASA, ESA, and STScI")
        #expect(image.dateCaptured == "2020")
        #expect(image.width == 4000)
        #expect(image.height == 2748)
        #expect(image.imageURL.absoluteString.contains("/publicationjpg/heic2007a.jpg"))
    }
}
