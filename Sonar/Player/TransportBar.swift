import SwiftUI

extension PlaybackService.PlaybackMode {
    var title: String {
        switch self {
        case .sequence: "列表循环"
        case .playInOrder: "顺序播放"
        case .shuffle: "随机播放"
        case .repeatOne: "单曲循环"
        }
    }

    var systemImage: String {
        switch self {
        case .sequence: "repeat"
        case .playInOrder: "arrow.right"
        case .shuffle: "shuffle"
        case .repeatOne: "repeat.1"
        }
    }

    var next: Self {
        switch self {
        case .shuffle: .repeatOne
        case .repeatOne: .playInOrder
        case .playInOrder: .sequence
        case .sequence: .shuffle
        }
    }
}

enum PlaybackStatusPresentation {
    static func text(for state: PlaybackService.State) -> String {
        switch state {
        case .idle:
            return "尚未开始播放"
        case .loading:
            return "正在连接音频"
        case .playing:
            return "正在播放"
        case .paused:
            return "已暂停"
        case let .failed(message):
            let reason = message.trimmingCharacters(in: .whitespacesAndNewlines)
            return reason.isEmpty ? "播放失败，点按重试" : "播放失败：\(reason)"
        }
    }
}

struct TransportBar: View {
    @Environment(PlaybackService.self) private var playbackService
    @Environment(ToastCenter.self) private var toastCenter
    @Environment(\.m3Scheme) private var scheme
    @Environment(\.sonarReduceMotion) private var reduceMotion
    @State private var dragValue: TimeInterval?

    private var displayedElapsed: TimeInterval { dragValue ?? playbackService.elapsed }
    private var isEnabled: Bool { playbackService.queue.current != nil }
    private var accentColor: Color { scheme.primary }
    private var inkColor: Color { Color(hex: "#F1EEE8") ?? .white }
    private var muteColor: Color { Color(hex: "#9A968F") ?? .white.opacity(0.6) }

