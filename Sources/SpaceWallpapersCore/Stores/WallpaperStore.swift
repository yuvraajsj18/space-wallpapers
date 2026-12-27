import Foundation
import Observation
import OSLog

@MainActor
@Observable
public final class WallpaperStore {
    public private(set) var settings: AppSettings
    public private(set) var currentImage: HubbleImage?
    public private(set) var currentLocalFileURL: URL?
    public private(set) var isLoading: Bool = false
    public private(set) var errorMessage: String?
    public private(set) var nextChangeDate: Date?
    /// Saved wallpapers, newest first.
    public private(set) var favorites: [FavoriteWallpaper] = []
    /// Local on-device taste profile learned from onboarding picks and implicit signals.
    public private(set) var tasteProfile: TasteProfile
    /// Loaded Hubble observation catalog (cached locally and refreshed in background).
    public private(set) var catalog: WallpaperCatalog?
    public private(set) var isCatalogLoading: Bool = false

    private let apiClient: any HubbleImageFetching
    public let catalogService: any WallpaperCatalogFetching
    private let cache: WallpaperCache
    private let applier: any WallpaperApplying
    private let favoritesLibrary: FavoritesLibrary
    private let downloadsDirectory: URL
    private let defaults: UserDefaults
    private let now: @Sendable () -> Date
    private let shuffleBands: Bool
    private let logger = Logger(subsystem: "com.yuvraj.SpaceWallpapers", category: "WallpaperStore")

    private var catalogPool: [HubbleImage] = []
    private var recentImageIDs: [String] = []
    private var recentContentHashes: [String] = []
    private var recentPrimaryCategories: [String] = []
    private var currentContentHash: String?
    private var currentImageAppliedAt: Date?
    private var currentImagePositiveActionRecorded: Bool = false
    private var nextPageNumber: Int = 1
    private var pagesCheckedWithoutUnseen: Int = 0
    private var schedulerTask: Task<Void, Never>?
    private var activeFetchTask: Task<Void, Never>?
    private var activeFetchID: UUID?
    private var activeFetchIsAutomatic: Bool = false
    private var hasStarted: Bool = false

    private enum Keys {
        static let settings = "space_wallpapers.settings.v1"
        static let currentImage = "space_wallpapers.current_image.v1"
        static let currentFilePath = "space_wallpapers.current_file_path.v1"
        static let currentContentHash = "space_wallpapers.current_hash.v1"
        static let nextChangeDate = "space_wallpapers.next_change_date.v1"
        static let nextPageNumber = "space_wallpapers.next_page.v1"
        static let recentImageIDs = "space_wallpapers.recent_ids.v1"
        static let recentContentHashes = "space_wallpapers.recent_hashes.v1"
        static let tasteProfile = "space_wallpapers.taste_profile.v1"
        static let recentPrimaryCategories = "space_wallpapers.recent_categories.v1"
    }

    public init(
        apiClient: any HubbleImageFetching = HubbleAPIClient(),
        catalogService: any WallpaperCatalogFetching = CatalogService(),
        cache: WallpaperCache = WallpaperCache(),
        applier: any WallpaperApplying = NSWorkspaceWallpaperApplier(),
        favoritesLibrary: FavoritesLibrary = FavoritesLibrary(),
        downloadsDirectory: URL = WallpaperStore.defaultDownloadsDirectory(),
        defaults: UserDefaults = .standard,
        now: @escaping @Sendable () -> Date = { Date() },
        shuffleBands: Bool = true
    ) {
        self.apiClient = apiClient
        self.catalogService = catalogService
        self.cache = cache
        self.applier = applier
        self.favoritesLibrary = favoritesLibrary
        self.downloadsDirectory = downloadsDirectory
        self.defaults = defaults
        self.now = now
        self.shuffleBands = shuffleBands

        if let data = defaults.data(forKey: Keys.settings),
           let decoded = try? JSONDecoder().decode(AppSettings.self, from: data) {
            self.settings = decoded
        } else {
            self.settings = AppSettings()
        }

        if let path = defaults.string(forKey: Keys.currentFilePath),
           FileManager.default.fileExists(atPath: path) {
            self.currentLocalFileURL = URL(fileURLWithPath: path)
            if let data = defaults.data(forKey: Keys.currentImage),
               let decoded = try? JSONDecoder().decode(HubbleImage.self, from: data) {
                self.currentImage = decoded
            }
            self.currentContentHash = defaults.string(forKey: Keys.currentContentHash)
        } else {
            self.currentLocalFileURL = nil
            self.currentImage = nil
            self.currentContentHash = nil
            defaults.removeObject(forKey: Keys.currentFilePath)
            defaults.removeObject(forKey: Keys.currentImage)
            defaults.removeObject(forKey: Keys.currentContentHash)
        }

        if let storedNext = defaults.object(forKey: Keys.nextChangeDate) as? Date {
            self.nextChangeDate = storedNext
        }

        let storedPage = defaults.integer(forKey: Keys.nextPageNumber)
        if storedPage >= 1 && storedPage <= HubbleAPIClient.maxCatalogPages {
            self.nextPageNumber = storedPage
        }

        if let ids = defaults.stringArray(forKey: Keys.recentImageIDs) {
            self.recentImageIDs = ids
        }

        if let hashes = defaults.stringArray(forKey: Keys.recentContentHashes) {
            self.recentContentHashes = hashes
        }

        if let recentCats = defaults.stringArray(forKey: Keys.recentPrimaryCategories) {
            self.recentPrimaryCategories = recentCats
        }

        let loadedFavorites = favoritesLibrary.load()
        self.favorites = loadedFavorites

        if let tasteData = defaults.data(forKey: Keys.tasteProfile),
           let decodedTaste = try? JSONDecoder().decode(TasteProfile.self, from: tasteData) {
            self.tasteProfile = decodedTaste
        } else {
            var initialTaste = TasteProfile()
            if loadedFavorites.count >= TasteProfile.minimumOnboardingPicks {
                // Bootstrap returning users who already curated 3+ favorites without interrupting them.
                initialTaste.hasCompletedOnboarding = true
                for fav in loadedFavorites.prefix(20) {
                    initialTaste.record(
                        imageID: fav.id,
                        kind: .favoriteAdded,
                        features: TasteFeatures.extract(from: fav.image),
                        at: fav.savedAt
                    )
                }
            }
            self.tasteProfile = initialTaste
        }
    }

