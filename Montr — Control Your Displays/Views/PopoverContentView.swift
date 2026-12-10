import SwiftUI

// MARK: - Main View

struct PopoverContentView: View {
    @StateObject private var displayManager = DisplayManager.shared
    @StateObject private var brightnessController = BrightnessController.shared
    @StateObject private var colorTempController = ColorTemperatureController.shared
    @StateObject private var profileManager = ProfileManager.shared
    @State private var selectedDisplayIndex: Int = 0

    var body: some View {
        VStack(spacing: 0) {
            headerView
                .padding(.horizontal, MontrTheme.Spacing.l)
                .padding(.top, MontrTheme.Spacing.l)
                .padding(.bottom, MontrTheme.Spacing.m)

            ScrollView(.vertical, showsIndicators: false) {
                VStack(spacing: MontrTheme.Spacing.l) {
                    if displayManager.displays.isEmpty {
                        EmptyDisplayState()
                    } else {
                        VStack(spacing: 0) {
                            // Tab bar (index 0 = All, 1+ = individual displays)
                            DisplayTabBar(
                                displays: displayManager.displays,
                                selectedIndex: $selectedDisplayIndex,
                                showAllTab: displayManager.displays.count > 1
                            )

                            if selectedDisplayIndex == 0 && displayManager.displays.count > 1 {
                                AllDisplaysContent(displays: displayManager.displays)
                            } else {
                                let displayIndex =
                                    displayManager.displays.count > 1
                                    ? selectedDisplayIndex - 1 : selectedDisplayIndex
                                if displayIndex >= 0 && displayIndex < displayManager.displays.count {
                                    DisplayTabContent(display: displayManager.displays[displayIndex])
                                        .id(displayManager.displays[displayIndex].id)
                                }
                            }
                        }
                        .background(
                            RoundedRectangle(cornerRadius: MontrTheme.Radius.large)
                                .fill(MontrTheme.cardBackground)
                        )
                    }

                    ProfilesSection()
                }
                .padding(.horizontal, MontrTheme.Spacing.l)
            }

            Spacer(minLength: MontrTheme.Spacing.m)

            footerView
                .padding(.horizontal, MontrTheme.Spacing.l)
                .padding(.bottom, MontrTheme.Spacing.m)
        }
        .frame(width: 360, height: 420)
        .background(MontrTheme.background)
        .environment(\.colorScheme, .dark)
        .onChange(of: displayManager.displays.count) { _, newCount in
            // Index 0 = "All" (only shown if > 1 display), index 1+ = individual displays
            let maxIndex = newCount > 1 ? newCount : max(0, newCount - 1)
            if selectedDisplayIndex > maxIndex {
                selectedDisplayIndex = 0
            }
        }
    }

    // MARK: - Header

    private var headerView: some View {
        HStack(spacing: MontrTheme.Spacing.s) {
            HStack(spacing: MontrTheme.Spacing.s) {
                ZStack {
                    RoundedRectangle(cornerRadius: MontrTheme.Radius.small)
                        .fill(MontrTheme.teal)
                        .frame(width: 24, height: 24)

                    Image(systemName: "display")
                        .font(.system(size: 11, weight: .semibold))
                        .foregroundColor(.black)
                }
                .accessibilityHidden(true)

                Text("Montr")
                    .font(.system(size: 15, weight: .semibold))
                    .foregroundColor(MontrTheme.textPrimary)
            }

            Spacer()

            QuickDimButton()

            SettingsLink {
                Image(systemName: "gearshape.fill")
                    .font(.system(size: 14))
                    .foregroundColor(MontrTheme.textSecondary)
                    .frame(width: 18, height: 18)
            }
            .buttonStyle(MontrPlainButtonStyle())
            .help("Settings")
            .accessibilityLabel("Settings")
        }
    }

    // MARK: - Footer

    private var footerView: some View {
        HStack {
            Text(appVersion)
                .font(MontrTheme.Font.caption)
                .foregroundColor(MontrTheme.textSecondary)

            Spacer()

            HStack(spacing: MontrTheme.Spacing.xs) {
                Circle()
                    .fill(
                        displayManager.displays.isEmpty
                            ? MontrTheme.textSecondary : MontrTheme.connectedGreen
                    )
                    .frame(width: 6, height: 6)

                Text(connectionSummary)
                    .font(MontrTheme.Font.caption)
                    .foregroundColor(MontrTheme.textSecondary)
            }
            .accessibilityElement(children: .combine)
        }
    }

