import CoreGraphics
import Foundation
import ImageIO
import Testing
@testable import SpaceWallpapersCore

private final class MockHubbleFetcher: HubbleImageFetching, @unchecked Sendable {
    var pagesByNumber: [Int: [HubbleImage]]
    var defaultPages: [HubbleImage]
    var dataByURL: [URL: Result<Data, Error>]
    var downloadDelayNanoseconds: UInt64 = 0
    var fetchCallCount: Int = 0
    var downloadCallCount: Int = 0

    init(
        pages: [HubbleImage],
        pagesByNumber: [Int: [HubbleImage]] = [:],
        dataByURL: [URL: Result<Data, Error>]
    ) {
        self.defaultPages = pages
        self.pagesByNumber = pagesByNumber
        self.dataByURL = dataByURL
    }

    func fetchCatalogPage(page: Int, targetDisplayAspect: Double) async throws -> [HubbleImage] {
        fetchCallCount += 1
        return pagesByNumber[page] ?? defaultPages
    }

    func downloadImageFile(from url: URL) async throws -> URL {
        downloadCallCount += 1
        if downloadDelayNanoseconds > 0 {
            try await Task.sleep(nanoseconds: downloadDelayNanoseconds)
        }
        guard let result = dataByURL[url] else {
            throw HubbleAPIError.httpStatus(404)
        }
        let data = try result.get()
        let tempURL = FileManager.default.temporaryDirectory
            .appendingPathComponent("mock-hubble-\(UUID().uuidString).png")
        try data.write(to: tempURL)
        return tempURL
    }
}

@MainActor
private final class MockWallpaperApplier: WallpaperApplying {
    var appliedCalls: [(URL, DisplayScope)] = []
    var errorToThrow: Error?
    var screenDesktopURLs: [URL?] = []

    func applyWallpaper(at fileURL: URL, scope: DisplayScope) throws {
        if let errorToThrow {
            throw errorToThrow
        }
        appliedCalls.append((fileURL, scope))
        if screenDesktopURLs.isEmpty {
            screenDesktopURLs = [fileURL]
        } else {
            switch scope {
            case .allDisplays:
                screenDesktopURLs = Array(repeating: fileURL, count: screenDesktopURLs.count)
            case .mainDisplay:
                screenDesktopURLs[0] = fileURL
            }
        }
    }

    func currentDesktopImageURLs() -> Set<URL> {
        Set(screenDesktopURLs.compactMap { $0?.standardizedFileURL })
    }

    func desktopImageURLs(for scope: DisplayScope) -> [URL?] {
        switch scope {
        case .allDisplays:
            return screenDesktopURLs
        case .mainDisplay:
            return screenDesktopURLs.first.map { [$0] } ?? []
        }
    }

    func primaryDisplayAspectRatio() -> Double {
        16.0 / 9.0
    }
}

