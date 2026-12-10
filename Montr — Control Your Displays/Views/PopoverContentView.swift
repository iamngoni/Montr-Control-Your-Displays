import SwiftUI

// MARK: - Main View

/// The menu bar popover. Follows the system appearance; the popover's own material is the background.
struct PopoverContentView: View {
    @ObservedObject private var displayManager = DisplayManager.shared
    /// Stable identifier of the selected display; `nil` means "All" when several are connected.
    @State private var selectedID: String?

    private var displays: [Display] { displayManager.displays }
    private var showsPicker: Bool { displays.count > 1 }

    private var selectedDisplay: Display? {
        if let selectedID, let display = displays.first(where: { $0.stableIdentifier == selectedID }) {
            return display
        }
        return showsPicker ? nil : displays.first
    }

    var body: some View {
        VStack(spacing: 12) {
            if displays.isEmpty {
                EmptyDisplayState()
            } else {
                if showsPicker {
                    DisplayPicker(displays: displays, selectedID: $selectedID)
                }

                if let display = selectedDisplay {
                    SingleDisplayPanel(display: display)
                        .id(display.stableIdentifier)
                } else {
                    AllDisplaysPanel(displays: displays)
                }
            }

            QuickToggles()

            ProfilesSection()

            Rectangle()
                .fill(Lumen.divider)
                .frame(height: 1)

            PopoverFooter(displays: displays)
        }
        .padding(14)
        .frame(width: 348)
        .fixedSize(horizontal: false, vertical: true)
        .onChange(of: displays.map(\.stableIdentifier)) { _, ids in
            if let selectedID, !ids.contains(selectedID) {
                self.selectedID = nil
            }
        }
    }
}

// MARK: - Display Picker

private struct DisplayPicker: View {
    let displays: [Display]
    @Binding var selectedID: String?

    @ObservedObject private var brightness = BrightnessController.shared
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    /// Up to four tiles share the width; more scroll sideways at a fixed size.
    private var scrolls: Bool { displays.count + 1 > 4 }

    var body: some View {
        if scrolls {
            ScrollView(.horizontal, showsIndicators: false) { tiles }
        } else {
            tiles
        }
    }

    private var tiles: some View {
        HStack(spacing: 6) {
            PickerTile(
                title: "All", systemImage: "square.grid.2x2", level: nil,
                isSelected: selectedID == nil, fixedWidth: scrolls ? 76 : nil,
                help: "Control every display together"
            ) { select(nil) }

            ForEach(displays) { display in
                PickerTile(
                    title: display.displayName,
                    systemImage: display.symbolName,
                    level: Double(brightness.getBrightness(for: display)),
                    isSelected: selectedID == display.stableIdentifier,
                    fixedWidth: scrolls ? 76 : nil,
                    help: display.displayName
                ) { select(display.stableIdentifier) }
            }
        }
    }

    private func select(_ id: String?) {
        if reduceMotion {
            selectedID = id
        } else {
            withAnimation(Lumen.spring) { selectedID = id }
        }
    }
}

private struct PickerTile: View {
    let title: String
    let systemImage: String
    /// Brightness 0–100 shown as a small bar; `nil` hides it.
    let level: Double?
    let isSelected: Bool
    let fixedWidth: CGFloat?
    let help: String
    let action: () -> Void

    @State private var isHovering = false

    var body: some View {
        Button(action: action) {
            VStack(spacing: 5) {
                Image(systemName: systemImage)
                    .font(.system(size: 15, weight: .regular))
                    .frame(height: 18)
                Text(title)
                    .font(.system(size: 10.5, weight: isSelected ? .semibold : .medium))
                    .lineLimit(1)
                    .truncationMode(.tail)
                    .padding(.horizontal, 6)

                ZStack(alignment: .leading) {
                    Capsule().fill(Lumen.track)
                    if let level {
                        Capsule()
                            .fill(isSelected ? Lumen.fg : Lumen.fg2)
                            .frame(width: max(3, 36 * level / 100))
                    }
                }
                .frame(width: 36, height: 3)
                .opacity(level == nil ? 0 : 1)
            }
            .foregroundStyle(isSelected || isHovering ? Lumen.fg : Lumen.fg2)
            .frame(maxWidth: fixedWidth == nil ? .infinity : nil)
            .frame(width: fixedWidth, height: 68)
            .background(
                RoundedRectangle(cornerRadius: 14, style: .continuous)
                    .fill(isSelected ? Lumen.chipSelected : (isHovering ? Lumen.hover : Lumen.card))
                    .overlay(
                        RoundedRectangle(cornerRadius: 14, style: .continuous)
                            .strokeBorder(isSelected ? Lumen.chipSelectedStroke : Lumen.cardStroke, lineWidth: 1)
                    )
                    .shadow(color: .black.opacity(isSelected ? 0.08 : 0), radius: 3, y: 1)
            )
            .contentShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
        }
        .buttonStyle(LumenPressStyle())
        .onHover { isHovering = $0 }
        .help(help)
        .accessibilityLabel(title)
        .accessibilityValue(level.map { "\(Int($0)) percent" } ?? "")
        .accessibilityAddTraits(isSelected ? .isSelected : [])
    }
}