    var body: some View {
        VStack(spacing: 12) {
            VStack(spacing: 6) {
                PlayerProgressSlider(
                    value: displayedElapsed,
                    duration: playbackService.duration,
                    onEditing: { dragValue = $0 },
                    onCommit: commitSeek
                )
                .frame(height: 28)

                HStack(alignment: .center) {
                    timecode(displayedElapsed)
                    Spacer()
                    HStack(spacing: 8) {
                        LowfreqBeatMeter(
                            isPlaying: playbackService.state == .playing,
                            accent: accentColor,
                            reduceMotion: reduceMotion
                        )
                        Text(playbackService.preferredQuality.shortBadge)
                            .font(.system(size: 10.5, weight: .medium, design: .monospaced))
                            .tracking(0.6)
                            .foregroundStyle(muteColor)
                    }
                    Spacer()
                    Text("-" + format(max(0, playbackService.duration - displayedElapsed)))
                        .font(.system(size: 10.5, weight: .regular, design: .monospaced))
                        .monospacedDigit()
                        .foregroundStyle(muteColor)
                }
            }

            HStack(spacing: 0) {
                Button {
                    AppHaptics.light()
                    let mode: PlaybackService.PlaybackMode = playbackService.playbackMode == .shuffle ? .sequence : .shuffle
                    playbackService.setPlaybackMode(mode)
                    toastCenter.show(mode.title)
                } label: {
                    Image(systemName: "shuffle")
                        .font(.system(size: 16, weight: .medium))
                        .foregroundStyle(playbackService.playbackMode == .shuffle ? accentColor : muteColor)
                        .frame(maxWidth: .infinity, minHeight: 44)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.bounce)
                .disabled(!isEnabled)
                .accessibilityLabel(playbackService.playbackMode == .shuffle ? "关闭随机播放" : "随机播放")
                .accessibilityAddTraits(playbackService.playbackMode == .shuffle ? .isSelected : [])
                .accessibilityIdentifier("player-shuffle-button")

                outlineCircleButton("backward.end.fill", label: "上一首") {
                    Task { await playbackService.previous() }
                }
                .frame(maxWidth: .infinity)

                Button(action: performPrimaryPlaybackAction) {
                    ZStack {
                        Circle()
                            .fill(accentColor)
                        if playbackService.state == .loading {
                            ProgressView().tint(Color(hex: "#0E0E0E") ?? .black)
                        } else {
                            Image(systemName: playbackIcon)
                                .font(.system(size: 22, weight: .bold))
                                .foregroundStyle(Color(hex: "#0E0E0E") ?? .black)
                                .offset(x: playbackIcon == "play.fill" ? 1.5 : 0)
                                .contentTransition(reduceMotion ? .identity : .symbolEffect(.replace))
                        }
                    }
                    .frame(width: 54, height: 54)
                    .contentShape(Circle())
                }
                .buttonStyle(.bounce(scale: 0.90, opacity: 0.90, haptic: false))
                .frame(maxWidth: .infinity)
                .disabled(!isEnabled)
                .accessibilityLabel(playbackControlLabel)
                .accessibilityIdentifier("player-play-pause-button")

                outlineCircleButton("forward.end.fill", label: "下一首") {
                    Task { await playbackService.next() }
                }
                .frame(maxWidth: .infinity)

                Button {
                    AppHaptics.light()
                    let mode: PlaybackService.PlaybackMode
                    switch playbackService.playbackMode {
                    case .sequence, .shuffle: mode = .repeatOne
                    case .repeatOne: mode = .playInOrder
                    case .playInOrder: mode = .sequence
                    }
                    playbackService.setPlaybackMode(mode)
                    toastCenter.show(mode.title)
                } label: {
                    Image(systemName: repeatSymbol)
                        .font(.system(size: 16, weight: .medium))
                        .foregroundStyle(playbackService.playbackMode == .shuffle ? muteColor : inkColor)
                        .contentTransition(reduceMotion ? .identity : .symbolEffect(.replace))
                        .frame(maxWidth: .infinity, minHeight: 44)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.bounce)
                .disabled(!isEnabled)
                .accessibilityLabel("播放模式，\(playbackService.playbackMode.title)")
                .accessibilityIdentifier("player-playback-mode")
                .contextMenu {
                    ForEach(PlaybackService.PlaybackMode.allCases, id: \.self) { mode in
                        Button(mode.title, systemImage: mode.systemImage) {
                            playbackService.setPlaybackMode(mode)
                        }
                    }
                }
            }

            PlaybackStatusLine()
        }
        .padding(.horizontal, 20)
        .padding(.vertical, 14)
        .background(Color(hex: "#0E0E0E") ?? .black, in: RoundedRectangle(cornerRadius: 20, style: .continuous))
        .overlay {
            RoundedRectangle(cornerRadius: 20, style: .continuous)
                .strokeBorder(inkColor.opacity(0.08), lineWidth: 1)
                .allowsHitTesting(false)
        }
        .padding(.horizontal, 20)
        .onChange(of: playbackService.queue.current?.musicID) { _, _ in dragValue = nil }
    }

    private func outlineCircleButton(_ symbol: String, label: String, action: @escaping () -> Void) -> some View {
        Button {
            AppHaptics.light()
            action()
        } label: {
            Image(systemName: symbol)
                .font(.system(size: 15, weight: .semibold))
                .foregroundStyle(isEnabled ? inkColor : muteColor.opacity(0.4))
                .frame(width: 44, height: 44)
                .background(
                    Circle()
                        .strokeBorder(inkColor.opacity(0.18), lineWidth: 1)
                )
                .contentShape(Circle())
        }
        .buttonStyle(.bounce(scale: 0.90, opacity: 0.85, haptic: false))
        .disabled(!isEnabled)
        .accessibilityLabel(label)
    }

    private var repeatSymbol: String {
        switch playbackService.playbackMode {
        case .repeatOne: "repeat.1"
        case .playInOrder: "arrow.right"
        case .shuffle, .sequence: "repeat"
        }
    }

    private var playbackIcon: String {
        switch playbackService.state {
        case .failed:
            return "arrow.clockwise"
        case .playing:
            return "pause.fill"
        case .idle, .paused:
            return hasReachedEnd ? "arrow.counterclockwise" : "play.fill"
        case .loading:
            return "play.fill"
        }
    }

    private var hasReachedEnd: Bool {
        playbackService.duration.isFinite
            && playbackService.elapsed.isFinite
            && playbackService.duration > 0
            && playbackService.elapsed >= playbackService.duration - 0.25
    }