@Suite("WallpaperStore Behavior")
@MainActor
struct WallpaperStoreTests {
    @Test("Applies UHD Hubble wallpaper, falls back when primary is oversized, and persists settings")
    func appliesWallpaperWithFallbackAndSettings() async throws {
        let suiteName = "SpaceWallpapersStoreTests.\(UUID().uuidString)"
        let defaults = try #require(UserDefaults(suiteName: suiteName))
        defer { defaults.removePersistentDomain(forName: suiteName) }

        let tempDir = FileManager.default.temporaryDirectory
            .appendingPathComponent("SpaceWallpapersStore-\(UUID().uuidString)", isDirectory: true)
        defer { try? FileManager.default.removeItem(at: tempDir) }

        let oversizedURL = URL(string: "https://cdn.esahubble.org/archives/images/large/GOOD.jpg")!
        let fallbackURL = URL(string: "https://cdn.esahubble.org/archives/images/wallpaper_uhd/GOOD.jpg")!
        let badURL = URL(string: "https://cdn.esahubble.org/archives/images/large/BAD.jpg")!
        let detailsURL = URL(string: "https://esahubble.org/images/GOOD/")!

        let goodImage = HubbleImage(
            id: "GOOD",
            title: "Carina Nebula Landscape",
            credit: "ESA/Hubble & NASA",
            dateCaptured: "2019",
            imageURL: oversizedURL,
            fallbackImageURL: fallbackURL,
            detailsURL: detailsURL,
            width: 3840,
            height: 2160
        )
        let badImage = HubbleImage(
            id: "BAD",
            title: "Broken Entry",
            credit: "ESA/Hubble & NASA",
            dateCaptured: "2018",
            imageURL: badURL,
            detailsURL: detailsURL,
            width: 1920,
            height: 1080
        )

        let hdPNG = try makeTestPNG(width: 1920, height: 1080, shade: 0.3)
        let fetcher = MockHubbleFetcher(
            pages: [badImage, goodImage],
            dataByURL: [
                badURL: .failure(HubbleAPIError.httpStatus(500)),
                oversizedURL: .failure(HubbleAPIError.fileTooLarge(120_000_000)),
                fallbackURL: .success(hdPNG)
            ]
        )
        let applier = MockWallpaperApplier()
        let cache = WallpaperCache(directoryURL: tempDir)
        let fixedNow = Date(timeIntervalSince1970: 1_750_000_000)

        let store = WallpaperStore(
            apiClient: fetcher,
            cache: cache,
            applier: applier,
            defaults: defaults,
            now: { fixedNow },
            shuffleBands: false
        )

        await store.applyNextWallpaper()
        defer { store.stop() }

        #expect(store.currentImage?.id == "GOOD")
        #expect(store.currentImage?.width == 1920)
        #expect(store.currentImage?.height == 1080)
        #expect(store.errorMessage == nil)
        #expect(applier.appliedCalls.count == 1)
        #expect(applier.appliedCalls.first?.1 == .allDisplays)

        store.updateDisplayScope(.mainDisplay)
        #expect(applier.appliedCalls.count == 2)
        #expect(applier.appliedCalls.last?.1 == .mainDisplay)

        store.updateFrequency(.every15Minutes)
        #expect(store.settings.frequency == .every15Minutes)
        #expect(store.nextChangeDate == fixedNow.addingTimeInterval(15 * 60))

        store.togglePaused()
        #expect(store.settings.isPaused == true)
        #expect(store.nextChangeDate == nil)

        store.togglePaused()
        #expect(store.settings.isPaused == false)
        #expect(store.nextChangeDate == fixedNow.addingTimeInterval(15 * 60))

        store.updateFrequency(.manual)
        #expect(store.nextChangeDate == nil)
    }

    @Test("Deterministically deduplicates byte-identical images across distinct archive IDs")
    func deduplicatesByContentHash() async throws {
        let suiteName = "SpaceWallpapersDedup.\(UUID().uuidString)"
        let defaults = try #require(UserDefaults(suiteName: suiteName))
        defer { defaults.removePersistentDomain(forName: suiteName) }

        let tempDir = FileManager.default.temporaryDirectory
            .appendingPathComponent("SpaceWallpapersDedup-\(UUID().uuidString)", isDirectory: true)
        defer { try? FileManager.default.removeItem(at: tempDir) }

        let urlA = URL(string: "https://cdn.esahubble.org/archives/images/large/A.jpg")!
        let urlB = URL(string: "https://cdn.esahubble.org/archives/images/large/B.jpg")!
        let urlC = URL(string: "https://cdn.esahubble.org/archives/images/large/C.jpg")!
        let details = URL(string: "https://esahubble.org/images/A/")!

        let imgA = HubbleImage(id: "A", title: "Nebula A", credit: "ESA/Hubble", dateCaptured: "2020", imageURL: urlA, detailsURL: details, width: 3840, height: 2160)
        let imgB = HubbleImage(id: "B", title: "Nebula A Twin", credit: "ESA/Hubble", dateCaptured: "2020", imageURL: urlB, detailsURL: details, width: 3840, height: 2160)
        let imgC = HubbleImage(id: "C", title: "Galaxy C", credit: "ESA/Hubble", dateCaptured: "2021", imageURL: urlC, detailsURL: details, width: 3840, height: 2160)

        let bytes1 = try makeTestPNG(width: 1920, height: 1080, shade: 0.2)
        let bytes2 = try makeTestPNG(width: 1920, height: 1080, shade: 0.8)

        let fetcher = MockHubbleFetcher(
            pages: [imgA, imgB, imgC],
            dataByURL: [
                urlA: .success(bytes1),
                urlB: .success(bytes1),
                urlC: .success(bytes2)
            ]
        )
        let store = WallpaperStore(
            apiClient: fetcher,
            cache: WallpaperCache(directoryURL: tempDir),
            applier: MockWallpaperApplier(),
            defaults: defaults,
            shuffleBands: false
        )
        defer { store.stop() }

        await store.applyNextWallpaper()
        #expect(store.currentImage?.id == "A")

        // Next call draws B (same bytes as A), skips it, and deterministically applies C.
        await store.applyNextWallpaper()
        #expect(store.currentImage?.id == "C")
    }