// MARK: - Stage (hero card)

/// The stage card that holds the readout and the monitor drawing.
private struct StageCard<Content: View>: View {
    var glow: Color
    @ViewBuilder var content: Content

    var body: some View {
        ZStack(alignment: .topLeading) {
            LinearGradient(colors: [Lumen.heroTop, Lumen.heroBottom], startPoint: .top, endPoint: .bottom)
            RadialGradient(
                colors: [glow, glow.opacity(0)], center: UnitPoint(x: 0.74, y: 0.5),
                startRadius: 0, endRadius: 140)
            content
        }
        .frame(height: 178)
        .clipShape(RoundedRectangle(cornerRadius: 18, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 18, style: .continuous)
                .strokeBorder(Lumen.cardStroke, lineWidth: 1)
        )
    }
}

private struct StageReadout: View {
    let eyebrow: String
    let value: Int
    let caption: String
    let isNightShiftOn: Bool
    let kelvin: Int

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            LumenEyebrow(text: eyebrow)
                .padding(.leading, 2)

            HStack(alignment: .top, spacing: 2) {
                Text("\(value)")
                    .font(.system(size: value >= 100 ? 54 : 64, weight: .thin))
                    .monospacedDigit()
                    .tracking(-2)
                    .contentTransition(.numericText(value: Double(value)))
                    .foregroundStyle(Lumen.fg)
                Text("%")
                    .font(.system(size: 20, weight: .light))
                    .foregroundStyle(Lumen.fg2)
                    .padding(.top, 12)
            }
            .accessibilityElement(children: .combine)
            .accessibilityLabel("\(eyebrow) \(value) percent")

            Text(caption)
                .font(.system(size: 11, weight: .medium))
                .foregroundStyle(Lumen.fg2)
                .lineLimit(1)
                .truncationMode(.tail)
                .padding(.leading, 2)

            Spacer(minLength: 8)

            WarmthPill(isOn: isNightShiftOn, kelvin: kelvin)
        }
        .frame(maxWidth: 150, alignment: .leading)
        .padding(16)
    }
}

private struct WarmthPill: View {
    let isOn: Bool
    let kelvin: Int

    var body: some View {
        HStack(spacing: 5) {
            Image(systemName: isOn ? "moon.fill" : "sun.max")
                .font(.system(size: 9.5, weight: .semibold))
            Text(isOn ? "Night Shift · \(kelvin) K" : "Daylight · 6500 K")
                .font(.system(size: 10.5, weight: .semibold))
                .monospacedDigit()
        }
        .foregroundStyle(isOn ? Lumen.amberText : Lumen.fg2)
        .padding(.horizontal, 9)
        .padding(.vertical, 4)
        .background(Capsule().fill(isOn ? Lumen.amberSoft : Lumen.card))
    }
}

// MARK: - Single Display

private struct SingleDisplayPanel: View {
    let display: Display

    @ObservedObject private var brightnessController = BrightnessController.shared
    @ObservedObject private var colorTemp = ColorTemperatureController.shared
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var brightness: Double = 100
    @State private var contrast: Double = 75
    @State private var volume: Double = 50
    @State private var isMuted = false
    @State private var kelvin: Double = 6500

    private var supportsVolume: Bool { brightnessController.supportsVolume(for: display) }
    private var supportsContrast: Bool { display.supportsDDC && !display.isBuiltIn }
    /// What the screen actually looks like: daylight when Night Shift is off.
    private var shownKelvin: Double { colorTemp.isEnabled ? kelvin : 6500 }

