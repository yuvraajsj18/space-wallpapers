import AppKit
import ImageIO
import Observation
import SpaceWallpapersCore
import SwiftUI

enum AppTab: String, CaseIterable, Identifiable {
    case home
    case myList
    case search

    var id: String { rawValue }

    var title: String {
        switch self {
        case .home: return "Home"
        case .myList: return "My List"
        case .search: return "Search"
        }
    }
}

@MainActor
@Observable
final class AppNavigationState {
    var activeTab: AppTab = .home
}

struct ContentView: View {
    let store: WallpaperStore
    let navigation: AppNavigationState

    @State private var downloadNotice: DownloadNotice?
    @State private var inspectedWallpaper: InspectableWallpaper?
    @State private var showSchedulePopover = false

    private static let relativeFormatter: RelativeDateTimeFormatter = {
        let formatter = RelativeDateTimeFormatter()
        formatter.unitsStyle = .short
        return formatter
    }()

    var body: some View {
        Group {
            if store.needsTasteOnboarding {
                TasteOnboardingView(store: store)
            } else {
                mainCinemaShell
            }
        }
        .frame(minWidth: 960, idealWidth: 1320, minHeight: 680, idealHeight: 860)
        .background(CinemaWindowSizer())
        .background(CeisiumTheme.cinemaBackground)
        .tint(CeisiumTheme.copperGlow)
        .preferredColorScheme(.dark)
        .task {
            await store.warmCatalog()
        }
        .sheet(item: $inspectedWallpaper) { item in
            WallpaperDetailSheet(item: item, store: store) { url in
                downloadNotice = DownloadNotice(url: url)
            }
        }
        .overlay(alignment: .bottom) {
            if let downloadNotice {
                DownloadToast(notice: downloadNotice) { self.downloadNotice = nil }
                    .padding(.bottom, 18)
                    .transition(.move(edge: .bottom).combined(with: .opacity))
            }
        }
        .animation(.easeOut(duration: 0.18), value: downloadNotice)
    }

    private var mainCinemaShell: some View {
        VStack(spacing: 0) {
            topNavigationBar
            Divider().overlay(CeisiumTheme.cinemaBorder)

            if let errorMessage = store.errorMessage {
                errorBanner(message: errorMessage)
                    .padding(.horizontal, 24)
                    .padding(.top, 12)
            }

            switch navigation.activeTab {
            case .home:
                homeCinemaFeed
            case .myList:
                myListTabContent
            case .search:
                SearchWallpapersView(
                    store: store,
                    embedded: true,
                    onInspect: { item in
                        inspectedWallpaper = InspectableWallpaper(catalogItem: item)
                    }
                )
            }
        }
    }

    // MARK: - Netflix-Style Top Navigation Bar

