import SwiftUI

// MARK: - Theme

/// Shared colour, type and spacing tokens for the popover, settings window and sheets.
/// Montr is a dark-only UI; roots should also force `.dark` so system controls match.
enum MontrTheme {
    // Surfaces
    static let background = Color(red: 0.075, green: 0.082, blue: 0.10)
    static let cardBackground = Color(red: 0.12, green: 0.13, blue: 0.15)
    static let inputBackground = Color(red: 0.18, green: 0.19, blue: 0.21)
    static let iconBackground = Color(red: 0.17, green: 0.18, blue: 0.20)
    static let hoverFill = Color.white.opacity(0.06)
    static let divider = Color.white.opacity(0.09)
    static let sliderTrack = Color(white: 0.26)

    // Accent & semantic
    static let teal = Color(red: 0.0, green: 0.78, blue: 0.73)
    static let tealDark = Color(red: 0.0, green: 0.55, blue: 0.52)
    static let warmOrange = Color(red: 1.0, green: 0.6, blue: 0.2)
    static let connectedGreen = Color(red: 0.2, green: 0.8, blue: 0.4)
    static let destructive = Color(red: 1.0, green: 0.42, blue: 0.40)

    // Text (secondary tuned for >= 4.5:1 on cardBackground)
    static let textPrimary = Color.white
    static let textSecondary = Color(white: 0.64)

    enum Spacing {
        static let xxs: CGFloat = 4
        static let xs: CGFloat = 6
        static let s: CGFloat = 8
        static let m: CGFloat = 12
        static let l: CGFloat = 16
        static let xl: CGFloat = 20
    }

    enum Radius {
        static let small: CGFloat = 6
        static let medium: CGFloat = 8
        static let large: CGFloat = 12
    }

    enum Font {
        static let title = SwiftUI.Font.system(size: 13, weight: .semibold)
        static let body = SwiftUI.Font.system(size: 13, weight: .medium)
        static let callout = SwiftUI.Font.system(size: 12)
        static let calloutMedium = SwiftUI.Font.system(size: 12, weight: .medium)
        static let caption = SwiftUI.Font.system(size: 11)
        static let sectionLabel = SwiftUI.Font.system(size: 10, weight: .semibold)
        static let badge = SwiftUI.Font.system(size: 10, weight: .semibold)
        static let value = SwiftUI.Font.system(size: 12, weight: .medium).monospacedDigit()
    }

    static let motion = Animation.easeOut(duration: 0.15)
}

extension View {
    /// The animation to use for small state changes, or none when Reduce Motion is on.
    func montrAnimation<V: Equatable>(_ value: V, reduceMotion: Bool) -> some View {
        animation(reduceMotion ? nil : MontrTheme.motion, value: value)
    }
}

// MARK: - Slider

/// Custom track slider used across Montr.
/// Unlike the hand-rolled sliders it replaces, it supports VoiceOver adjustment,
/// arrow keys, hover/drag/focus/disabled states, and maps the pointer to the thumb centre.
struct MontrSlider: View {
    enum Fill {
        /// Track fills from the left up to the thumb.
        case progress([Color])
        /// The whole track is a gradient (e.g. colour temperature).
        case spectrum([Color])

        static let accent = Fill.progress([MontrTheme.tealDark, MontrTheme.teal])
    }

    @Binding var value: Double
    var range: ClosedRange<Double> = 0...100
    var step: Double = 1
    /// Amount moved per arrow key / VoiceOver increment. Defaults to 5% of the range.
    var keyboardStep: Double?
    /// When true the low end of `range` is on the right (used for colour temperature).
    var isReversed = false
    var fill: Fill = .accent
    let accessibilityLabel: String
    var accessibilityValue: ((Double) -> String)?
    /// Called continuously while dragging.
    var onDrag: ((Double) -> Void)?
    /// Called when a change is finished (drag end, key press, VoiceOver adjust).
    var onCommit: (Double) -> Void = { _ in }

    @Environment(\.isEnabled) private var isEnabled
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var isHovering = false
    @State private var isDragging = false
    @FocusState private var isFocused: Bool

    private let thumbSize: CGFloat = 14
    private let trackHeight: CGFloat = 6

