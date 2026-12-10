import AppKit
import SwiftUI

// MARK: - Tokens

/// Design tokens for the popover and HUD ("Lumen" design).
/// Every colour resolves against the current appearance, so these views follow the
/// system Light/Dark setting instead of forcing dark.
enum Lumen {
    static let card = adaptive(light: hex(0xFFFFFF, 0.72), dark: hex(0xFFFFFF, 0.06))
    static let cardStroke = adaptive(light: hex(0x000000, 0.05), dark: hex(0xFFFFFF, 0.06))
    static let track = adaptive(light: hex(0x000000, 0.12), dark: hex(0xFFFFFF, 0.10))
    static let fg = adaptive(light: hex(0x1C1C1E), dark: hex(0xFFFFFF))
    static let fgInverse = adaptive(light: hex(0xFFFFFF), dark: hex(0x1C1C1E))
    static let fg2 = adaptive(light: hex(0x3C3C43, 0.62), dark: hex(0xFFFFFF, 0.55))
    static let fg3 = adaptive(light: hex(0x3C3C43, 0.78), dark: hex(0xFFFFFF, 0.72))
    static let chipSelected = adaptive(light: hex(0xFFFFFF), dark: hex(0xFFFFFF, 0.18))
    static let chipSelectedStroke = adaptive(light: hex(0x000000, 0.12), dark: hex(0xFFFFFF, 0.25))
    static let divider = adaptive(light: hex(0x000000, 0.10), dark: hex(0xFFFFFF, 0.10))
    static let toggleOff = adaptive(light: hex(0x000000, 0.08), dark: hex(0xFFFFFF, 0.12))
    static let hover = adaptive(light: hex(0x000000, 0.05), dark: hex(0xFFFFFF, 0.06))
    static let amber = Color(nsColor: hex(0xFFB547))
    static let amberText = adaptive(light: hex(0xB86E00), dark: hex(0xFFB547))
    static let amberSoft = adaptive(light: hex(0xFFB547, 0.22), dark: hex(0xFFB547, 0.15))
    static let amberStroke = Color(nsColor: hex(0xFFB547, 0.32))
    static let green = adaptive(light: hex(0x1F9D5C), dark: hex(0x5FD49A))
    static let red = adaptive(light: hex(0xD93A2B), dark: hex(0xFF6B5E))
    static let heroTop = adaptive(light: hex(0xFFFFFF), dark: hex(0x1B1B20))
    static let heroBottom = adaptive(light: hex(0xE9E9EF), dark: hex(0x0A0A0D))
    static let bezel = adaptive(light: hex(0x1C1C1E), dark: hex(0x2C2C32))
    static let lightFill = adaptive(light: hex(0xFFFFFF), dark: hex(0xF5F5F7))
    /// Icons drawn on top of the light brightness fill.
    static let onLight = Color(nsColor: hex(0x1C1C1E, 0.6))

    static let kelvinRange: ClosedRange<Double> = 2700...6500
    static let kelvinRamp: [Color] = [
        Color(nsColor: hex(0xA8CBFF)), Color(nsColor: hex(0xF4F6FF)),
        Color(nsColor: hex(0xFFD59A)), Color(nsColor: hex(0xFF8A2B)),
    ]

    static let spring = Animation.spring(response: 0.32, dampingFraction: 0.86)

    static func adaptive(light: NSColor, dark: NSColor) -> Color {
        Color(
            nsColor: NSColor(name: nil) { appearance in
                appearance.bestMatch(from: [.darkAqua, .aqua]) == .darkAqua ? dark : light
            })
    }

    static func hex(_ value: UInt32, _ alpha: CGFloat = 1) -> NSColor {
        NSColor(
            srgbRed: CGFloat((value >> 16) & 0xFF) / 255,
            green: CGFloat((value >> 8) & 0xFF) / 255,
            blue: CGFloat(value & 0xFF) / 255,
            alpha: alpha)
    }