    public nonisolated static func defaultDownloadsDirectory() -> URL {
        FileManager.default.urls(for: .downloadsDirectory, in: .userDomainMask).first
            ?? FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent("Downloads", isDirectory: true)
    }

    public func start() {
        guard !hasStarted else { return }
        hasStarted = true
        logger.info("Starting WallpaperStore (frequency=\(self.settings.frequency.rawValue, privacy: .public), paused=\(self.settings.isPaused, privacy: .public))")

        guard isAutoRotationActive else {
            nextChangeDate = nil
            persistState()
            return
        }

        if currentImage == nil || currentLocalFileURL == nil {
            startFetch(isAutomatic: true)
            return
        }

        if let scheduled = nextChangeDate, scheduled <= now() {
            startFetch(isAutomatic: true)
        } else {
            rescheduleTimer(resetInterval: nextChangeDate == nil)
        }
    }

    public func stop() {
        schedulerTask?.cancel()
        schedulerTask = nil
        activeFetchTask?.cancel()
        activeFetchTask = nil
        activeFetchID = nil
        activeFetchIsAutomatic = false
        isLoading = false
    }

    public var isAutoRotationActive: Bool {
        settings.frequency.interval != nil && !settings.isPaused
    }

    public var needsTasteOnboarding: Bool {
        !tasteProfile.hasCompletedOnboarding
    }

    public func starterDeck() -> [CatalogWallpaper] {
        TasteStarterDeck.buildDeck(from: catalog)
    }

    public func catalogItem(for id: String) -> CatalogWallpaper? {
        if let hit = catalog?.wallpapers.first(where: { $0.id.caseInsensitiveCompare(id) == .orderedSame }) {
            return hit
        }
        return TasteStarterDeck.iconicWallpapers.first(where: { $0.id.caseInsensitiveCompare(id) == .orderedSame })
    }

    public func warmCatalog(forceRefresh: Bool = false) async {
        if catalog == nil, let cached = catalogService.loadCachedCatalog() {
            catalog = cached
            enrichCurrentImageFromCatalogIfNeeded()
        }
        guard !isCatalogLoading else { return }
        isCatalogLoading = true
        defer { isCatalogLoading = false }
        if let fresh = try? await catalogService.fetchCatalog(forceRefresh: forceRefresh) {
            catalog = fresh
            enrichCurrentImageFromCatalogIfNeeded()
        }
    }

    /// Completes Netflix-style cold-start onboarding with 3+ picks, seeds the local taste profile,
    /// and immediately sets the user's first pick as wallpaper.
    public func completeTasteOnboarding(selected: [CatalogWallpaper]) {
        guard !selected.isEmpty else {
            skipTasteOnboarding()
            return
        }
        tasteProfile.completeOnboarding(with: selected, at: now())
        catalogPool.removeAll()
        persistState()
        logger.info("Completed taste onboarding with \(selected.count) picks")
        applyCatalogWallpaper(selected[0], recordExplicitPick: false)
    }

    public func skipTasteOnboarding() {
        tasteProfile.skipOnboarding()
        persistState()
        if currentImage == nil && isAutoRotationActive && !isLoading {
            startFetch(isAutomatic: true)
        }
    }

    public func reopenTasteOnboarding() {
        tasteProfile.hasCompletedOnboarding = false
        persistState()
    }

    public func matchPercentage(for item: CatalogWallpaper) -> Int? {
        tasteProfile.matchPercentage(for: TasteFeatures.extract(from: item), now: now())
    }

    public func matchPercentage(for image: HubbleImage) -> Int? {
        let features = TasteFeatures.extract(from: image, catalogItem: catalogItem(for: image.id))
        return tasteProfile.matchPercentage(for: features, now: now())
    }

    public func pickedForYou(limit: Int = 12) -> [CatalogWallpaper] {
        let pool = effectiveBrowseCatalog()
        let excluded = Set([currentImage?.id].compactMap { $0 })
        return tasteProfile.recommendedRow(from: pool, excluding: excluded, limit: limit, now: now())
    }