    var body: some View {
        VStack(spacing: 12) {
            StageCard(glow: Lumen.glow(kelvin: shownKelvin).opacity(0.35 * brightness / 100)) {
                LumenMonitor(
                    brightness: brightness, kelvin: shownKelvin, isLaptop: display.isBuiltIn,
                    width: display.isBuiltIn ? 116 : 132
                )
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .trailing)
                .padding(.trailing, display.isBuiltIn ? 24 : 18)
                .padding(.top, 10)

                StageReadout(
                    eyebrow: "Brightness",
                    value: Int(brightness.rounded()),
                    caption: "\(display.displayName) · \(display.controlMethodBadge)",
                    isNightShiftOn: colorTemp.isEnabled,
                    kelvin: Int(kelvin)
                )
            }
            .help(display.controlMethodHelp)
            .lumenAnimation(brightness, reduceMotion: reduceMotion)

            LumenBrightnessBar(value: $brightness, kelvin: shownKelvin) { value in
                Task { await brightnessController.setBrightness(for: display, value: Int(value)) }
            }

            VStack(spacing: 12) {
                WarmthSection(kelvin: $kelvin, isNightShiftOn: colorTemp.isEnabled) { value in
                    Task {
                        await colorTemp.setTemperatureForSingleDisplay(display, kelvin: Int(value))
                        await colorTemp.enable()
                    }
                }

                if supportsContrast || supportsVolume {
                    Rectangle().fill(Lumen.divider).frame(height: 1)

                    HStack(spacing: 18) {
                        if supportsContrast {
                            MiniControl(title: "Contrast", systemImage: "circle.lefthalf.filled", value: $contrast) {
                                value in
                                Task { await brightnessController.setContrast(for: display, value: Int(value)) }
                            }
                        }
                        if supportsVolume {
                            VolumeMiniControl(
                                volume: $volume, isMuted: isMuted,
                                onToggleMute: { Task { await brightnessController.toggleMute(for: display) } },
                                onDrag: {
                                    if isMuted {
                                        isMuted = false
                                        Task { await brightnessController.setMuted(for: display, muted: false) }
                                    }
                                },
                                onCommit: { value in
                                    Task { await brightnessController.setVolume(for: display, value: Int(value)) }
                                })
                        }
                    }
                }
            }
            .padding(14)
            .lumenCard()
        }
        .onAppear {
            brightness = Double(brightnessController.getBrightness(for: display))
            kelvin = Double(colorTemp.getTemperature(for: display))
            if supportsContrast { contrast = Double(brightnessController.getContrast(for: display)) }
            if supportsVolume {
                volume = Double(brightnessController.getVolume(for: display))
                isMuted = brightnessController.isMuted(for: display)
            }
        }
        .onChange(of: brightnessController.displayBrightness[display.stableIdentifier]) { _, newValue in
            if let newValue { brightness = Double(newValue) }
        }
        .onChange(of: brightnessController.displayContrast[display.stableIdentifier]) { _, newValue in
            if let newValue { contrast = Double(newValue) }
        }
        .onChange(of: brightnessController.displayVolume[display.stableIdentifier]) { _, newValue in
            if let newValue { volume = Double(newValue) }
        }
        .onChange(of: brightnessController.displayMuted[display.stableIdentifier]) { _, newValue in
            if let newValue { isMuted = newValue }
        }
        .onChange(of: colorTemp.perDisplayTemperature[display.stableIdentifier]) { _, newValue in
            if let newValue { kelvin = Double(newValue) }
        }
        .onChange(of: colorTemp.globalTemperature) { _, newValue in
            if colorTemp.schedule.applyToAllDisplays { kelvin = Double(newValue) }
        }
    }
}

// MARK: - All Displays

private struct AllDisplaysPanel: View {
    let displays: [Display]

    @ObservedObject private var brightnessController = BrightnessController.shared
    @ObservedObject private var colorTemp = ColorTemperatureController.shared
    @State private var master: Double = 100
    @State private var isDraggingMaster = false
    @State private var contrast: Double = 75
    @State private var volume: Double = 50
    @State private var isMuted = false
    @State private var kelvin: Double = 6500

    private var volumeDisplays: [Display] { displays.filter { brightnessController.supportsVolume(for: $0) } }
    private var contrastDisplays: [Display] { displays.filter { $0.supportsDDC && !$0.isBuiltIn } }
    private var shownKelvin: Double { colorTemp.isEnabled ? kelvin : 6500 }