    /// Colour of a white screen at a colour temperature, as a top/bottom gradient pair:
    /// blue-white at 6500 K through paper at ~4600 K to candle orange at 2700 K.
    static func screenTint(kelvin: Double) -> (top: Color, bottom: Color) {
        let t = 1 - (min(max(kelvin, kelvinRange.lowerBound), kelvinRange.upperBound) - kelvinRange.lowerBound)
            / (kelvinRange.upperBound - kelvinRange.lowerBound)
        let tops: [UInt32] = [0xF4F7FF, 0xFFF3E0, 0xFFE2BF]
        let bottoms: [UInt32] = [0xBFD2F5, 0xFFD7A3, 0xF59A4A]
        return (Color(nsColor: lerp(tops, t)), Color(nsColor: lerp(bottoms, t)))
    }

    /// Glow colour thrown by a screen at a colour temperature.
    static func glow(kelvin: Double) -> Color {
        screenTint(kelvin: kelvin).bottom
    }

    private static func lerp(_ stops: [UInt32], _ t: Double) -> NSColor {
        let scaled = t * Double(stops.count - 1)
        let i = min(Int(scaled), stops.count - 2)
        let f = CGFloat(scaled - Double(i))
        let a = hex(stops[i]), b = hex(stops[i + 1])
        return NSColor(
            srgbRed: a.redComponent + (b.redComponent - a.redComponent) * f,
            green: a.greenComponent + (b.greenComponent - a.greenComponent) * f,
            blue: a.blueComponent + (b.blueComponent - a.blueComponent) * f,
            alpha: 1)
    }
}

extension View {
    /// Animate with Lumen's spring, or not at all when Reduce Motion is on.
    func lumenAnimation<V: Equatable>(_ value: V, reduceMotion: Bool) -> some View {
        animation(reduceMotion ? nil : Lumen.spring, value: value)
    }

    func lumenCard(cornerRadius: CGFloat = 16) -> some View {
        background(
            RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
                .fill(Lumen.card)
                .overlay(
                    RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
                        .strokeBorder(Lumen.cardStroke, lineWidth: 1)
                )
        )
    }
}

// MARK: - Monitor Illustration

/// A small drawing of a display whose screen shows the real brightness and colour temperature.
struct LumenMonitor: View {
    /// 0–100.
    var brightness: Double
    var kelvin: Double
    var isLaptop = false
    var width: CGFloat = 144
    var showsWindows = true

    private var screenHeight: CGFloat { width * 0.62 }
    private var level: Double { min(max(brightness, 0), 100) / 100 }

    var body: some View {
        VStack(spacing: 0) {
            screen
                .padding(width * 0.028)
                .background(
                    RoundedRectangle(cornerRadius: width * 0.065, style: .continuous)
                        .fill(Lumen.bezel)
                )
                .shadow(color: Lumen.glow(kelvin: kelvin).opacity(0.45 * level), radius: width * 0.2)

            if isLaptop {
                UnevenRoundedRectangle(
                    bottomLeadingRadius: width * 0.03, bottomTrailingRadius: width * 0.03
                )
                .fill(Lumen.bezel)
                .frame(width: width * 1.16, height: width * 0.04)
            } else {
                Rectangle()
                    .fill(Lumen.bezel)
                    .frame(width: width * 0.11, height: width * 0.11)
                Capsule()
                    .fill(Lumen.bezel)
                    .frame(width: width * 0.39, height: max(width * 0.035, 3))
            }
        }
        .accessibilityHidden(true)
    }

