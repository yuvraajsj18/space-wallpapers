import SpaceWallpapersCore
import SwiftUI

struct SettingsCard: View {
    let store: WallpaperStore
    var onRefineTaste: (() -> Void)? = nil

    private var frequencyBinding: Binding<ChangeFrequency> {
        Binding(
            get: { store.settings.frequency },
            set: { store.updateFrequency($0) }
        )
    }

    private var displayScopeBinding: Binding<DisplayScope> {
        Binding(
            get: { store.settings.displayScope },
            set: { store.updateDisplayScope($0) }
        )
    }

    var body: some View {
        VStack(spacing: 0) {
            HStack {
                VStack(alignment: .leading, spacing: 2) {
                    Text("Change wallpaper")
                        .font(.system(size: 13, weight: .medium))
                        .foregroundStyle(CeisiumTheme.cinemaForeground)
                    Text("Auto-rotation interval")
                        .font(.system(size: 11))
                        .foregroundStyle(CeisiumTheme.cinemaMuted)
                }

                Spacer(minLength: 12)

                Picker("Change wallpaper", selection: frequencyBinding) {
                    ForEach(ChangeFrequency.allCases) { option in
                        Text(option.displayName).tag(option)
                    }
                }
                .labelsHidden()
                .pickerStyle(.menu)
                .tint(CeisiumTheme.copperGlow)
                .frame(width: 146)
            }
            .padding(.horizontal, 14)
            .padding(.vertical, 11)

            Divider()
                .overlay(CeisiumTheme.cinemaBorder)
                .padding(.horizontal, 14)

            HStack {
                VStack(alignment: .leading, spacing: 2) {
                    Text("Displays")
                        .font(.system(size: 13, weight: .medium))
                        .foregroundStyle(CeisiumTheme.cinemaForeground)
                    Text("Where the wallpaper is applied")
                        .font(.system(size: 11))
                        .foregroundStyle(CeisiumTheme.cinemaMuted)
                }

                Spacer(minLength: 12)

                Picker("Displays", selection: displayScopeBinding) {
                    ForEach(DisplayScope.allCases) { scope in
                        Text(scope.displayName).tag(scope)
                    }
                }
                .labelsHidden()
                .pickerStyle(.menu)
                .tint(CeisiumTheme.copperGlow)
                .frame(width: 146)
            }
            .padding(.horizontal, 14)
            .padding(.vertical, 11)

            if store.settings.frequency != .manual {
                Divider()
                    .overlay(CeisiumTheme.cinemaBorder)
                    .padding(.horizontal, 14)

                HStack {
                    VStack(alignment: .leading, spacing: 2) {
                        Text("Auto-rotation")
                            .font(.system(size: 13, weight: .medium))
                            .foregroundStyle(CeisiumTheme.cinemaForeground)
                        Text(store.settings.isPaused ? "Paused until you resume" : "75% tailored to your taste · 25% discovery")
                            .font(.system(size: 11))
                            .foregroundStyle(CeisiumTheme.cinemaMuted)
                    }

                    Spacer(minLength: 12)

                    Button {
                        store.togglePaused()
                    } label: {
                        Label(
                            store.settings.isPaused ? "Resume" : "Pause",
                            systemImage: store.settings.isPaused ? "play.fill" : "pause.fill"
                        )
                        .font(.system(size: 12, weight: .medium))
                    }
                    .buttonStyle(CeisiumSecondaryButtonStyle())
                }
                .padding(.horizontal, 14)
                .padding(.vertical, 11)
            }

            if let onRefineTaste {
                Divider()
                    .overlay(CeisiumTheme.cinemaBorder)
                    .padding(.horizontal, 14)

                Button(action: onRefineTaste) {
                    HStack {
                        VStack(alignment: .leading, spacing: 2) {
                            Text("Refine your taste")
                                .font(.system(size: 13, weight: .medium))
                                .foregroundStyle(CeisiumTheme.cinemaForeground)
                            Text("Pick 3 wallpapers to tune recommendations")
                                .font(.system(size: 11))
                                .foregroundStyle(CeisiumTheme.cinemaMuted)
                        }
                        Spacer()
                        Image(systemName: "chevron.right")
                            .font(.system(size: 11, weight: .semibold))
                            .foregroundStyle(CeisiumTheme.cinemaMuted)
                    }
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .padding(.horizontal, 14)
                .padding(.vertical, 11)
            }
        }
        .background(CeisiumTheme.cinemaSurface)
        .clipShape(RoundedRectangle(cornerRadius: CeisiumTheme.cardRadius, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: CeisiumTheme.cardRadius, style: .continuous)
                .strokeBorder(CeisiumTheme.cinemaBorder, lineWidth: 1)
        )
    }
}
