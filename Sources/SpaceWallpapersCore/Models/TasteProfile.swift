import Foundation

public enum TasteSignalKind: String, Codable, Equatable, Hashable, Sendable {
    case onboardingPick
    case favoriteAdded
    case download
    case explicitPick
    case favoriteApplied
    case kept
    case quickSkip
    case favoriteRemoved

    public var weight: Double {
        switch self {
        case .onboardingPick: return 3.5
        case .favoriteAdded: return 3.0
        case .download: return 2.5
        case .explicitPick: return 2.2
        case .favoriteApplied: return 1.8
        case .kept: return 0.7
        case .quickSkip: return -1.4
        case .favoriteRemoved: return -2.0
        }
    }
}

public struct TasteFeatures: Codable, Equatable, Hashable, Sendable {
    public let categories: [String]
    public let objectType: String?
    public let constellation: String?
    public let tokens: [String]

    public init(
        categories: [String] = [],
        objectType: String? = nil,
        constellation: String? = nil,
        tokens: [String] = []
    ) {
        self.categories = categories
        self.objectType = objectType
        self.constellation = constellation
        self.tokens = tokens
    }

    public var isEmpty: Bool {
        categories.isEmpty && objectType == nil && constellation == nil && tokens.isEmpty
    }

    public static func extract(from item: CatalogWallpaper) -> TasteFeatures {
        let categories = normalizeList(item.categories ?? [])
        let objectType = normalizeSingle(item.objectType)
        let constellation = normalizeSingle(item.constellation)
        var textParts = [item.title]
        if let desc = item.description { textParts.append(desc) }
        if let objs = item.objects { textParts.append(objs.joined(separator: " ")) }
        if let ot = item.objectType { textParts.append(ot) }
        let tokens = extractTokens(from: textParts.joined(separator: " "))
        return TasteFeatures(
            categories: categories,
            objectType: objectType,
            constellation: constellation,
            tokens: tokens
        )
    }

    public static func extract(from image: HubbleImage, catalogItem: CatalogWallpaper? = nil) -> TasteFeatures {
        if let catalogItem {
            return extract(from: catalogItem)
        }
        let categories = normalizeList(image.categories ?? [])
        let objectType = normalizeSingle(image.objectType)
        let constellation = normalizeSingle(image.constellation)
        var textParts = [image.title]
        if let summary = image.summary { textParts.append(summary) }
        if let objs = image.objects { textParts.append(objs.joined(separator: " ")) }
        if let ot = image.objectType { textParts.append(ot) }
        let tokens = extractTokens(from: textParts.joined(separator: " "))
        return TasteFeatures(
            categories: categories,
            objectType: objectType,
            constellation: constellation,
            tokens: tokens
        )
    }

    private static func normalizeSingle(_ raw: String?) -> String? {
        guard let raw else { return nil }
        let cleaned = raw.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        return cleaned.isEmpty ? nil : cleaned
    }

    private static func normalizeList(_ raw: [String]) -> [String] {
        var result: [String] = []
        for item in raw {
            let cleaned = item.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
            if !cleaned.isEmpty && !result.contains(cleaned) {
                result.append(cleaned)
            }
        }
        return result
    }

    private static let meaningfulTerms: Set<String> = [
        "nebula", "nebulae", "galaxy", "galaxies", "spiral", "barred", "elliptical",
        "lenticular", "irregular", "interacting", "merging", "merger", "collision",
        "starburst", "cluster", "globular", "open", "planetary", "emission", "reflection",
        "dark", "pillars", "supernova", "remnant", "pulsar", "quasar", "lensing",
        "gravitational", "deep", "field", "ultra", "extreme", "ring", "ringed",
        "dust", "gas", "cloud", "clouds", "jet", "jets", "outflow", "shock",
        "star-forming", "nursery", "birth", "dwarf", "giant", "massive", "binary",
        "halo", "core", "disk", "disc", "arm", "arms", "filament", "filaments",
        "bubble", "veil", "lagoon", "carina", "orion", "crab", "eagle", "whirlpool",
        "sombrero", "andromeda", "triangulum", "antennae", "tarantula", "helix",
        "butterfly", "hourglass", "cat", "rosette", "horsehead", "saturn", "jupiter",
        "mars", "uranus", "neptune", "planet", "planetary", "comet", "aurora",
        "eclipse", "ring", "rings", "moon", "infrared", "ultraviolet", "visible",
        "panoramic", "mosaic", "cosmic", "rose", "crown", "eye", "bridge"
    ]