    private var span: Double { max(range.upperBound - range.lowerBound, .ulpOfOne) }

    private var fraction: Double {
        let raw = min(max((value - range.lowerBound) / span, 0), 1)
        return isReversed ? 1 - raw : raw
    }

    var body: some View {
        GeometryReader { geometry in
            let usable = max(geometry.size.width - thumbSize, 1)
            let thumbX = usable * fraction

            ZStack(alignment: .leading) {
                switch fill {
                case .progress(let colors):
                    Capsule()
                        .fill(MontrTheme.sliderTrack)
                        .frame(height: trackHeight)
                    Capsule()
                        .fill(LinearGradient(colors: colors, startPoint: .leading, endPoint: .trailing))
                        .frame(width: thumbX + thumbSize / 2, height: trackHeight)
                case .spectrum(let colors):
                    Capsule()
                        .fill(LinearGradient(colors: colors, startPoint: .leading, endPoint: .trailing))
                        .frame(height: trackHeight)
                }

                Circle()
                    .fill(.white)
                    .frame(width: thumbSize, height: thumbSize)
                    .shadow(color: .black.opacity(0.3), radius: 2, y: 1)
                    .overlay(
                        Circle()
                            .stroke(MontrTheme.teal, lineWidth: 2)
                            .padding(-3)
                            .opacity(isFocused ? 1 : 0)
                    )
                    .scaleEffect(isDragging ? 1.15 : (isHovering && isEnabled ? 1.08 : 1))
                    .offset(x: thumbX)
            }
            .frame(width: geometry.size.width, height: geometry.size.height)
            .contentShape(Rectangle())
            .gesture(
                DragGesture(minimumDistance: 0)
                    .onChanged { gesture in
                        guard isEnabled else { return }
                        isDragging = true
                        var f = min(max((gesture.location.x - thumbSize / 2) / usable, 0), 1)
                        if isReversed { f = 1 - f }
                        setValue(range.lowerBound + f * span)
                        onDrag?(value)
                    }
                    .onEnded { _ in
                        guard isEnabled, isDragging else { return }
                        isDragging = false
                        onCommit(value)
                    }
            )
        }
        .frame(height: 20)
        .opacity(isEnabled ? 1 : 0.4)
        .focusable(isEnabled)
        .focused($isFocused)
        .focusEffectDisabled()
        .onKeyPress(.leftArrow) {
            nudge(isReversed ? 1 : -1)
            return .handled
        }
        .onKeyPress(.rightArrow) {
            nudge(isReversed ? -1 : 1)
            return .handled
        }
        .onHover { isHovering = $0 }
        .montrAnimation(isDragging, reduceMotion: reduceMotion)
        .montrAnimation(isHovering, reduceMotion: reduceMotion)
        .accessibilityElement()
        .accessibilityLabel(accessibilityLabel)
        .accessibilityValue(accessibilityValue?(value) ?? "\(Int(value.rounded())) percent")
        .accessibilityAdjustableAction { direction in
            switch direction {
            case .increment: nudge(1)
            case .decrement: nudge(-1)
            @unknown default: break
            }
        }
    }

    private func setValue(_ newValue: Double) {
        let stepped = step > 0 ? (newValue / step).rounded() * step : newValue
        value = min(max(stepped, range.lowerBound), range.upperBound)
    }

    private func nudge(_ direction: Double) {
        guard isEnabled else { return }
        setValue(value + direction * (keyboardStep ?? max(step, span / 20)))
        onCommit(value)
    }
}

// MARK: - Switch

/// Native macOS switch in Montr's accent colour. Keeps keyboard and VoiceOver support
/// that the old tap-gesture toggle style lacked; the label is read by VoiceOver only.
struct MontrSwitch: View {
    let label: String
    @Binding var isOn: Bool
    var controlSize: ControlSize = .regular

    var body: some View {
        Toggle(label, isOn: $isOn)
            .toggleStyle(.switch)
            .tint(MontrTheme.teal)
            .controlSize(controlSize)
            .labelsHidden()
    }
}

// MARK: - Section Label

struct MontrSectionLabel: View {
    let title: String
    var systemImage: String?