    private var averageBrightness: Double {
        guard !displays.isEmpty else { return 100 }
        return Double(displays.reduce(0) { $0 + brightnessController.getBrightness(for: $1) }) / Double(displays.count)
    }

    private func level(of display: Display) -> Double {
        isDraggingMaster ? master : Double(brightnessController.getBrightness(for: display))
    }

    var body: some View {
        VStack(spacing: 12) {
            StageCard(glow: Lumen.glow(kelvin: shownKelvin).opacity(0.3 * master / 100)) {
                MonitorLineup(displays: Array(displays.prefix(3)), kelvin: shownKelvin, level: level(of:))
                    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .trailing)
                    .padding(.trailing, 12)
                    .padding(.top, 4)

                StageReadout(
                    eyebrow: "All displays",
                    value: Int(master.rounded()),
                    caption: "Average of \(displays.count) · moves together",
                    isNightShiftOn: colorTemp.isEnabled,
                    kelvin: Int(kelvin)
                )
            }

            LumenBrightnessBar(
                value: $master, kelvin: shownKelvin, accessibilityLabel: "Brightness for all displays",
                onDrag: { _ in isDraggingMaster = true }
            ) { value in
                isDraggingMaster = false
                Task {
                    for display in displays {
                        await brightnessController.setBrightness(for: display, value: Int(value))
                    }
                }
            }

            VStack(spacing: 12) {
                ForEach(displays) { display in
                    DisplayLevelRow(display: display, overrideLevel: isDraggingMaster ? master : nil)
                }
            }
            .padding(14)
            .lumenCard()

            VStack(spacing: 12) {
                WarmthSection(kelvin: $kelvin, isNightShiftOn: colorTemp.isEnabled) { value in
                    Task {
                        await colorTemp.setGlobalTemperature(Int(value))
                        await colorTemp.enable()
                    }
                }

                if !contrastDisplays.isEmpty || !volumeDisplays.isEmpty {
                    Rectangle().fill(Lumen.divider).frame(height: 1)

                    HStack(spacing: 18) {
                        if !contrastDisplays.isEmpty {
                            MiniControl(title: "Contrast", systemImage: "circle.lefthalf.filled", value: $contrast) {
                                value in
                                Task {
                                    for display in contrastDisplays {
                                        await brightnessController.setContrast(for: display, value: Int(value))
                                    }
                                }
                            }
                        }
                        if !volumeDisplays.isEmpty {
                            VolumeMiniControl(
                                volume: $volume, isMuted: isMuted,
                                onToggleMute: { setMuted(!isMuted) },
                                onDrag: { if isMuted { setMuted(false) } },
                                onCommit: { value in
                                    Task {
                                        for display in volumeDisplays {
                                            await brightnessController.setVolume(for: display, value: Int(value))
                                        }
                                    }
                                })
                        }
                    }
                }
            }
            .padding(14)
            .lumenCard()
        }
        .onAppear {
            master = averageBrightness
            if !contrastDisplays.isEmpty {
                contrast = Double(contrastDisplays.reduce(0) { $0 + brightnessController.getContrast(for: $1) })
                    / Double(contrastDisplays.count)
            }
            if !volumeDisplays.isEmpty {
                volume = Double(volumeDisplays.reduce(0) { $0 + brightnessController.getVolume(for: $1) })
                    / Double(volumeDisplays.count)
                isMuted = volumeDisplays.allSatisfy { brightnessController.isMuted(for: $0) }
            }
            kelvin = Double(colorTemp.globalTemperature)
        }
        .onChange(of: brightnessController.displayBrightness) { _, _ in
            if !isDraggingMaster { master = averageBrightness }
        }
        .onChange(of: colorTemp.globalTemperature) { _, newValue in
            kelvin = Double(newValue)
        }
    }

    private func setMuted(_ muted: Bool) {
        isMuted = muted
        let targets = volumeDisplays
        Task {
            for display in targets {
                await brightnessController.setMuted(for: display, muted: muted)
            }
        }
    }
}

/// Up to three monitors side by side, each lit by its own brightness. The first stands in the middle.
private struct MonitorLineup: View {
    let displays: [Display]
    let kelvin: Double
    let level: (Display) -> Double

