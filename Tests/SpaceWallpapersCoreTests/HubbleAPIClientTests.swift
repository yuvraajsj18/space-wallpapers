import Foundation
import Testing
@testable import SpaceWallpapersCore

@Suite("HubbleAPIClient ESA/Hubble Archive & Provenance")
struct HubbleAPIClientTests {
    @Test("Ranks by selected file dimensions (8919px large ahead of 4000px publicationjpg) and filters portrait/non-Hubble/artist items")
    func parsesRanksAndFiltersESAHubbleArchive() throws {
        let html = """
        <script>
        var images = [
            {
                id: 'heic2007a',
                title: 'Tapestry of Blazing Starbirth',
                width: 17043,
                height: 11710,
                src: 'https://cdn.esahubble.org/archives/images/thumb300y/heic2007a.jpg',
                url: '/images/heic2007a/',
                potw: ''
            },
            {
                id: 'heic1509a',
                title: 'Westerlund 2 — Hubble&#39;s 25th anniversary image',
                width: 8919,
                height: 6683,
                src: 'https://cdn.esahubble.org/archives/images/thumb300y/heic1509a.jpg',
                url: '/images/heic1509a/',
                potw: ''
            },
            {
                id: 'potw2050a',
                title: 'Rings of Relativity',
                width: 3547,
                height: 2065,
                src: 'https://cdn.esahubble.org/archives/images/thumb300y/potw2050a.jpg',
                url: '/images/potw2050a/',
                potw: '14 December 2020'
            },
            {
                id: 'heic1501a',
                title: 'Pillars of Creation (portrait)',
                width: 6780,
                height: 7071,
                src: 'https://cdn.esahubble.org/archives/images/thumb300y/heic1501a.jpg',
                url: '/images/heic1501a/',
                potw: ''
            },
            {
                id: 'heic2017a',
                title: 'Low-res Jupiter',
                width: 1663,
                height: 1375,
                src: 'https://cdn.esahubble.org/archives/images/thumb300y/heic2017a.jpg',
                url: '/images/heic2017a/',
                potw: ''
            },
            {
                id: 'heic2401a',
                title: 'Artist&#39;s impression of an exoplanet',
                width: 4000,
                height: 2250,
                src: 'https://cdn.esahubble.org/archives/images/thumb300y/heic2401a.jpg',
                url: '/images/heic2401a/',
                potw: ''
            },
            {
                id: 'heic2305a',
                title: 'Webb and Hubble comparison view',
                width: 4000,
                height: 2250,
                src: 'https://cdn.esahubble.org/archives/images/thumb300y/heic2305a.jpg',
                url: '/images/heic2305a/',
                potw: ''
            }
        ];
        </script>
        """

        let images = HubbleAPIClient.parseWallpaperArchive(html: html, targetDisplayAspect: 16.0 / 9.0)
        try #require(images.count == 3)

        // Selected file sizes:
        // - heic1509a (large): 8919x6683 -> ~44.7M usable 16:9 pixels (ranks #1)
        // - heic2007a (publicationjpg): 4000x2748 -> ~9.0M usable 16:9 pixels (ranks #2)
        // - potw2050a (large): 3547x2065 -> ~7.1M usable 16:9 pixels (ranks #3)
        #expect(images[0].id == "heic1509a")
        #expect(images[1].id == "heic2007a")
        #expect(images[2].id == "potw2050a")

        #expect(images[0].title == "Westerlund 2 — Hubble's 25th anniversary image")
        #expect(images[0].imageURL.absoluteString == "https://cdn.esahubble.org/archives/images/large/heic1509a.jpg")
        #expect(images[0].width == 8919)
        #expect(images[0].height == 6683)

        #expect(images[1].imageURL.absoluteString == "https://cdn.esahubble.org/archives/images/publicationjpg/heic2007a.jpg")
        #expect(images[1].width == 4000)
        #expect(images[1].height == 2748)

        #expect(images[2].dateCaptured == "2020")
        #expect(images[2].detailsURL.absoluteString == "https://esahubble.org/images/potw2050a/")
    }

