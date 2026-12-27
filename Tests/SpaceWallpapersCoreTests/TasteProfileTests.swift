import Foundation
import Testing
@testable import SpaceWallpapersCore

@Suite("TasteProfile & 75/25 Recommendation Engine")
struct TasteProfileTests {
    private func makeWallpaper(
        id: String,
        title: String,
        category: String,
        objectType: String,
        constellation: String = "Orion",
        width: Int = 3840,
        height: Int = 2160
    ) -> CatalogWallpaper {
        CatalogWallpaper(
            id: id,
            title: title,
            description: "Hubble observation of \(title) (\(objectType)) in \(constellation).",
            credit: "ESA/Hubble & NASA",
            year: "2020",
            width: width,
            height: height,
            objects: [title],
            objectType: objectType,
            constellation: constellation,
            categories: [category],
            thumbUrl: "https://cdn.esahubble.org/archives/images/thumb300y/\(id).jpg",
            imageUrl: "https://cdn.esahubble.org/archives/images/large/\(id).jpg",
            detailsUrl: "https://esahubble.org/images/\(id)/"
        )
    }

    @Test("Enforces exact 75% personalized / 25% exploration cadence across rotation draws")
    func enforces75Personalized25ExplorationCadence() {
        let now = Date(timeIntervalSince1970: 1_750_000_000)
        var profile = TasteProfile()

        let nebulaPicks = [
            makeWallpaper(id: "seed1", title: "Carina Nebula Pillars", category: "Nebulae", objectType: "Emission Nebula"),
            makeWallpaper(id: "seed2", title: "Orion Star-Forming Nebula", category: "Nebulae", objectType: "Diffuse Nebula"),
            makeWallpaper(id: "seed3", title: "Lagoon Nebula Dust", category: "Nebulae", objectType: "Emission Nebula")
        ]
        profile.completeOnboarding(with: nebulaPicks, at: now)
        #expect(profile.hasCompletedOnboarding)
        #expect(profile.topPreferredCategory(now: now) == "nebulae")

        var unseen: [CatalogWallpaper] = []
        for i in 1...12 {
            unseen.append(makeWallpaper(id: "neb_\(i)", title: "Nebula \(i)", category: "Nebulae", objectType: "Emission Nebula"))
        }
        for i in 1...12 {
            unseen.append(makeWallpaper(id: "gal_\(i)", title: "Spiral Galaxy \(i)", category: "Galaxies", objectType: "Spiral Galaxy", constellation: "Virgo"))
        }
        for i in 1...6 {
            unseen.append(makeWallpaper(id: "clu_\(i)", title: "Globular Cluster \(i)", category: "Star Clusters", objectType: "Globular Cluster", constellation: "Hercules"))
        }

        var personalizedCount = 0
        var explorationCount = 0
        var explorationOutsideNebulae = 0

        for step in 0..<12 {
            let selection = profile.selectNextCandidate(
                from: unseen,
                targetDisplayAspect: 16.0 / 9.0,
                shuffle: false,
                now: now
            )
            #expect(selection != nil)
            if let selection {
                unseen.removeAll { $0.id == selection.wallpaper.id }
                if step % 4 == 3 {
                    #expect(selection.isExploration == true)
                    explorationCount += 1
                    if !(selection.wallpaper.categories ?? []).contains("Nebulae") {
                        explorationOutsideNebulae += 1
                    }
                } else {
                    #expect(selection.isExploration == false)
                    #expect((selection.wallpaper.categories ?? []).contains("Nebulae"))
                    personalizedCount += 1
                }
            }
        }

        #expect(personalizedCount == 9)   // 75%
        #expect(explorationCount == 3)    // 25%
        #expect(explorationOutsideNebulae == 3)
    }