    var body: some View {
        let ordered: [Display] =
            displays.count == 3 ? [displays[1], displays[0], displays[2]] : displays
        HStack(alignment: .bottom, spacing: -14) {
            ForEach(ordered) { display in
                let isCentre = display.id == displays.first?.id
                LumenMonitor(
                    brightness: level(display), kelvin: kelvin, isLaptop: display.isBuiltIn,
                    width: isCentre ? 78 : 60, showsWindows: isCentre
                )
                .zIndex(isCentre ? 1 : 0)
                .shadow(color: .black.opacity(0.35), radius: 6, y: 3)
                .padding(.bottom, isCentre ? 14 : 0)
            }
        }
        .padding(.bottom, 20)
    }
}

private struct DisplayLevelRow: View {
    let display: Display
    /// While the master slider is dragged, every row follows it.
    let overrideLevel: Double?

    @ObservedObject private var brightnessController = BrightnessController.shared
    @State private var value: Double = 100

    var body: some View {
        HStack(spacing: 10) {
            Image(systemName: display.symbolName)
                .font(.system(size: 12))
                .foregroundStyle(Lumen.fg3)
                .frame(width: 16)
                .accessibilityHidden(true)

            Text(display.displayName)
                .font(.system(size: 12, weight: .medium))
                .foregroundStyle(Lumen.fg)
                .lineLimit(1)
                .truncationMode(.tail)
                .frame(width: 100, alignment: .leading)
                .help(display.displayName)

            LumenThinBar(
                value: Binding(get: { overrideLevel ?? value }, set: { value = $0 }),
                accessibilityLabel: "\(display.displayName) brightness", trackHeight: 6
            ) { newValue in
                Task { await brightnessController.setBrightness(for: display, value: Int(newValue)) }
            }

            Text("\(Int((overrideLevel ?? value).rounded()))")
                .font(.system(size: 12, weight: .semibold).monospacedDigit())
                .foregroundStyle(Lumen.fg3)
                .frame(width: 26, alignment: .trailing)
                .accessibilityHidden(true)
        }
        .onAppear { value = Double(brightnessController.getBrightness(for: display)) }
        .onChange(of: brightnessController.displayBrightness[display.stableIdentifier]) { _, newValue in
            if let newValue { value = Double(newValue) }
        }
    }
}

// MARK: - Warmth & Mini Controls

private struct WarmthSection: View {
    @Binding var kelvin: Double
    let isNightShiftOn: Bool
    let onCommit: (Double) -> Void

    var body: some View {
        VStack(spacing: 10) {
            HStack {
                HStack(spacing: 6) {
                    Image(systemName: "thermometer.sun")
                    Text("Warmth")
                }
                .font(.system(size: 13, weight: .semibold))
                .foregroundStyle(Lumen.fg)

                Spacer()

                Text(isNightShiftOn ? "\(Int(kelvin)) K" : "Off")
                    .font(.system(size: 12, weight: .semibold).monospacedDigit())
                    .foregroundStyle(isNightShiftOn ? Lumen.amberText : Lumen.fg2)
                    .contentTransition(.numericText(value: kelvin))
            }

            LumenKelvinBar(kelvin: $kelvin, onCommit: onCommit)
                .help(isNightShiftOn ? "Colour temperature" : "Drag to turn on Night Shift at this warmth")

            HStack {
                Text("6500 K  Daylight")
                Spacer()
                Text("Candle  2700 K")
            }
            .font(.system(size: 10, weight: .medium))
            .foregroundStyle(Lumen.fg2)
            .accessibilityHidden(true)
        }
    }
}

private struct MiniControl: View {
    let title: String
    let systemImage: String
    @Binding var value: Double
    var valueText: String?
    var isDimmed = false
    var iconAction: (() -> Void)?
    var iconHelp: String?
    var onDrag: ((Double) -> Void)?
    let onCommit: (Double) -> Void

    var body: some View {
        VStack(spacing: 8) {
            HStack(spacing: 5) {
                if let iconAction {
                    Button(action: iconAction) { icon }
                        .buttonStyle(LumenPressStyle())
                        .help(iconHelp ?? title)
                        .accessibilityLabel(iconHelp ?? title)
                } else {
                    icon.accessibilityHidden(true)
                }
                Text(title)
                    .font(.system(size: 12, weight: .medium))
                    .foregroundStyle(Lumen.fg3)
                Spacer(minLength: 4)
                Text(valueText ?? "\(Int(value.rounded()))")
                    .font(.system(size: 12, weight: .semibold).monospacedDigit())
                    .foregroundStyle(isDimmed ? Lumen.fg2 : Lumen.fg)
            }
            LumenThinBar(
                value: $value, accessibilityLabel: title, tint: isDimmed ? Lumen.fg2 : Lumen.fg,
                onDrag: onDrag, onCommit: onCommit)
        }
    }

