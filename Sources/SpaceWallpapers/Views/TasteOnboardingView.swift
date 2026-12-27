import AppKit
import SpaceWallpapersCore
import SwiftUI

/// Netflix-inspired cold-start taste picker ("Select 3 you like") modeled on Mobbin Netflix onboarding.
struct TasteOnboardingView: View {
    let store: WallpaperStore

    @State private var selectedIDs: [String]

    init(store: WallpaperStore, initialSelectedIDs: [String] = []) {
        self.store = store
        self._selectedIDs = State(initialValue: initialSelectedIDs)
    }

    private var deck: [CatalogWallpaper] {
        store.starterDeck()
    }

    private var remainingNeeded: Int {
        max(0, TasteProfile.minimumOnboardingPicks - selectedIDs.count)
    }

    private var canFinish: Bool {
        selectedIDs.count >= TasteProfile.minimumOnboardingPicks
    }

    private let columns = [
        GridItem(.flexible(), spacing: 12),
        GridItem(.flexible(), spacing: 12),
        GridItem(.flexible(), spacing: 12)
    ]

    var body: some View {
        VStack(spacing: 0) {
            // Top bar (Netflix-style brand left, Skip right)
            HStack {
                HStack(spacing: 9) {
                    if let appIcon = NSApp.applicationIconImage {
                        Image(nsImage: appIcon)
                            .resizable()
                            .interpolation(.high)
                            .aspectRatio(contentMode: .fit)
                            .frame(width: 24, height: 24)
                    }
                    Text("SPACE WALL")
                        .font(.system(size: 13.5, weight: .heavy))
                        .tracking(1.4)
                        .foregroundStyle(CeisiumTheme.copperGlow)
                }

                Spacer()

                Button("Skip for now") {
                    store.skipTasteOnboarding()
                }
                .buttonStyle(.plain)
                .font(.system(size: 12.5, weight: .medium))
                .foregroundStyle(CeisiumTheme.cinemaMuted)
            }
            .padding(.horizontal, 28)
            .padding(.vertical, 16)

            Divider().overlay(CeisiumTheme.cinemaBorder)

            // Main two-column Netflix layout (left prompt column, right selectable poster grid)
            HStack(alignment: .top, spacing: 28) {
                VStack(alignment: .leading, spacing: 14) {
                    Text("PERSONALIZE YOUR SKY")
                        .font(.system(size: 11, weight: .bold))
                        .tracking(1.1)
                        .foregroundStyle(CeisiumTheme.copperGlow)

                    Text("Select 3 you like.")
                        .font(.system(size: 28, weight: .bold))
                        .foregroundStyle(CeisiumTheme.cinemaForeground)
                        .fixedSize(horizontal: false, vertical: true)

                    Text("This helps Space Wall learn the nebulae, galaxies, and deep-space views you love — keeping ~75% tailored to your taste and ~25% fresh cosmic discoveries.")
                        .font(.system(size: 13))
                        .lineSpacing(3)
                        .foregroundStyle(CeisiumTheme.cinemaMuted)
                        .fixedSize(horizontal: false, vertical: true)

                    // Visual progress indicator
                    VStack(alignment: .leading, spacing: 8) {
                        HStack(spacing: 6) {
                            ForEach(0..<TasteProfile.minimumOnboardingPicks, id: \.self) { idx in
                                Capsule()
                                    .fill(idx < selectedIDs.count ? CeisiumTheme.copperGlow : Color.white.opacity(0.14))
                                    .frame(height: 4)
                            }
                        }

                        Text(progressCaption)
                            .font(.system(size: 12, weight: .medium))
                            .foregroundStyle(canFinish ? CeisiumTheme.matchGreen : CeisiumTheme.cinemaMuted)
                            .monospacedDigit()
                    }
                    .padding(.top, 8)

                    Spacer()

                    VStack(alignment: .leading, spacing: 4) {
                        Label("100% private & on-device", systemImage: "lock.shield")
                            .font(.system(size: 11.5, weight: .medium))
                            .foregroundStyle(CeisiumTheme.cinemaMuted)
                        Text("Your taste adapts silently as you favorite, download, or skip wallpapers.")
                            .font(.system(size: 11))
                            .foregroundStyle(CeisiumTheme.cinemaMuted.opacity(0.75))
                            .fixedSize(horizontal: false, vertical: true)
                    }
                    .padding(.bottom, 6)
                }
                .frame(width: 244, alignment: .leading)
                .padding(.top, 6)

                ScrollView {
                    LazyVGrid(columns: columns, spacing: 12) {
                        ForEach(deck) { item in
                            OnboardingWallpaperTile(
                                item: item,
                                isSelected: selectedIDs.contains(item.id),
                                onToggle: { toggleSelection(item.id) }
                            )
                        }
                    }
                    .padding(.vertical, 4)
                    .padding(.trailing, 4)
                }
            }
            .padding(.horizontal, 28)
            .padding(.top, 20)
            .padding(.bottom, 16)

            Divider().overlay(CeisiumTheme.cinemaBorder)

            // Bottom sticky CTA bar (exact Netflix pattern: disabled gray -> vibrant Finished)
            HStack {
                if !selectedIDs.isEmpty {
                    Text("\(selectedIDs.count) selected")
                        .font(.system(size: 12.5, weight: .medium))
                        .foregroundStyle(CeisiumTheme.cinemaMuted)
                        .monospacedDigit()
                }
                Spacer()
                Button {
                    let chosen = selectedIDs.compactMap { id in
                        deck.first(where: { $0.id == id })
                    }
                    store.completeTasteOnboarding(selected: chosen)
                } label: {
                    Text(continueButtonLabel)
                        .font(.system(size: 13.5, weight: .semibold))
                        .frame(minWidth: 180)
                }
                .buttonStyle(CeisiumPrimaryButtonStyle())
                .disabled(!canFinish)
            }
            .padding(.horizontal, 28)
            .padding(.vertical, 14)
            .background(CeisiumTheme.cinemaSurface)
        }
        .background(CeisiumTheme.cinemaBackground)
    }