    static func extractTokens(from text: String) -> [String] {
        let lower = text.lowercased()
        let rawTokens = lower.components(separatedBy: CharacterSet.alphanumerics.union(CharacterSet(charactersIn: "-")).inverted)
        var seen = Set<String>()
        var result: [String] = []
        for token in rawTokens where token.count >= 3 {
            let canonical: String
            switch token {
            case "nebulae": canonical = "nebula"
            case "galaxies": canonical = "galaxy"
            case "clusters": canonical = "cluster"
            case "clouds": canonical = "cloud"
            case "jets": canonical = "jet"
            case "filaments": canonical = "filament"
            case "rings": canonical = "ring"
            case "arms": canonical = "arm"
            default: canonical = token
            }
            if meaningfulTerms.contains(token) || meaningfulTerms.contains(canonical) {
                if seen.insert(canonical).inserted {
                    result.append(canonical)
                }
            }
        }
        return Array(result.prefix(16))
    }
}

public struct TasteEvent: Codable, Equatable, Hashable, Sendable {
    public let id: String
    public let kind: TasteSignalKind
    public let timestamp: Date
    public let features: TasteFeatures

    public init(id: String, kind: TasteSignalKind, timestamp: Date, features: TasteFeatures) {
        self.id = id
        self.kind = kind
        self.timestamp = timestamp
        self.features = features
    }
}

public struct TasteSelectionResult: Equatable, Sendable {
    public let wallpaper: CatalogWallpaper
    public let isExploration: Bool
    public let score: Double
}

public struct TasteProfile: Codable, Equatable, Sendable {
    public static let minimumOnboardingPicks = 3
    public static let maxStoredEvents = 160

    public var hasCompletedOnboarding: Bool
    public var onboardingSeedIDs: [String]
    public var rotationCounter: Int
    public var events: [TasteEvent]

