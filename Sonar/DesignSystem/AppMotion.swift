import SwiftUI
import UIKit

enum AppHaptics {
    static func light() {
        let generator = UIImpactFeedbackGenerator(style: .light)
        generator.prepare()
        generator.impactOccurred()
    }

    static func medium() {
        let generator = UIImpactFeedbackGenerator(style: .medium)
        generator.prepare()
        generator.impactOccurred()
    }

    static func rigid() {
        let generator = UIImpactFeedbackGenerator(style: .rigid)
        generator.prepare()
        generator.impactOccurred()
    }

    static func selection() {
        let generator = UISelectionFeedbackGenerator()
        generator.prepare()
        generator.selectionChanged()
    }

    static func notification(_ type: UINotificationFeedbackGenerator.FeedbackType) {
        let generator = UINotificationFeedbackGenerator()
        generator.prepare()
        generator.notificationOccurred(type)
    }
}

enum AppMotion {
    static let short: TimeInterval = 0.16
    static let textSwap: TimeInterval = 0.18
    static let toastOut: TimeInterval = 0.18
    static let toastIn: TimeInterval = 0.22
    static let iconSwap: TimeInterval = 0.24
    static let medium: TimeInterval = 0.30
    static let long: TimeInterval = 0.42
    static let queueReorder: TimeInterval = 0.16
    static let tonearm: TimeInterval = 0.42
    static let discRotation: TimeInterval = 20
    static let lyricsFollowResume: TimeInterval = 3.5
    static let progressUpdate: TimeInterval = 0.2

    static func smoothOut(duration: TimeInterval = 0.24, reduceMotion: Bool) -> Animation? {
        guard !reduceMotion else { return nil }
        return .timingCurve(0.22, 1, 0.36, 1, duration: duration)
    }

    static func bouncePop(duration: TimeInterval = 0.36, reduceMotion: Bool) -> Animation? {
        guard !reduceMotion else { return nil }
        return .timingCurve(0.34, 1.36, 0.64, 1, duration: duration)
    }

    static func emphasized(duration: TimeInterval = medium, reduceMotion: Bool) -> Animation? {
        guard !reduceMotion else { return nil }
        return .timingCurve(0.2, 0, 0, 1, duration: duration)
    }

    static func emphasizedDecelerate(duration: TimeInterval = medium, reduceMotion: Bool) -> Animation? {
        guard !reduceMotion else { return nil }
        return .timingCurve(0.05, 0.7, 0.1, 1, duration: duration)
    }

    static func emphasizedAccelerate(duration: TimeInterval = medium, reduceMotion: Bool) -> Animation? {
        guard !reduceMotion else { return nil }
        return .timingCurve(0.3, 0, 0.8, 0.15, duration: duration)
    }

    static func standardSpring(reduceMotion: Bool) -> Animation? {
        guard !reduceMotion else { return nil }
        return .interpolatingSpring(mass: 1, stiffness: 540, damping: 36)
    }

    static func expressiveSpring(reduceMotion: Bool) -> Animation? {
        guard !reduceMotion else { return nil }
        return .interpolatingSpring(mass: 1, stiffness: 420, damping: 24)
    }
}

struct BounceButtonStyle: ButtonStyle {
    @Environment(\.sonarReduceMotion) private var reduceMotion
    var scale: CGFloat = 0.94
    var opacity: CGFloat = 0.88
    var haptic: Bool = true

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .scaleEffect(configuration.isPressed && !reduceMotion ? scale : 1.0)
            .opacity(configuration.isPressed ? opacity : 1.0)
            .animation(reduceMotion ? nil : .spring(response: 0.25, dampingFraction: 0.65), value: configuration.isPressed)
            .onChange(of: configuration.isPressed) { _, isPressed in
                if isPressed && haptic {
                    AppHaptics.light()
                }
            }
    }
}

struct CircleIconButtonStyle: ButtonStyle {
    @Environment(\.sonarReduceMotion) private var reduceMotion
    var diameter: CGFloat = 36
    var haptic: Bool = true

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .scaleEffect(configuration.isPressed && !reduceMotion ? 0.90 : 1.0)
            .opacity(configuration.isPressed ? 0.80 : 1.0)
            .background(
                Circle()
                    .fill(configuration.isPressed ? Color.white.opacity(0.14) : Color.clear)
                    .frame(width: diameter, height: diameter)
            )
            .animation(reduceMotion ? nil : .spring(response: 0.24, dampingFraction: 0.62), value: configuration.isPressed)
            .onChange(of: configuration.isPressed) { _, isPressed in
                if isPressed && haptic {
                    AppHaptics.light()
                }
            }
    }
}