    private var screen: some View {
        let tint = Lumen.screenTint(kelvin: kelvin)
        let radius = width * 0.042
        return RoundedRectangle(cornerRadius: radius, style: .continuous)
            .fill(LinearGradient(colors: [tint.top, tint.bottom], startPoint: .topLeading, endPoint: .bottomTrailing))
            .overlay(alignment: .topLeading) {
                if showsWindows {
                    GeometryReader { geo in
                        let w = geo.size.width, h = geo.size.height
                        Rectangle()
                            .fill(.white.opacity(0.55))
                            .frame(height: max(h * 0.06, 2))
                        RoundedRectangle(cornerRadius: 3)
                            .fill(.white.opacity(0.7))
                            .frame(width: w * 0.52, height: h * 0.54)
                            .shadow(color: .black.opacity(0.12), radius: 4, y: 2)
                            .offset(x: w * 0.16, y: h * 0.2)
                        RoundedRectangle(cornerRadius: 3)
                            .fill(.white.opacity(0.85))
                            .frame(width: w * 0.35, height: h * 0.42)
                            .shadow(color: .black.opacity(0.15), radius: 4, y: 2)
                            .offset(x: w * 0.54, y: h * 0.42)
                    }
                    .clipShape(RoundedRectangle(cornerRadius: radius, style: .continuous))
                }
            }
            // Dim the screen like the real panel: never fully black so the shape stays readable.
            .overlay(
                RoundedRectangle(cornerRadius: radius, style: .continuous)
                    .fill(Color.black.opacity((1 - level) * 0.72))
            )
            .frame(width: width * 0.944, height: screenHeight)
    }
}

// MARK: - Slider Base

/// Shared drag, keyboard and VoiceOver behaviour for Lumen sliders. The look is supplied by `track`,
/// which receives the position of the value along the track (0–1, left to right).
struct LumenSlider<Track: View>: View {
    @Binding var value: Double
    var range: ClosedRange<Double> = 0...100
    var step: Double = 1
    var keyboardStep: Double?
    /// When true the low end of `range` is on the right (used for colour temperature).
    var isReversed = false
    /// Horizontal space at each end that the value's centre can't reach (e.g. half a thumb).
    var inset: CGFloat = 0
    var height: CGFloat
    let accessibilityLabel: String
    var accessibilityValue: ((Double) -> String)?
    var onDrag: ((Double) -> Void)?
    var onCommit: (Double) -> Void = { _ in }
    @ViewBuilder var track: (_ fraction: Double, _ isActive: Bool) -> Track

    @Environment(\.isEnabled) private var isEnabled
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var isHovering = false
    @State private var isDragging = false
    @FocusState private var isFocused: Bool

    private var span: Double { max(range.upperBound - range.lowerBound, .ulpOfOne) }

    private var fraction: Double {
        let raw = min(max((value - range.lowerBound) / span, 0), 1)
        return isReversed ? 1 - raw : raw
    }

