import AppKit
import ImageIO
import SpaceWallpapersCore
import SwiftUI

struct SearchWallpapersView: View {
    let store: WallpaperStore

    @State private var query: String = ""
    @State private var selectedCategory: String? = nil
    @State private var catalog: WallpaperCatalog? = nil
    @State private var results: [CatalogWallpaper] = []
    @State private var isLoadingCatalog: Bool = false
    @State private var isSearchingRemote: Bool = false
    @State private var statusText: String = "Loading Hubble catalog…"
    @State private var catalogError: String? = nil
    @State private var applyingID: String? = nil
    @State private var remoteSearchTask: Task<Void, Never>? = nil
    @FocusState private var searchFocused: Bool

    private let columns = [GridItem(.adaptive(minimum: 210, maximum: 300), spacing: 14)]

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            searchHeader
                .padding(.horizontal, 18)
                .padding(.top, 14)
                .padding(.bottom, 12)

            if let categories = catalog?.categories, !categories.isEmpty {
                categoryBar(categories: Array(categories.prefix(8)))
                Divider().overlay(CeisiumTheme.border)
            } else {
                Divider().overlay(CeisiumTheme.border)
            }

            if let directID = directPasteIDNotInResults {
                directApplyBanner(id: directID)
                Divider().overlay(CeisiumTheme.border)
            }

            contentArea