struct CellHighlightButtonStyle: ButtonStyle {
    @Environment(\.sonarReduceMotion) private var reduceMotion
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .background(
                RoundedRectangle(cornerRadius: 10, style: .continuous)
                    .fill(configuration.isPressed ? Color.white.opacity(0.08) : Color.clear)
            )
            .scaleEffect(configuration.isPressed && !reduceMotion ? 0.985 : 1.0)
            .animation(reduceMotion ? nil : .spring(response: 0.22, dampingFraction: 0.72), value: configuration.isPressed)
    }
}

extension ButtonStyle where Self == BounceButtonStyle {
    static var bounce: BounceButtonStyle { BounceButtonStyle() }
    static func bounce(scale: CGFloat = 0.94, opacity: CGFloat = 0.88, haptic: Bool = true) -> BounceButtonStyle {
        BounceButtonStyle(scale: scale, opacity: opacity, haptic: haptic)
    }
}

extension ButtonStyle where Self == CircleIconButtonStyle {
    static var circleIcon: CircleIconButtonStyle { CircleIconButtonStyle() }
    static func circleIcon(diameter: CGFloat = 36, haptic: Bool = true) -> CircleIconButtonStyle {
        CircleIconButtonStyle(diameter: diameter, haptic: haptic)
    }
}

extension ButtonStyle where Self == CellHighlightButtonStyle {
    static var cellHighlight: CellHighlightButtonStyle { CellHighlightButtonStyle() }
}

extension AnyTransition {
    static func sonarTextSwap(reduceMotion: Bool) -> AnyTransition {
        guard !reduceMotion else { return .identity }
        return .asymmetric(
            insertion: .opacity.combined(with: .offset(y: 4)),
            removal: .opacity.combined(with: .offset(y: -4))
        )
    }

    static func sonarToast(reduceMotion: Bool) -> AnyTransition {
        guard !reduceMotion else { return .opacity }
        return .asymmetric(
            insertion: .opacity
                .combined(with: .scale(scale: 0.96))
                .combined(with: .offset(y: 8)),
            removal: .opacity
                .combined(with: .scale(scale: 0.98))
                .combined(with: .offset(y: 6))
        )
    }
}

private struct SonarLikeBurstModifier: ViewModifier {
    let trigger: Int
    let color: Color

    @Environment(\.sonarReduceMotion) private var reduceMotion
    @State private var burstProgress: CGFloat = 0
    @State private var showBurst = false
    @State private var popScale: CGFloat = 1
    @State private var burstTask: Task<Void, Never>?

    private static let particleCount = 6

    func body(content: Content) -> some View {
        content
            .scaleEffect(popScale)
            .overlay {
                if showBurst && !reduceMotion {
                    ZStack {
                        ForEach(0..<Self.particleCount, id: \.self) { index in
                            let angle = (Double(index) / Double(Self.particleCount)) * 2 * .pi - .pi / 2
                            let radius = 8 + 11 * burstProgress
                            Circle()
                                .fill(color)
                                .frame(width: 3, height: 3)
                                .scaleEffect(max(0.15, 1 - burstProgress * 0.85))
                                .opacity(Double(max(0, 1 - burstProgress)))
                                .offset(
                                    x: cos(angle) * radius,
                                    y: sin(angle) * radius
                                )
                        }
                    }
                    .allowsHitTesting(false)
                    .accessibilityHidden(true)
                }
            }
            .onChange(of: trigger) { oldValue, newValue in
                guard newValue > oldValue, !reduceMotion else { return }
                triggerBurst()
            }
            .onDisappear {
                burstTask?.cancel()
                burstTask = nil
                popScale = 1
                showBurst = false
                burstProgress = 0
            }
    }

    private func triggerBurst() {
        burstTask?.cancel()
        burstProgress = 0
        showBurst = true

        withAnimation(AppMotion.bouncePop(duration: 0.24, reduceMotion: false)) {
            popScale = 1.18
        }

        burstTask = Task { @MainActor in
            // 等一帧让 6 颗粒子以 burstProgress == 0 完成首次挂载，再触发动画避免状态合并吞掉首帧。
            await Task.yield()
            guard !Task.isCancelled else { return }
            withAnimation(AppMotion.smoothOut(duration: 0.44, reduceMotion: false)) {
                burstProgress = 1
            }
            try? await Task.sleep(for: .milliseconds(160))
            guard !Task.isCancelled else { return }
            withAnimation(AppMotion.smoothOut(duration: 0.2, reduceMotion: false)) {
                popScale = 1
            }
            try? await Task.sleep(for: .milliseconds(300))
            guard !Task.isCancelled else { return }
            showBurst = false
            burstProgress = 0
        }
    }
}

extension View {
    func sonarLikeBurst(trigger: Int, color: Color) -> some View {
        modifier(SonarLikeBurstModifier(trigger: trigger, color: color))
    }
}