    private var progressCaption: String {
        if canFinish {
            return "\(selectedIDs.count) chosen · Ready to start"
        }
        return "\(selectedIDs.count) of \(TasteProfile.minimumOnboardingPicks) minimum chosen"
    }

    private var continueButtonLabel: String {
        if canFinish {
            return "Finished"
        }
        if selectedIDs.isEmpty {
            return "Pick 3 to Continue"
        }
        return "Pick \(remainingNeeded) more"
    }

    private func toggleSelection(_ id: String) {
        withAnimation(.spring(response: 0.22, dampingFraction: 0.78)) {
            if let idx = selectedIDs.firstIndex(of: id) {
                selectedIDs.remove(at: idx)
            } else {
                selectedIDs.append(id)
            }
        }
    }
}

private struct OnboardingWallpaperTile: View {
    let item: CatalogWallpaper
    let isSelected: Bool
    let onToggle: () -> Void

    @State private var isHovering = false

    private var objectLabel: String {
        if let firstObj = item.objects?.first, !firstObj.isEmpty {
            return firstObj
        }
        return item.categories?.first ?? "Hubble"
    }

    var body: some View {
        Button(action: onToggle) {
            ZStack(alignment: .bottomLeading) {
                RemoteThumbnailImage(url: item.thumbnailURL, maxPixelSize: 480)
                    .aspectRatio(16.0 / 10.0, contentMode: .fill)

                // Subtle bottom readability gradient
                LinearGradient(
                    colors: [Color.black.opacity(0.0), Color.black.opacity(0.35), Color.black.opacity(0.88)],
                    startPoint: .top,
                    endPoint: .bottom
                )

                // Netflix-style darkened scrim + centered thumbs-up badge positioned cleanly above text
                if isSelected {
                    Color.black.opacity(0.46)
                        .overlay {
                            Image(systemName: "hand.thumbsup.fill")
                                .font(.system(size: 17, weight: .bold))
                                .foregroundStyle(.white)
                                .frame(width: 38, height: 38)
                                .background(Circle().fill(CeisiumTheme.copperGlow))
                                .shadow(color: .black.opacity(0.45), radius: 8, y: 3)
                                .offset(y: -14)
                        }
                        .transition(.opacity.combined(with: .scale(scale: 0.92)))
                }

                // Inline galaxy/object name & title right on tile
                VStack(alignment: .leading, spacing: 2) {
                    Text(objectLabel.uppercased())
                        .font(.system(size: 9.5, weight: .bold))
                        .tracking(0.6)
                        .foregroundStyle(isSelected ? CeisiumTheme.copperGlow : Color.white.opacity(0.76))
                        .lineLimit(1)

                    Text(item.title)
                        .font(.system(size: 11.5, weight: .semibold))
                        .foregroundStyle(.white)
                        .lineLimit(1)
                }
                .padding(.horizontal, 10)
                .padding(.bottom, 8)
            }
            .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: 10, style: .continuous)
                    .strokeBorder(
                        isSelected
                            ? CeisiumTheme.copperGlow
                            : (isHovering ? Color.white.opacity(0.45) : CeisiumTheme.cinemaBorder),
                        lineWidth: isSelected ? 2.5 : 1
                    )
            )
            .scaleEffect(isHovering && !isSelected ? 1.02 : 1.0)
            .animation(.easeOut(duration: 0.14), value: isHovering)
        }
        .buttonStyle(.plain)
        .onHover { isHovering = $0 }
    }
}