    private var icon: some View {
        Image(systemName: systemImage)
            .font(.system(size: 11, weight: .medium))
            .foregroundStyle(Lumen.fg3)
            .frame(width: 14)
    }
}

private struct VolumeMiniControl: View {
    @Binding var volume: Double
    let isMuted: Bool
    let onToggleMute: () -> Void
    let onDrag: () -> Void
    let onCommit: (Double) -> Void

    var body: some View {
        MiniControl(
            title: "Volume",
            systemImage: isMuted ? "speaker.slash.fill" : "speaker.wave.2.fill",
            value: $volume,
            valueText: isMuted ? "Muted" : nil,
            isDimmed: isMuted,
            iconAction: onToggleMute,
            iconHelp: isMuted ? "Unmute" : "Mute",
            onDrag: { _ in onDrag() },
            onCommit: onCommit)
    }
}

// MARK: - Quick Toggles

private struct QuickToggles: View {
    @ObservedObject private var brightnessController = BrightnessController.shared
    @ObservedObject private var colorTemp = ColorTemperatureController.shared
    @ObservedObject private var sun = SunriseSunsetService.shared
    /// Not observable (plain UserDefaults); read on each render of the tiles.
    private var quickDimLevel: Int { SettingsManager.shared.quickDimPercentage }

    var body: some View {
        HStack(spacing: 8) {
            ToggleTile(
                title: "Night Shift",
                subtitle: NightShiftStatus.subtitle(
                    isOn: colorTemp.isEnabled, schedule: colorTemp.schedule,
                    sunrise: sun.sunrise, sunset: sun.sunset),
                systemImage: "moon.fill",
                isOn: colorTemp.isEnabled
            ) {
                Task { await colorTemp.toggle() }
            }

            ToggleTile(
                title: "Quick Dim",
                subtitle: "\(brightnessController.quickDimEnabled ? "On" : "Off") · \(quickDimLevel)%",
                systemImage: "sun.min.fill",
                isOn: brightnessController.quickDimEnabled
            ) {
                Task { await brightnessController.toggleQuickDim() }
            }
            .help(
                brightnessController.quickDimEnabled
                    ? "Restore brightness" : "Dim every display to \(quickDimLevel)%")
        }
    }
}

private struct ToggleTile: View {
    let title: String
    let subtitle: String
    let systemImage: String
    let isOn: Bool
    let action: () -> Void

    @State private var isHovering = false
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        Button(action: action) {
            HStack(spacing: 10) {
                Image(systemName: systemImage)
                    .font(.system(size: 14, weight: .medium))
                    .foregroundStyle(isOn ? Color(nsColor: Lumen.hex(0x1C1C1E)) : Lumen.fg)
                    .frame(width: 32, height: 32)
                    .background(Circle().fill(isOn ? Lumen.amber : Lumen.toggleOff))

                VStack(alignment: .leading, spacing: 1) {
                    Text(title)
                        .font(.system(size: 12.5, weight: .semibold))
                        .foregroundStyle(Lumen.fg)
                    Text(subtitle)
                        .font(.system(size: 10.5, weight: .medium))
                        .foregroundStyle(isOn ? Lumen.amberText : Lumen.fg2)
                        .lineLimit(1)
                        .minimumScaleFactor(0.85)
                }
                Spacer(minLength: 0)
            }
            .padding(.horizontal, 12)
            .padding(.vertical, 10)
            .frame(maxWidth: .infinity)
            .background(
                RoundedRectangle(cornerRadius: 16, style: .continuous)
                    .fill(isOn ? Lumen.amberSoft : (isHovering ? Lumen.hover : Lumen.card))
                    .overlay(
                        RoundedRectangle(cornerRadius: 16, style: .continuous)
                            .strokeBorder(isOn ? Lumen.amberStroke : Lumen.cardStroke, lineWidth: 1)
                    )
            )
            .contentShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
        }
        .buttonStyle(LumenPressStyle())
        .onHover { isHovering = $0 }
        .lumenAnimation(isOn, reduceMotion: reduceMotion)
        .accessibilityLabel(title)
        .accessibilityValue(subtitle)
        .accessibilityAddTraits(isOn ? .isSelected : [])
    }
}