    var body: some View {
        GeometryReader { geo in
            let usable = max(geo.size.width - inset * 2, 1)
            track(fraction, isDragging || isHovering || isFocused)
                .frame(width: geo.size.width, height: geo.size.height)
                .contentShape(Rectangle())
                .gesture(
                    DragGesture(minimumDistance: 0)
                        .onChanged { gesture in
                            guard isEnabled else { return }
                            isDragging = true
                            var f = min(max((gesture.location.x - inset) / usable, 0), 1)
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
        .frame(height: height)
        .opacity(isEnabled ? 1 : 0.45)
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
        .lumenAnimation(isDragging, reduceMotion: reduceMotion)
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

// MARK: - Sliders

/// The large brightness bar: a glowing fill that warms toward the top of the range.
struct LumenBrightnessBar: View {
    @Binding var value: Double
    var kelvin: Double = 6500
    var accessibilityLabel = "Brightness"
    var onDrag: ((Double) -> Void)?
    var onCommit: (Double) -> Void

    private let height: CGFloat = 46
    private let radius: CGFloat = 14

    var body: some View {
        LumenSlider(
            value: $value, height: height, accessibilityLabel: accessibilityLabel,
            onDrag: onDrag, onCommit: onCommit
        ) { fraction, isActive in
            GeometryReader { geo in
                let fillWidth = max(height, geo.size.width * fraction)
                ZStack(alignment: .leading) {
                    RoundedRectangle(cornerRadius: radius, style: .continuous)
                        .fill(Lumen.track)

                    RoundedRectangle(cornerRadius: radius, style: .continuous)
                        .fill(
                            LinearGradient(
                                stops: [
                                    .init(color: Lumen.lightFill, location: 0.55),
                                    .init(color: Lumen.screenTint(kelvin: kelvin).bottom.opacity(0.55), location: 1),
                                ], startPoint: .leading, endPoint: .trailing)
                        )
                        .frame(width: fillWidth)
                        .shadow(color: Lumen.glow(kelvin: kelvin).opacity(0.35 * fraction), radius: 12)

                    Capsule()
                        .fill(Color.black.opacity(isActive ? 0.3 : 0.18))
                        .frame(width: 4, height: 16)
                        .offset(x: fillWidth - 14)

                    Image(systemName: "sun.min.fill")
                        .font(.system(size: 14, weight: .medium))
                        .foregroundStyle(Lumen.onLight)
                        .offset(x: 14)

                    // Hidden once the fill reaches it, so it never sits under the grip.
                    Image(systemName: "sun.max.fill")
                        .font(.system(size: 15, weight: .medium))
                        .foregroundStyle(Lumen.fg2)
                        .opacity(fillWidth > geo.size.width - 44 ? 0 : 1)
                        .frame(maxWidth: .infinity, alignment: .trailing)
                        .padding(.trailing, 14)
                }
            }
        }
    }
}

/// A thin track with a solid fill, for secondary values (contrast, volume, per-display rows).
struct LumenThinBar: View {
    @Binding var value: Double
    let accessibilityLabel: String
    var trackHeight: CGFloat = 4
    var tint: Color = Lumen.fg
    var onDrag: ((Double) -> Void)?
    var onCommit: (Double) -> Void

    var body: some View {
        LumenSlider(
            value: $value, height: 16, accessibilityLabel: accessibilityLabel,
            onDrag: onDrag, onCommit: onCommit
        ) { fraction, isActive in
            GeometryReader { geo in
                let h = isActive ? trackHeight + 2 : trackHeight
                ZStack(alignment: .leading) {
                    Capsule().fill(Lumen.track)
                    Capsule().fill(tint).frame(width: max(h, geo.size.width * fraction))
                }
                .frame(height: h)
                .frame(maxHeight: .infinity)
            }
        }
    }
}

/// Colour temperature slider: the track is the colour you get, cool on the left and warm on the right.
struct LumenKelvinBar: View {
    @Binding var kelvin: Double
    var onCommit: (Double) -> Void

    private let thumb: CGFloat = 22

    var body: some View {
        LumenSlider(
            value: $kelvin, range: Lumen.kelvinRange, step: 50, keyboardStep: 200,
            isReversed: true, inset: thumb / 2, height: thumb,
            accessibilityLabel: "Warmth",
            accessibilityValue: { "\(Int($0)) kelvin" },
            onCommit: onCommit
        ) { fraction, isActive in
            GeometryReader { geo in
                let usable = geo.size.width - thumb
                ZStack(alignment: .leading) {
                    Capsule()
                        .fill(LinearGradient(colors: Lumen.kelvinRamp, startPoint: .leading, endPoint: .trailing))
                        .frame(height: 10)
                    Circle()
                        .fill(.white)
                        .overlay(Circle().strokeBorder(Lumen.screenTint(kelvin: kelvin).bottom, lineWidth: 3))
                        .frame(width: thumb, height: thumb)
                        .shadow(color: .black.opacity(0.3), radius: 3, y: 1.5)
                        .scaleEffect(isActive ? 1.08 : 1)
                        .offset(x: usable * fraction)
                }
                .frame(maxHeight: .infinity)
            }
        }
    }
}

// MARK: - Buttons

/// Plain button with a hover wash, used for icon buttons and tiles.
struct LumenPressStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .scaleEffect(configuration.isPressed ? 0.97 : 1)
            .opacity(configuration.isPressed ? 0.85 : 1)
            .animation(.easeOut(duration: 0.12), value: configuration.isPressed)
    }
}

/// Small uppercase heading.
struct LumenEyebrow: View {
    let text: String

    var body: some View {
        Text(text)
            .font(.system(size: 9.5, weight: .semibold))
            .tracking(1.4)
            .textCase(.uppercase)
            .foregroundStyle(Lumen.fg2)
            .accessibilityAddTraits(.isHeader)
    }
}
