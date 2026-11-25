import SpaceWallpapersCore
import SwiftUI

struct SettingsCard: View {
    let store: WallpaperStore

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
                        .foregroundStyle(CeisiumTheme.foreground)
                    Text("How often to fetch a new Hubble image")
                        .font(.system(size: 11.5))
                        .foregroundStyle(CeisiumTheme.mutedForeground)
                }

                Spacer(minLength: 12)

                Picker("Change wallpaper", selection: frequencyBinding) {
                    ForEach(ChangeFrequency.allCases) { option in
                        Text(option.displayName).tag(option)
                    }
                }
                .labelsHidden()
                .pickerStyle(.menu)
                .tint(CeisiumTheme.primary)
                .frame(width: 152)
            }
            .padding(.horizontal, 14)
            .padding(.vertical, 12)

            Divider()
                .overlay(CeisiumTheme.border)
                .padding(.horizontal, 14)

            HStack {
                VStack(alignment: .leading, spacing: 2) {
                    Text("Displays")
                        .font(.system(size: 13, weight: .medium))
                        .foregroundStyle(CeisiumTheme.foreground)
                    Text("Where the wallpaper is applied")
                        .font(.system(size: 11.5))
                        .foregroundStyle(CeisiumTheme.mutedForeground)
                }

                Spacer(minLength: 12)

                Picker("Displays", selection: displayScopeBinding) {
                    ForEach(DisplayScope.allCases) { scope in
                        Text(scope.displayName).tag(scope)
                    }
                }
                .labelsHidden()
                .pickerStyle(.menu)
                .tint(CeisiumTheme.primary)
                .frame(width: 152)
            }
            .padding(.horizontal, 14)
            .padding(.vertical, 12)
        }
        .background(CeisiumTheme.card)
        .clipShape(RoundedRectangle(cornerRadius: CeisiumTheme.cardRadius, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: CeisiumTheme.cardRadius, style: .continuous)
                .strokeBorder(CeisiumTheme.border, lineWidth: 1)
        )
    }
}