    public func becauseYouLikedRow(limit: Int = 12) -> (categoryTitle: String, items: [CatalogWallpaper])? {
        let pool = effectiveBrowseCatalog()
        let excluded = Set([currentImage?.id].compactMap { $0 })
        if let topCat = tasteProfile.topPreferredCategory(now: now()) {
            let matching = pool.filter { item in
                guard !excluded.contains(item.id) else { return false }
                return (item.categories ?? []).contains { $0.lowercased() == topCat }
            }
            if !matching.isEmpty {
                let displayTitle = matching.first?.categories?.first(where: { $0.lowercased() == topCat }) ?? topCat.capitalized
                return (displayTitle, Array(matching.prefix(limit)))
            }
        }
        return nil
    }

    public func exploreNewRow(limit: Int = 12) -> [CatalogWallpaper] {
        let pool = effectiveBrowseCatalog()
        let excluded = Set([currentImage?.id].compactMap { $0 })
        return tasteProfile.explorationRow(from: pool, excluding: excluded, limit: limit, now: now())
    }

    private func effectiveBrowseCatalog() -> [CatalogWallpaper] {
        if let catalog, !catalog.wallpapers.isEmpty {
            return catalog.wallpapers
        }
        return TasteStarterDeck.iconicWallpapers
    }

    private func enrichCurrentImageFromCatalogIfNeeded() {
        guard let currentImage else { return }
        if let item = catalogItem(for: currentImage.id) {
            let enriched = currentImage.enriched(from: item)
            if enriched != currentImage {
                self.currentImage = enriched
                persistState()
            }
        }
    }

    private func recordTasteSignal(for image: HubbleImage, kind: TasteSignalKind) {
        let features = TasteFeatures.extract(from: image, catalogItem: catalogItem(for: image.id))
        tasteProfile.record(imageID: image.id, kind: kind, features: features, at: now())
    }

    private func recordImplicitDwellOrSkipBeforeSwitch(isAutomatic: Bool) {
        guard let current = currentImage, let appliedAt = currentImageAppliedAt else { return }
        let dwell = now().timeIntervalSince(appliedAt)
        if !isAutomatic && dwell <= 60 && !currentImagePositiveActionRecorded {
            recordTasteSignal(for: current, kind: .quickSkip)
        } else if (isAutomatic && dwell >= 300) || (!isAutomatic && dwell >= 600) {
            recordTasteSignal(for: current, kind: .kept)
        }
    }

    private func recordPrimaryCategory(for image: HubbleImage) {
        let primary = image.categories?.first ?? catalogItem(for: image.id)?.categories?.first
        guard let primary, !primary.isEmpty else { return }
        recentPrimaryCategories.append(primary)
        if recentPrimaryCategories.count > 12 {
            recentPrimaryCategories.removeFirst(recentPrimaryCategories.count - 12)
        }
    }

    public func requestNextWallpaper() {
        startFetch(isAutomatic: false)
    }

    public func applyNextWallpaper() async {
        if let existing = activeFetchTask {
            await existing.value
            return
        }
        startFetch(isAutomatic: false)
        await activeFetchTask?.value
    }

    // MARK: - Direct Apply & Deep Links

    @discardableResult
    public func handleDeepLink(_ url: URL) -> Bool {
        guard let id = SpaceWallDeepLink.wallpaperID(from: url) else {
            return false
        }
        applyWallpaper(id: id)
        return true
    }

    /// Applies a specific wallpaper selected from Search or the catalog, cancelling any in-flight fetch.
    public func applyCatalogWallpaper(_ item: CatalogWallpaper, recordExplicitPick: Bool = true) {
        if recordExplicitPick {
            tasteProfile.record(
                imageID: item.id,
                kind: .explicitPick,
                features: TasteFeatures.extract(from: item),
                at: now()
            )
            catalogPool.removeAll()
        }
        guard let image = item.toHubbleImage() else {
            applyWallpaper(id: item.id)
            return
        }
        startDirectApply(candidate: image, id: item.id)
    }

    /// Resolves and applies a specific Hubble archive ID (e.g. from `spacewall://w/<id>` or direct ID search).
    public func applyWallpaper(id: String) {
        let trimmed = id.trimmingCharacters(in: .whitespacesAndNewlines)
        guard SpaceWallDeepLink.isSafeArchiveID(trimmed) else {
            errorMessage = HubbleAPIError.invalidURL.localizedDescription
            return
        }
        if let favorite = favorites.first(where: { $0.id.caseInsensitiveCompare(trimmed) == .orderedSame }) {
            applyFavorite(favorite)
            return
        }
        if let cached = catalogService.loadCachedCatalog()?.wallpapers.first(where: {
            $0.id.caseInsensitiveCompare(trimmed) == .orderedSame
        }), let image = cached.toHubbleImage() {
            startDirectApply(candidate: image, id: cached.id)
            return
        }
        startDirectApply(candidate: nil, id: trimmed)
    }

    public func applyWallpaperAndWait(id: String) async {
        applyWallpaper(id: id)
        await activeFetchTask?.value
    }

    private func startDirectApply(candidate: HubbleImage?, id: String) {
        if activeFetchTask != nil {
            activeFetchTask?.cancel()
            activeFetchTask = nil
            activeFetchID = nil
            activeFetchIsAutomatic = false
            isLoading = false
        }

        let fetchID = UUID()
        activeFetchID = fetchID
        activeFetchIsAutomatic = false
        activeFetchTask = Task { [weak self] in
            await self?.performDirectApply(fetchID: fetchID, candidate: candidate, id: id)
        }
    }

