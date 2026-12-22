import SwiftUI

enum VinylGeometry {
    static func discDiameter(width: CGFloat, height: CGFloat) -> CGFloat {
        max(0, min(
            width * NCMDesignTokens.Player.discWidthRatio,
            height / (1 + NCMDesignTokens.Player.discTopClearanceRatio)
        ))
    }

    static func tonearmFrame(disc: CGFloat) -> CGRect {
        let size = disc * NCMDesignTokens.Player.tonearmSizeRatio
        let pivot = size * NCMDesignTokens.Player.tonearmPivotRatio
        return CGRect(
            x: disc * 0.5 - pivot,
            y: disc * NCMDesignTokens.Player.tonearmTopRatio - pivot,
            width: size,
            height: size
        )
    }
}

enum PlayerArtworkTransitionMetrics {
    static func scale(progress: CGFloat, reduceMotion: Bool) -> CGFloat {
        guard !reduceMotion else { return 1 }
        return 0.90 + 0.10 * clamped(progress)
    }

    static func opacity(progress: CGFloat, reduceMotion: Bool) -> Double {
        guard !reduceMotion else { return 1 }
        return Double(0.25 + 0.75 * clamped(progress))
    }

    private static func clamped(_ progress: CGFloat) -> CGFloat {
        min(max(progress, 0), 1)
    }
}

struct AlbumFace: View {
    let expansionProgress: CGFloat
    var sharedImage: UIImage? = nil
    var coverNamespace: Namespace.ID? = nil
    let onCoverAction: () -> Void

    @Environment(PlaybackService.self) private var playbackService
    @Environment(\.sonarReduceMotion) private var reduceMotion

    var body: some View {
        GeometryReader { proxy in
            let artworkSize = max(0, min(proxy.size.width - 48, proxy.size.height - 24, 336))

            artwork(size: artworkSize)
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .center)
            .contentShape(Rectangle())
            .onTapGesture {
                AppHaptics.light()
                onCoverAction()
            }
            .accessibilityElement(children: .ignore)
            .accessibilityLabel("显示歌词")
            .accessibilityIdentifier("player-album-cover")
        }
    }

    private func artwork(size: CGFloat) -> some View {
        let paused = playbackService.state == .paused && !reduceMotion
        let expansionScale = PlayerArtworkTransitionMetrics.scale(
            progress: expansionProgress,
            reduceMotion: reduceMotion
        )
        return SharedCoverArtwork(
            image: sharedImage,
            trackID: playbackService.queue.current?.musicID,
            cornerRadius: 6
        )
        .modifier(SharedCoverGeometryModifier(namespace: coverNamespace, enabled: !reduceMotion))
        .frame(width: size, height: size)
        .scaleEffect((paused ? 0.975 : 1) * expansionScale)
        .shadow(
            color: .black.opacity(0.45),
            radius: 26,
            y: 14
        )
        .animation(
            AppMotion.standardSpring(reduceMotion: reduceMotion),
            value: playbackService.state
        )
    }
}

private struct SharedCoverGeometryModifier: ViewModifier {
    let namespace: Namespace.ID?
    let enabled: Bool

    func body(content: Content) -> some View {
        if let namespace, enabled {
            content.matchedGeometryEffect(id: "player-shared-cover", in: namespace)
        } else {
            content
        }
    }
}