    @Test("Display error stops candidate loop immediately after one download and cleans up abandoned cache file")
    func displayErrorStopsRetryingAndCleansCache() async throws {
        let suiteName = "SpaceWallpapersDisplayErr.\(UUID().uuidString)"
        let defaults = try #require(UserDefaults(suiteName: suiteName))
        defer { defaults.removePersistentDomain(forName: suiteName) }

        let tempDir = FileManager.default.temporaryDirectory
            .appendingPathComponent("SpaceWallpapersDisplayErr-\(UUID().uuidString)", isDirectory: true)
        defer { try? FileManager.default.removeItem(at: tempDir) }

        let url1 = URL(string: "https://cdn.esahubble.org/archives/images/large/ONE.jpg")!
        let url2 = URL(string: "https://cdn.esahubble.org/archives/images/large/TWO.jpg")!
        let details = URL(string: "https://esahubble.org/images/ONE/")!

        let img1 = HubbleImage(id: "ONE", title: "One", credit: "ESA/Hubble", dateCaptured: "2020", imageURL: url1, detailsURL: details, width: 3840, height: 2160)
        let img2 = HubbleImage(id: "TWO", title: "Two", credit: "ESA/Hubble", dateCaptured: "2021", imageURL: url2, detailsURL: details, width: 3840, height: 2160)

        let fetcher = MockHubbleFetcher(
            pages: [img1, img2],
            dataByURL: [
                url1: .success(try makeTestPNG(width: 1920, height: 1080, shade: 0.25)),
                url2: .success(try makeTestPNG(width: 1920, height: 1080, shade: 0.75))
            ]
        )
        let applier = MockWallpaperApplier()
        applier.errorToThrow = WallpaperApplyError.displayUpdateFailed(underlying: "Permission denied")

        let store = WallpaperStore(
            apiClient: fetcher,
            cache: WallpaperCache(directoryURL: tempDir),
            applier: applier,
            defaults: defaults,
            shuffleBands: false
        )
        defer { store.stop() }

        await store.applyNextWallpaper()

        #expect(fetcher.downloadCallCount == 1)
        #expect(store.errorMessage?.contains("Permission denied") == true)
        let leftover = (try? FileManager.default.contentsOfDirectory(at: tempDir, includingPropertiesForKeys: nil)) ?? []
        #expect(leftover.isEmpty)
    }