    private var connectionSummary: String {
        switch displayManager.displays.count {
        case 0: return "No displays"
        case 1: return "1 display"
        case let count: return "\(count) displays"
        }
    }

    private var appVersion: String {
        let version = Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "1.0"
        return "v\(version)"
    }
}

// MARK: - Quick Dim Button

private struct QuickDimButton: View {
    @StateObject private var brightnessController = BrightnessController.shared
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var isHovering = false

    private var isOn: Bool { brightnessController.quickDimEnabled }

    var body: some View {
        Button {
            Task { await brightnessController.toggleQuickDim() }
        } label: {
            HStack(spacing: MontrTheme.Spacing.xs) {
                Image(systemName: "sun.min.fill")
                    .font(.system(size: 11, weight: .medium))

                Text("Quick Dim")
                    .font(MontrTheme.Font.calloutMedium)
            }
            .foregroundColor(isOn ? .black : (isHovering ? MontrTheme.textPrimary : MontrTheme.textSecondary))
            .padding(.horizontal, MontrTheme.Spacing.m)
            .padding(.vertical, MontrTheme.Spacing.xs)
            .background(
                Capsule()
                    .fill(isOn ? MontrTheme.teal : (isHovering ? MontrTheme.hoverFill : .clear))
                    .overlay(
                        Capsule()
                            .strokeBorder(
                                isOn ? Color.clear : MontrTheme.textSecondary.opacity(0.35),
                                lineWidth: 1)
                    )
            )
            .contentShape(Capsule())
        }
        .buttonStyle(.plain)
        .onHover { isHovering = $0 }
        .montrAnimation(isOn, reduceMotion: reduceMotion)
        .help(
            isOn
                ? "Restore brightness"
                : "Dim all displays to \(SettingsManager.shared.quickDimPercentage)%"
        )
        .accessibilityValue(isOn ? "On" : "Off")
        .accessibilityAddTraits(isOn ? .isSelected : [])
    }
}

// MARK: - Display Tab Bar

private struct DisplayTabBar: View {
    let displays: [Display]
    @Binding var selectedIndex: Int
    var showAllTab: Bool = false

    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: MontrTheme.Spacing.xxs) {
                if showAllTab {
                    TabChip(
                        title: "All",
                        systemImage: "rectangle.on.rectangle",
                        isSelected: selectedIndex == 0,
                        help: "Control all displays together"
                    ) {
                        select(0)
                    }
                }

                ForEach(Array(displays.enumerated()), id: \.element.id) { index, display in
                    let tabIndex = showAllTab ? index + 1 : index

                    TabChip(
                        title: display.displayName,
                        systemImage: display.symbolName,
                        isSelected: tabIndex == selectedIndex,
                        help: display.displayName
                    ) {
                        select(tabIndex)
                    }
                }
            }
            .padding(.horizontal, MontrTheme.Spacing.xxs)
            .padding(.vertical, MontrTheme.Spacing.s)
        }
        .overlay(alignment: .bottom) {
            Rectangle()
                .fill(MontrTheme.divider)
                .frame(height: 1)
        }
    }

    private func select(_ index: Int) {
        if reduceMotion {
            selectedIndex = index
        } else {
            withAnimation(MontrTheme.motion) { selectedIndex = index }
        }
    }
}

private struct TabChip: View {
    let title: String
    let systemImage: String
    let isSelected: Bool
    let help: String
    let action: () -> Void

    @State private var isHovering = false