    private func performDirectApply(fetchID: UUID, candidate: HubbleImage?, id: String) async {
        guard activeFetchID == fetchID else { return }
        isLoading = true
        errorMessage = nil
        defer {
            if activeFetchID == fetchID {
                isLoading = false
                activeFetchTask = nil
                activeFetchID = nil
                activeFetchIsAutomatic = false
            }
        }

        var stagedCacheURL: URL?
        do {
            try Task.checkCancellation()
            let resolvedCandidate: HubbleImage
            if let candidate {
                resolvedCandidate = candidate
            } else {
                logger.info("Resolving Hubble wallpaper by ID \(id, privacy: .public)")
                resolvedCandidate = try await apiClient.fetchWallpaperByID(id)
            }
            try Task.checkCancellation()

            let saved = try await downloadAndValidate(candidate: resolvedCandidate)
            stagedCacheURL = saved.fileURL
            try Task.checkCancellation()

            try applier.applyWallpaper(at: saved.fileURL, scope: settings.displayScope)
            stagedCacheURL = nil

            var resolvedImage = HubbleImage(
                id: resolvedCandidate.id,
                title: resolvedCandidate.title,
                credit: resolvedCandidate.credit,
                dateCaptured: resolvedCandidate.dateCaptured,
                imageURL: resolvedCandidate.imageURL,
                fallbackImageURL: resolvedCandidate.fallbackImageURL,
                detailsURL: resolvedCandidate.detailsURL,
                width: saved.width,
                height: saved.height,
                summary: resolvedCandidate.summary,
                objects: resolvedCandidate.objects,
                objectType: resolvedCandidate.objectType,
                constellation: resolvedCandidate.constellation,
                categories: resolvedCandidate.categories
            )
            if let catalogHit = catalogItem(for: resolvedImage.id) {
                resolvedImage = resolvedImage.enriched(from: catalogHit)
            }

            currentImage = resolvedImage
            currentLocalFileURL = saved.fileURL
            currentContentHash = saved.contentHash
            currentImageAppliedAt = now()
            currentImagePositiveActionRecorded = true
            recordShownImage(resolvedImage.id)
            recordContentHash(saved.contentHash)
            recordPrimaryCategory(for: resolvedImage)
            if candidate == nil {
                recordTasteSignal(for: resolvedImage, kind: .explicitPick)
            }

            var protected = applier.currentDesktopImageURLs()
            protected.insert(saved.fileURL.standardizedFileURL)
            let cacheCopy = cache
            Task.detached(priority: .utility) {
                cacheCopy.pruneOldWallpapers(keeping: protected)
            }

            rescheduleTimer(resetInterval: true)
            persistState()
            logger.info("Applied direct wallpaper \(resolvedImage.id, privacy: .public) (\(saved.width)x\(saved.height))")
        } catch {
            if let stagedCacheURL {
                removeAbandonedCacheFile(stagedCacheURL)
            }
            if Self.isCancellation(error) {
                logger.info("Direct wallpaper apply cancelled")
                return
            }
            errorMessage = error.localizedDescription
            logger.error("Failed to apply wallpaper \(id, privacy: .public): \(error.localizedDescription, privacy: .public)")
        }
    }

    public func updateFrequency(_ frequency: ChangeFrequency) {
        guard settings.frequency != frequency else { return }
        settings.frequency = frequency
        if frequency != .manual && settings.isPaused {
            settings.isPaused = false
        }
        logger.info("Updated change frequency to \(frequency.rawValue, privacy: .public)")
        cancelAutomaticFetchIfRunning()
        rescheduleTimer(resetInterval: true)
        persistState()
    }

    public func updateDisplayScope(_ scope: DisplayScope) {
        guard settings.displayScope != scope else { return }
        settings.displayScope = scope
        logger.info("Updated display scope to \(scope.rawValue, privacy: .public)")
        persistState()

        if let fileURL = currentLocalFileURL, FileManager.default.fileExists(atPath: fileURL.path) {
            do {
                try applier.applyWallpaper(at: fileURL, scope: scope)
                errorMessage = nil
            } catch {
                errorMessage = error.localizedDescription
                logger.error("Failed to re-apply wallpaper for new display scope: \(error.localizedDescription, privacy: .public)")
            }
        }
    }

    public func togglePaused() {
        guard settings.frequency != .manual else { return }
        settings.isPaused.toggle()
        logger.info("Toggled pause state: \(self.settings.isPaused, privacy: .public)")
        if settings.isPaused {
            cancelAutomaticFetchIfRunning()
        }
        rescheduleTimer(resetInterval: !settings.isPaused)
        persistState()
    }

    public func handleSystemWake() {
        guard hasStarted, isAutoRotationActive, !isLoading, activeFetchTask == nil else { return }
        logger.info("System woke from sleep; checking wallpaper schedule")
        if let scheduled = nextChangeDate, scheduled <= now() {
            startFetch(isAutomatic: true)
        } else {
            rescheduleTimer(resetInterval: false)
        }
    }

    /// Re-applies the active wallpaper when switching macOS Spaces if any target display shows a different image.
    public func syncCurrentWallpaperToActiveSpace() {
        guard let fileURL = currentLocalFileURL, FileManager.default.fileExists(atPath: fileURL.path) else {
            return
        }
        let targetURLs = applier.desktopImageURLs(for: settings.displayScope)
        let standardized = fileURL.standardizedFileURL
        guard !targetURLs.isEmpty, !targetURLs.allSatisfy({ $0?.standardizedFileURL == standardized }) else {
            return
        }
        try? applier.applyWallpaper(at: fileURL, scope: settings.displayScope)
    }