    @Test("Failed manual download overlapping an overdue deadline still schedules automatic retry")
    func failedManualFetchOverlappingDeadlineReschedulesRetry() async throws {
        let suiteName = "SpaceWallpapersOverlap.\(UUID().uuidString)"
        let defaults = try #require(UserDefaults(suiteName: suiteName))
        defer { defaults.removePersistentDomain(forName: suiteName) }

        let tempDir = FileManager.default.temporaryDirectory
            .appendingPathComponent("SpaceWallpapersOverlap-\(UUID().uuidString)", isDirectory: true)
        defer { try? FileManager.default.removeItem(at: tempDir) }

        let url = URL(string: "https://cdn.esahubble.org/archives/images/large/FAIL.jpg")!
        let img = HubbleImage(id: "FAIL", title: "Fail", credit: "ESA/Hubble", dateCaptured: "2020", imageURL: url, detailsURL: URL(string: "https://esahubble.org/images/FAIL/")!, width: 3840, height: 2160)

        let fixedNow = Date(timeIntervalSince1970: 1_750_000_000)
        defaults.set(fixedNow.addingTimeInterval(-30), forKey: "space_wallpapers.next_change_date.v1")

        let fetcher = MockHubbleFetcher(pages: [img], dataByURL: [url: .failure(HubbleAPIError.httpStatus(503))])
        let store = WallpaperStore(
            apiClient: fetcher,
            cache: WallpaperCache(directoryURL: tempDir),
            applier: MockWallpaperApplier(),
            defaults: defaults,
            now: { fixedNow },
            shuffleBands: false
        )
        defer { store.stop() }

        await store.applyNextWallpaper()

        #expect(store.errorMessage != nil)
        #expect(store.nextChangeDate == fixedNow.addingTimeInterval(5 * 60))
    }

    @Test("Multi-display Space sync updates when a secondary display shows an older wallpaper")
    func multiDisplaySpaceSyncUpdatesWhenAnyTargetDisplayDiffers() async throws {
        let suiteName = "SpaceWallpapersSpaceSync.\(UUID().uuidString)"
        let defaults = try #require(UserDefaults(suiteName: suiteName))
        defer { defaults.removePersistentDomain(forName: suiteName) }

        let tempDir = FileManager.default.temporaryDirectory
            .appendingPathComponent("SpaceWallpapersSpaceSync-\(UUID().uuidString)", isDirectory: true)
        defer { try? FileManager.default.removeItem(at: tempDir) }

        let url = URL(string: "https://cdn.esahubble.org/archives/images/large/SYNC.jpg")!
        let img = HubbleImage(id: "SYNC", title: "Sync", credit: "ESA/Hubble", dateCaptured: "2020", imageURL: url, detailsURL: URL(string: "https://esahubble.org/images/SYNC/")!, width: 3840, height: 2160)

        let fetcher = MockHubbleFetcher(pages: [img], dataByURL: [url: .success(try makeTestPNG(width: 1920, height: 1080, shade: 0.4))])
        let applier = MockWallpaperApplier()
        applier.screenDesktopURLs = [nil, nil]

        let store = WallpaperStore(
            apiClient: fetcher,
            cache: WallpaperCache(directoryURL: tempDir),
            applier: applier,
            defaults: defaults,
            shuffleBands: false
        )
        defer { store.stop() }

        await store.applyNextWallpaper()
        #expect(applier.appliedCalls.count == 1)

        // Simulate switching Spaces on display 2 while display 1 still shows the current wallpaper.
        let activeFile = try #require(store.currentLocalFileURL)
        applier.screenDesktopURLs = [activeFile, URL(fileURLWithPath: "/System/Library/Desktop Pictures/Old.heic")]
        store.syncCurrentWallpaperToActiveSpace()
        #expect(applier.appliedCalls.count == 2)

        // When both displays match, sync is a no-op.
        store.syncCurrentWallpaperToActiveSpace()
        #expect(applier.appliedCalls.count == 2)
    }