            Divider().overlay(CeisiumTheme.border)
            footerBar
        }
        .frame(minWidth: 560, idealWidth: 780, minHeight: 420, idealHeight: 580)
        .background(CeisiumTheme.background)
        .tint(CeisiumTheme.primary)
        .task {
            searchFocused = true
            await loadCatalog()
        }
        .onChange(of: query) { _, newValue in
            performSearch(for: newValue, category: selectedCategory, immediateRemote: false)
        }
        .onChange(of: selectedCategory) { _, newCategory in
            performSearch(for: query, category: newCategory, immediateRemote: true)
        }
        .onChange(of: store.isLoading) { _, loading in
            if !loading {
                applyingID = nil
            }
        }
        .onDisappear {
            remoteSearchTask?.cancel()
        }
    }

    private var directPasteIDNotInResults: String? {
        guard let directID = SpaceWallDeepLink.extractDirectID(from: query) else {
            return nil
        }
        if results.contains(where: { $0.id.caseInsensitiveCompare(directID) == .orderedSame }) {
            return nil
        }
        return directID
    }

    private var searchHeader: some View {
        HStack(spacing: 10) {
            HStack(spacing: 8) {
                Image(systemName: "magnifyingglass")
                    .font(.system(size: 13.5, weight: .medium))
                    .foregroundStyle(CeisiumTheme.mutedForeground)

                TextField(
                    "Search nebulae, galaxies, NGC IDs, or paste a spacewall.app link…",
                    text: $query
                )
                .textFieldStyle(.plain)
                .font(.system(size: 13.5))
                .foregroundStyle(CeisiumTheme.foreground)
                .focused($searchFocused)
                .onSubmit {
                    performSearch(for: query, category: selectedCategory, immediateRemote: true)
                }

                if isSearchingRemote {
                    ProgressView()
                        .controlSize(.small)
                        .tint(CeisiumTheme.primary)
                }

                if !query.isEmpty {
                    Button {
                        query = ""
                        searchFocused = true
                    } label: {
                        Image(systemName: "xmark.circle.fill")
                            .font(.system(size: 13))
                            .foregroundStyle(CeisiumTheme.mutedForeground)
                    }
                    .buttonStyle(.plain)
                    .help("Clear search")
                }
            }
            .padding(.horizontal, 11)
            .padding(.vertical, 8)
            .background(
                RoundedRectangle(cornerRadius: CeisiumTheme.controlRadius, style: .continuous)
                    .fill(CeisiumTheme.card)
            )
            .overlay(
                RoundedRectangle(cornerRadius: CeisiumTheme.controlRadius, style: .continuous)
                    .strokeBorder(CeisiumTheme.controlBorder, lineWidth: 1)
            )
        }
    }

    private func categoryBar(categories: [CatalogCategory]) -> some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 7) {
                categoryChip(title: "All", isSelected: selectedCategory == nil) {
                    selectedCategory = nil
                }
                ForEach(categories) { category in
                    categoryChip(
                        title: category.name,
                        isSelected: selectedCategory == category.name
                    ) {
                        selectedCategory = (selectedCategory == category.name) ? nil : category.name
                    }
                }
            }
            .padding(.horizontal, 18)
            .padding(.bottom, 10)
        }
    }

    private func categoryChip(title: String, isSelected: Bool, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Text(title)
                .font(.system(size: 11.5, weight: .medium))
                .foregroundStyle(isSelected ? CeisiumTheme.primaryForeground : CeisiumTheme.foreground)
                .padding(.horizontal, 10)
                .padding(.vertical, 5)
                .background(
                    Capsule().fill(isSelected ? CeisiumTheme.primary : CeisiumTheme.secondary)
                )
                .overlay(
                    Capsule().strokeBorder(
                        isSelected ? CeisiumTheme.primary : CeisiumTheme.controlBorder,
                        lineWidth: 1
                    )
                )
        }
        .buttonStyle(.plain)
    }

    private func directApplyBanner(id: String) -> some View {
        HStack(spacing: 10) {
            Image(systemName: "link")
                .font(.system(size: 12.5, weight: .medium))
                .foregroundStyle(CeisiumTheme.primary)
            Text("Detected Hubble archive ID **\(id)**")
                .font(.system(size: 12))
                .foregroundStyle(CeisiumTheme.foreground)
            Spacer()
            Button {
                applyingID = id
                store.applyWallpaper(id: id)
            } label: {
                Label("Set as Wallpaper", systemImage: "photo.on.rectangle")
            }
            .buttonStyle(CeisiumPrimaryButtonStyle())
            .disabled(store.isLoading)
        }
        .padding(.horizontal, 18)
        .padding(.vertical, 10)
        .background(CeisiumTheme.card)
    }

    @ViewBuilder
    private var contentArea: some View {
        if isLoadingCatalog && results.isEmpty {
            VStack(spacing: 10) {
                ProgressView()
                    .controlSize(.regular)
                    .tint(CeisiumTheme.primary)
                Text("Loading Hubble observation catalog…")
                    .font(.system(size: 12.5))
                    .foregroundStyle(CeisiumTheme.mutedForeground)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        } else if results.isEmpty {
            VStack(spacing: 10) {
                Image(systemName: "sparkle.magnifyingglass")
                    .font(.system(size: 26, weight: .light))
                    .foregroundStyle(CeisiumTheme.primary)
                Text(catalogError == nil ? "No matching wallpapers" : "Couldn’t load catalog")
                    .font(.system(size: 14, weight: .semibold))
                    .foregroundStyle(CeisiumTheme.foreground)
                Text(
                    catalogError
                        ?? "Try searching for a nebula, galaxy, constellation, NGC ID, or paste a spacewall.app link."
                )
                .font(.system(size: 12))
                .multilineTextAlignment(.center)
                .foregroundStyle(CeisiumTheme.mutedForeground)
                .frame(maxWidth: 360)

                if catalogError != nil {
                    Button("Retry") {
                        Task { await loadCatalog(forceRefresh: true) }
                    }
                    .buttonStyle(CeisiumSecondaryButtonStyle())
                    .padding(.top, 4)
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .padding(32)
        } else {
            ScrollView {
                LazyVGrid(columns: columns, spacing: 14) {
                    ForEach(results) { item in
                        SearchWallpaperTile(
                            item: item,
                            isCurrent: store.currentImage?.id == item.id,
                            isApplying: applyingID == item.id && store.isLoading,
                            onApply: {
                                applyingID = item.id
                                store.applyCatalogWallpaper(item)
                            }
                        )
                    }
                }
                .padding(18)
            }
        }
    }

    private var footerBar: some View {
        HStack {
            Text(statusText)
                .font(.system(size: 11.5))
                .foregroundStyle(CeisiumTheme.mutedForeground)
                .lineLimit(1)
            Spacer()
            if let ceisiumURL = URL(string: "https://ceisium.com") {
                Link(destination: ceisiumURL) {
                    HStack(spacing: 3) {
                        Text("Search by")
                            .foregroundStyle(CeisiumTheme.mutedForeground)
                        Text("Ceisium ↗")
                            .fontWeight(.semibold)
                            .foregroundStyle(CeisiumTheme.link)
                    }
                    .font(.system(size: 11.5))
                }
                .buttonStyle(.plain)
            }
        }
        .padding(.horizontal, 18)
        .padding(.vertical, 9)
        .background(CeisiumTheme.card)
    }

    private func loadCatalog(forceRefresh: Bool = false) async {
        if let cached = store.catalogService.loadCachedCatalog() {
            catalog = cached
            catalogError = nil
            performSearch(for: query, category: selectedCategory, immediateRemote: false)
        } else {
            isLoadingCatalog = true
        }

        do {
            let fresh = try await store.catalogService.fetchCatalog(forceRefresh: forceRefresh)
            catalog = fresh
            catalogError = nil
            isLoadingCatalog = false
            performSearch(for: query, category: selectedCategory, immediateRemote: false)
        } catch {
            isLoadingCatalog = false
            if catalog == nil {
                catalogError = error.localizedDescription
                statusText = "Offline — paste a Hubble ID or try again"
            }
        }
    }

    private func performSearch(for rawQuery: String, category: String?, immediateRemote: Bool) {
        remoteSearchTask?.cancel()

        let trimmed = rawQuery.trimmingCharacters(in: .whitespacesAndNewlines)
        let allItems = catalog?.wallpapers ?? []
        let localHits = CatalogService.searchLocally(
            in: allItems,
            query: trimmed,
            category: category,
            limit: 36
        )
        results = localHits

        if trimmed.isEmpty {
            isSearchingRemote = false
            if let cat = category {
                let count = allItems.filter { ($0.categories ?? []).contains { $0.caseInsensitiveCompare(cat) == .orderedSame } }.count
                statusText = "\(cat) · \(count) Hubble observations"
            } else {
                statusText = "\(catalog?.count ?? allItems.count) Hubble observations"
            }
            return
        }

        statusText = "\(localHits.count) quick matches"
        guard trimmed.count >= 2 else {
            isSearchingRemote = false
            return
        }

        remoteSearchTask = Task {
            if !immediateRemote {
                try? await Task.sleep(for: .milliseconds(260))
            }
            guard !Task.isCancelled else { return }

            isSearchingRemote = true
            defer {
                if !Task.isCancelled {
                    isSearchingRemote = false
                }
            }

            do {
                let response = try await store.catalogService.searchRemote(
                    query: trimmed,
                    category: category,
                    limit: 36
                )
                guard !Task.isCancelled else { return }
                if !response.results.isEmpty || localHits.isEmpty {
                    results = response.results
                }
                if response.provider == "ceisium" {
                    let ms = response.latencyMs.map { " · \($0)ms" } ?? ""
                    statusText = "\(results.count) results via Ceisium\(ms)"
                } else {
                    statusText = "\(results.count) results"
                }
            } catch {
                // Keep instant local matches seamlessly when offline or rate-limited.
            }
        }
    }
}

private struct SearchWallpaperTile: View {
    let item: CatalogWallpaper
    let isCurrent: Bool
    let isApplying: Bool
    let onApply: () -> Void

    @State private var isHovering = false

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            RemoteThumbnailImage(url: item.thumbnailURL)
                .aspectRatio(16.0 / 10.0, contentMode: .fit)
                .overlay(alignment: .topLeading) {
                    if isCurrent {
                        Text("On desktop")
                            .font(.system(size: 10.5, weight: .semibold))
                            .foregroundStyle(CeisiumTheme.primaryForeground)
                            .padding(.horizontal, 8)
                            .padding(.vertical, 4)
                            .background(Capsule().fill(Color.black.opacity(0.65)))
                            .padding(8)
                    } else if isApplying {
                        HStack(spacing: 5) {
                            ProgressView()
                                .controlSize(.mini)
                                .tint(CeisiumTheme.primaryForeground)
                            Text("Applying…")
                                .font(.system(size: 10.5, weight: .semibold))
                                .foregroundStyle(CeisiumTheme.primaryForeground)
                        }
                        .padding(.horizontal, 8)
                        .padding(.vertical, 4)
                        .background(Capsule().fill(Color.black.opacity(0.68)))
                        .padding(8)
                    }
                }
                .overlay {
                    if isHovering && !isCurrent && !isApplying {
                        Color.black.opacity(0.36)
                            .overlay {
                                Button(action: onApply) {
                                    Label("Set as Wallpaper", systemImage: "photo.on.rectangle")
                                }
                                .buttonStyle(CeisiumPrimaryButtonStyle())
                            }
                            .transition(.opacity)
                    }
                }
                .clipped()
                .contentShape(Rectangle())
                .onTapGesture(count: 2) {
                    if !isCurrent && !isApplying { onApply() }
                }

            VStack(alignment: .leading, spacing: 3) {
                Text(item.title)
                    .font(.system(size: 12, weight: .medium))
                    .foregroundStyle(CeisiumTheme.foreground)
                    .lineLimit(1)
                    .help(item.title)

                Text(item.metadataLine)
                    .font(.system(size: 10.5))
                    .foregroundStyle(CeisiumTheme.mutedForeground)
                    .monospacedDigit()
                    .lineLimit(1)
            }
            .padding(.horizontal, 10)
            .padding(.vertical, 8)
        }
        .background(CeisiumTheme.card)
        .clipShape(RoundedRectangle(cornerRadius: CeisiumTheme.cardRadius, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: CeisiumTheme.cardRadius, style: .continuous)
                .strokeBorder(isCurrent ? CeisiumTheme.primary : CeisiumTheme.border, lineWidth: isCurrent ? 1.5 : 1)
        )
        .onHover { hovering in
            withAnimation(.easeOut(duration: 0.12)) { isHovering = hovering }
        }
        .contextMenu {
            Button("Set as Wallpaper", action: onApply).disabled(isCurrent || isApplying)
            if let details = item.detailsUrl.flatMap(URL.init(string:)) {
                Link("Open on ESA/Hubble", destination: details)
            }
            if let hubble = item.toHubbleImage() {
                PostOnXLink(image: hubble)
            }
        }
    }
}

