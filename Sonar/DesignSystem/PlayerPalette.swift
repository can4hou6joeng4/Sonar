import SwiftUI

struct PlayerPalette {
    struct HexValues: Equatable, Sendable {
        let surface: String
        let ink: String
        let muted: String
        let queueBackground: String
    }

    let hex: HexValues

    var surface: Color { Color(hex: hex.surface) ?? .clear }
    var ink: Color { Color(hex: hex.ink) ?? .clear }
    var muted: Color { Color(hex: hex.muted) ?? .clear }
    var queueBackground: Color { Color(hex: hex.queueBackground) ?? .clear }

    var controlSurface: Color { surface }
    var onAccent: Color { surface }
    var subtleBorder: Color { ink.opacity(0.08) }
    var progressTrack: Color { ink.opacity(0.12) }
    var topControlBorder: Color { ink.opacity(0.16) }
    var controlBorder: Color { ink.opacity(0.18) }

    init(scheme: M3Scheme) {
        hex = HexValues(
            surface: "#0E0E0E",
            ink: "#F1EEE8",
            muted: "#9A968F",
            queueBackground: "#161616"
        )
    }
}

private struct PlayerPaletteEnvironmentKey: EnvironmentKey {
    static let defaultValue = PlayerPalette(
        scheme: .tonalSpot(seedHex: M3Scheme.fallbackSeedHex, dark: false)
    )
}

extension EnvironmentValues {
    var playerPalette: PlayerPalette {
        get { self[PlayerPaletteEnvironmentKey.self] }
        set { self[PlayerPaletteEnvironmentKey.self] = newValue }
    }
}
