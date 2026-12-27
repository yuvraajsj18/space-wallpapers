import SpaceWallpapersCore
import SwiftUI

struct SettingsCard: View {
    let store: WallpaperStore
    var inPopover: Bool = false
    var onRefineTaste: (() -> Void)? = nil

    private let controlWidth: CGFloat = 140

    var body: some View {
        VStack(spacing: 0) {
            HStack(alignment: .center, spacing: 12) {
                VStack(alignment: .leading, spacing: 2) {
                    Text("Change wallpaper")
                        .font(.system(size: 13, weight: .medium))
                        .foregroundStyle(CeisiumTheme.cinemaForeground)
                    Text("Auto-rotation interval")
                        .font(.system(size: 11))
                        .foregroundStyle(CeisiumTheme.cinemaMuted)
                }

                Spacer(minLength: 8)

                Menu {
                    ForEach(ChangeFrequency.allCases) { option in
                        Button {
                            store.updateFrequency(option)
                        } label: {
                            if store.settings.frequency == option {
                                Label(option.displayName, systemImage: "checkmark")
                            } else {
                                Text(option.displayName)
                            }
                        }
                    }
                } label: {
                    uniformMenuLabel(store.settings.frequency.displayName)
                }
                .menuStyle(.borderlessButton)
                .menuIndicator(.hidden)
                .frame(width: controlWidth)
            }
            .padding(.horizontal, 14)
            .padding(.vertical, 11)

            Divider()
                .overlay(CeisiumTheme.cinemaBorder)
                .padding(.horizontal, 14)

            HStack(alignment: .center, spacing: 12) {
                VStack(alignment: .leading, spacing: 2) {
                    Text("Displays")
                        .font(.system(size: 13, weight: .medium))
                        .foregroundStyle(CeisiumTheme.cinemaForeground)
                    Text("Where the wallpaper is applied")
                        .font(.system(size: 11))
                        .foregroundStyle(CeisiumTheme.cinemaMuted)
                }

                Spacer(minLength: 8)

                Menu {
                    ForEach(DisplayScope.allCases) { scope in
                        Button {
                            store.updateDisplayScope(scope)
                        } label: {
                            if store.settings.displayScope == scope {
                                Label(scope.displayName, systemImage: "checkmark")
                            } else {
                                Text(scope.displayName)
                            }
                        }
                    }
                } label: {
                    uniformMenuLabel(store.settings.displayScope.displayName)
                }
                .menuStyle(.borderlessButton)
                .menuIndicator(.hidden)
                .frame(width: controlWidth)
            }
            .padding(.horizontal, 14)
            .padding(.vertical, 11)

            if store.settings.frequency != .manual {
                Divider()
                    .overlay(CeisiumTheme.cinemaBorder)
                    .padding(.horizontal, 14)

                HStack(alignment: .center, spacing: 12) {
                    VStack(alignment: .leading, spacing: 2) {
                        Text("Auto-rotation")
                            .font(.system(size: 13, weight: .medium))
                            .foregroundStyle(CeisiumTheme.cinemaForeground)
                        Text(store.settings.isPaused ? "Paused until you resume" : "75% tailored · 25% discovery")
                            .font(.system(size: 11))
                            .foregroundStyle(CeisiumTheme.cinemaMuted)
                    }

                    Spacer(minLength: 8)

                    Button {
                        store.togglePaused()
                    } label: {
                        HStack(spacing: 6) {
                            Image(systemName: store.settings.isPaused ? "play.fill" : "pause.fill")
                                .font(.system(size: 10.5, weight: .semibold))
                            Text(store.settings.isPaused ? "Resume" : "Pause")
                                .font(.system(size: 12, weight: .medium))
                        }
                        .foregroundStyle(CeisiumTheme.cinemaForeground)
                        .frame(width: controlWidth, height: 30)
                        .background(
                            RoundedRectangle(cornerRadius: CeisiumTheme.controlRadius, style: .continuous)
                                .fill(CeisiumTheme.cinemaElevated)
                        )
                        .overlay(
                            RoundedRectangle(cornerRadius: CeisiumTheme.controlRadius, style: .continuous)
                                .strokeBorder(CeisiumTheme.cinemaControlBorder, lineWidth: 1)
                        )
                    }
                    .buttonStyle(.plain)
                }
                .padding(.horizontal, 14)
                .padding(.vertical, 11)
            }

            if let onRefineTaste {
                Divider()
                    .overlay(CeisiumTheme.cinemaBorder)
                    .padding(.horizontal, 14)

                Button(action: onRefineTaste) {
                    HStack(alignment: .center) {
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
        .background(inPopover ? Color.clear : CeisiumTheme.cinemaSurface)
        .clipShape(RoundedRectangle(cornerRadius: inPopover ? 0 : CeisiumTheme.cardRadius, style: .continuous))
        .overlay {
            if !inPopover {
                RoundedRectangle(cornerRadius: CeisiumTheme.cardRadius, style: .continuous)
                    .strokeBorder(CeisiumTheme.cinemaBorder, lineWidth: 1)
            }
        }
    }

    private func uniformMenuLabel(_ title: String) -> some View {
        HStack(spacing: 6) {
            Text(title)
                .font(.system(size: 12, weight: .medium))
                .foregroundStyle(CeisiumTheme.cinemaForeground)
                .lineLimit(1)
            Spacer(minLength: 4)
            Image(systemName: "chevron.up.chevron.down")
                .font(.system(size: 9.5, weight: .semibold))
                .foregroundStyle(CeisiumTheme.cinemaMuted)
        }
        .padding(.horizontal, 10)
        .frame(width: controlWidth, height: 30)
        .background(
            RoundedRectangle(cornerRadius: CeisiumTheme.controlRadius, style: .continuous)
                .fill(CeisiumTheme.cinemaElevated)
        )
        .overlay(
            RoundedRectangle(cornerRadius: CeisiumTheme.controlRadius, style: .continuous)
                .strokeBorder(CeisiumTheme.cinemaControlBorder, lineWidth: 1)
        )
    }
}