    // MARK: - Favorites

    public var isCurrentFavorite: Bool {
        guard let id = currentImage?.id else { return false }
        return favorites.contains { $0.id == id }
    }

    public func favoriteFileURL(_ favorite: FavoriteWallpaper) -> URL {
        favoritesLibrary.fileURL(for: favorite)
    }

    /// Saves the current wallpaper to Favorites, or removes it if it is already saved.
    public func toggleCurrentFavorite() {
        guard let image = currentImage else { return }
        if let existing = favorites.first(where: { $0.id == image.id }) {
            removeFavorite(existing)
            return
        }
        guard let fileURL = currentLocalFileURL else {
            errorMessage = FavoritesError.noCurrentWallpaper.localizedDescription
            return
        }
        do {
            let favorite = try favoritesLibrary.addFile(
                at: fileURL,
                image: image,
                contentHash: currentContentHash,
                savedAt: now()
            )
            favorites.removeAll { $0.id == favorite.id }
            favorites.insert(favorite, at: 0)
            try favoritesLibrary.save(favorites)
            currentImagePositiveActionRecorded = true
            recordTasteSignal(for: image, kind: .favoriteAdded)
            catalogPool.removeAll()
            persistState()
            errorMessage = nil
            logger.info("Saved \(image.id, privacy: .public) to favorites")
        } catch {
            errorMessage = error.localizedDescription
            logger.error("Failed to save favorite: \(error.localizedDescription, privacy: .public)")
        }
    }

    public func removeFavorite(_ favorite: FavoriteWallpaper) {
        favorites.removeAll { $0.id == favorite.id }
        favoritesLibrary.removeFile(for: favorite)
        recordTasteSignal(for: favorite.image, kind: .favoriteRemoved)
        catalogPool.removeAll()
        persistState()
        do {
            try favoritesLibrary.save(favorites)
        } catch {
            errorMessage = error.localizedDescription
        }
        logger.info("Removed \(favorite.id, privacy: .public) from favorites")
    }

    /// Sets a saved wallpaper on the desktop. It stays until the next scheduled change.
    public func applyFavorite(_ favorite: FavoriteWallpaper) {
        let sourceURL = favoritesLibrary.fileURL(for: favorite)
        guard FileManager.default.fileExists(atPath: sourceURL.path) else {
            errorMessage = FavoritesError.fileMissing.localizedDescription
            return
        }

        // A favorite chosen by hand wins over any download already in flight.
        if activeFetchTask != nil {
            activeFetchTask?.cancel()
            activeFetchTask = nil
            activeFetchID = nil
            activeFetchIsAutomatic = false
            isLoading = false
        }

        do {
            let cachedURL = try cache.importValidatedFile(from: sourceURL, imageID: favorite.id)
            do {
                try applier.applyWallpaper(at: cachedURL, scope: settings.displayScope)
            } catch {
                try? FileManager.default.removeItem(at: cachedURL)
                throw error
            }

            var appliedImage = favorite.image
            if let catalogHit = catalogItem(for: appliedImage.id) {
                appliedImage = appliedImage.enriched(from: catalogHit)
            }
            currentImage = appliedImage
            currentLocalFileURL = cachedURL
            currentContentHash = favorite.contentHash
            currentImageAppliedAt = now()
            currentImagePositiveActionRecorded = true
            recordShownImage(favorite.id)
            recordPrimaryCategory(for: appliedImage)
            recordTasteSignal(for: appliedImage, kind: .favoriteApplied)
            if let hash = favorite.contentHash {
                recordContentHash(hash)
            }
            errorMessage = nil

            var protected = applier.currentDesktopImageURLs()
            protected.insert(cachedURL.standardizedFileURL)
            let cacheCopy = cache
            Task.detached(priority: .utility) {
                cacheCopy.pruneOldWallpapers(keeping: protected)
            }

            rescheduleTimer(resetInterval: true)
            persistState()
            logger.info("Applied favorite \(favorite.id, privacy: .public)")
        } catch {
            errorMessage = error.localizedDescription
            logger.error("Failed to apply favorite: \(error.localizedDescription, privacy: .public)")
        }
    }

    // MARK: - Download

    /// Copies the current wallpaper at full resolution into the Downloads folder.
    @discardableResult
    public func downloadCurrentWallpaper() -> URL? {
        guard let image = currentImage, let fileURL = currentLocalFileURL else {
            errorMessage = FavoritesError.noCurrentWallpaper.localizedDescription
            return nil
        }
        return export(fileURL: fileURL, image: image)
    }

    /// Copies a saved wallpaper at full resolution into the Downloads folder.
    @discardableResult
    public func downloadFavorite(_ favorite: FavoriteWallpaper) -> URL? {
        export(fileURL: favoritesLibrary.fileURL(for: favorite), image: favorite.image)
    }