    @Test("Launch in Manual or Paused mode does not auto-fetch and clears stale metadata when file is missing")
    func startRespectsManualAndPausedModesAndClearsStaleMetadata() async throws {
        let suiteName = "SpaceWallpapersManualStart.\(UUID().uuidString)"
        let defaults = try #require(UserDefaults(suiteName: suiteName))
        defer { defaults.removePersistentDomain(forName: suiteName) }

        let tempDir = FileManager.default.temporaryDirectory
            .appendingPathComponent("SpaceWallpapersManual-\(UUID().uuidString)", isDirectory: true)
        defer { try? FileManager.default.removeItem(at: tempDir) }

        let url = URL(string: "https://cdn.esahubble.org/archives/images/large/GOOD.jpg")!
        let image = HubbleImage(
            id: "GOOD",
            title: "Carina",
            credit: "ESA/Hubble",
            dateCaptured: "2019",
            imageURL: url,
            detailsURL: URL(string: "https://esahubble.org/images/GOOD/")!,
            width: 3840,
            height: 2160
        )

        for settings in [
            AppSettings(frequency: .manual, displayScope: .allDisplays, isPaused: false),
            AppSettings(frequency: .hourly, displayScope: .allDisplays, isPaused: true)
        ] {
            defaults.set(try JSONEncoder().encode(settings), forKey: "space_wallpapers.settings.v1")
            defaults.set(try JSONEncoder().encode(image), forKey: "space_wallpapers.current_image.v1")
            defaults.set("/nonexistent/path/missing.jpg", forKey: "space_wallpapers.current_file_path.v1")

            let fetcher = MockHubbleFetcher(pages: [image], dataByURL: [url: .success(try makeTestPNG(width: 1920, height: 1080, shade: 0.4))])
            let applier = MockWallpaperApplier()
            let store = WallpaperStore(
                apiClient: fetcher,
                cache: WallpaperCache(directoryURL: tempDir),
                applier: applier,
                defaults: defaults,
                shuffleBands: false
            )
            #expect(store.currentImage == nil)
            #expect(store.currentLocalFileURL == nil)

            store.start()
            try await Task.sleep(nanoseconds: 50_000_000)
            store.stop()

            #expect(fetcher.fetchCallCount == 0)
            #expect(applier.appliedCalls.isEmpty)
            #expect(store.nextChangeDate == nil)
        }
    }

    @Test("Changing frequency, pausing, or waking during an automatic launch download preserves schedule and pause state")
    func cancellingLaunchDownloadAndWakeHandling() async throws {
        let suiteName = "SpaceWallpapersCancel.\(UUID().uuidString)"
        let defaults = try #require(UserDefaults(suiteName: suiteName))
        defer { defaults.removePersistentDomain(forName: suiteName) }

        let tempDir = FileManager.default.temporaryDirectory
            .appendingPathComponent("SpaceWallpapersCancel-\(UUID().uuidString)", isDirectory: true)
        defer { try? FileManager.default.removeItem(at: tempDir) }

        let url = URL(string: "https://cdn.esahubble.org/archives/images/large/SLOW.jpg")!
        let image = HubbleImage(
            id: "SLOW",
            title: "Slow Nebula",
            credit: "ESA/Hubble",
            dateCaptured: "2020",
            imageURL: url,
            detailsURL: URL(string: "https://esahubble.org/images/SLOW/")!,
            width: 3840,
            height: 2160
        )

        let failingFetcher = MockHubbleFetcher(pages: [image], dataByURL: [url: .failure(HubbleAPIError.httpStatus(500))])
        failingFetcher.downloadDelayNanoseconds = 200_000_000
        let fixedNow = Date(timeIntervalSince1970: 1_750_000_000)

        let store1 = WallpaperStore(
            apiClient: failingFetcher,
            cache: WallpaperCache(directoryURL: tempDir),
            applier: MockWallpaperApplier(),
            defaults: defaults,
            now: { fixedNow },
            shuffleBands: false
        )
        store1.start()
        try await Task.sleep(nanoseconds: 30_000_000)
        store1.updateFrequency(.every5Minutes)
        try await Task.sleep(nanoseconds: 250_000_000)
        store1.stop()

        #expect(store1.errorMessage == nil)
        #expect(store1.nextChangeDate == fixedNow.addingTimeInterval(5 * 60))

        defaults.removePersistentDomain(forName: suiteName)
        let slowSuccessFetcher = MockHubbleFetcher(pages: [image], dataByURL: [url: .success(try makeTestPNG(width: 1920, height: 1080, shade: 0.5))])
        slowSuccessFetcher.downloadDelayNanoseconds = 200_000_000
        let applier2 = MockWallpaperApplier()
        let store2 = WallpaperStore(
            apiClient: slowSuccessFetcher,
            cache: WallpaperCache(directoryURL: tempDir),
            applier: applier2,
            defaults: defaults,
            now: { fixedNow },
            shuffleBands: false
        )
        store2.start()
        try await Task.sleep(nanoseconds: 30_000_000)
        store2.togglePaused()
        try await Task.sleep(nanoseconds: 250_000_000)
        store2.stop()

        #expect(applier2.appliedCalls.isEmpty)
        #expect(store2.currentImage == nil)
        #expect(store2.nextChangeDate == nil)

        defaults.removePersistentDomain(forName: suiteName)
        let overdueDate = fixedNow.addingTimeInterval(-60)
        defaults.set(overdueDate, forKey: "space_wallpapers.next_change_date.v1")
        let wakeFetcher = MockHubbleFetcher(pages: [image], dataByURL: [url: .success(try makeTestPNG(width: 1920, height: 1080, shade: 0.6))])
        wakeFetcher.downloadDelayNanoseconds = 150_000_000
        let applier3 = MockWallpaperApplier()
        let store3 = WallpaperStore(
            apiClient: wakeFetcher,
            cache: WallpaperCache(directoryURL: tempDir),
            applier: applier3,
            defaults: defaults,
            now: { fixedNow },
            shuffleBands: false
        )
        store3.start()
        try await Task.sleep(nanoseconds: 30_000_000)
        store3.handleSystemWake()
        try await Task.sleep(nanoseconds: 250_000_000)
        store3.stop()

        #expect(applier3.appliedCalls.count == 1)
        #expect(store3.currentImage?.id == "SLOW")
        #expect(store3.nextChangeDate == fixedNow.addingTimeInterval(60 * 60))
    }