    public init(
        hasCompletedOnboarding: Bool = false,
        onboardingSeedIDs: [String] = [],
        rotationCounter: Int = 0,
        events: [TasteEvent] = []
    ) {
        self.hasCompletedOnboarding = hasCompletedOnboarding
        self.onboardingSeedIDs = onboardingSeedIDs
        self.rotationCounter = rotationCounter
        self.events = events
    }

    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        self.hasCompletedOnboarding = try container.decodeIfPresent(Bool.self, forKey: .hasCompletedOnboarding) ?? false
        self.onboardingSeedIDs = try container.decodeIfPresent([String].self, forKey: .onboardingSeedIDs) ?? []
        self.rotationCounter = try container.decodeIfPresent(Int.self, forKey: .rotationCounter) ?? 0
        self.events = try container.decodeIfPresent([TasteEvent].self, forKey: .events) ?? []
    }

    public var hasSignals: Bool {
        !events.isEmpty
    }

    public mutating func record(
        imageID: String,
        kind: TasteSignalKind,
        features: TasteFeatures,
        at date: Date
    ) {
        guard !features.isEmpty else { return }
        events.append(TasteEvent(id: imageID, kind: kind, timestamp: date, features: features))
        if events.count > Self.maxStoredEvents {
            events.removeFirst(events.count - Self.maxStoredEvents)
        }
    }

    public mutating func completeOnboarding(with picks: [CatalogWallpaper], at date: Date) {
        hasCompletedOnboarding = true
        onboardingSeedIDs = picks.map(\.id)
        for item in picks {
            record(
                imageID: item.id,
                kind: .onboardingPick,
                features: TasteFeatures.extract(from: item),
                at: date
            )
        }
    }

    public mutating func skipOnboarding() {
        hasCompletedOnboarding = true
    }

    /// Computes category, objectType, constellation, and token weights with gentle recency decay.
    public func featureWeights(now: Date) -> (
        categories: [String: Double],
        objectTypes: [String: Double],
        constellations: [String: Double],
        tokens: [String: Double],
        dislikedIDs: Set<String>
    ) {
        var categories: [String: Double] = [:]
        var objectTypes: [String: Double] = [:]
        var constellations: [String: Double] = [:]
        var tokens: [String: Double] = [:]
        var idScores: [String: Double] = [:]

        let total = events.count
        for (index, event) in events.enumerated() {
            let ageDays = max(0, now.timeIntervalSince(event.timestamp) / 86_400.0)
            let timeDecay = pow(0.5, ageDays / 45.0)
            let rankFromNewest = max(0, total - 1 - index)
            let orderDecay = pow(0.985, Double(rankFromNewest))
            let effectiveWeight = event.kind.weight * timeDecay * orderDecay

            idScores[event.id, default: 0] += event.kind.weight

            for cat in event.features.categories {
                categories[cat, default: 0] += effectiveWeight
            }
            if let ot = event.features.objectType {
                objectTypes[ot, default: 0] += effectiveWeight
            }
            if let constellation = event.features.constellation {
                constellations[constellation, default: 0] += effectiveWeight
            }
            for token in event.features.tokens {
                tokens[token, default: 0] += effectiveWeight
            }
        }

        let dislikedIDs = Set(idScores.compactMap { $0.value < -0.5 ? $0.key : nil })
        return (categories, objectTypes, constellations, tokens, dislikedIDs)
    }

    public func score(for features: TasteFeatures, now: Date) -> Double {
        guard !events.isEmpty, !features.isEmpty else { return 0 }
        let weights = featureWeights(now: now)
        return Self.computeScore(features: features, weights: weights)
    }

    private static func computeScore(
        features: TasteFeatures,
        weights: (
            categories: [String: Double],
            objectTypes: [String: Double],
            constellations: [String: Double],
            tokens: [String: Double],
            dislikedIDs: Set<String>
        )
    ) -> Double {
        var score = 0.0

        if !features.categories.isEmpty {
            let catSum = features.categories.reduce(0.0) { $0 + (weights.categories[$1] ?? 0.0) }
            score += (catSum / Double(features.categories.count)) * 1.15
        }
        if let ot = features.objectType, let w = weights.objectTypes[ot] {
            score += w * 1.25
        }
        if let c = features.constellation, let w = weights.constellations[c] {
            score += w * 0.45
        }
        if !features.tokens.isEmpty {
            let tokenSum = features.tokens.reduce(0.0) { $0 + (weights.tokens[$1] ?? 0.0) }
            score += (tokenSum / sqrt(Double(features.tokens.count))) * 0.55
        }
        return score
    }

    /// Maps a positive affinity score into a Netflix-like 72–99% match value.
    public func matchPercentage(for features: TasteFeatures, now: Date) -> Int? {
        guard !events.isEmpty else { return nil }
        let raw = score(for: features, now: now)
        guard raw > 0.35 else { return nil }
        // Smoothly compress affinity into [72, 99]
        let normalized = 1.0 - exp(-raw / 5.5)
        let pct = Int((72.0 + normalized * 27.0).rounded())
        return min(99, max(72, pct))
    }

    public func topPreferredCategory(now: Date) -> String? {
        guard !events.isEmpty else { return nil }
        let weights = featureWeights(now: now)
        guard let best = weights.categories.max(by: { $0.value < $1.value }), best.value > 0.8 else {
            return nil
        }
        return best.key
    }

    /// Whether the next rotation draw should be an exploration pick (~25%, every 4th slot).
    public var nextDrawIsExploration: Bool {
        (rotationCounter % 4) == 3
    }

    /// Picks the next wallpaper from unseen catalog candidates using a strict 75% personalized / 25% exploration cadence.
    public mutating func selectNextCandidate(
        from unseen: [CatalogWallpaper],
        targetDisplayAspect: Double,
        recentPrimaryCategories: [String] = [],
        shuffle: Bool = true,
        now: Date
    ) -> TasteSelectionResult? {
        guard !unseen.isEmpty else { return nil }

        let isExplorationTurn = nextDrawIsExploration
        rotationCounter += 1

        let weights = featureWeights(now: now)
        let preferredHighRes = unseen.filter { item in
            let w = item.width ?? 0
            let h = item.height ?? 0
            guard w > 0, h > 0 else { return true }
            let img = HubbleImage(
                id: item.id,
                title: item.title,
                credit: item.credit,
                dateCaptured: item.year,
                imageURL: URL(string: "https://esahubble.org")!,
                detailsURL: URL(string: "https://esahubble.org")!,
                width: w,
                height: h
            )
            return img.isHighResolutionPriority(forDisplayAspect: targetDisplayAspect)
        }
        let candidatePool = preferredHighRes.isEmpty ? unseen : preferredHighRes

        let lastTwoCategories = Array(recentPrimaryCategories.suffix(2)).map { $0.lowercased() }
        let repeatedCategory = (lastTwoCategories.count == 2 && lastTwoCategories[0] == lastTwoCategories[1])
            ? lastTwoCategories[0]
            : nil

        let scored: [(item: CatalogWallpaper, score: Double, primaryCategory: String?)] = candidatePool.map { item in
            let features = TasteFeatures.extract(from: item)
            var s = Self.computeScore(features: features, weights: weights)
            if weights.dislikedIDs.contains(item.id) {
                s -= 6.0
            }
            let primaryCat = features.categories.first
            if let repeatedCategory, primaryCat == repeatedCategory {
                s -= 1.5
            }
            return (item, s, primaryCat)
        }

        if isExplorationTurn {
            // 25% exploration: deliberately pick outside the user's dominant top category / top-scoring cluster,
            // while still avoiding strongly disliked items.
            let topCat = weights.categories.max(by: { $0.value < $1.value })?.key
            let nonDisliked = scored.filter { !weights.dislikedIDs.contains($0.item.id) }
            let base = nonDisliked.isEmpty ? scored : nonDisliked

            let diverse = base.filter { entry in
                if let topCat, entry.primaryCategory == topCat { return false }
                return true
            }
            let sortedByLowAffinity = (diverse.isEmpty ? base : diverse).sorted { lhs, rhs in
                // Prefer neutral-to-mildly-unexplored (near 0) rather than strongly negative
                abs(lhs.score) < abs(rhs.score)
            }

            let bandCount = min(sortedByLowAffinity.count, 16)
            let chosen = shuffle
                ? sortedByLowAffinity[0..<bandCount].randomElement()!
                : sortedByLowAffinity[0]
            return TasteSelectionResult(wallpaper: chosen.item, isExploration: true, score: chosen.score)
        } else {
            // 75% personalized: pick from the top affinity band with gentle variety shuffling.
            let sortedDesc = scored.sorted { lhs, rhs in
                if abs(lhs.score - rhs.score) > 0.001 {
                    return lhs.score > rhs.score
                }
                let lp = (lhs.item.width ?? 0) * (lhs.item.height ?? 0)
                let rp = (rhs.item.width ?? 0) * (rhs.item.height ?? 0)
                return lp > rp
            }
            let bandCount = min(sortedDesc.count, 8)
            let chosen = shuffle
                ? sortedDesc[0..<bandCount].randomElement()!
                : sortedDesc[0]
            return TasteSelectionResult(wallpaper: chosen.item, isExploration: false, score: chosen.score)
        }
    }

    /// Re-ranks fallback archive candidates (when catalog.json is unavailable) using the same 75/25 personalized/exploration split.
    public func rankArchiveCandidates(
        _ unseen: [HubbleImage],
        targetDisplayAspect: Double,
        catalogByID: [String: CatalogWallpaper] = [:],
        shuffle: Bool = true,
        now: Date
    ) -> [HubbleImage] {
        guard !events.isEmpty, unseen.count > 1 else { return unseen }
        let weights = featureWeights(now: now)
        let scored = unseen.map { img -> (image: HubbleImage, score: Double) in
            let features = TasteFeatures.extract(from: img, catalogItem: catalogByID[img.id.lowercased()])
            var s = Self.computeScore(features: features, weights: weights)
            if img.isHighResolutionPriority(forDisplayAspect: targetDisplayAspect) {
                s += 0.5
            }
            if weights.dislikedIDs.contains(img.id) {
                s -= 6.0
            }
            return (img, s)
        }

        let sorted = scored.sorted { $0.score > $1.score }
        let splitIndex = max(1, (sorted.count * 3) / 4)
        var personalized = Array(sorted[..<splitIndex].map(\.image))
        var exploration = Array(sorted[splitIndex...].map(\.image))

        if shuffle {
            personalized = Self.shuffleInBands(personalized, bandSize: 4)
            exploration.shuffle()
        }

        // Interleave 3 personalized : 1 exploration (75% / 25%)
        var result: [HubbleImage] = []
        result.reserveCapacity(unseen.count)
        var pIdx = 0
        var eIdx = 0
        var slot = 0
        while pIdx < personalized.count || eIdx < exploration.count {
            let wantExploration = (slot % 4) == 3
            if wantExploration && eIdx < exploration.count {
                result.append(exploration[eIdx])
                eIdx += 1
            } else if pIdx < personalized.count {
                result.append(personalized[pIdx])
                pIdx += 1
            } else if eIdx < exploration.count {
                result.append(exploration[eIdx])
                eIdx += 1
            }
            slot += 1
        }
        return result
    }

    /// Returns ranked personalized recommendations for the "Picked for You" Netflix row.
    public func recommendedRow(
        from catalog: [CatalogWallpaper],
        excluding excludedIDs: Set<String>,
        limit: Int = 12,
        now: Date
    ) -> [CatalogWallpaper] {
        let candidates = catalog.filter { !excludedIDs.contains($0.id) }
        guard !events.isEmpty else {
            return Array(candidates.prefix(limit))
        }
        let weights = featureWeights(now: now)
        let scored = candidates.map { item -> (CatalogWallpaper, Double) in
            let f = TasteFeatures.extract(from: item)
            var s = Self.computeScore(features: f, weights: weights)
            if weights.dislikedIDs.contains(item.id) { s -= 6.0 }
            return (item, s)
        }
        .sorted { lhs, rhs in
            if abs(lhs.1 - rhs.1) > 0.001 { return lhs.1 > rhs.1 }
            return ((lhs.0.width ?? 0) * (lhs.0.height ?? 0)) > ((rhs.0.width ?? 0) * (rhs.0.height ?? 0))
        }
        return Array(scored.prefix(limit).map(\.0))
    }

    /// Returns diverse exploration picks outside the user's top preferred category.
    public func explorationRow(
        from catalog: [CatalogWallpaper],
        excluding excludedIDs: Set<String>,
        limit: Int = 12,
        now: Date
    ) -> [CatalogWallpaper] {
        let weights = featureWeights(now: now)
        let topCat = topPreferredCategory(now: now)
        let candidates = catalog.filter { item in
            guard !excludedIDs.contains(item.id) else { return false }
            guard !weights.dislikedIDs.contains(item.id) else { return false }
            if let topCat {
                let cats = (item.categories ?? []).map { $0.lowercased() }
                if cats.contains(topCat) { return false }
            }
            return true
        }
        // Pick evenly across distinct categories so the Explore row feels varied
        var byCategory: [String: [CatalogWallpaper]] = [:]
        var categoryOrder: [String] = []
        for item in candidates {
            let key = item.categories?.first ?? "Cosmic"
            if byCategory[key] == nil { categoryOrder.append(key) }
            byCategory[key, default: []].append(item)
        }
        var result: [CatalogWallpaper] = []
        var round = 0
        while result.count < limit {
            var addedAny = false
            for cat in categoryOrder {
                if let list = byCategory[cat], round < list.count {
                    result.append(list[round])
                    addedAny = true
                    if result.count >= limit { break }
                }
            }
            if !addedAny { break }
            round += 1
        }
        return result
    }

    private static func shuffleInBands<T>(_ items: [T], bandSize: Int) -> [T] {
        guard items.count > 1 else { return items }
        var out: [T] = []
        out.reserveCapacity(items.count)
        var i = 0
        while i < items.count {
            let end = min(i + bandSize, items.count)
            out.append(contentsOf: items[i..<end].shuffled())
            i = end
        }
        return out
    }
}