    @Test("Detail parser requires pure Hubble Observation, extracts full credit & 4K UHD fallback, and rejects collages and mixed ground-based credits")
    func parsesAndVerifiesDetailProvenance() throws {
        let base = HubbleImage(
            id: "heic1509a",
            title: "Westerlund 2",
            credit: "ESA/Hubble & NASA",
            dateCaptured: "2015",
            imageURL: URL(string: "https://cdn.esahubble.org/archives/images/large/heic1509a.jpg")!,
            fallbackImageURL: URL(string: "https://cdn.esahubble.org/archives/images/wallpaper5/heic1509a.jpg")!,
            detailsURL: URL(string: "https://esahubble.org/images/heic1509a/")!,
            width: 8919,
            height: 6683
        )

        let validDetailHTML = """
        <table>
          <tr><td class="title">Type:</td><td>Observation</td></tr>
        </table>
        <div class="credit"><p><a href="https://nasa.gov">NASA</a>, <a href="https://esa.int">ESA</a>, and R. Palma (STScI/AURA)</p></div>
        <a href="https://cdn.esahubble.org/archives/images/large/heic1509a.jpg">Large JPEG</a>
        <a href="https://cdn.esahubble.org/archives/images/wallpaper_uhd/heic1509a.jpg">3840x2160 (UHD)</a>
        <a href="https://cdn.esahubble.org/archives/images/wallpaper5/heic1509a.jpg">2048x1536</a>
        """

        let enriched = try HubbleAPIClient.parseImageDetail(html: validDetailHTML, for: base)
        #expect(enriched.credit == "NASA, ESA, and R. Palma (STScI/AURA)")
        #expect(enriched.imageURL.absoluteString == "https://cdn.esahubble.org/archives/images/large/heic1509a.jpg")
        #expect(enriched.fallbackImageURL?.absoluteString == "https://cdn.esahubble.org/archives/images/wallpaper_uhd/heic1509a.jpg")

        // Collage (like opo1724a) must be rejected.
        let collageHTML = """
        <table><tr><td class="title">Type:</td><td>Collage</td></tr></table>
        <div class="credit">NASA, ESA, and J. Lowenthal</div>
        """
        #expect(throws: HubbleAPIError.self) {
            try HubbleAPIClient.parseImageDetail(html: collageHTML, for: base)
        }

        // Mixed ground-based CFHT / NOAO composite (like heic0602a) must be rejected.
        let mixedGroundHTML = """
        <table><tr><td class="title">Type:</td><td>Observation</td></tr></table>
        <div class="credit">Image: European Space Agency &amp; NASA; CFHT image: Canada-France-Hawaii Telescope; NOAO image: NOAO/AURA/NSF</div>
        """
        #expect(throws: HubbleAPIError.self) {
            try HubbleAPIClient.parseImageDetail(html: mixedGroundHTML, for: base)
        }
    }

    @Test("Oversized downloads cancel in-flight and throw fileTooLarge instead of URLError.cancelled")
    func oversizedDownloadThrowsFileTooLarge() async throws {
        let config = URLSessionConfiguration.ephemeral
        config.protocolClasses = [OversizedStubURLProtocol.self]
        let session = URLSession(configuration: config)
        let client = HubbleAPIClient(session: session, maxDownloadBytes: 64 * 1024)

        let url = URL(string: "https://cdn.esahubble.org/archives/images/large/oversized.jpg")!
        do {
            let fileURL = try await client.downloadImageFile(from: url)
            try? FileManager.default.removeItem(at: fileURL)
            Issue.record("Expected HubbleAPIError.fileTooLarge to be thrown")
        } catch let error as HubbleAPIError {
            guard case .fileTooLarge = error else {
                Issue.record("Expected .fileTooLarge, got \(error)")
                return
            }
        } catch {
            Issue.record("Expected HubbleAPIError.fileTooLarge, got \(error)")
        }
    }
}

private final class OversizedStubURLProtocol: URLProtocol, @unchecked Sendable {
    override class func canInit(with request: URLRequest) -> Bool { true }
    override class func canonicalRequest(for request: URLRequest) -> URLRequest { request }

    override func startLoading() {
        guard let url = request.url else { return }
        let totalSize = 512 * 1024
        let response = HTTPURLResponse(
            url: url,
            statusCode: 200,
            httpVersion: "HTTP/1.1",
            headerFields: ["Content-Length": "\(totalSize)"]
        )!
        client?.urlProtocol(self, didReceive: response, cacheStoragePolicy: .notAllowed)

        let chunk = Data(repeating: 0xAA, count: 32 * 1024)
        for _ in 0..<16 {
            client?.urlProtocol(self, didLoad: chunk)
        }
        client?.urlProtocolDidFinishLoading(self)
    }

    override func stopLoading() {}
}