    @Test("Saves the current wallpaper to Favorites, re-applies it later from a cache copy, downloads it, and survives relaunch")
    func favoritesSaveApplyDownloadAndRemove() async throws {
        let suiteName = "SpaceWallpapersFavoritesTests.\(UUID().uuidString)"
        let defaults = try #require(UserDefaults(suiteName: suiteName))
        defer { defaults.removePersistentDomain(forName: suiteName) }

        let root = FileManager.default.temporaryDirectory
            .appendingPathComponent("SpaceWallpapersFavorites-\(UUID().uuidString)", isDirectory: true)
        defer { try? FileManager.default.removeItem(at: root) }
        let cacheDir = root.appendingPathComponent("cache", isDirectory: true)
        let favoritesDir = root.appendingPathComponent("favorites", isDirectory: true)
        let downloadsDir = root.appendingPathComponent("downloads", isDirectory: true)

        let detailsURL = URL(string: "https://esahubble.org/images/FAV/")!
        let firstURL = URL(string: "https://cdn.esahubble.org/archives/images/large/FAV1.jpg")!
        let secondURL = URL(string: "https://cdn.esahubble.org/archives/images/large/FAV2.jpg")!
        let first = HubbleImage(id: "FAV1", title: "Pillars of Creation: Eagle/Nebula", credit: "ESA/Hubble & NASA", dateCaptured: "2014", imageURL: firstURL, detailsURL: detailsURL, width: 1920, height: 1080)
        let second = HubbleImage(id: "FAV2", title: "Veil Nebula", credit: "ESA/Hubble & NASA", dateCaptured: "2015", imageURL: secondURL, detailsURL: detailsURL, width: 1920, height: 1080)

        let fetcher = MockHubbleFetcher(
            pages: [first, second],
            dataByURL: [
                firstURL: .success(try makeTestPNG(width: 1920, height: 1080, shade: 0.2)),
                secondURL: .success(try makeTestPNG(width: 1920, height: 1080, shade: 0.8))
            ]
        )
        let applier = MockWallpaperApplier()
        let fixedNow = Date(timeIntervalSince1970: 1_750_000_000)
        let library = FavoritesLibrary(directoryURL: favoritesDir)
        let store = WallpaperStore(
            apiClient: fetcher,
            cache: WallpaperCache(directoryURL: cacheDir),
            applier: applier,
            favoritesLibrary: library,
            downloadsDirectory: downloadsDir,
            defaults: defaults,
            now: { fixedNow },
            shuffleBands: false
        )
        defer { store.stop() }

        await store.applyNextWallpaper()
        #expect(store.currentImage?.id == "FAV1")
        #expect(store.isCurrentFavorite == false)

        store.toggleCurrentFavorite()
        #expect(store.isCurrentFavorite)
        let favorite = try #require(store.favorites.first)
        #expect(favorite.id == "FAV1")
        #expect(favorite.savedAt == fixedNow)
        let favoriteFile = store.favoriteFileURL(favorite)
        #expect(FileManager.default.fileExists(atPath: favoriteFile.path))
        #expect(favoriteFile.deletingLastPathComponent().standardizedFileURL == favoritesDir.standardizedFileURL)

        // Download the current wallpaper twice: readable name, never overwritten.
        let download1 = try #require(store.downloadCurrentWallpaper())
        let download2 = try #require(store.downloadCurrentWallpaper())
        #expect(download1.lastPathComponent == "Pillars of Creation Eagle Nebula (FAV1).png")
        #expect(download1.deletingLastPathComponent().standardizedFileURL == downloadsDir.standardizedFileURL)
        #expect(download2.lastPathComponent.hasSuffix(" 2.png"))
        #expect(FileManager.default.contentsEqual(atPath: download1.path, andPath: favoriteFile.path))

        // Move on, then bring the favorite back.
        await store.applyNextWallpaper()
        #expect(store.currentImage?.id == "FAV2")
        #expect(store.isCurrentFavorite == false)

        store.updateFrequency(.hourly)
        store.applyFavorite(favorite)
        #expect(store.currentImage?.id == "FAV1")
        #expect(store.isCurrentFavorite)
        #expect(store.errorMessage == nil)
        let appliedURL = try #require(applier.appliedCalls.last?.0)
        // The desktop points at a cache copy, so removing the favorite cannot break the wallpaper.
        #expect(appliedURL.deletingLastPathComponent().standardizedFileURL == cacheDir.standardizedFileURL)
        #expect(FileManager.default.contentsEqual(atPath: appliedURL.path, andPath: favoriteFile.path))
        #expect(store.nextChangeDate == fixedNow.addingTimeInterval(60 * 60))

        // Favorites persist across relaunch.
        let relaunched = WallpaperStore(
            apiClient: fetcher,
            cache: WallpaperCache(directoryURL: cacheDir),
            applier: MockWallpaperApplier(),
            favoritesLibrary: library,
            downloadsDirectory: downloadsDir,
            defaults: defaults,
            now: { fixedNow },
            shuffleBands: false
        )
        #expect(relaunched.favorites.map(\.id) == ["FAV1"])
        #expect(relaunched.isCurrentFavorite)

        // Toggling again removes the entry and its file, but the applied cache copy stays.
        store.toggleCurrentFavorite()
        #expect(store.favorites.isEmpty)
        #expect(!FileManager.default.fileExists(atPath: favoriteFile.path))
        #expect(FileManager.default.fileExists(atPath: appliedURL.path))
        #expect(library.load().isEmpty)
    }

    private func makeTestPNG(width: Int, height: Int, shade: CGFloat) throws -> Data {
        let colorSpace = CGColorSpaceCreateDeviceRGB()
        guard let ctx = CGContext(
            data: nil,
            width: width,
            height: height,
            bitsPerComponent: 8,
            bytesPerRow: width * 4,
            space: colorSpace,
            bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
        ) else {
            throw WallpaperCacheError.invalidImageData
        }
        ctx.setFillColor(red: shade, green: 0.4, blue: 1.0 - shade, alpha: 1.0)
        ctx.fill(CGRect(x: 0, y: 0, width: width, height: height))
        guard let cgImage = ctx.makeImage() else {
            throw WallpaperCacheError.invalidImageData
        }

        let mutableData = NSMutableData()
        guard let dest = CGImageDestinationCreateWithData(mutableData, "public.png" as CFString, 1, nil) else {
            throw WallpaperCacheError.invalidImageData
        }
        CGImageDestinationAddImage(dest, cgImage, nil)
        guard CGImageDestinationFinalize(dest) else {
            throw WallpaperCacheError.invalidImageData
        }
        return mutableData as Data
    }
}