    private var topNavigationBar: some View {
        HStack(spacing: 16) {
            Button {
                navigation.activeTab = .home
            } label: {
                HStack(spacing: 8) {
                    if let appIcon = NSApp.applicationIconImage {
                        Image(nsImage: appIcon)
                            .resizable()
                            .interpolation(.high)
                            .aspectRatio(contentMode: .fit)
                            .frame(width: 24, height: 24)
                    }
                    Text("SPACE WALL")
                        .font(.system(size: 13.5, weight: .heavy))
                        .tracking(1.3)
                        .foregroundStyle(CeisiumTheme.copperGlow)
                }
            }
            .buttonStyle(.plain)

            HStack(spacing: 4) {
                navTabPill(.home, label: "Home")
                navTabPill(
                    .myList,
                    label: store.favorites.isEmpty ? "My List" : "My List (\(store.favorites.count))"
                )
                navTabPill(.search, label: "Explore")
            }

            Spacer()

            // Quick Search pill (hidden when already on Explore/Search tab)
            if navigation.activeTab != .search {
                Button {
                    navigation.activeTab = .search
                } label: {
                    HStack(spacing: 7) {
                        Image(systemName: "magnifyingglass")
                            .font(.system(size: 11.5, weight: .medium))
                            .foregroundStyle(CeisiumTheme.cinemaMuted)
                        Text("Search Hubble…")
                            .font(.system(size: 12))
                            .foregroundStyle(CeisiumTheme.cinemaMuted)
                            .lineLimit(1)
                        Spacer(minLength: 4)
                        Text("⌘K")
                            .font(.system(size: 10, weight: .semibold))
                            .foregroundStyle(CeisiumTheme.cinemaMuted.opacity(0.75))
                            .padding(.horizontal, 5)
                            .padding(.vertical, 2)
                            .background(RoundedRectangle(cornerRadius: 4).fill(Color.white.opacity(0.08)))
                    }
                    .frame(width: 196)
                    .padding(.horizontal, 11)
                    .padding(.vertical, 6)
                    .background(RoundedRectangle(cornerRadius: CeisiumTheme.controlRadius, style: .continuous).fill(CeisiumTheme.cinemaSurface))
                    .overlay(RoundedRectangle(cornerRadius: CeisiumTheme.controlRadius, style: .continuous).strokeBorder(CeisiumTheme.cinemaControlBorder, lineWidth: 1))
                }
                .buttonStyle(.plain)
            }

            // Rotation & Display schedule popover button
            Button {
                showSchedulePopover.toggle()
            } label: {
                HStack(spacing: 6) {
                    Circle()
                        .fill(store.isAutoRotationActive ? CeisiumTheme.matchGreen : CeisiumTheme.cinemaMuted)
                        .frame(width: 6, height: 6)
                    Text(scheduleBadgeLabel)
                        .font(.system(size: 12, weight: .medium))
                        .foregroundStyle(CeisiumTheme.cinemaForeground)
                    Image(systemName: "chevron.down")
                        .font(.system(size: 9.5, weight: .bold))
                        .foregroundStyle(CeisiumTheme.cinemaMuted)
                }
                .padding(.horizontal, 11)
                .padding(.vertical, 6)
                .background(RoundedRectangle(cornerRadius: CeisiumTheme.controlRadius, style: .continuous).fill(CeisiumTheme.cinemaSurface))
                .overlay(RoundedRectangle(cornerRadius: CeisiumTheme.controlRadius, style: .continuous).strokeBorder(CeisiumTheme.cinemaControlBorder, lineWidth: 1))
            }
            .buttonStyle(.plain)
            .popover(isPresented: $showSchedulePopover, arrowEdge: .bottom) {
                SettingsCard(store: store, inPopover: true) {
                    showSchedulePopover = false
                    store.reopenTasteOnboarding()
                }
                .frame(width: 360)
                .padding(.vertical, 4)
                .background(CeisiumTheme.cinemaSurface)
                .preferredColorScheme(.dark)
            }
        }
        .padding(.horizontal, 24)
        .padding(.vertical, 12)
        .background(CeisiumTheme.cinemaBackground)
    }

    private func navTabPill(_ tab: AppTab, label: String) -> some View {
        let active = navigation.activeTab == tab
        return Button {
            navigation.activeTab = tab
        } label: {
            Text(label)
                .font(.system(size: 12.5, weight: active ? .semibold : .medium))
                .foregroundStyle(active ? .white : CeisiumTheme.cinemaMuted)
                .padding(.horizontal, 12)
                .padding(.vertical, 6)
                .background(
                    RoundedRectangle(cornerRadius: CeisiumTheme.controlRadius, style: .continuous)
                        .fill(active ? Color.white.opacity(0.14) : Color.clear)
                )
        }
        .buttonStyle(.plain)
    }

    private var scheduleBadgeLabel: String {
        if store.settings.frequency == .manual { return "Manual" }
        if store.settings.isPaused { return "Paused" }
        return store.settings.frequency.shortLabel
    }

    // MARK: - Netflix Home Feed (Hero Billboard + Personalized & Exploration Rails)