/// When Night Shift will next change, in words that fit a tile: "Until 7:00 AM", "From 10:00 PM".
enum NightShiftStatus {
    static func subtitle(
        isOn: Bool, schedule: NightShiftSchedule, sunrise: Date?, sunset: Date?, now: Date = Date()
    ) -> String {
        switch schedule.mode {
        case .manual:
            return isOn ? "On · manual" : "Off"
        case .sunsetToSunrise:
            if isOn {
                return sunrise.map { "Until \(format(next($0, after: now)))" } ?? "Until sunrise"
            }
            return sunset.map { "From \(format(next($0, after: now)))" } ?? "From sunset"
        case .custom:
            guard let range = schedule.customTimeRange else { return isOn ? "On" : "Off" }
            return isOn ? "Until \(format(range.end))" : "From \(format(range.start))"
        }
    }

    /// The next time this clock time happens: today's if it's still ahead, otherwise tomorrow's.
    static func next(_ date: Date, after now: Date) -> Date {
        let calendar = Calendar.current
        let time = calendar.dateComponents([.hour, .minute], from: date)
        return calendar.nextDate(after: now, matching: time, matchingPolicy: .nextTime) ?? date
    }

    static func format(_ date: Date) -> String {
        date.formatted(date: .omitted, time: .shortened)
    }

    static func format(_ time: TimeOfDay) -> String {
        let date = Calendar.current.date(bySettingHour: time.hour, minute: time.minute, second: 0, of: Date()) ?? Date()
        return format(date)
    }
}

// MARK: - Profiles

private struct ProfilesSection: View {
    @ObservedObject private var profileManager = ProfileManager.shared
    @State private var showingNewProfile = false
    @State private var newProfileName = ""

    private var trimmedName: String {
        newProfileName.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            LumenEyebrow(text: "Profiles")
                .padding(.leading, 2)

            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 6) {
                    ForEach(profileManager.profiles) { profile in
                        ProfileChip(
                            name: profile.name,
                            isActive: profileManager.activeProfile?.id == profile.id
                        ) {
                            Task { await profileManager.applyProfile(profile) }
                        }
                    }

                    Button {
                        showingNewProfile = true
                    } label: {
                        FooterIcon(systemImage: "plus", shape: .circle)
                    }
                    .buttonStyle(LumenPressStyle())
                    .help("Save current settings as a new profile")
                    .accessibilityLabel("New profile")

                    if profileManager.profiles.isEmpty {
                        Text("Save your current setup as a profile")
                            .font(.system(size: 11))
                            .foregroundStyle(Lumen.fg2)
                    }
                }
                .padding(.horizontal, 2)
            }
        }
        .alert("New Profile", isPresented: $showingNewProfile) {
            TextField("Profile name", text: $newProfileName)
            Button("Cancel", role: .cancel) { newProfileName = "" }
            Button("Create") {
                let name = trimmedName
                newProfileName = ""
                guard !name.isEmpty else { return }
                Task { _ = await profileManager.createProfile(name: name) }
            }
            .disabled(trimmedName.isEmpty)
        } message: {
            Text("The profile saves the current brightness, contrast and Night Shift settings for every display.")
        }
    }
}

private struct ProfileChip: View {
    let name: String
    let isActive: Bool
    let action: () -> Void

    @State private var isHovering = false

    var body: some View {
        Button(action: action) {
            HStack(spacing: 5) {
                Image(systemName: Self.symbol(for: name))
                    .font(.system(size: 10.5, weight: .semibold))
                Text(name)
                    .font(.system(size: 11.5, weight: .semibold))
                    .lineLimit(1)
            }
            .foregroundStyle(isActive ? Lumen.fgInverse : (isHovering ? Lumen.fg : Lumen.fg3))
            .frame(maxWidth: 140)
            .padding(.horizontal, 10)
            .padding(.vertical, 6)
            .background(
                Capsule()
                    .fill(isActive ? Lumen.fg : (isHovering ? Lumen.hover : Lumen.card))
                    .overlay(Capsule().strokeBorder(isActive ? Color.clear : Lumen.cardStroke, lineWidth: 1))
            )
            .contentShape(Capsule())
        }
        .buttonStyle(LumenPressStyle())
        .onHover { isHovering = $0 }
        .help(isActive ? "\(name) (active)" : "Apply \(name)")
        .accessibilityAddTraits(isActive ? .isSelected : [])
    }