private struct RemoteThumbnailImage: View {
    let url: URL?
    @State private var image: NSImage?

    var body: some View {
        CeisiumTheme.secondary
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .overlay {
                if let image {
                    Image(nsImage: image)
                        .resizable()
                        .aspectRatio(contentMode: .fill)
                } else {
                    Image(systemName: "sparkles")
                        .font(.system(size: 16, weight: .light))
                        .foregroundStyle(CeisiumTheme.mutedForeground.opacity(0.5))
                }
            }
            .clipped()
            .task(id: url) {
                guard let url else {
                    image = nil
                    return
                }
                image = await RemoteThumbnailCache.shared.thumbnail(for: url)
            }
    }
}

@MainActor
private final class RemoteThumbnailCache {
    static let shared = RemoteThumbnailCache()
    private let cache: NSCache<NSString, NSImage> = {
        let c = NSCache<NSString, NSImage>()
        c.countLimit = 250
        return c
    }()

    func thumbnail(for url: URL) async -> NSImage? {
        let key = url.absoluteString as NSString
        if let cached = cache.object(forKey: key) {
            return cached
        }
        var request = URLRequest(url: url)
        request.cachePolicy = .returnCacheDataElseLoad
        request.timeoutInterval = 15

        guard let (data, response) = try? await URLSession.shared.data(for: request),
              let http = response as? HTTPURLResponse,
              (200..<300).contains(http.statusCode) else {
            return nil
        }

        let decoded = await Task.detached(priority: .utility) { () -> NSImage? in
            guard let source = CGImageSourceCreateWithData(data as CFData, nil) else {
                return NSImage(data: data)
            }
            let options: [CFString: Any] = [
                kCGImageSourceCreateThumbnailFromImageAlways: true,
                kCGImageSourceCreateThumbnailWithTransform: true,
                kCGImageSourceShouldCacheImmediately: true,
                kCGImageSourceThumbnailMaxPixelSize: 480
            ]
            if let cg = CGImageSourceCreateThumbnailAtIndex(source, 0, options as CFDictionary) {
                return NSImage(cgImage: cg, size: NSSize(width: cg.width, height: cg.height))
            }
            return NSImage(data: data)
        }.value

        if let decoded {
            cache.setObject(decoded, forKey: key)
        }
        return decoded
    }
}