    private var homeCinemaFeed: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 26) {
                heroBillboard
                    .padding(.horizontal, 24)
                    .padding(.top, 16)

                let picked = store.pickedForYou(limit: 12)
                if !picked.isEmpty {
                    NetflixCarouselRow(
                        title: store.tasteProfile.hasSignals ? "Picked for You" : "Featured Hubble Observations",
                        subtitle: store.tasteProfile.hasSignals ? "Tailored on-device to your likes" : nil,
                        items: picked,
                        store: store,
                        onApply: { store.applyCatalogWallpaper($0) },
                        onInspect: { inspectedWallpaper = InspectableWallpaper(catalogItem: $0) }
                    )
                }

                if let becauseRow = store.becauseYouLikedRow(limit: 12) {
                    NetflixCarouselRow(
                        title: "Because You Like \(becauseRow.categoryTitle)",
                        subtitle: nil,
                        items: becauseRow.items,
                        store: store,
                        onApply: { store.applyCatalogWallpaper($0) },
                        onInspect: { inspectedWallpaper = InspectableWallpaper(catalogItem: $0) }
                    )
                }

                let explore = store.exploreNewRow(limit: 12)
                if !explore.isEmpty {
                    NetflixCarouselRow(
                        title: "Explore Something New",
                        subtitle: "Fresh corners of the Hubble archive",
                        items: explore,
                        store: store,
                        onApply: { store.applyCatalogWallpaper($0) },
                        onInspect: { inspectedWallpaper = InspectableWallpaper(catalogItem: $0) }
                    )
                }

                if !store.favorites.isEmpty {
                    myListCarouselRow
                }
            }
            .padding(.bottom, 28)
        }
    }

    // MARK: - Full-Bleed Rounded Hero Billboard (with Inline Galaxy Name & Science Details)

    private var activeEnrichedImage: HubbleImage? {
        guard let img = store.currentImage else { return nil }
        if let cat = store.catalogItem(for: img.id) {
            return img.enriched(from: cat)
        }
        return img
    }

    private var heroBillboard: some View {
        let image = activeEnrichedImage
        let matchPct = image.flatMap { store.matchPercentage(for: $0) }

        return ZStack(alignment: .bottomLeading) {
            // Background visual
            Group {
                if let fileURL = store.currentLocalFileURL {
                    ThumbnailImage(url: fileURL, maxPixelSize: 1440)
                } else if let previewFallback = store.starterDeck().first?.src.flatMap(URL.init(string:)) {
                    RemoteThumbnailImage(url: previewFallback, maxPixelSize: 1200)
                } else {
                    CeisiumTheme.cinemaSurface
                }
            }
            .frame(maxWidth: .infinity)
            .frame(height: 360)
            .clipped()

            // Netflix-style multi-stop directional vignette for crisp readability
            LinearGradient(
                colors: [
                    Color.black.opacity(0.08),
                    Color.black.opacity(0.42),
                    Color(nsColor: NSColor(srgbRed: 0.06, green: 0.05, blue: 0.04, alpha: 0.96))
                ],
                startPoint: .top,
                endPoint: .bottom
            )
            LinearGradient(
                colors: [
                    Color(nsColor: NSColor(srgbRed: 0.06, green: 0.05, blue: 0.04, alpha: 0.84)),
                    Color(nsColor: NSColor(srgbRed: 0.06, green: 0.05, blue: 0.04, alpha: 0.35)),
                    Color.clear
                ],
                startPoint: .leading,
                endPoint: .trailing
            )

            // Top bar inside Hero: On Desktop status + next change countdown
            VStack {
                HStack {
                    HStack(spacing: 7) {
                        Circle()
                            .fill(store.isLoading ? CeisiumTheme.copperGlow : CeisiumTheme.matchGreen)
                            .frame(width: 7, height: 7)
                        Text(store.isLoading ? "UPDATING DESKTOP" : "ON YOUR DESKTOP")
                            .font(.system(size: 10.5, weight: .bold))
                            .tracking(0.8)
                            .foregroundStyle(.white)
                    }
                    .padding(.horizontal, 10)
                    .padding(.vertical, 5)
                    .background(RoundedRectangle(cornerRadius: 6, style: .continuous).fill(Color.black.opacity(0.58)))
                    .overlay(RoundedRectangle(cornerRadius: 6, style: .continuous).strokeBorder(Color.white.opacity(0.14), lineWidth: 1))

                    Spacer()

                    heroSchedulePill
                }
                Spacer()
            }
            .padding(18)

            // Bottom-left Hero Copy & Actions — ALL details visible without clicking!
            HStack(alignment: .bottom, spacing: 20) {
                VStack(alignment: .leading, spacing: 10) {
                    // Inline Object / Galaxy Name + Metadata Chips (no clicking required!)
                    heroMetadataRow(image: image, matchPct: matchPct)

                    Text(image?.title ?? "Hubble Space Telescope")
                        .font(.system(size: 26, weight: .bold))
                        .foregroundStyle(.white)
                        .lineLimit(2)
                        .shadow(color: .black.opacity(0.45), radius: 6, y: 2)

                    if let summary = image?.summary, !summary.isEmpty {
                        Text(summary)
                            .font(.system(size: 13))
                            .lineSpacing(3)
                            .foregroundStyle(Color.white.opacity(0.86))
                            .lineLimit(3)
                            .frame(maxWidth: 580, alignment: .leading)
                    } else {
                        Text("Real full-resolution Hubble Space Telescope observations, personally curated on your device.")
                            .font(.system(size: 13))
                            .foregroundStyle(Color.white.opacity(0.78))
                            .lineLimit(2)
                            .frame(maxWidth: 540, alignment: .leading)
                    }

                    // Netflix Action Bar
                    HStack(spacing: 10) {
                        Button {
                            store.requestNextWallpaper()
                        } label: {
                            HStack(spacing: 7) {
                                if store.isLoading {
                                    ProgressView()
                                        .controlSize(.small)
                                } else {
                                    Image(systemName: "arrow.triangle.2.circlepath")
                                        .font(.system(size: 13, weight: .bold))
                                }
                                Text(store.isLoading ? "Fetching…" : "Next Wallpaper")
                            }
                        }
                        .buttonStyle(NetflixWhitePillButtonStyle())
                        .disabled(store.isLoading)

                        if let image {
                            Button {
                                inspectedWallpaper = InspectableWallpaper(
                                    image: image,
                                    localFileURL: store.currentLocalFileURL,
                                    catalogFallback: store.catalogItem(for: image.id)
                                )
                            } label: {
                                HStack(spacing: 6) {
                                    Image(systemName: "info.circle")
                                        .font(.system(size: 13.5, weight: .semibold))
                                    Text("More Info")
                                }
                            }
                            .buttonStyle(NetflixGlassPillButtonStyle())

                            if store.currentLocalFileURL != nil {
                                Button {
                                    store.toggleCurrentFavorite()
                                } label: {
                                    Image(systemName: store.isCurrentFavorite ? "heart.fill" : "plus")
                                }
                                .buttonStyle(
                                    NetflixCircleIconButtonStyle(
                                        isActive: store.isCurrentFavorite,
                                        activeColor: CeisiumTheme.destructive
                                    )
                                )
                                .help(store.isCurrentFavorite ? "Remove from My List" : "Add to My List")

                                Button {
                                    if let url = store.downloadCurrentWallpaper() {
                                        downloadNotice = DownloadNotice(url: url)
                                    }
                                } label: {
                                    Image(systemName: "arrow.down.to.line")
                                }
                                .buttonStyle(NetflixCircleIconButtonStyle())
                                .help("Download full resolution")

                                if let fileURL = store.currentLocalFileURL {
                                    WallpaperShareLink(image: image, fileURL: fileURL)
                                        .labelStyle(.iconOnly)
                                        .buttonStyle(NetflixCircleIconButtonStyle())
                                }
                            }

                            if let xURL = image.xPostURL {
                                Link(destination: xURL) {
                                    HStack(spacing: 5) {
                                        Text("Post on X")
                                        Image(systemName: "arrow.up.right")
                                            .font(.system(size: 10.5, weight: .bold))
                                    }
                                    .font(.system(size: 13, weight: .semibold))
                                    .foregroundStyle(.white)
                                    .padding(.horizontal, 14)
                                    .frame(height: 36)
                                    .background(
                                        RoundedRectangle(cornerRadius: CeisiumTheme.controlRadius, style: .continuous)
                                            .fill(Color.white.opacity(0.14))
                                    )
                                    .overlay(
                                        RoundedRectangle(cornerRadius: CeisiumTheme.controlRadius, style: .continuous)
                                            .strokeBorder(Color.white.opacity(0.18), lineWidth: 1)
                                    )
                                }
                                .buttonStyle(.plain)
                                .help("Open an editable post on X")
                            }

                            Link(destination: image.detailsURL) {
                                HStack(spacing: 4) {
                                    Text("ESA/Hubble")
                                    Image(systemName: "arrow.up.right")
                                        .font(.system(size: 10.5, weight: .bold))
                                }
                                .font(.system(size: 12.5, weight: .semibold))
                                .foregroundStyle(CeisiumTheme.copperGlow)
                                .padding(.horizontal, 8)
                                .padding(.vertical, 6)
                            }
                            .buttonStyle(.plain)
                            .help("Open official ESA/Hubble observation page")
                        }
                    }
                    .padding(.top, 2)
                }

                Spacer(minLength: 8)
            }
            .padding(.horizontal, 24)
            .padding(.bottom, 22)
        }
        .frame(height: 360)
        .clipShape(RoundedRectangle(cornerRadius: CeisiumTheme.heroRadius, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: CeisiumTheme.heroRadius, style: .continuous)
                .strokeBorder(CeisiumTheme.cinemaBorder, lineWidth: 1)
        )
        .shadow(color: .black.opacity(0.45), radius: 18, y: 8)
    }

    @ViewBuilder
    private func heroMetadataRow(image: HubbleImage?, matchPct: Int?) -> some View {
        HStack(spacing: 8) {
            if let matchPct {
                Text("\(matchPct)% Match")
                    .font(.system(size: 12, weight: .bold))
                    .foregroundStyle(CeisiumTheme.matchGreen)
            }

            if let primaryObj = image?.primaryObjectName {
                Text(primaryObj)
                    .font(.system(size: 11.5, weight: .bold))
                    .foregroundStyle(.white)
                    .padding(.horizontal, 8)
                    .padding(.vertical, 3)
                    .background(RoundedRectangle(cornerRadius: 5, style: .continuous).fill(CeisiumTheme.primary.opacity(0.88)))
            }

            if let objectType = image?.displayObjectType, !objectType.isEmpty {
                Text(objectType)
                    .font(.system(size: 12, weight: .medium))
                    .foregroundStyle(Color.white.opacity(0.88))
            }

            if let constellation = image?.constellation, !constellation.isEmpty {
                Text("·")
                    .foregroundStyle(Color.white.opacity(0.45))
                Text(constellation)
                    .font(.system(size: 12, weight: .medium))
                    .foregroundStyle(Color.white.opacity(0.82))
            }

            if let year = image?.dateCaptured, !year.isEmpty {
                Text("·")
                    .foregroundStyle(Color.white.opacity(0.45))
                Text(year)
                    .font(.system(size: 12))
                    .foregroundStyle(Color.white.opacity(0.78))
                    .monospacedDigit()
            }

            if let badge = image?.qualityBadge {
                Text(badge)
                    .font(.system(size: 10, weight: .bold))
                    .foregroundStyle(.white.opacity(0.92))
                    .padding(.horizontal, 6)
                    .padding(.vertical, 2)
                    .overlay(
                        RoundedRectangle(cornerRadius: 4, style: .continuous)
                            .strokeBorder(Color.white.opacity(0.38), lineWidth: 1)
                    )
            }
        }
    }

    @ViewBuilder
    private var heroSchedulePill: some View {
        if store.isAutoRotationActive {
            TimelineView(.periodic(from: .now, by: 30)) { context in
                scheduleChipContent(text: scheduleStatusText(now: context.date))
            }
        } else {
            scheduleChipContent(text: scheduleStatusText(now: Date()))
        }
    }

    private func scheduleChipContent(text: String) -> some View {
        HStack(spacing: 8) {
            Text(text)
                .font(.system(size: 11, weight: .medium))
                .foregroundStyle(.white.opacity(0.9))
                .monospacedDigit()

            if store.settings.frequency != .manual {
                Button {
                    store.togglePaused()
                } label: {
                    Image(systemName: store.settings.isPaused ? "play.fill" : "pause.fill")
                        .font(.system(size: 10, weight: .bold))
                        .foregroundStyle(.white)
                        .frame(width: 22, height: 22)
                        .background(RoundedRectangle(cornerRadius: 5, style: .continuous).fill(Color.white.opacity(0.16)))
                }
                .buttonStyle(.plain)
                .help(store.settings.isPaused ? "Resume auto-change" : "Pause auto-change")
            }
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 5)
        .background(RoundedRectangle(cornerRadius: 6, style: .continuous).fill(Color.black.opacity(0.58)))
        .overlay(RoundedRectangle(cornerRadius: 6, style: .continuous).strokeBorder(Color.white.opacity(0.14), lineWidth: 1))
    }

    // MARK: - My List Horizontal Rail (on Home)

    private var myListCarouselRow: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(alignment: .firstTextBaseline) {
                Text("My List")
                    .font(.system(size: 16, weight: .bold))
                    .foregroundStyle(CeisiumTheme.cinemaForeground)
                Spacer()
                Button("See all") {
                    navigation.activeTab = .myList
                }
                .buttonStyle(.plain)
                .font(.system(size: 12, weight: .semibold))
                .foregroundStyle(CeisiumTheme.copperGlow)
            }
            .padding(.horizontal, 24)

            ScrollView(.horizontal, showsIndicators: false) {
                LazyHStack(spacing: 12) {
                    ForEach(store.favorites.prefix(12)) { favorite in
                        let catFallback = store.catalogItem(for: favorite.id)
                        let enriched = catFallback.map { favorite.image.enriched(from: $0) } ?? favorite.image
                        NetflixFavoriteRailCard(
                            favorite: favorite,
                            enrichedImage: enriched,
                            fileURL: store.favoriteFileURL(favorite),
                            isCurrent: store.currentImage?.id == favorite.id,
                            onApply: { store.applyFavorite(favorite) },
                            onInspect: {
                                inspectedWallpaper = InspectableWallpaper(
                                    image: enriched,
                                    localFileURL: store.favoriteFileURL(favorite),
                                    catalogFallback: catFallback
                                )
                            }
                        )
                    }
                }
                .padding(.horizontal, 24)
            }
        }
    }

    // MARK: - My List Full Tab

    private var myListTabContent: some View {
        FavoritesGalleryView(
            store: store,
            embedded: true,
            onInspect: { fav in
                let catFallback = store.catalogItem(for: fav.id)
                inspectedWallpaper = InspectableWallpaper(
                    image: fav.image,
                    localFileURL: store.favoriteFileURL(fav),
                    catalogFallback: catFallback
                )
            }
        )
    }

    private func errorBanner(message: String) -> some View {
        HStack(spacing: 8) {
            Image(systemName: "exclamationmark.triangle.fill")
                .font(.system(size: 12))
                .foregroundStyle(CeisiumTheme.destructive)
            Text(message)
                .font(.system(size: 12))
                .foregroundStyle(CeisiumTheme.cinemaForeground)
                .lineLimit(2)
            Spacer(minLength: 4)
            Button("Retry") {
                store.requestNextWallpaper()
            }
            .buttonStyle(.plain)
            .font(.system(size: 12, weight: .semibold))
            .foregroundStyle(CeisiumTheme.copperGlow)
            .disabled(store.isLoading)
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 10)
        .background(
            RoundedRectangle(cornerRadius: CeisiumTheme.controlRadius, style: .continuous)
                .fill(CeisiumTheme.destructiveSurface)
        )
        .overlay(
            RoundedRectangle(cornerRadius: CeisiumTheme.controlRadius, style: .continuous)
                .strokeBorder(CeisiumTheme.destructive.opacity(0.32), lineWidth: 1)
        )
    }

    private func scheduleStatusText(now: Date) -> String {
        if store.settings.frequency == .manual {
            return "Auto-change off"
        }
        if store.settings.isPaused {
            return "Paused"
        }
        guard let nextDate = store.nextChangeDate else {
            return "Scheduled \(store.settings.frequency.displayName.lowercased())"
        }
        let remaining = nextDate.timeIntervalSince(now)
        if remaining <= 45 {
            return "Changing shortly…"
        }
        return "Next \(Self.relativeFormatter.localizedString(for: nextDate, relativeTo: now))"
    }
}