    var body: some View {
        Button(action: action) {
            HStack(spacing: MontrTheme.Spacing.xs) {
                Image(systemName: systemImage)
                    .font(.system(size: 10, weight: .medium))
                    .accessibilityHidden(true)

                Text(title)
                    .font(.system(size: 12, weight: isSelected ? .semibold : .medium))
                    .lineLimit(1)
                    .truncationMode(.tail)
            }
            .foregroundColor(
                isSelected
                    ? MontrTheme.teal : (isHovering ? MontrTheme.textPrimary : MontrTheme.textSecondary)
            )
            .frame(maxWidth: 150)
            .padding(.horizontal, MontrTheme.Spacing.m)
            .padding(.vertical, MontrTheme.Spacing.xs)
            .background(
                RoundedRectangle(cornerRadius: MontrTheme.Radius.small)
                    .fill(
                        isSelected
                            ? MontrTheme.teal.opacity(0.15)
                            : (isHovering ? MontrTheme.hoverFill : .clear))
            )
            .contentShape(RoundedRectangle(cornerRadius: MontrTheme.Radius.small))
        }
        .buttonStyle(.plain)
        .onHover { isHovering = $0 }
        .help(help)
        .accessibilityAddTraits(isSelected ? .isSelected : [])
    }
}

// MARK: - Shared Control Rows

/// Section label + icon + slider + value readout, used for brightness, contrast and volume.
private struct SliderControl<Leading: View>: View {
    let title: String
    @Binding var value: Double
    var trailingSymbol: String
    var isDimmed = false
    var onDrag: ((Double) -> Void)?
    var onCommit: (Double) -> Void
    @ViewBuilder var leading: Leading

    var body: some View {
        VStack(alignment: .leading, spacing: MontrTheme.Spacing.s) {
            MontrSectionLabel(title: title)

            HStack(spacing: MontrTheme.Spacing.m) {
                leading
                    .frame(width: 16)

                MontrSlider(
                    value: $value,
                    fill: .accent,
                    accessibilityLabel: title,
                    onDrag: onDrag,
                    onCommit: onCommit
                )
                .opacity(isDimmed ? 0.5 : 1)

                Image(systemName: trailingSymbol)
                    .font(.system(size: 12))
                    .foregroundColor(MontrTheme.textSecondary)
                    .frame(width: 16)
                    .accessibilityHidden(true)

                Text("\(Int(value.rounded()))%")
                    .font(MontrTheme.Font.value)
                    .foregroundColor(isDimmed ? MontrTheme.textSecondary : MontrTheme.textPrimary)
                    .frame(width: 40, alignment: .trailing)
                    .accessibilityHidden(true)
            }
        }
    }
}

private struct ControlSymbol: View {
    let name: String

    var body: some View {
        Image(systemName: name)
            .font(.system(size: 12))
            .foregroundColor(MontrTheme.textSecondary)
            .accessibilityHidden(true)
    }
}

private struct MuteButton: View {
    let isMuted: Bool
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            Image(systemName: isMuted ? "speaker.slash.fill" : "speaker.wave.1.fill")
                .font(.system(size: 12))
                .foregroundColor(isMuted ? MontrTheme.warmOrange : MontrTheme.textSecondary)
                .frame(width: 16, height: 16)
        }
        .buttonStyle(MontrPlainButtonStyle(padding: EdgeInsets(top: 2, leading: 2, bottom: 2, trailing: 2)))
        .help(isMuted ? "Unmute" : "Mute")
        .accessibilityLabel(isMuted ? "Unmute" : "Mute")
    }
}

/// Night Shift header, switch, temperature slider and scale labels.
private struct NightShiftControl: View {
    @Binding var temperature: Double
    let isEnabled: Bool
    let onToggle: (Bool) -> Void
    let onCommit: (Double) -> Void

    static let range: ClosedRange<Double> = 2700...6500

    var body: some View {
        VStack(alignment: .leading, spacing: MontrTheme.Spacing.s) {
            HStack {
                MontrSectionLabel(title: "Night Shift", systemImage: "moon.fill")

                Spacer()

                MontrSwitch(
                    label: "Night Shift",
                    isOn: Binding(get: { isEnabled }, set: onToggle),
                    controlSize: .mini
                )
            }

            // Left = cooler (6500K), right = warmer (2700K)
            MontrSlider(
                value: $temperature,
                range: Self.range,
                step: 50,
                keyboardStep: 200,
                isReversed: true,
                fill: .spectrum([MontrTheme.teal, MontrTheme.warmOrange]),
                accessibilityLabel: "Colour temperature",
                accessibilityValue: { "\(Int($0)) kelvin" },
                onCommit: onCommit
            )
            .disabled(!isEnabled)

            HStack {
                Text("Daylight")
                Spacer()
                Text(verbatim: "\(Int(temperature))K")
                    .font(.system(size: 11, weight: .medium).monospacedDigit())
                    .foregroundColor(isEnabled ? MontrTheme.textPrimary : MontrTheme.textSecondary)
                Spacer()
                Text("Candlelight")
            }
            .font(.system(size: 10))
            .foregroundColor(MontrTheme.textSecondary)
            .accessibilityHidden(true)
        }
    }
}