    private func export(fileURL: URL, image: HubbleImage) -> URL? {
        do {
            let saved = try FavoritesLibrary.exportCopy(of: fileURL, image: image, to: downloadsDirectory)
            if currentImage?.id == image.id {
                currentImagePositiveActionRecorded = true
            }
            recordTasteSignal(for: image, kind: .download)
            persistState()
            errorMessage = nil
            logger.info("Downloaded \(image.id, privacy: .public) to \(saved.lastPathComponent, privacy: .public)")
            return saved
        } catch {
            errorMessage = error.localizedDescription
            logger.error("Download failed: \(error.localizedDescription, privacy: .public)")
            return nil
        }
    }

    private func startFetch(isAutomatic: Bool) {
        guard !isLoading, activeFetchTask == nil else { return }
        let fetchID = UUID()
        activeFetchID = fetchID
        activeFetchIsAutomatic = isAutomatic
        activeFetchTask = Task { [weak self] in
            await self?.performFetch(fetchID: fetchID, isAutomatic: isAutomatic)
        }
    }

    private func cancelAutomaticFetchIfRunning() {
        if activeFetchIsAutomatic {
            activeFetchTask?.cancel()
            activeFetchTask = nil
            activeFetchID = nil
            activeFetchIsAutomatic = false
            isLoading = false
        }
    }

    private func performFetch(fetchID: UUID, isAutomatic: Bool) async {
        guard activeFetchID == fetchID, !isLoading else { return }
        recordImplicitDwellOrSkipBeforeSwitch(isAutomatic: isAutomatic)
        isLoading = true
        errorMessage = nil
        defer {
            if activeFetchID == fetchID {
                isLoading = false
                activeFetchTask = nil
                activeFetchID = nil
                activeFetchIsAutomatic = false
            }
        }

        do {
            let maxAttempts = 6
            var lastError: Error?
            var catalogCandidateFailures = 0

            for attempt in 1...maxAttempts {
                try Task.checkCancellation()
                let preferCatalog = catalogCandidateFailures < 2
                guard let draw = try await drawNextCandidate(preferLocalCatalog: preferCatalog) else {
                    throw HubbleAPIError.emptyCatalog
                }
                let rawCandidate = draw.image

                var stagedCacheURL: URL?
                do {
                    logger.info("Verifying Hubble candidate \(rawCandidate.id, privacy: .public) (attempt \(attempt), source=\(draw.fromLocalCatalog ? "catalog" : "archive", privacy: .public))")
                    let candidate: HubbleImage
                    if draw.fromLocalCatalog {
                        candidate = rawCandidate
                    } else {
                        candidate = try await apiClient.verifyAndEnrichCandidate(rawCandidate)
                    }
                    try Task.checkCancellation()

                    let saved = try await downloadAndValidate(candidate: candidate)
                    stagedCacheURL = saved.fileURL
                    try Task.checkCancellation()

                    // Skip byte-identical duplicates published under multiple ESA/Hubble IDs.
                    if recentContentHashes.contains(saved.contentHash) {
                        logger.info("Skipping duplicate image content for \(candidate.id, privacy: .public)")
                        removeAbandonedCacheFile(saved.fileURL)
                        stagedCacheURL = nil
                        recordShownImage(candidate.id)
                        continue
                    }

                    try applier.applyWallpaper(at: saved.fileURL, scope: settings.displayScope)
                    stagedCacheURL = nil

                    var resolvedImage = HubbleImage(
                        id: candidate.id,
                        title: candidate.title,
                        credit: candidate.credit,
                        dateCaptured: candidate.dateCaptured,
                        imageURL: candidate.imageURL,
                        fallbackImageURL: candidate.fallbackImageURL,
                        detailsURL: candidate.detailsURL,
                        width: saved.width,
                        height: saved.height,
                        summary: candidate.summary,
                        objects: candidate.objects,
                        objectType: candidate.objectType,
                        constellation: candidate.constellation,
                        categories: candidate.categories
                    )
                    if let catalogHit = catalogItem(for: resolvedImage.id) {
                        resolvedImage = resolvedImage.enriched(from: catalogHit)
                    }

                    currentImage = resolvedImage
                    currentLocalFileURL = saved.fileURL
                    currentContentHash = saved.contentHash
                    currentImageAppliedAt = now()
                    currentImagePositiveActionRecorded = false
                    recordShownImage(candidate.id)
                    recordContentHash(saved.contentHash)
                    recordPrimaryCategory(for: resolvedImage)

                    var protected = applier.currentDesktopImageURLs()
                    protected.insert(saved.fileURL.standardizedFileURL)
                    let cacheCopy = cache
                    Task.detached(priority: .utility) {
                        cacheCopy.pruneOldWallpapers(keeping: protected)
                    }

                    rescheduleTimer(resetInterval: true)
                    persistState()
                    logger.info("Applied wallpaper \(candidate.id, privacy: .public) (\(saved.width)x\(saved.height))")
                    return
                } catch let applyError as WallpaperApplyError {
                    if let stagedCacheURL {
                        removeAbandonedCacheFile(stagedCacheURL)
                    }
                    throw applyError
                } catch {
                    if let stagedCacheURL {
                        removeAbandonedCacheFile(stagedCacheURL)
                    }
                    if Self.isCancellation(error) {
                        logger.info("Wallpaper download cancelled; leaving current schedule intact")
                        return
                    }
                    if draw.fromLocalCatalog {
                        catalogCandidateFailures += 1
                    }
                    lastError = error
                    logger.warning("Candidate \(rawCandidate.id, privacy: .public) failed: \(error.localizedDescription, privacy: .public)")
                    recordShownImage(rawCandidate.id)
                }
            }

            throw lastError ?? HubbleAPIError.emptyCatalog
        } catch {
            if Self.isCancellation(error) {
                logger.info("Wallpaper update cancelled; leaving current schedule intact")
                return
            }
            errorMessage = error.localizedDescription
            logger.error("Failed to apply next wallpaper: \(error.localizedDescription, privacy: .public)")
            let deadlineOverdue = nextChangeDate.map { $0 <= now() } ?? false
            if isAutomatic || deadlineOverdue {
                scheduleRetryIfNeeded()
            }
        }
    }

