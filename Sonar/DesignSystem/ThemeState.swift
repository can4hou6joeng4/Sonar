import Observation
import SwiftUI

enum AppearanceMode: String, CaseIterable, Identifiable, Sendable {
    case system = "跟随系统"
    case light = "明亮"
    case dark = "深色"

    var id: Self { self }

    var title: String {
        switch self {
        case .system: "跟随系统"
        // 保留旧 rawValue 读取已有偏好，只把界面文案对齐当前原型。
        case .light: "浅色"
        case .dark: "深色"
        }
    }

    var colorScheme: ColorScheme? {
        switch self {
        case .system: nil
        case .light: .light
        case .dark: .dark
        }
    }

    func resolved(using systemColorScheme: ColorScheme) -> ColorScheme {
        colorScheme ?? systemColorScheme
    }
}

enum ThemeSeedPreset: String, CaseIterable, Identifiable, Sendable {
    case blue
    case purple
    case green
    case orange
    case pink
    case teal
    case red
    case indigo
    case amber
    case cyan

    var id: Self { self }
    var name: String {
        switch self {
        case .orange: "晨光琥珀"
        case .amber: "钠灯金"
        case .pink: "夜班粉"
        case .green: "湿沥青青"
        case .red: "运河番茄"
        case .blue: "冷调信号"
        case .purple: "午夜紫"
        case .teal: "深水青"
        case .indigo: "电台靛"
        case .cyan: "雾蓝"
        }
    }

    var hex: String {
        switch self {
        case .orange: "#E8A77A"
        case .amber: "#D9A021"
        case .pink: "#EE9AAB"
        case .green: "#B9C94A"
        case .red: "#E4502F"
        case .blue: "#6FA8DC"
        case .purple: "#B892FF"
        case .teal: "#5FB4A2"
        case .indigo: "#8A95E6"
        case .cyan: "#6EC4D8"
        }
    }
}

enum ThemeSeedSource: String, CaseIterable, Identifiable, Sendable {
    case artwork
    case preset
    case fallback

    var id: Self { self }
}

@MainActor
@Observable
final class SonarThemeState {
    static let fallbackHex = M3Scheme.fallbackSeedHex

    @ObservationIgnored private let defaults: UserDefaults
    @ObservationIgnored private let usesFixedDefaults: Bool
    @ObservationIgnored private static let appearanceKey = "appearanceMode"
    @ObservationIgnored private static let seedSourceKey = "themeSeedSource"
    @ObservationIgnored private static let seedPresetKey = "themeSeedPreset"

    private var storedAppearanceMode: AppearanceMode
    private var storedSeedSource: ThemeSeedSource
    private var storedSelectedPreset: ThemeSeedPreset

    var appearanceMode: AppearanceMode {
        get { storedAppearanceMode }
        set {
            guard !usesFixedDefaults else { return }
            storedAppearanceMode = newValue
            defaults.set(newValue.rawValue, forKey: Self.appearanceKey)
        }
    }

    var seedSource: ThemeSeedSource {
        get { storedSeedSource }
        set {
            guard !usesFixedDefaults else { return }
            storedSeedSource = newValue
            defaults.set(newValue.rawValue, forKey: Self.seedSourceKey)
        }
    }

    var selectedPreset: ThemeSeedPreset {
        get { storedSelectedPreset }
        set {
            guard !usesFixedDefaults else { return }
            storedSelectedPreset = newValue
            defaults.set(newValue.rawValue, forKey: Self.seedPresetKey)
        }
    }

    private(set) var artworkSeedHex: String?

    init(defaults: UserDefaults = .standard, usesFixedDefaults: Bool = false) {
        self.defaults = defaults
        self.usesFixedDefaults = usesFixedDefaults
        let storedDefaults = usesFixedDefaults ? nil : defaults
        storedAppearanceMode = storedDefaults?.string(forKey: Self.appearanceKey)
            .flatMap(AppearanceMode.init(rawValue:)) ?? .dark
        storedSeedSource = storedDefaults?.string(forKey: Self.seedSourceKey)
            .flatMap(ThemeSeedSource.init(rawValue:)) ?? .artwork
        storedSelectedPreset = storedDefaults?.string(forKey: Self.seedPresetKey)
            .flatMap(ThemeSeedPreset.init(rawValue:)) ?? .orange
    }

    var resolvedSeedHex: String {
        switch seedSource {
        case .artwork:
            artworkSeedHex ?? selectedPreset.hex
        case .preset:
            selectedPreset.hex
        case .fallback:
            NCMDesignTokens.Palette.dark.accent
        }
    }

    var accent: Color {
        Color(hex: resolvedSeedHex) ?? Color(hex: NCMDesignTokens.Palette.dark.accent) ?? .orange
    }

    var ambient: [Color] {
        ArtworkPalette.from(accentHex: resolvedSeedHex).ambientHex.compactMap(Color.init(hex:))
    }

    func scheme(for systemColorScheme: ColorScheme) -> M3Scheme {
        let resolved = appearanceMode.resolved(using: systemColorScheme)
        return .spotlight(dark: resolved == .dark, accentHex: resolvedSeedHex)
    }

    func update(accentHex: String?) {
        artworkSeedHex = accentHex.flatMap(M3Scheme.normalizedHex)
    }

    func useArtworkSeed() {
        seedSource = .artwork
    }

    func usePreset(_ preset: ThemeSeedPreset) {
        selectedPreset = preset
        seedSource = .preset
    }

    func useFallbackSeed() {
        seedSource = .fallback
    }
}