    private var playbackControlLabel: String {
        switch playbackService.state {
        case .playing:
            return "暂停"
        case .loading:
            return playbackService.playbackRequested ? "暂停加载" : "播放"
        case .failed:
            return "重试播放"
        case .idle, .paused:
            return hasReachedEnd ? "重新播放" : "播放"
        }
    }

    private func timecode(_ value: TimeInterval) -> some View {
        Text(format(value))
            .font(.caption2.monospacedDigit())
            .foregroundStyle(NCMDesignTokens.Player.secondaryInk)
    }

    private func transportButton(
        _ image: String,
        size: CGFloat,
        label: String,
        action: @escaping () -> Void
    ) -> some View {
        Button(action: {
            AppHaptics.light()
            action()
        }) {
            Image(systemName: image)
                .font(.system(size: size, weight: .medium))
                .frame(maxWidth: .infinity, minHeight: 52)
                .contentShape(Rectangle())
        }
        .buttonStyle(.bounce(scale: 0.88, opacity: 0.82, haptic: false))
        .frame(maxWidth: .infinity)
        .foregroundStyle(isEnabled ? NCMDesignTokens.Player.primaryInk : NCMDesignTokens.Player.tertiaryInk)
        .disabled(!isEnabled)
        .accessibilityLabel(label)
    }

    private func commitSeek(_ value: TimeInterval) {
        dragValue = nil
        Task { await playbackService.seek(to: value) }
    }

    private func performPrimaryPlaybackAction() {
        AppHaptics.medium()
        Task {
            if case .failed = playbackService.state {
                await playbackService.retryCurrent()
            } else if hasReachedEnd,
                      playbackService.state == .idle || playbackService.state == .paused {
                await playbackService.seek(to: 0)
                await playbackService.play()
            } else {
                await playbackService.togglePlayback()
            }
        }
    }

    private func format(_ time: TimeInterval) -> String {
        guard time.isFinite, time >= 0 else { return "0:00" }
        return String(format: "%d:%02d", Int(time) / 60, Int(time) % 60)
    }
}

private struct PlaybackStatusLine: View {
    @Environment(PlaybackService.self) private var playbackService

    var body: some View {
        Group {
            switch playbackService.state {
            case .loading, .failed:
                ViewThatFits(in: .horizontal) {
                    playbackStatus(showsFailureReason: true)
                        .fixedSize(horizontal: true, vertical: false)
                    playbackStatus(showsFailureReason: false)
                }
                .frame(maxWidth: .infinity, minHeight: 28)
                .accessibilityLabel(PlaybackStatusPresentation.text(for: playbackService.state))
                .accessibilityIdentifier("player-playback-status")
            case .idle, .playing, .paused:
                EmptyView()
            }
        }
        .font(.caption.weight(.medium))
        .foregroundStyle(NCMDesignTokens.Player.secondaryInk)
        .padding(.horizontal, NCMDesignTokens.Layout.horizontalPadding)
    }

    @ViewBuilder
    private func playbackStatus(showsFailureReason: Bool) -> some View {
        Group {
            switch playbackService.state {
            case .failed:
                Button(action: retryPlayback) {
                    statusLabel(
                        systemImage: "arrow.clockwise",
                        text: showsFailureReason
                            ? PlaybackStatusPresentation.text(for: playbackService.state)
                            : "失败，重试"
                    )
                }
                .buttonStyle(.plain)
                .accessibilityHint("重新解析并播放当前歌曲")
            case .loading:
                HStack(spacing: 7) {
                    ProgressView()
                        .controlSize(.mini)
                        .tint(NCMDesignTokens.Player.secondaryInk)
                    Text(PlaybackStatusPresentation.text(for: playbackService.state))
                }
            case .idle, .playing, .paused:
                statusLabel(
                    systemImage: stateSystemImage,
                    text: PlaybackStatusPresentation.text(for: playbackService.state)
                )
            }
        }
        .lineLimit(1)
        .minimumScaleFactor(0.82)
    }

    private var stateSystemImage: String {
        switch playbackService.state {
        case .playing: "waveform"
        case .paused: "pause.fill"
        case .idle, .loading, .failed: "play.fill"
        }
    }