    var body: some View {
        HStack(spacing: MontrTheme.Spacing.xs) {
            if let systemImage {
                Image(systemName: systemImage)
                    .font(.system(size: 10, weight: .semibold))
            }
            Text(title)
                .font(MontrTheme.Font.sectionLabel)
                .textCase(.uppercase)
                .tracking(0.6)
        }
        .foregroundColor(MontrTheme.textSecondary)
        .accessibilityAddTraits(.isHeader)
    }
}

// MARK: - Badge

struct MontrBadge: View {
    let text: String
    var systemImage: String?
    var tint: Color = MontrTheme.teal

    var body: some View {
        HStack(spacing: MontrTheme.Spacing.xxs) {
            if let systemImage {
                Image(systemName: systemImage)
                    .font(.system(size: 9, weight: .semibold))
            }
            Text(text)
                .font(MontrTheme.Font.badge)
        }
        .foregroundColor(tint)
        .padding(.horizontal, MontrTheme.Spacing.s)
        .padding(.vertical, 3)
        .background(
            RoundedRectangle(cornerRadius: 4)
                .fill(tint.opacity(0.15))
        )
        .fixedSize()
    }
}

extension Display {
    /// Badge tint that matches the control method: hardware (DDC/CI) uses the accent,
    /// software dimming is warm to signal it is an approximation, built-in is neutral.
    var controlMethodTint: Color {
        if isBuiltIn { return MontrTheme.textSecondary }
        return supportsDDC ? MontrTheme.teal : MontrTheme.warmOrange
    }

    var controlMethodHelp: String {
        if isBuiltIn { return "Controlled through macOS" }
        return supportsDDC
            ? "Controlled in hardware over DDC/CI"
            : "This display doesn't support DDC/CI, so Montr dims it in software"
    }

    var symbolName: String {
        isBuiltIn ? "laptopcomputer" : "display"
    }
}

// MARK: - Hover Button Style

/// Plain button that shows a subtle hover/press background, for icon and text buttons.
struct MontrPlainButtonStyle: ButtonStyle {
    var cornerRadius: CGFloat = MontrTheme.Radius.small
    var padding: EdgeInsets = EdgeInsets(top: 4, leading: 6, bottom: 4, trailing: 6)

    func makeBody(configuration: Configuration) -> some View {
        HoverBody(configuration: configuration, cornerRadius: cornerRadius, padding: padding)
    }

    private struct HoverBody: View {
        let configuration: Configuration
        let cornerRadius: CGFloat
        let padding: EdgeInsets
        @State private var isHovering = false
        @Environment(\.isEnabled) private var isEnabled

        var body: some View {
            configuration.label
                .padding(padding)
                .background(
                    RoundedRectangle(cornerRadius: cornerRadius)
                        .fill(
                            configuration.isPressed
                                ? Color.white.opacity(0.12)
                                : (isHovering && isEnabled ? MontrTheme.hoverFill : .clear)
                        )
                )
                .contentShape(RoundedRectangle(cornerRadius: cornerRadius))
                .opacity(isEnabled ? 1 : 0.45)
                .onHover { isHovering = $0 }
        }
    }
}

// MARK: - Previews

#Preview("Controls") {
    struct Demo: View {
        @State var value = 60.0
        @State var kelvin = 4200.0
        @State var on = true
        var body: some View {
            VStack(alignment: .leading, spacing: 16) {
                MontrSectionLabel(title: "Brightness", systemImage: "sun.max.fill")
                MontrSlider(value: $value, accessibilityLabel: "Brightness")
                MontrSlider(
                    value: $kelvin, range: 2700...6500, step: 100, isReversed: true,
                    fill: .spectrum([MontrTheme.teal, MontrTheme.warmOrange]),
                    accessibilityLabel: "Colour temperature")
                MontrSlider(value: $value, accessibilityLabel: "Disabled").disabled(true)
                HStack {
                    MontrBadge(text: "DDC/CI")
                    MontrBadge(text: "Software", tint: MontrTheme.warmOrange)
                    MontrBadge(text: "Synced", systemImage: "link")
                    Spacer()
                    MontrSwitch(label: "Night Shift", isOn: $on, controlSize: .small)
                }
            }
            .padding()
            .frame(width: 320)
            .background(MontrTheme.cardBackground)
            .environment(\.colorScheme, .dark)
        }
    }
    return Demo()
}