// MARK: - Netflix Horizontal Carousel Row & Card

private struct NetflixCarouselRow: View {
    let title: String
    let subtitle: String?
    let items: [CatalogWallpaper]
    let store: WallpaperStore
    let onApply: (CatalogWallpaper) -> Void
    let onInspect: (CatalogWallpaper) -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(alignment: .firstTextBaseline, spacing: 10) {
                Text(title)
                    .font(.system(size: 16, weight: .bold))
                    .foregroundStyle(CeisiumTheme.cinemaForeground)
                if let subtitle {
                    Text(subtitle)
                        .font(.system(size: 11.5))
                        .foregroundStyle(CeisiumTheme.cinemaMuted)
                }
                Spacer()
            }
            .padding(.horizontal, 24)

            ScrollView(.horizontal, showsIndicators: false) {
                LazyHStack(spacing: 12) {
                    ForEach(items) { item in
                        NetflixCatalogCard(
                            item: item,
                            isCurrent: store.currentImage?.id.caseInsensitiveCompare(item.id) == .orderedSame,
                            matchPercent: store.matchPercentage(for: item),
                            isBusy: store.isLoading,
                            onApply: { onApply(item) },
                            onInspect: { onInspect(item) }
                        )
                    }
                }
                .padding(.horizontal, 24)
            }
        }
    }
}