    private func removeAbandonedCacheFile(_ fileURL: URL) {
        let active = applier.currentDesktopImageURLs()
        if !active.contains(fileURL.standardizedFileURL) {
            try? FileManager.default.removeItem(at: fileURL)
        }
    }

    private func downloadAndValidate(candidate: HubbleImage) async throws -> WallpaperCache.SavedWallpaper {
        do {
            return try await fetchAndValidateFile(from: candidate.imageURL, imageID: candidate.id)
        } catch let primaryError {
            if Self.isCancellation(primaryError) {
                throw primaryError
            }
            guard let fallbackURL = candidate.fallbackImageURL, fallbackURL != candidate.imageURL else {
                throw primaryError
            }
            logger.info("Primary download failed for \(candidate.id, privacy: .public); trying fallback wallpaper variant")
            return try await fetchAndValidateFile(from: fallbackURL, imageID: candidate.id)
        }
    }

    private func fetchAndValidateFile(from url: URL, imageID: String) async throws -> WallpaperCache.SavedWallpaper {
        let tempFileURL = try await apiClient.downloadImageFile(from: url)
        let cacheCopy = cache
        return try await Task.detached(priority: .userInitiated) {
            defer { try? FileManager.default.removeItem(at: tempFileURL) }
            return try cacheCopy.saveValidatedImage(fromFile: tempFileURL, imageID: imageID)
        }.value
    }

    private static func isCancellation(_ error: Error) -> Bool {
        if Task.isCancelled || error is CancellationError {
            return true
        }
        if let urlError = error as? URLError, urlError.code == .cancelled {
            return true
        }
        return false
    }

    private func drawNextCandidate(preferLocalCatalog: Bool) async throws -> (image: HubbleImage, fromLocalCatalog: Bool)? {
        if preferLocalCatalog,
           tasteProfile.hasSignals,
           let catalog,
           !catalog.wallpapers.isEmpty {
            let targetAspect = applier.primaryDisplayAspectRatio()
            let recentSet = Set(recentImageIDs)
            var unseen = catalog.wallpapers.filter { !recentSet.contains($0.id) && $0.id != currentImage?.id }
            if unseen.isEmpty && !recentImageIDs.isEmpty {
                recentImageIDs = [currentImage?.id].compactMap { $0 }
                if let currentContentHash {
                    recentContentHashes = [currentContentHash]
                } else {
                    recentContentHashes.removeAll()
                }
                unseen = catalog.wallpapers.filter { $0.id != currentImage?.id }
            }
            if let selection = tasteProfile.selectNextCandidate(
                from: unseen,
                targetDisplayAspect: targetAspect,
                recentPrimaryCategories: recentPrimaryCategories,
                shuffle: shuffleBands,
                now: now()
            ), let hubbleImage = selection.wallpaper.toHubbleImage() {
                logger.info("Taste engine selected \(selection.wallpaper.id, privacy: .public) (exploration=\(selection.isExploration, privacy: .public), score=\(selection.score, privacy: .public))")
                return (hubbleImage, true)
            }
        }

        if catalogPool.isEmpty {
            try await refillCatalogPool()
        }

        // Only reset history after a full pass through all catalog pages finds zero unseen wallpapers.
        if catalogPool.isEmpty && !recentImageIDs.isEmpty && pagesCheckedWithoutUnseen >= HubbleAPIClient.maxCatalogPages {
            recentImageIDs.removeAll()
            if let currentID = currentImage?.id {
                recentImageIDs.append(currentID)
            }
            // Keep the active wallpaper's hash so we never immediately repeat what is already on screen.
            if let currentContentHash {
                recentContentHashes = [currentContentHash]
            } else {
                recentContentHashes.removeAll()
            }
            pagesCheckedWithoutUnseen = 0
            try await refillCatalogPool()
        }

        guard !catalogPool.isEmpty else { return nil }
        return (catalogPool.removeFirst(), false)
    }