    /// Pick an icon from the profile's name; anything unrecognised gets a neutral one.
    static func symbol(for name: String) -> String {
        let n = name.lowercased()
        let table: [([String], String)] = [
            (["night", "sleep", "evening", "bed"], "moon.stars.fill"),
            (["movie", "cinema", "film", "tv", "watch"], "film"),
            (["work", "focus", "code", "office"], "scope"),
            (["read", "book"], "book"),
            (["game", "gaming", "play"], "gamecontroller"),
            (["photo", "design", "colour", "color"], "paintpalette"),
            (["day", "morning", "bright", "sun"], "sun.max"),
        ]
        return table.first { keys, _ in keys.contains { n.contains($0) } }?.1 ?? "circle.hexagongrid"
    }
}

// MARK: - Footer

private struct PopoverFooter: View {
    let displays: [Display]

    @ObservedObject private var brightnessController = BrightnessController.shared

    private var notResponding: Int {
        displays.filter { !brightnessController.isResponding($0) }.count
    }

    private var summary: String {
        let count: String
        switch displays.count {
        case 0: return "No displays"
        case 1: count = "1 display"
        default: count = "\(displays.count) displays"
        }
        if notResponding == 0 {
            return displays.count == 1 ? "\(count) · responding" : "\(count) · all responding"
        }
        return "\(count) · \(notResponding) not responding"
    }

    var body: some View {
        HStack {
            HStack(spacing: 6) {
                Circle()
                    .fill(displays.isEmpty ? Lumen.fg2 : (notResponding == 0 ? Lumen.green : Lumen.red))
                    .frame(width: 6, height: 6)
                Text(summary)
                    .font(.system(size: 11, weight: .medium))
                    .foregroundStyle(Lumen.fg2)
            }
            .accessibilityElement(children: .combine)
            .help(
                notResponding == 0
                    ? "Every display accepted its last brightness command"
                    : "A display didn't answer over DDC/CI, so Montr is dimming it in software")

            Spacer()

            HStack(spacing: 4) {
                SettingsLink {
                    FooterIcon(systemImage: "gearshape")
                }
                .buttonStyle(LumenPressStyle())
                .help("Settings")
                .accessibilityLabel("Settings")

                Button {
                    NSApp.terminate(nil)
                } label: {
                    FooterIcon(systemImage: "power")
                }
                .buttonStyle(LumenPressStyle())
                .help("Quit Montr")
                .accessibilityLabel("Quit Montr")
            }
        }
        .padding(.horizontal, 2)
    }
}

private struct FooterIcon: View {
    enum Shape { case rounded, circle }

    let systemImage: String
    var shape: Shape = .rounded
    @State private var isHovering = false

    var body: some View {
        Image(systemName: systemImage)
            .font(.system(size: 13, weight: .medium))
            .foregroundStyle(isHovering ? Lumen.fg : Lumen.fg3)
            .frame(width: 28, height: 28)
            .background {
                let fill = isHovering ? Lumen.hover : Lumen.card
                switch shape {
                case .rounded: RoundedRectangle(cornerRadius: 8, style: .continuous).fill(fill)
                case .circle: Circle().fill(fill).overlay(Circle().strokeBorder(Lumen.cardStroke, lineWidth: 1))
                }
            }
            .contentShape(Rectangle())
            .onHover { isHovering = $0 }
    }
}

// MARK: - Empty State

private struct EmptyDisplayState: View {
    @ObservedObject private var displayManager = DisplayManager.shared

    var body: some View {
        VStack(spacing: 12) {
            LumenMonitor(brightness: 8, kelvin: 6500, width: 96, showsWindows: false)

            VStack(spacing: 4) {
                Text("No displays found")
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundStyle(Lumen.fg)
                Text("Montr picks up displays as soon as they're connected.")
                    .font(.system(size: 11))
                    .foregroundStyle(Lumen.fg2)
                    .multilineTextAlignment(.center)
            }

            Button {
                Task { await displayManager.refreshDisplays() }
            } label: {
                Label("Scan again", systemImage: "arrow.clockwise")
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundStyle(Lumen.fg)
                    .padding(.horizontal, 12)
                    .padding(.vertical, 6)
                    .background(Capsule().fill(Lumen.card))
            }
            .buttonStyle(LumenPressStyle())
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 24)
        .lumenCard(cornerRadius: 18)
    }
}

// MARK: - Preview

#Preview {
    PopoverContentView()
}