private struct NetflixCatalogCard: View {
    let item: CatalogWallpaper
    let isCurrent: Bool
    let matchPercent: Int?
    let isBusy: Bool
    let onApply: () -> Void
    let onInspect: () -> Void

    @State private var isHovering = false

    private var objectSubtitle: String {
        var parts: [String] = []
        if let firstObj = item.objects?.first, !firstObj.isEmpty {
            parts.append(firstObj)
        }
        if let ot = item.displayObjectType, !ot.isEmpty {
            parts.append(ot)
        } else if let cat = item.categories?.first, !cat.isEmpty {
            parts.append(cat)
        }
        return parts.isEmpty ? item.metadataLine : parts.joined(separator: " · ")
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            ZStack(alignment: .bottomLeading) {
                RemoteThumbnailImage(url: item.thumbnailURL, maxPixelSize: 480)
                    .frame(width: 236, height: 138)
                    .clipped()

                LinearGradient(
                    colors: [Color.clear, Color.black.opacity(0.65)],
                    startPoint: .center,
                    endPoint: .bottom
                )

                // Top badges
                VStack {
                    HStack {
                        if isCurrent {
                            Text("ON DESKTOP")
                                .font(.system(size: 9.5, weight: .bold))
                                .tracking(0.5)
                                .foregroundStyle(.white)
                                .padding(.horizontal, 7)
                                .padding(.vertical, 3)
                                .background(RoundedRectangle(cornerRadius: 5, style: .continuous).fill(CeisiumTheme.copperGlow))
                        } else if let matchPercent {
                            Text("\(matchPercent)% Match")
                                .font(.system(size: 10, weight: .bold))
                                .foregroundStyle(CeisiumTheme.matchGreen)
                                .padding(.horizontal, 7)
                                .padding(.vertical, 3)
                                .background(RoundedRectangle(cornerRadius: 5, style: .continuous).fill(Color.black.opacity(0.72)))
                        }
                        Spacer()
                    }
                    Spacer()
                }
                .padding(8)

                // Hover overlay (Apply + Info button)
                if isHovering {
                    Color.black.opacity(0.42)
                        .overlay {
                            HStack(spacing: 8) {
                                if !isCurrent {
                                    Button(action: onApply) {
                                        Label("Set", systemImage: "sparkles")
                                            .font(.system(size: 12, weight: .semibold))
                                    }
                                    .buttonStyle(NetflixWhitePillButtonStyle())
                                    .disabled(isBusy)
                                }
                                Button(action: onInspect) {
                                    Image(systemName: "info")
                                }
                                .buttonStyle(NetflixCircleIconButtonStyle())
                                .help("View galaxy details & description")
                            }
                        }
                        .transition(.opacity)
                }
            }
            .frame(width: 236, height: 138)
            .contentShape(Rectangle())
            .onTapGesture {
                onInspect()
            }

            VStack(alignment: .leading, spacing: 3) {
                Text(item.title)
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundStyle(CeisiumTheme.cinemaForeground)
                    .lineLimit(1)

                Text(objectSubtitle)
                    .font(.system(size: 10.5))
                    .foregroundStyle(CeisiumTheme.cinemaMuted)
                    .lineLimit(1)
            }
            .padding(.horizontal, 10)
            .padding(.vertical, 9)
        }
        .frame(width: 236)
        .background(CeisiumTheme.cinemaSurface)
        .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 10, style: .continuous)
                .strokeBorder(
                    isCurrent
                        ? CeisiumTheme.copperGlow
                        : (isHovering ? Color.white.opacity(0.28) : CeisiumTheme.cinemaBorder),
                    lineWidth: isCurrent ? 1.5 : 1
                )
        )
        .scaleEffect(isHovering ? 1.02 : 1.0)
        .animation(.easeOut(duration: 0.14), value: isHovering)
        .onHover { isHovering = $0 }
    }
}