/// Curated diverse deck of 12 verified iconic pure-Hubble observations for Netflix-style cold-start onboarding.
public enum TasteStarterDeck {
    public static let iconicWallpapers: [CatalogWallpaper] = [
        CatalogWallpaper(
            id: "heic1501a",
            title: "Pillars of Creation in the Eagle Nebula",
            description: "Towering elephant trunks of cool interstellar hydrogen gas and dust inside the Eagle Nebula where newborn stars are emerging.",
            credit: "NASA, ESA/Hubble and the Hubble Heritage Team",
            year: "2015",
            width: 6780,
            height: 7071,
            objects: ["Messier 16", "Eagle Nebula"],
            objectType: "Emission Nebula",
            constellation: "Serpens",
            categories: ["Nebulae"],
            thumbUrl: "https://cdn.esahubble.org/archives/images/thumb300y/heic1501a.jpg",
            src: "https://cdn.esahubble.org/archives/images/wallpaper5/heic1501a.jpg",
            imageUrl: "https://cdn.esahubble.org/archives/images/large/heic1501a.jpg",
            fallbackImageUrl: "https://cdn.esahubble.org/archives/images/wallpaper5/heic1501a.jpg",
            fullUrl: "https://cdn.esahubble.org/archives/images/large/heic1501a.jpg",
            detailsUrl: "https://esahubble.org/images/heic1501a/"
        ),
        CatalogWallpaper(
            id: "heic0506a",
            title: "The Whirlpool Galaxy (M51) and Companion",
            description: "Graceful, winding spiral arms lined with pink star-forming regions and dark dust lanes sweeping around a luminous yellowish core.",
            credit: "NASA, ESA, S. Beckwith (STScI), and The Hubble Heritage Team (STScI/AURA)",
            year: "2005",
            width: 4000,
            height: 2776,
            objects: ["Messier 51", "NGC 5194"],
            objectType: "Spiral Galaxy",
            constellation: "Canes Venatici",
            categories: ["Galaxies"],
            thumbUrl: "https://cdn.esahubble.org/archives/images/thumb300y/heic0506a.jpg",
            src: "https://cdn.esahubble.org/archives/images/wallpaper5/heic0506a.jpg",
            imageUrl: "https://cdn.esahubble.org/archives/images/publicationjpg/heic0506a.jpg",
            fallbackImageUrl: "https://cdn.esahubble.org/archives/images/wallpaper5/heic0506a.jpg",
            fullUrl: "https://cdn.esahubble.org/archives/images/publicationjpg/heic0506a.jpg",
            detailsUrl: "https://esahubble.org/images/heic0506a/"
        ),
        CatalogWallpaper(
            id: "heic0707a",
            title: "Star Birth in the Extreme — Carina Nebula",
            description: "A 50-light-year-wide panoramic view of tempestuous star birth and sculpted dust pillars in the Carina Nebula.",
            credit: "NASA, ESA, N. Smith (UC Berkeley) and The Hubble Heritage Team",
            year: "2007",
            width: 8000,
            height: 3900,
            objects: ["Carina Nebula", "NGC 3372"],
            objectType: "Star-Forming Nebula",
            constellation: "Carina",
            categories: ["Nebulae"],
            thumbUrl: "https://cdn.esahubble.org/archives/images/thumb300y/heic0707a.jpg",
            src: "https://cdn.esahubble.org/archives/images/wallpaper5/heic0707a.jpg",
            imageUrl: "https://cdn.esahubble.org/archives/images/large/heic0707a.jpg",
            fallbackImageUrl: "https://cdn.esahubble.org/archives/images/wallpaper5/heic0707a.jpg",
            fullUrl: "https://cdn.esahubble.org/archives/images/large/heic0707a.jpg",
            detailsUrl: "https://esahubble.org/images/heic0707a/"
        ),
        CatalogWallpaper(
            id: "heic0604a",
            title: "The Magnificent Starburst Galaxy Messier 82",
            description: "A glowing cigar-shaped starburst galaxy blasting plumes of glowing hydrogen filaments out of its blazing core.",
            credit: "NASA, ESA and the Hubble Heritage Team (STScI/AURA)",
            year: "2006",
            width: 9500,
            height: 7400,
            objects: ["Messier 82", "NGC 3034"],
            objectType: "Starburst Galaxy",
            constellation: "Ursa Major",
            categories: ["Galaxies"],
            thumbUrl: "https://cdn.esahubble.org/archives/images/thumb300y/heic0604a.jpg",
            src: "https://cdn.esahubble.org/archives/images/wallpaper5/heic0604a.jpg",
            imageUrl: "https://cdn.esahubble.org/archives/images/large/heic0604a.jpg",
            fallbackImageUrl: "https://cdn.esahubble.org/archives/images/wallpaper5/heic0604a.jpg",
            fullUrl: "https://cdn.esahubble.org/archives/images/large/heic0604a.jpg",
            detailsUrl: "https://esahubble.org/images/heic0604a/"
        ),
        CatalogWallpaper(
            id: "heic0515a",
            title: "Most Detailed Image of the Crab Nebula",
            description: "The intricate, expanding filamentary web of a supernova remnant observed by astronomers in 1054 AD, powered by a spinning pulsar.",
            credit: "NASA, ESA, J. Hester and A. Loll (Arizona State University)",
            year: "2005",
            width: 3864,
            height: 3864,
            objects: ["Messier 1", "Crab Nebula"],
            objectType: "Supernova Remnant",
            constellation: "Taurus",
            categories: ["Nebulae", "Supernovae"],
            thumbUrl: "https://cdn.esahubble.org/archives/images/thumb300y/heic0515a.jpg",
            src: "https://cdn.esahubble.org/archives/images/wallpaper5/heic0515a.jpg",
            imageUrl: "https://cdn.esahubble.org/archives/images/large/heic0515a.jpg",
            fallbackImageUrl: "https://cdn.esahubble.org/archives/images/wallpaper5/heic0515a.jpg",
            fullUrl: "https://cdn.esahubble.org/archives/images/large/heic0515a.jpg",
            detailsUrl: "https://esahubble.org/images/heic0515a/"
        ),
        CatalogWallpaper(
            id: "heic1107a",
            title: "A Rose Made of Galaxies — Arp 273",
            description: "A dramatic pair of interacting galaxies gravitationally distorted into the shape of a cosmic rose 300 million light-years away.",
            credit: "NASA, ESA and the Hubble Heritage Team (STScI/AURA)",
            year: "2011",
            width: 4000,
            height: 3770,
            objects: ["Arp 273", "UGC 1810"],
            objectType: "Interacting Galaxies",
            constellation: "Andromeda",
            categories: ["Galaxies"],
            thumbUrl: "https://cdn.esahubble.org/archives/images/thumb300y/heic1107a.jpg",
            src: "https://cdn.esahubble.org/archives/images/wallpaper5/heic1107a.jpg",
            imageUrl: "https://cdn.esahubble.org/archives/images/large/heic1107a.jpg",
            fallbackImageUrl: "https://cdn.esahubble.org/archives/images/wallpaper5/heic1107a.jpg",
            fullUrl: "https://cdn.esahubble.org/archives/images/large/heic1107a.jpg",
            detailsUrl: "https://esahubble.org/images/heic1107a/"
        ),
        CatalogWallpaper(
            id: "heic0601a",
            title: "Hubble's Sharpest View of the Orion Nebula",
            description: "A vivid tapestry of more than 3,000 stars glowing inside the nearest massive star-forming region to Earth.",
            credit: "NASA, ESA, M. Robberto (STScI/ESA) and the Hubble Orion Treasury Team",
            year: "2006",
            width: 4000,
            height: 4000,
            objects: ["Messier 42", "Orion Nebula"],
            objectType: "Diffuse Nebula",
            constellation: "Orion",
            categories: ["Nebulae", "Star Clusters"],
            thumbUrl: "https://cdn.esahubble.org/archives/images/thumb300y/heic0601a.jpg",
            src: "https://cdn.esahubble.org/archives/images/wallpaper5/heic0601a.jpg",
            imageUrl: "https://cdn.esahubble.org/archives/images/publicationjpg/heic0601a.jpg",
            fallbackImageUrl: "https://cdn.esahubble.org/archives/images/wallpaper5/heic0601a.jpg",
            fullUrl: "https://cdn.esahubble.org/archives/images/publicationjpg/heic0601a.jpg",
            detailsUrl: "https://esahubble.org/images/heic0601a/"
        ),
        CatalogWallpaper(
            id: "heic0706a",
            title: "Barred Spiral Galaxy NGC 1672",
            description: "Sweeping arms studded with bright blue star clusters and glowing red ionized hydrogen curving from a bold central stellar bar.",
            credit: "NASA, ESA, and The Hubble Heritage Team (STScI/AURA)",
            year: "2007",
            width: 5302,
            height: 3805,
            objects: ["NGC 1672"],
            objectType: "Barred Spiral Galaxy",
            constellation: "Dorado",
            categories: ["Galaxies"],
            thumbUrl: "https://cdn.esahubble.org/archives/images/thumb300y/heic0706a.jpg",
            src: "https://cdn.esahubble.org/archives/images/wallpaper5/heic0706a.jpg",
            imageUrl: "https://cdn.esahubble.org/archives/images/large/heic0706a.jpg",
            fallbackImageUrl: "https://cdn.esahubble.org/archives/images/wallpaper5/heic0706a.jpg",
            fullUrl: "https://cdn.esahubble.org/archives/images/large/heic0706a.jpg",
            detailsUrl: "https://esahubble.org/images/heic0706a/"
        ),
        CatalogWallpaper(
            id: "opo0328a",
            title: "The Majestic Sombrero Galaxy (M104)",
            description: "A brilliant white bulbous core encircled by a razor-sharp, symmetrically sculpted dark dust lane seen nearly edge-on.",
            credit: "NASA/ESA and The Hubble Heritage Team (STScI/AURA)",
            year: "2003",
            width: 4000,
            height: 2240,
            objects: ["Messier 104", "Sombrero Galaxy"],
            objectType: "Spiral Galaxy",
            constellation: "Virgo",
            categories: ["Galaxies"],
            thumbUrl: "https://cdn.esahubble.org/archives/images/thumb300y/opo0328a.jpg",
            src: "https://cdn.esahubble.org/archives/images/wallpaper5/opo0328a.jpg",
            imageUrl: "https://cdn.esahubble.org/archives/images/publicationjpg/opo0328a.jpg",
            fallbackImageUrl: "https://cdn.esahubble.org/archives/images/wallpaper5/opo0328a.jpg",
            fullUrl: "https://cdn.esahubble.org/archives/images/publicationjpg/opo0328a.jpg",
            detailsUrl: "https://esahubble.org/images/opo0328a/"
        ),
        CatalogWallpaper(
            id: "heic0910h",
            title: "Butterfly Emerges from Stellar Demise (NGC 6302)",
            description: "Wing-like lobes of scorching gas heated above 20,000 °C tearing outward from a dying star hidden inside a dense torus of dust.",
            credit: "NASA, ESA and the Hubble SM4 ERO Team",
            year: "2009",
            width: 4000,
            height: 3655,
            objects: ["NGC 6302", "Butterfly Nebula"],
            objectType: "Planetary Nebula",
            constellation: "Scorpius",
            categories: ["Nebulae", "Stars"],
            thumbUrl: "https://cdn.esahubble.org/archives/images/thumb300y/heic0910h.jpg",
            src: "https://cdn.esahubble.org/archives/images/wallpaper5/heic0910h.jpg",
            imageUrl: "https://cdn.esahubble.org/archives/images/large/heic0910h.jpg",
            fallbackImageUrl: "https://cdn.esahubble.org/archives/images/wallpaper5/heic0910h.jpg",
            fullUrl: "https://cdn.esahubble.org/archives/images/large/heic0910h.jpg",
            detailsUrl: "https://esahubble.org/images/heic0910h/"
        ),
        CatalogWallpaper(
            id: "heic1608a",
            title: "The Bubble Nebula (NGC 7635)",
            description: "An enormous 7-light-year-wide glowing shell carved into surrounding molecular clouds by fierce stellar winds from a super-hot massive star.",
            credit: "NASA, ESA, Hubble Heritage Team",
            year: "2016",
            width: 4000,
            height: 3920,
            objects: ["NGC 7635", "Bubble Nebula"],
            objectType: "Emission Nebula",
            constellation: "Cassiopeia",
            categories: ["Nebulae", "Stars"],
            thumbUrl: "https://cdn.esahubble.org/archives/images/thumb300y/heic1608a.jpg",
            src: "https://cdn.esahubble.org/archives/images/wallpaper5/heic1608a.jpg",
            imageUrl: "https://cdn.esahubble.org/archives/images/large/heic1608a.jpg",
            fallbackImageUrl: "https://cdn.esahubble.org/archives/images/wallpaper5/heic1608a.jpg",
            fullUrl: "https://cdn.esahubble.org/archives/images/large/heic1608a.jpg",
            detailsUrl: "https://esahubble.org/images/heic1608a/"
        ),
        CatalogWallpaper(
            id: "heic0611b",
            title: "Hubble Ultra Deep Field",
            description: "A breathtaking core sample of the cosmos revealing nearly 10,000 galaxies stretching back billions of years into cosmic history.",
            credit: "NASA, ESA, S. Beckwith (STScI) and the HUDF Team",
            year: "2006",
            width: 4000,
            height: 4000,
            objects: ["Hubble Ultra Deep Field"],
            objectType: "Deep Field",
            constellation: "Fornax",
            categories: ["Cosmology", "Galaxies"],
            thumbUrl: "https://cdn.esahubble.org/archives/images/thumb300y/heic0611b.jpg",
            src: "https://cdn.esahubble.org/archives/images/wallpaper5/heic0611b.jpg",
            imageUrl: "https://cdn.esahubble.org/archives/images/large/heic0611b.jpg",
            fallbackImageUrl: "https://cdn.esahubble.org/archives/images/wallpaper5/heic0611b.jpg",
            fullUrl: "https://cdn.esahubble.org/archives/images/large/heic0611b.jpg",
            detailsUrl: "https://esahubble.org/images/heic0611b/"
        )
    ]

    /// Builds a diverse 12-item deck for onboarding, enriching iconic picks with live catalog metadata if available.
    public static func buildDeck(from catalog: WallpaperCatalog?) -> [CatalogWallpaper] {
        guard let catalog, !catalog.wallpapers.isEmpty else {
            return iconicWallpapers
        }
        let byID = Dictionary(uniqueKeysWithValues: catalog.wallpapers.map { ($0.id.lowercased(), $0) })
        return iconicWallpapers.map { starter in
            if let live = byID[starter.id.lowercased()] {
                return live
            }
            return starter
        }
    }
}