    private func refillCatalogPool() async throws {
        let targetAspect = applier.primaryDisplayAspectRatio()
        var lastError: Error?
        let pagesToTry = HubbleAPIClient.maxCatalogPages
        let catalogByID = Dictionary(
            uniqueKeysWithValues: (catalog?.wallpapers ?? []).map { ($0.id.lowercased(), $0) }
        )

        for _ in 0..<pagesToTry {
            try Task.checkCancellation()
            let page = nextPageNumber
            nextPageNumber = (nextPageNumber % HubbleAPIClient.maxCatalogPages) + 1
            defaults.set(nextPageNumber, forKey: Keys.nextPageNumber)

            do {
                let fetched = try await apiClient.fetchCatalogPage(
                    page: page,
                    targetDisplayAspect: targetAspect
                )
                let recentSet = Set(recentImageIDs)
                let unseen = fetched.filter { !recentSet.contains($0.id) && $0.id != currentImage?.id }
                if !unseen.isEmpty {
                    pagesCheckedWithoutUnseen = 0
                    if tasteProfile.hasSignals {
                        let ranked = tasteProfile.rankArchiveCandidates(
                            unseen,
                            targetDisplayAspect: targetAspect,
                            catalogByID: catalogByID,
                            shuffle: shuffleBands,
                            now: now()
                        )
                        catalogPool.append(contentsOf: ranked)
                    } else {
                        let priority = unseen.filter { $0.isHighResolutionPriority(forDisplayAspect: targetAspect) }
                        let standard = unseen.filter { !$0.isHighResolutionPriority(forDisplayAspect: targetAspect) }
                        let orderedPriority = shuffleBands ? Self.variedTopOrdering(priority) : priority
                        catalogPool.append(contentsOf: orderedPriority + standard)
                    }
                    return
                }
                pagesCheckedWithoutUnseen += 1
                if pagesCheckedWithoutUnseen >= HubbleAPIClient.maxCatalogPages {
                    return
                }
            } catch {
                if Self.isCancellation(error) {
                    throw error
                }
                lastError = error
                logger.warning("Catalog page \(page) failed: \(error.localizedDescription, privacy: .public)")
                // Avoid hammering 25 pages when offline.
                if pagesCheckedWithoutUnseen >= 2 {
                    break
                }
                pagesCheckedWithoutUnseen += 1
            }
        }

        if let lastError {
            throw lastError
        }
    }

    private static func variedTopOrdering(_ items: [HubbleImage]) -> [HubbleImage] {
        guard items.count > 1 else { return items }
        let bandSize = 4
        var result: [HubbleImage] = []
        result.reserveCapacity(items.count)
        var index = 0
        while index < items.count {
            let end = min(index + bandSize, items.count)
            result.append(contentsOf: items[index..<end].shuffled())
            index = end
        }
        return result
    }

    private func recordShownImage(_ id: String) {
        recentImageIDs.removeAll { $0 == id }
        recentImageIDs.append(id)
        if recentImageIDs.count > 200 {
            recentImageIDs.removeFirst(recentImageIDs.count - 200)
        }
    }

    private func recordContentHash(_ hash: String) {
        recentContentHashes.removeAll { $0 == hash }
        recentContentHashes.append(hash)
        if recentContentHashes.count > 200 {
            recentContentHashes.removeFirst(recentContentHashes.count - 200)
        }
    }

    private func rescheduleTimer(resetInterval: Bool) {
        guard let interval = settings.frequency.interval, !settings.isPaused else {
            schedulerTask?.cancel()
            schedulerTask = nil
            nextChangeDate = nil
            return
        }

        let targetDate: Date
        if resetInterval {
            targetDate = now().addingTimeInterval(interval)
        } else {
            targetDate = nextChangeDate ?? now().addingTimeInterval(interval)
        }

        scheduleTimer(for: targetDate)
    }

    private func scheduleRetryIfNeeded() {
        guard let interval = settings.frequency.interval, !settings.isPaused else {
            schedulerTask?.cancel()
            schedulerTask = nil
            nextChangeDate = nil
            persistState()
            return
        }

        let retryDelay = min(interval, 5 * 60)
        scheduleTimer(for: now().addingTimeInterval(retryDelay))
        persistState()
    }

    private func scheduleTimer(for targetDate: Date) {
        schedulerTask?.cancel()
        nextChangeDate = targetDate
        let delay = max(1.0, targetDate.timeIntervalSince(now()))

        schedulerTask = Task { [weak self] in
            let nanoseconds = UInt64(delay * 1_000_000_000)
            do {
                try await Task.sleep(nanoseconds: nanoseconds)
            } catch {
                return
            }
            guard !Task.isCancelled else { return }
            self?.startFetch(isAutomatic: true)
        }
    }

    private func persistState() {
        if let data = try? JSONEncoder().encode(settings) {
            defaults.set(data, forKey: Keys.settings)
        }
        if let currentImage, let data = try? JSONEncoder().encode(currentImage) {
            defaults.set(data, forKey: Keys.currentImage)
        } else {
            defaults.removeObject(forKey: Keys.currentImage)
        }
        if let currentLocalFileURL {
            defaults.set(currentLocalFileURL.path, forKey: Keys.currentFilePath)
        } else {
            defaults.removeObject(forKey: Keys.currentFilePath)
        }
        if let currentContentHash {
            defaults.set(currentContentHash, forKey: Keys.currentContentHash)
        } else {
            defaults.removeObject(forKey: Keys.currentContentHash)
        }
        if let nextChangeDate {
            defaults.set(nextChangeDate, forKey: Keys.nextChangeDate)
        } else {
            defaults.removeObject(forKey: Keys.nextChangeDate)
        }
        defaults.set(nextPageNumber, forKey: Keys.nextPageNumber)
        defaults.set(recentImageIDs, forKey: Keys.recentImageIDs)
        defaults.set(recentContentHashes, forKey: Keys.recentContentHashes)
        defaults.set(recentPrimaryCategories, forKey: Keys.recentPrimaryCategories)
        if let tasteData = try? JSONEncoder().encode(tasteProfile) {
            defaults.set(tasteData, forKey: Keys.tasteProfile)
        }
    }
}