private struct NetflixFavoriteRailCard: View {
    let favorite: FavoriteWallpaper
    let enrichedImage: HubbleImage
    let fileURL: URL
    let isCurrent: Bool
    let onApply: () -> Void
    let onInspect: () -> Void

    @State private var isHovering = false

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            ZStack {
                ThumbnailImage(url: fileURL, maxPixelSize: 480)
                    .frame(width: 236, height: 138)
                    .clipped()

                if isHovering {
                    Color.black.opacity(0.42)
                        .overlay {
                            HStack(spacing: 8) {
                                if !isCurrent {
                                    Button(action: onApply) {
                                        Label("Set", systemImage: "sparkles")
                                            .font(.system(size: 12, weight: .semibold))
                                    }
                                    .buttonStyle(NetflixWhitePillButtonStyle())
                                }
                                Button(action: onInspect) {
                                    Image(systemName: "info")
                                }
                                .buttonStyle(NetflixCircleIconButtonStyle())
                                .help("View details")
                            }
                        }
                        .transition(.opacity)
                }
            }
            .frame(width: 236, height: 138)
            .contentShape(Rectangle())
            .onTapGesture { onInspect() }

            VStack(alignment: .leading, spacing: 3) {
                Text(enrichedImage.title)
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundStyle(CeisiumTheme.cinemaForeground)
                    .lineLimit(1)

                Text(enrichedImage.primaryObjectName ?? enrichedImage.displayObjectType ?? "Saved Favorite")
                    .font(.system(size: 10.5))
                    .foregroundStyle(CeisiumTheme.cinemaMuted)
                    .lineLimit(1)
            }
            .padding(.horizontal, 10)
            .padding(.vertical, 9)
        }
        .frame(width: 236)
        .background(CeisiumTheme.cinemaSurface)
        .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 10, style: .continuous)
                .strokeBorder(isCurrent ? CeisiumTheme.copperGlow : CeisiumTheme.cinemaBorder, lineWidth: isCurrent ? 1.5 : 1)
        )
        .scaleEffect(isHovering ? 1.02 : 1.0)
        .animation(.easeOut(duration: 0.14), value: isHovering)
        .onHover { isHovering = $0 }
    }
}