    @Test("Quick skips reduce affinity while favorites and downloads boost match percentage")
    func quickSkipsAndPositiveSignalsShapeScores() {
        let now = Date(timeIntervalSince1970: 1_750_000_000)
        var profile = TasteProfile()

        let galaxy = makeWallpaper(id: "g1", title: "Whirlpool Spiral Galaxy", category: "Galaxies", objectType: "Spiral Galaxy", constellation: "Virgo")
        let planet = makeWallpaper(id: "p1", title: "Saturn Rings Planet", category: "Solar System", objectType: "Planet", constellation: "Zodiac")

        profile.record(imageID: galaxy.id, kind: .favoriteAdded, features: TasteFeatures.extract(from: galaxy), at: now)
        profile.record(imageID: galaxy.id, kind: .download, features: TasteFeatures.extract(from: galaxy), at: now)
        profile.record(imageID: planet.id, kind: .quickSkip, features: TasteFeatures.extract(from: planet), at: now)
        profile.record(imageID: planet.id, kind: .quickSkip, features: TasteFeatures.extract(from: planet), at: now)

        let galaxyScore = profile.score(for: TasteFeatures.extract(from: galaxy), now: now)
        let planetScore = profile.score(for: TasteFeatures.extract(from: planet), now: now)

        #expect(galaxyScore > 0)
        #expect(planetScore < 0)
        #expect((profile.matchPercentage(for: TasteFeatures.extract(from: galaxy), now: now) ?? 0) >= 85)
        #expect(profile.matchPercentage(for: TasteFeatures.extract(from: planet), now: now) == nil)
    }

    @Test("HubbleImage detail parser extracts object names, constellation, categories, and description")
    func detailParserExtractsObjectDetails() throws {
        let html = """
        <div class="archive-image">
          <p>This Hubble image showcases the dramatic starburst galaxy Messier 82 blasting glowing hydrogen plumes into space.</p>
          <p><strong>Credit:</strong></p>
        </div>
        <div class="credit">NASA, ESA and the Hubble Heritage Team</div>
        <h3>About the Image</h3>
        <table>
          <tr><td class="title">Type:</td><td>Observation</td></tr>
          <tr><td class="title">Size:</td><td>9500 x 7400 px</td></tr>
        </table>
        <h3>About the Object</h3>
        <table>
          <tr><td class="title">Name:</td><td><a href="#">Messier 82</a>, <a href="#">NGC 3034</a></td></tr>
          <tr><td class="title">Type:</td><td>Starburst Galaxy</td></tr>
          <tr><td class="title">Constellation:</td><td><a href="#">Ursa Major</a></td></tr>
          <tr><td class="title">Category:</td><td><a href="#">Galaxies</a></td></tr>
        </table>
        <a href="https://cdn.esahubble.org/archives/images/large/heic0604a.jpg">Full</a>
        """

        let base = HubbleImage(
            id: "heic0604a",
            title: "Messier 82",
            credit: "ESA/Hubble & NASA",
            dateCaptured: "2006",
            imageURL: URL(string: "https://cdn.esahubble.org/archives/images/large/heic0604a.jpg")!,
            detailsURL: URL(string: "https://esahubble.org/images/heic0604a/")!,
            width: 9500,
            height: 7400
        )

        let enriched = try HubbleAPIClient.parseImageDetail(html: html, for: base)
        #expect(enriched.objects == ["Messier 82", "NGC 3034"])
        #expect(enriched.objectType == "Starburst Galaxy")
        #expect(enriched.constellation == "Ursa Major")
        #expect(enriched.categories == ["Galaxies"])
        #expect(enriched.summary?.contains("starburst galaxy Messier 82") == true)
    }

    @Test("Starter deck provides 12 diverse iconic observations with metadata")
    func starterDeckHasDiverseIconicEntries() {
        let deck = TasteStarterDeck.buildDeck(from: nil)
        #expect(deck.count == 12)
        let categories = Set(deck.flatMap { $0.categories ?? [] })
        #expect(categories.contains("Nebulae"))
        #expect(categories.contains("Galaxies"))
        #expect(deck.allSatisfy { ($0.description?.isEmpty == false) && ($0.objects?.isEmpty == false) })
    }

    @Test("Formats raw ESA/Hubble colon-separated object types into clean labels")
    func formatsObjectTypeTaxonomies() {
        #expect(HubbleObjectTypeFormatter.format("Local Universe : Galaxy : Type : Spiral") == "Spiral Galaxy")
        #expect(HubbleObjectTypeFormatter.format("Milky Way : Nebula : Type : Supernova Remnant") == "Supernova Remnant")
        #expect(HubbleObjectTypeFormatter.format("Milky Way : Star : Grouping : Cluster : Open Milky Way : Nebula") == "Open Star Cluster")
        #expect(HubbleObjectTypeFormatter.format("Milky Way : Nebula : Appearance : Emission : H II Region") == "Emission Nebula")
        #expect(HubbleObjectTypeFormatter.format("Starburst Galaxy") == "Starburst Galaxy")
    }
}