    private func statusLabel(systemImage: String, text: String) -> some View {
        HStack(spacing: 7) {
            Image(systemName: systemImage)
            Text(text)
        }
        .contentShape(Rectangle())
    }

    private func retryPlayback() {
        Task { await playbackService.retryCurrent() }
    }
}

private struct LowfreqBeatMeter: View {
    let isPlaying: Bool
    let accent: Color
    let reduceMotion: Bool

    private let baseHeights: [CGFloat] = [0.62, 1.0, 0.84, 0.70, 0.90, 0.58, 0.76, 0.50, 0.66]

    var body: some View {
        TimelineView(.animation(minimumInterval: 1.0 / 30.0, paused: !isPlaying || reduceMotion)) { context in
            let t = context.date.timeIntervalSinceReferenceDate
            let phase = (t * 112.0 / 60.0).truncatingRemainder(dividingBy: 1.0)
            let env = exp(-phase * 5.5)
            let off = exp(-((phase + 0.5).truncatingRemainder(dividingBy: 1.0)) * 7.0) * 0.35

            HStack(alignment: .bottom, spacing: 2) {
                ForEach(0..<baseHeights.count, id: \.self) { index in
                    let activeLevel = 0.28 + 0.72 * min(1.0, Double(baseHeights[index]) * env + (index > 4 ? off : off * 0.3))
                    let level = (isPlaying && !reduceMotion) ? activeLevel : (0.20 + 0.65 * Double(baseHeights[index]))
                    RoundedRectangle(cornerRadius: 0.75)
                        .fill(accent)
                        .frame(width: 2.2, height: max(2, 12 * level))
                }
            }
            .frame(height: 12, alignment: .bottom)
        }
        .accessibilityHidden(true)
    }
}

private extension Quality {
    var shortBadge: String {
        switch self {
        case .master: "MASTER"
        case .hiRes: "HI-RES"
        case .lossless: "FLAC"
        case .high: "320K"
        case .standard: "128K"
        }
    }
}

private struct PlayerProgressSlider: View {
    let value: TimeInterval
    let duration: TimeInterval
    let onEditing: (TimeInterval) -> Void
    let onCommit: (TimeInterval) -> Void

    @Environment(\.m3Scheme) private var scheme
    @State private var isDragging = false

    private var progress: CGFloat {
        guard duration.isFinite, duration > 0, value.isFinite else { return 0 }
        return min(max(value / duration, 0), 1)
    }

    var body: some View {
        GeometryReader { proxy in
            let width = max(proxy.size.width, 1)
            ZStack(alignment: .leading) {
                Capsule()
                    .fill((Color(hex: "#F1EEE8") ?? .white).opacity(0.12))
                    .frame(height: 2)
                Capsule()
                    .fill(scheme.primary)
                    .frame(width: width * progress, height: 2)
                Circle()
                    .fill(scheme.primary)
                    .frame(width: isDragging ? 11 : 6, height: isDragging ? 11 : 6)
                    .offset(x: min(max(width * progress - (isDragging ? 5.5 : 3), 0), width - (isDragging ? 11 : 6)))
                    .animation(.easeOut(duration: 0.14), value: isDragging)
            }
            .frame(maxHeight: .infinity)
            .contentShape(Rectangle())
            .gesture(
                DragGesture(minimumDistance: 0)
                    .onChanged { gesture in
                        isDragging = true
                        onEditing(value(at: gesture.location.x, width: width))
                    }
                    .onEnded { gesture in
                        isDragging = false
                        onCommit(value(at: gesture.location.x, width: width))
                    }
            )
        }
        .allowsHitTesting(duration.isFinite && duration > 0)
        .accessibilityElement()
        .accessibilityLabel("播放进度")
        .accessibilityValue("\(Int(progress * 100))%")
        .accessibilityIdentifier("player-progress-slider")
        .accessibilityAdjustableAction { direction in
            guard duration.isFinite, duration > 0, value.isFinite else { return }
            let delta: TimeInterval = direction == .increment ? 5 : -5
            onCommit(min(max(value + delta, 0), max(duration, 0)))
        }
    }

    private func value(at x: CGFloat, width: CGFloat) -> TimeInterval {
        guard duration.isFinite, duration > 0 else { return 0 }
        return min(max(x / width, 0), 1) * duration
    }
}