/// One-time cinema window resize so upgrading users from v1.4/1.5.0 don't get stuck with a tiny saved frame.
private struct CinemaWindowSizer: NSViewRepresentable {
    private static let sizedKey = "space_wallpapers.cinema_window_sized.v2"

    func makeNSView(context: Context) -> NSView {
        let view = NSView()
        DispatchQueue.main.async {
            Self.expandWindowIfNeeded(for: view)
        }
        return view
    }

    func updateNSView(_ nsView: NSView, context: Context) {
        DispatchQueue.main.async {
            Self.expandWindowIfNeeded(for: nsView)
        }
    }

    @MainActor
    private static func expandWindowIfNeeded(for view: NSView) {
        guard let window = view.window else { return }
        guard !UserDefaults.standard.bool(forKey: sizedKey) else { return }
        UserDefaults.standard.set(true, forKey: sizedKey)

        let screen = window.screen ?? NSScreen.main
        let visible = screen?.visibleFrame ?? NSRect(x: 0, y: 0, width: 1440, height: 900)
        let targetWidth = min(1360, max(1120, visible.width * 0.85))
        let targetHeight = min(880, max(760, visible.height * 0.86))

        if window.frame.width < targetWidth - 40 || window.frame.height < targetHeight - 40 {
            let newX = visible.origin.x + (visible.width - targetWidth) / 2.0
            let newY = visible.origin.y + (visible.height - targetHeight) / 2.0
            window.setFrame(
                NSRect(x: newX.rounded(), y: newY.rounded(), width: targetWidth.rounded(), height: targetHeight.rounded()),
                display: true,
                animate: false
            )
        }
    }
}