// MARK: - All Displays Content

private struct AllDisplaysContent: View {
    let displays: [Display]

    @StateObject private var brightnessController = BrightnessController.shared
    @StateObject private var colorTempController = ColorTemperatureController.shared
    @State private var brightness: Double = 100
    @State private var contrast: Double = 75
    @State private var volume: Double = 50
    @State private var isMuted: Bool = false
    @State private var temperature: Double = 6500

    private var volumeDisplays: [Display] {
        displays.filter { brightnessController.supportsVolume(for: $0) }
    }

    // Contrast is only supported for external DDC displays
    private var contrastDisplays: [Display] {
        displays.filter { $0.supportsDDC && !$0.isBuiltIn }
    }

    private var averageBrightness: Double {
        guard !displays.isEmpty else { return 100 }
        let total = displays.reduce(0) { $0 + brightnessController.getBrightness(for: $1) }
        return Double(total) / Double(displays.count)
    }

    private var averageContrast: Double {
        guard !contrastDisplays.isEmpty else { return 75 }
        let total = contrastDisplays.reduce(0) { $0 + brightnessController.getContrast(for: $1) }
        return Double(total) / Double(contrastDisplays.count)
    }

    private var averageVolume: Double {
        guard !volumeDisplays.isEmpty else { return 50 }
        let total = volumeDisplays.reduce(0) { $0 + brightnessController.getVolume(for: $1) }
        return Double(total) / Double(volumeDisplays.count)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: MontrTheme.Spacing.l) {
            HStack {
                VStack(alignment: .leading, spacing: 2) {
                    Text("All Displays")
                        .font(MontrTheme.Font.title)
                        .foregroundColor(MontrTheme.textPrimary)

                    Text("\(displays.count) connected")
                        .font(MontrTheme.Font.caption)
                        .foregroundColor(MontrTheme.textSecondary)
                }

                Spacer()

                MontrBadge(text: "Synced", systemImage: "link")
                    .help("Changes here apply to every connected display")
            }

            SliderControl(
                title: "Brightness",
                value: $brightness,
                trailingSymbol: "sun.max.fill",
                onCommit: { value in
                    Task {
                        for display in displays {
                            await brightnessController.setBrightness(for: display, value: Int(value))
                        }
                    }
                }
            ) {
                ControlSymbol(name: "sun.min.fill")
            }

            if !contrastDisplays.isEmpty {
                SliderControl(
                    title: "Contrast",
                    value: $contrast,
                    trailingSymbol: "circle.righthalf.filled",
                    onCommit: { value in
                        Task {
                            for display in contrastDisplays {
                                await brightnessController.setContrast(for: display, value: Int(value))
                            }
                        }
                    }
                ) {
                    ControlSymbol(name: "circle.lefthalf.filled")
                }
            }

            if !volumeDisplays.isEmpty {
                SliderControl(
                    title: "Volume",
                    value: $volume,
                    trailingSymbol: "speaker.wave.3.fill",
                    isDimmed: isMuted,
                    onDrag: { _ in
                        // Adjusting volume unmutes
                        if isMuted { setMuted(false) }
                    },
                    onCommit: { value in
                        Task {
                            for display in volumeDisplays {
                                await brightnessController.setVolume(for: display, value: Int(value))
                            }
                        }
                    }
                ) {
                    MuteButton(isMuted: isMuted) { setMuted(!isMuted) }
                }
            }

            NightShiftControl(
                temperature: $temperature,
                isEnabled: colorTempController.isEnabled,
                onToggle: { newValue in
                    Task {
                        if newValue {
                            await colorTempController.enable()
                        } else {
                            await colorTempController.disable()
                        }
                    }
                },
                onCommit: { value in
                    Task { await colorTempController.setGlobalTemperature(Int(value)) }
                }
            )
        }
        .padding(MontrTheme.Spacing.l)
        .onAppear {
            brightness = averageBrightness
            contrast = averageContrast
            volume = averageVolume
            isMuted = !volumeDisplays.isEmpty && volumeDisplays.allSatisfy { brightnessController.isMuted(for: $0) }
            temperature = Double(colorTempController.globalTemperature)
        }
        .onChange(of: colorTempController.globalTemperature) { _, newValue in
            temperature = Double(newValue)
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

// MARK: - Display Tab Content

private struct DisplayTabContent: View {
    let display: Display

    @StateObject private var brightnessController = BrightnessController.shared
    @StateObject private var colorTempController = ColorTemperatureController.shared
    @State private var brightness: Double = 100
    @State private var contrast: Double = 75
    @State private var volume: Double = 50
    @State private var isMuted: Bool = false
    @State private var temperature: Double = 6500

    private var supportsVolume: Bool {
        brightnessController.supportsVolume(for: display)
    }

    // Contrast only supported for external DDC displays
    private var supportsContrast: Bool {
        display.supportsDDC && !display.isBuiltIn
    }

    var body: some View {
        VStack(alignment: .leading, spacing: MontrTheme.Spacing.l) {
            HStack(alignment: .top) {
                VStack(alignment: .leading, spacing: 2) {
                    Text(display.displayName)
                        .font(MontrTheme.Font.title)
                        .foregroundColor(MontrTheme.textPrimary)
                        .lineLimit(1)
                        .truncationMode(.tail)
                        .help(display.displayName)

                    if display.connectionType.displayName != display.displayName {
                        Text(display.connectionType.displayName)
                            .font(MontrTheme.Font.caption)
                            .foregroundColor(MontrTheme.textSecondary)
                    }
                }

                Spacer(minLength: MontrTheme.Spacing.s)

                MontrBadge(text: display.controlMethodBadge, tint: display.controlMethodTint)
                    .help(display.controlMethodHelp)
            }

            SliderControl(
                title: "Brightness",
                value: $brightness,
                trailingSymbol: "sun.max.fill",
                onCommit: { value in
                    Task { await brightnessController.setBrightness(for: display, value: Int(value)) }
                }
            ) {
                ControlSymbol(name: "sun.min.fill")
            }

            if supportsContrast {
                SliderControl(
                    title: "Contrast",
                    value: $contrast,
                    trailingSymbol: "circle.righthalf.filled",
                    onCommit: { value in
                        Task { await brightnessController.setContrast(for: display, value: Int(value)) }
                    }
                ) {
                    ControlSymbol(name: "circle.lefthalf.filled")
                }
            }

            if supportsVolume {
                SliderControl(
                    title: "Volume",
                    value: $volume,
                    trailingSymbol: "speaker.wave.3.fill",
                    isDimmed: isMuted,
                    onDrag: { _ in
                        // Adjusting volume unmutes (once, not on every drag event)
                        if isMuted {
                            isMuted = false
                            Task { await brightnessController.setMuted(for: display, muted: false) }
                        }
                    },
                    onCommit: { value in
                        Task { await brightnessController.setVolume(for: display, value: Int(value)) }
                    }
                ) {
                    MuteButton(isMuted: isMuted) {
                        Task { await brightnessController.toggleMute(for: display) }
                    }
                }
            }

            NightShiftControl(
                temperature: $temperature,
                isEnabled: colorTempController.isEnabled,
                onToggle: { newValue in
                    Task {
                        if newValue {
                            await colorTempController.enable()
                        } else {
                            await colorTempController.disable()
                        }
                    }
                },
                onCommit: { value in
                    // Individual display tab: only change this display
                    Task {
                        await colorTempController.setTemperatureForSingleDisplay(display, kelvin: Int(value))
                    }
                }
            )
        }
        .padding(MontrTheme.Spacing.l)
        .onAppear {
            brightness = Double(brightnessController.getBrightness(for: display))
            temperature = Double(colorTempController.getTemperature(for: display))
            if supportsContrast {
                contrast = Double(brightnessController.getContrast(for: display))
            }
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
        .onChange(of: colorTempController.perDisplayTemperature[display.stableIdentifier]) { _, newValue in
            if let newValue { temperature = Double(newValue) }
        }
        .onChange(of: colorTempController.globalTemperature) { _, newValue in
            if colorTempController.schedule.applyToAllDisplays {
                temperature = Double(newValue)
            }
        }
    }
}

// MARK: - Profiles Section

private struct ProfilesSection: View {
    @StateObject private var profileManager = ProfileManager.shared
    @State private var showingNewProfile = false
    @State private var newProfileName = ""

    private var trimmedName: String {
        newProfileName.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: MontrTheme.Spacing.s) {
            MontrSectionLabel(title: "Profiles")

            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: MontrTheme.Spacing.s) {
                    ForEach(profileManager.profiles) { profile in
                        ProfilePillButton(
                            name: profile.name,
                            isActive: profileManager.activeProfile?.id == profile.id
                        ) {
                            Task { await profileManager.applyProfile(profile) }
                        }
                    }

                    Button {
                        showingNewProfile = true
                    } label: {
                        Image(systemName: "plus")
                            .font(.system(size: 12, weight: .medium))
                            .foregroundColor(MontrTheme.textSecondary)
                            .frame(width: 32, height: 32)
                            .background(Circle().fill(MontrTheme.cardBackground))
                            .contentShape(Circle())
                    }
                    .buttonStyle(.plain)
                    .help("Save current settings as a new profile")
                    .accessibilityLabel("New profile")

                    if profileManager.profiles.isEmpty {
                        Text("Save your current setup as a profile")
                            .font(MontrTheme.Font.caption)
                            .foregroundColor(MontrTheme.textSecondary)
                    }
                }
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

// MARK: - Profile Pill Button

private struct ProfilePillButton: View {
    let name: String
    let isActive: Bool
    let action: () -> Void

    @State private var isHovering = false

    var body: some View {
        Button(action: action) {
            HStack(spacing: MontrTheme.Spacing.xs) {
                if isActive {
                    Image(systemName: "checkmark")
                        .font(.system(size: 10, weight: .bold))
                        .accessibilityHidden(true)
                }

                Text(name)
                    .font(MontrTheme.Font.calloutMedium)
                    .lineLimit(1)
                    .truncationMode(.tail)
            }
            .foregroundColor(isActive ? .black : MontrTheme.textPrimary)
            .frame(maxWidth: 140)
            .padding(.horizontal, 14)
            .padding(.vertical, MontrTheme.Spacing.s)
            .background(
                Capsule()
                    .fill(
                        isActive
                            ? MontrTheme.teal
                            : (isHovering ? MontrTheme.inputBackground : MontrTheme.cardBackground))
            )
            .contentShape(Capsule())
        }
        .buttonStyle(.plain)
        .onHover { isHovering = $0 }
        .help(isActive ? "\(name) (active)" : "Apply \(name)")
        .accessibilityAddTraits(isActive ? .isSelected : [])
    }
}

// MARK: - Empty Display State

private struct EmptyDisplayState: View {
    @StateObject private var displayManager = DisplayManager.shared

    var body: some View {
        VStack(spacing: MontrTheme.Spacing.m) {
            Image(systemName: "display.trianglebadge.exclamationmark")
                .font(.system(size: 28))
                .foregroundColor(MontrTheme.textSecondary)
                .accessibilityHidden(true)

            VStack(spacing: MontrTheme.Spacing.xxs) {
                Text("No Displays Found")
                    .font(MontrTheme.Font.title)
                    .foregroundColor(MontrTheme.textPrimary)

                Text("Montr picks up displays as soon as they're connected.")
                    .font(MontrTheme.Font.caption)
                    .foregroundColor(MontrTheme.textSecondary)
                    .multilineTextAlignment(.center)
            }

            Button {
                Task { await displayManager.refreshDisplays() }
            } label: {
                Label("Scan Again", systemImage: "arrow.clockwise")
                    .font(MontrTheme.Font.calloutMedium)
                    .foregroundColor(MontrTheme.teal)
            }
            .buttonStyle(MontrPlainButtonStyle(padding: EdgeInsets(top: 6, leading: 10, bottom: 6, trailing: 10)))
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 24)
        .padding(.horizontal, MontrTheme.Spacing.l)
        .background(
            RoundedRectangle(cornerRadius: MontrTheme.Radius.large)
                .fill(MontrTheme.cardBackground)
        )
    }
}

// MARK: - Preview

#Preview {
    PopoverContentView()
        .frame(width: 360, height: 420)
}
