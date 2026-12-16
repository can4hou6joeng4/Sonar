import Foundation
import Observation
import SwiftUI

private struct SonarReduceMotionKey: EnvironmentKey {
    static let defaultValue = false
}

extension EnvironmentValues {
    var sonarReduceMotion: Bool {
        get { self[SonarReduceMotionKey.self] }
        set { self[SonarReduceMotionKey.self] = newValue }
    }
}

@MainActor
@Observable
final class UIPlaybackPreferences {
    @ObservationIgnored private let defaults: UserDefaults
    @ObservationIgnored private let usesFixedDefaults: Bool

    private static let miniLyricsKey = "miniLyricsEnabled"
    private static let motionKey = "appMotionEnabled"
    private static let coverAccentKey = "coverAccentEnabled"

    private var storedMiniLyricsEnabled: Bool
    private var storedMotionEnabled: Bool
    private var storedCoverAccentEnabled: Bool

    var miniLyricsEnabled: Bool {
        get { storedMiniLyricsEnabled }
        set {
            guard !usesFixedDefaults else { return }
            storedMiniLyricsEnabled = newValue
            defaults.set(newValue, forKey: Self.miniLyricsKey)
        }
    }

    var motionEnabled: Bool {
        get { storedMotionEnabled }
        set {
            guard !usesFixedDefaults else { return }
            storedMotionEnabled = newValue
            defaults.set(newValue, forKey: Self.motionKey)
        }
    }

    var coverAccentEnabled: Bool {
        get { storedCoverAccentEnabled }
        set {
            guard !usesFixedDefaults else { return }
            storedCoverAccentEnabled = newValue
            defaults.set(newValue, forKey: Self.coverAccentKey)
        }
    }

    // 音质偏好归 PlaybackService：只有它能拿这个值去重新解析播放地址，
    // 放在这里会变成一份没人执行的副本。

    init(defaults: UserDefaults = .standard, usesFixedDefaults: Bool = false) {
        self.defaults = defaults
        self.usesFixedDefaults = usesFixedDefaults
        storedMiniLyricsEnabled = usesFixedDefaults || (defaults.object(forKey: Self.miniLyricsKey) as? Bool ?? true)
        storedMotionEnabled = usesFixedDefaults || (defaults.object(forKey: Self.motionKey) as? Bool ?? true)
        storedCoverAccentEnabled = usesFixedDefaults || (defaults.object(forKey: Self.coverAccentKey) as? Bool ?? true)
    }
}
