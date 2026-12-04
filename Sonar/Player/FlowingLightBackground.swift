import SwiftUI

/// LOWFREQ 深夜电台舞台底色：暖炭黑 `#161616` 基底，叠加极克制的封面强调色微光。
struct FlowingLightBackground: View {
    let track: Track?

    @Environment(\.artworkService) private var artworkService
    @Environment(SonarThemeState.self) private var themeState
    @Environment(UIPlaybackPreferences.self) private var preferences
    @Environment(\.sonarReduceMotion) private var reduceMotion
    @State private var accentHex = NCMDesignTokens.Palette.dark.accent

    private var activeAccent: Color {
        let hex = preferences.coverAccentEnabled ? accentHex : themeState.selectedPreset.hex
        return Color(hex: hex) ?? Color(hex: NCMDesignTokens.Palette.dark.accent) ?? .orange
    }

    var body: some View {
        ZStack {
            Color(hex: "#161616")
            RadialGradient(
                colors: [activeAccent.opacity(0.14), .clear],
                center: UnitPoint(x: 0.5, y: 0.22),
                startRadius: 20,
                endRadius: 420
            )
        }
        .ignoresSafeArea()
        .animation(
            AppMotion.emphasized(duration: AppMotion.long, reduceMotion: reduceMotion),
            value: accentHex
        )
        .task(id: taskID) {
            let resolved = await resolvedAccentHex()
            guard !Task.isCancelled else { return }
            accentHex = resolved
            themeState.update(accentHex: resolved)
        }
        .accessibilityHidden(true)
    }

    private var taskID: String {
        "\(track?.musicID ?? "none")-\(preferences.coverAccentEnabled)"
    }

    private func resolvedAccentHex() async -> String {
        guard preferences.coverAccentEnabled,
              let track,
              let artworkService,
              let image = try? await artworkService.image(for: track),
              let extracted = ArtworkPalette.accentHex(from: image) else {
            return themeState.selectedPreset.hex
        }
        return extracted
    }
}
