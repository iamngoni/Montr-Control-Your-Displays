import Combine
import CoreGraphics
import ServiceManagement
import SwiftUI

// MARK: - Settings Tab

enum SettingsTab: String, CaseIterable {
    case general = "General"
    case displays = "Displays"
    case nightShift = "Night Shift"
    case profiles = "Profiles"
    case shortcuts = "Shortcuts"
    case advanced = "Advanced"

    var icon: String {
        switch self {
        case .general: return "gearshape.fill"
        case .displays: return "display"
        case .nightShift: return "moon.fill"
        case .profiles: return "square.on.square"
        case .shortcuts: return "keyboard"
        case .advanced: return "wrench.and.screwdriver"
        }
    }
}

// MARK: - Main Settings View

struct SettingsView: View {
    @State private var selectedTab: SettingsTab = .general

    var body: some View {
        VStack(spacing: 0) {
            // Tab bar
            SettingsTabBar(selectedTab: $selectedTab)
                .padding(.top, 16)
                .padding(.horizontal, 20)
                .padding(.bottom, 16)

            // Divider between tab bar and content
            Rectangle()
                .fill(MontrTheme.divider)
                .frame(height: 1)

            // Content
            ScrollView {
                Group {
                    switch selectedTab {
                    case .general:
                        GeneralSettingsView()
                    case .displays:
                        DisplaysSettingsView()
                    case .nightShift:
                        NightShiftSettingsView()
                    case .profiles:
                        ProfilesSettingsView()
                    case .shortcuts:
                        ShortcutsSettingsView()
                    case .advanced:
                        AdvancedSettingsView()
                    }
                }
                .padding(.horizontal, 20)
                .padding(.top, 16)
                .padding(.bottom, 20)
            }
        }
        .frame(width: 560, height: 480)
        .background(MontrTheme.background)
        .preferredColorScheme(.dark)
    }
}

// MARK: - Settings Tab Bar

private struct SettingsTabBar: View {
    @Binding var selectedTab: SettingsTab

    var body: some View {
        HStack(spacing: 0) {
            ForEach(SettingsTab.allCases, id: \.self) { tab in
                SettingsTabButton(
                    tab: tab,
                    isSelected: selectedTab == tab
                ) {
                    withAnimation(.easeInOut(duration: 0.15)) {
                        selectedTab = tab
                    }
                }
            }

            Spacer()
        }
    }
}

private struct SettingsTabButton: View {
    let tab: SettingsTab
    let isSelected: Bool
    let action: () -> Void

    @State private var isHovering = false

    var body: some View {
        Button(action: action) {
            VStack(spacing: 6) {
                ZStack {
                    if isSelected || isHovering {
                        RoundedRectangle(cornerRadius: 12)
                            .fill(
                                isSelected
                                    ? MontrTheme.teal
                                    : MontrTheme.cardBackground
                            )
                            .frame(width: 48, height: 40)
                    }

                    Image(systemName: tab.icon)
                        .font(.system(size: 16, weight: .medium))
                        .foregroundColor(isSelected ? .black : MontrTheme.textSecondary)
                }
                .frame(width: 48, height: 40)

                Text(tab.rawValue)
                    .font(.system(size: 10))
                    .foregroundColor(isSelected ? MontrTheme.teal : MontrTheme.textSecondary)
            }
            .frame(width: 70)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .onHover { hovering in
            isHovering = hovering
        }
        .accessibilityAddTraits(isSelected ? .isSelected : [])
    }
}

// MARK: - General Settings

struct GeneralSettingsView: View {
    @ObservedObject private var updater = AppUpdater.shared
    @State private var launchAtLogin = SettingsManager.shared.launchAtLogin
    @State private var restoreOnQuit = SettingsManager.shared.restoreOnQuit
    @State private var quickDimPercentage = Double(SettingsManager.shared.quickDimPercentage)
    @State private var sentryEnabled = SettingsManager.shared.sentryEnabled

    var body: some View {
        VStack(spacing: 14) {
            // Grouped: Launch at login + Restore display settings
            VStack(spacing: 0) {
                // Launch at login
                SettingsRowContent(
                    icon: "power",
                    iconColor: MontrTheme.teal
                ) {
                    HStack {
                        VStack(alignment: .leading, spacing: 3) {
                            Text("Launch at login")
                                .font(.system(size: 13, weight: .medium))
                                .foregroundColor(MontrTheme.textPrimary)
                            Text("Start Montr when you log in")
                                .font(.system(size: 11))
                                .foregroundColor(MontrTheme.textSecondary)
                        }
                        Spacer()
                        MontrSwitch(label: "Launch at login", isOn: $launchAtLogin)
                    }
                }
                .onChange(of: launchAtLogin) { _, newValue in
                    SettingsManager.shared.launchAtLogin = newValue
                    setLaunchAtLogin(newValue)
                }

                // Divider
                Rectangle()
                    .fill(MontrTheme.divider)
                    .frame(height: 1)

                // Restore display settings
                SettingsRowContent(
                    icon: "arrow.counterclockwise",
                    iconColor: MontrTheme.teal
                ) {
                    HStack {
                        VStack(alignment: .leading, spacing: 3) {
                            Text("Restore display settings on quit")
                                .font(.system(size: 13, weight: .medium))
                                .foregroundColor(MontrTheme.textPrimary)
                            Text("Put displays back the way they were when Montr quits")
                                .font(.system(size: 11))
                                .foregroundColor(MontrTheme.textSecondary)
                        }
                        Spacer()
                        MontrSwitch(label: "Restore display settings on quit", isOn: $restoreOnQuit)
                    }
                }
                .onChange(of: restoreOnQuit) { _, newValue in
                    SettingsManager.shared.restoreOnQuit = newValue
                }
            }
            .background(
                RoundedRectangle(cornerRadius: 12)
                    .fill(MontrTheme.cardBackground)
            )
            .overlay(
                RoundedRectangle(cornerRadius: 12)
                    .stroke(MontrTheme.divider, lineWidth: 1)
            )

            // Quick Dim card
            SettingsCard(icon: "sun.min.fill", iconColor: MontrTheme.teal, title: "Quick Dim") {
                HStack(spacing: MontrTheme.Spacing.l) {
                    Text("Dim to")
                        .font(MontrTheme.Font.callout)
                        .foregroundColor(MontrTheme.textSecondary)
                        .fixedSize()

                    MontrSlider(
                        value: $quickDimPercentage,
                        range: 5...50,
                        step: 5,
                        accessibilityLabel: "Quick Dim level"
                    )

                    Text("\(Int(quickDimPercentage))%")
                        .font(MontrTheme.Font.value)
                        .foregroundColor(MontrTheme.textPrimary)
                        .frame(width: 40, alignment: .trailing)
                        .accessibilityHidden(true)
                }
            }
            .onChange(of: quickDimPercentage) { _, newValue in
                SettingsManager.shared.quickDimPercentage = Int(newValue)
            }

            // Privacy card
            SettingsCard(icon: "lock.shield", iconColor: MontrTheme.teal, title: "Privacy") {
                HStack {
                    VStack(alignment: .leading, spacing: 3) {
                        Text("Send crash reports (Sentry)")
                            .font(.system(size: 13, weight: .medium))
                            .foregroundColor(MontrTheme.textPrimary)
                        Text("Crash reports help us improve Montr. No personal data is collected.")
                            .font(.system(size: 11))
                            .foregroundColor(MontrTheme.textSecondary)
                    }
                    Spacer()
                    MontrSwitch(label: "Send crash reports", isOn: $sentryEnabled)
                }
            }
            .onChange(of: sentryEnabled) { _, newValue in
                SettingsManager.shared.sentryEnabled = newValue
            }

            // Updates card
            SettingsCard(icon: "sparkle", iconColor: MontrTheme.teal, title: "Updates") {
                HStack {
                    VStack(alignment: .leading, spacing: 3) {
                        Text("Check for updates automatically")
                            .font(.system(size: 13, weight: .medium))
                            .foregroundColor(MontrTheme.textPrimary)
                        Text("Montr checks once a day and asks before installing")
                            .font(.system(size: 11))
                            .foregroundColor(MontrTheme.textSecondary)
                    }
                    Spacer()
                    MontrSwitch(
                        label: "Check for updates automatically",
                        isOn: $updater.automaticallyChecksForUpdates
                    )
                }
            }

            HStack {
                Button {
                    updater.checkForUpdates()
                } label: {
                    HStack(spacing: 8) {
                        Image(systemName: "arrow.triangle.2.circlepath")
                            .font(.system(size: 12))
                            .foregroundColor(MontrTheme.teal)
                        Text("Check for Updates…")
                            .font(MontrTheme.Font.calloutMedium)
                    }
                    .foregroundColor(MontrTheme.textPrimary)
                    .padding(.horizontal, 10)
                    .padding(.vertical, 4)
                    .background(
                        Capsule()
                            .stroke(MontrTheme.divider, lineWidth: 1)
                    )
                }
                .buttonStyle(MontrPlainButtonStyle(cornerRadius: 20))
                .disabled(!updater.canCheckForUpdates)

                Spacer()

                Text(
                    "Version \(Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "–") (\(Bundle.main.infoDictionary?["CFBundleVersion"] as? String ?? "–"))"
                )
                .font(MontrTheme.Font.callout)
                .foregroundColor(MontrTheme.textSecondary)
                .textSelection(.enabled)
            }
            .padding(.top, 8)
        }
    }

    private func setLaunchAtLogin(_ enabled: Bool) {
        do {
            if enabled {
                try SMAppService.mainApp.register()
            } else {
                try SMAppService.mainApp.unregister()
            }
        } catch {
            print("Failed to set launch at login: \(error)")
        }
    }
}

// MARK: - Displays Settings

struct DisplaysSettingsView: View {
    @StateObject private var displayManager = DisplayManager.shared
    @State private var editingDisplay: Display?
    @State private var customName = ""

    private var primaryDisplayId: CGDirectDisplayID {
        CGMainDisplayID()
    }

    var body: some View {
        VStack(spacing: 12) {
            // Header row
            HStack(spacing: 10) {
                ZStack {
                    RoundedRectangle(cornerRadius: 8)
                        .fill(MontrTheme.iconBackground)
                        .frame(width: 32, height: 32)

                    Image(systemName: "display.2")
                        .font(.system(size: 13))
                        .foregroundColor(MontrTheme.teal)
                }

                Text("Connected Displays")
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundColor(MontrTheme.textPrimary)

                Spacer()

                Text(
                    "\(displayManager.displays.count) display\(displayManager.displays.count == 1 ? "" : "s")"
                )
                .font(.system(size: 12))
                .foregroundColor(MontrTheme.textSecondary)
            }
            .padding(.horizontal, 4)

            // Display list card
            VStack(spacing: 0) {
                if displayManager.displays.isEmpty {
                    HStack {
                        Image(systemName: "display.trianglebadge.exclamationmark")
                            .font(.system(size: 14))
                            .foregroundColor(MontrTheme.textSecondary)

                        Text("No displays connected")
                            .font(.system(size: 12))
                            .foregroundColor(MontrTheme.textSecondary)

                        Spacer()
                    }
                    .padding(16)
                } else {
                    ForEach(Array(displayManager.displays.enumerated()), id: \.element.id) {
                        index, display in
                        DisplayListRow(
                            display: display,
                            isPrimary: display.id == primaryDisplayId,
                            onRename: {
                                customName = display.customName ?? ""
                                editingDisplay = display
                            }
                        )

                        if index < displayManager.displays.count - 1 {
                            Rectangle()
                                .fill(MontrTheme.divider)
                                .frame(height: 1)
                        }
                    }
                }
            }
            .background(
                RoundedRectangle(cornerRadius: 12)
                    .fill(MontrTheme.cardBackground)
            )
            .overlay(
                RoundedRectangle(cornerRadius: 12)
                    .stroke(MontrTheme.divider, lineWidth: 1)
            )

            // Refresh button
            Button {
                Task {
                    await displayManager.refreshDisplays()
                }
            } label: {
                HStack(spacing: 8) {
                    Image(systemName: "arrow.clockwise")
                        .font(.system(size: 11))
                    Text("Refresh Displays")
                        .font(.system(size: 12))
                }
                .foregroundColor(MontrTheme.textSecondary)
                .frame(maxWidth: .infinity)
                .padding(.vertical, 12)
                .background(
                    RoundedRectangle(cornerRadius: 10)
                        .stroke(MontrTheme.divider, lineWidth: 1)
                )
            }
            .buttonStyle(MontrPlainButtonStyle(cornerRadius: 10, padding: EdgeInsets()))
        }
        .alert(
            "Rename Display",
            isPresented: Binding(
                get: { editingDisplay != nil },
                set: { if !$0 { editingDisplay = nil } }
            )
        ) {
            TextField("Display Name", text: $customName)
            Button("Cancel", role: .cancel) {
                editingDisplay = nil
            }
            Button("Save") {
                if let display = editingDisplay {
                    let trimmed = customName.trimmingCharacters(in: .whitespacesAndNewlines)
                    SettingsManager.shared.setCustomName(
                        trimmed.isEmpty ? nil : trimmed,
                        for: String(display.id)
                    )
                    Task {
                        await displayManager.refreshDisplays()
                    }
                }
                editingDisplay = nil
            }
        } message: {
            Text("Leave empty to use the name macOS reports.")
        }
    }
}

private struct DisplayListRow: View {
    let display: Display
    let isPrimary: Bool
    let onRename: () -> Void

    var body: some View {
        HStack(spacing: 12) {
            // Display icon
            ZStack {
                RoundedRectangle(cornerRadius: 8)
                    .fill(MontrTheme.inputBackground)
                    .frame(width: 40, height: 40)

                Image(systemName: display.symbolName)
                    .font(.system(size: 15))
                    .foregroundColor(MontrTheme.textSecondary)
            }
            .accessibilityHidden(true)

            // Display info
            VStack(alignment: .leading, spacing: 3) {
                HStack(spacing: MontrTheme.Spacing.s) {
                    Text(display.displayName)
                        .font(MontrTheme.Font.body)
                        .foregroundColor(MontrTheme.textPrimary)
                        .lineLimit(1)
                        .truncationMode(.tail)
                        .help(display.displayName)

                    if isPrimary {
                        MontrBadge(text: "Primary")
                            .help("This is the main display (menu bar and Dock)")
                    }
                }

                if display.modelName != display.displayName {
                    Text(display.modelName)
                        .font(MontrTheme.Font.caption)
                        .foregroundColor(MontrTheme.textSecondary)
                        .lineLimit(1)
                }
            }

            Spacer(minLength: MontrTheme.Spacing.s)

            MontrBadge(text: display.controlMethodBadge, tint: display.controlMethodTint)
                .help(display.controlMethodHelp)

            Button("Rename…", action: onRename)
                .font(MontrTheme.Font.caption)
                .foregroundColor(MontrTheme.textSecondary)
                .buttonStyle(MontrPlainButtonStyle())
                .accessibilityLabel("Rename \(display.displayName)")
        }
        .padding(16)
    }
}

// MARK: - Night Shift Settings

struct NightShiftSettingsView: View {
    @StateObject private var colorTempController = ColorTemperatureController.shared
    @State private var schedule: NightShiftSchedule

    init() {
        _schedule = State(initialValue: SettingsManager.shared.nightShiftSchedule)
    }

    var body: some View {
        VStack(spacing: 12) {
            // Schedule card
            SettingsCard(icon: "clock", iconColor: MontrTheme.teal, title: "Schedule") {
                VStack(spacing: 12) {
                    // Mode dropdown row
                    HStack {
                        Text("Mode")
                            .font(.system(size: 12))
                            .foregroundColor(MontrTheme.textSecondary)

                        Spacer()

                        Menu {
                            ForEach(NightShiftSchedule.ScheduleMode.allCases, id: \.self) { mode in
                                Button(mode.displayName) {
                                    schedule.mode = mode
                                    saveSchedule()
                                }
                            }
                        } label: {
                            Text(schedule.mode.displayName)
                                .font(.system(size: 12))
                                .foregroundColor(MontrTheme.textPrimary)
                            .padding(.horizontal, 12)
                            .padding(.vertical, 8)
                            .background(
                                RoundedRectangle(cornerRadius: 6)
                                    .fill(MontrTheme.inputBackground)
                            )
                        }
                        .menuStyle(.borderlessButton)
                        .fixedSize()
                        .accessibilityLabel("Schedule mode")
                    }

                    // Custom time pickers (shown when mode is custom)
                    if schedule.mode == .custom {
                        HStack(spacing: 16) {
                            VStack(alignment: .leading, spacing: 4) {
                                Text("Start")
                                    .font(.system(size: 10))
                                    .foregroundColor(MontrTheme.textSecondary)

                                Picker(
                                    "Start",
                                    selection: Binding(
                                        get: { schedule.customTimeRange?.start.hour ?? 22 },
                                        set: { hour in
                                            if schedule.customTimeRange == nil {
                                                schedule.customTimeRange = TimeRange(
                                                    start: TimeOfDay(hour: hour, minute: 0),
                                                    end: TimeOfDay(hour: 7, minute: 0)
                                                )
                                            } else {
                                                schedule.customTimeRange?.start.hour = hour
                                            }
                                            saveSchedule()
                                        }
                                    )
                                ) {
                                    ForEach(0..<24) { hour in
                                        Text(String(format: "%02d:00", hour)).tag(hour)
                                    }
                                }
                                .labelsHidden()
                                .frame(width: 90)
                            }

                            VStack(alignment: .leading, spacing: 4) {
                                Text("End")
                                    .font(.system(size: 10))
                                    .foregroundColor(MontrTheme.textSecondary)

                                Picker(
                                    "End",
                                    selection: Binding(
                                        get: { schedule.customTimeRange?.end.hour ?? 7 },
                                        set: { hour in
                                            schedule.customTimeRange?.end.hour = hour
                                            saveSchedule()
                                        }
                                    )
                                ) {
                                    ForEach(0..<24) { hour in
                                        Text(String(format: "%02d:00", hour)).tag(hour)
                                    }
                                }
                                .labelsHidden()
                                .frame(width: 90)
                            }

                            Spacer()
                        }
                    }
                }
            }

            // Transition card with gradient slider
            SettingsCard(icon: "sunset.fill", iconColor: MontrTheme.warmOrange, title: "Transition") {
                HStack(spacing: MontrTheme.Spacing.m) {
                    Text("Fade over")
                        .font(MontrTheme.Font.callout)
                        .foregroundColor(MontrTheme.textSecondary)
                        .fixedSize()

                    MontrSlider(
                        value: Binding(
                            get: { Double(schedule.transitionDuration) },
                            set: { schedule.transitionDuration = Int($0) }
                        ),
                        range: 1...120,
                        step: 1,
                        fill: .progress([.orange, .yellow]),
                        accessibilityLabel: "Transition duration",
                        accessibilityValue: { "\(Int($0)) minutes" },
                        onCommit: { _ in saveSchedule() }
                    )

                    Text("\(schedule.transitionDuration) min")
                        .font(MontrTheme.Font.value)
                        .foregroundColor(MontrTheme.textPrimary)
                        .frame(width: 50, alignment: .trailing)
                        .accessibilityHidden(true)
                }
            }

            // Display Mode card
            SettingsCard(icon: "display", iconColor: MontrTheme.teal, title: "Display Mode") {
                HStack {
                    VStack(alignment: .leading, spacing: 4) {
                        Text("Apply to all displays")
                            .font(.system(size: 13, weight: .medium))
                            .foregroundColor(MontrTheme.textPrimary)

                        Text("When disabled, each display can have its own color temperature.")
                            .font(.system(size: 11))
                            .foregroundColor(MontrTheme.textSecondary)
                    }

                    Spacer()

                    MontrSwitch(label: "Apply to all displays", isOn: $schedule.applyToAllDisplays)
                }
            }
            .onChange(of: schedule.applyToAllDisplays) { _, _ in
                saveSchedule()
            }
        }
    }

    private func saveSchedule() {
        SettingsManager.shared.nightShiftSchedule = schedule
        colorTempController.schedule = schedule
    }
}

// MARK: - Profiles Settings

struct ProfilesSettingsView: View {
    @StateObject private var profileManager = ProfileManager.shared
    @State private var selectedProfile: Profile?
    @State private var showingAddTrigger = false

    var body: some View {
        HStack(alignment: .top, spacing: 20) {
            // Left side - Profile list (no card background)
            VStack(alignment: .leading, spacing: 2) {
                ForEach(profileManager.profiles) { profile in
                    ProfileListRow(
                        profile: profile,
                        isSelected: selectedProfile?.id == profile.id,
                        isActive: profileManager.activeProfile?.id == profile.id
                    ) {
                        selectedProfile = profile
                    }
                }

                Spacer()
            }
            .frame(width: 110)

            // Right side - Profile details
            if let profile = selectedProfile {
                ProfileDetailPanel(
                    profile: profile,
                    onAddTrigger: { showingAddTrigger = true }
                )
            } else {
                VStack(spacing: MontrTheme.Spacing.s) {
                    Spacer()
                    Image(systemName: "square.on.square")
                        .font(.system(size: 24))
                        .foregroundColor(MontrTheme.textSecondary)
                        .accessibilityHidden(true)
                    Text(profileManager.profiles.isEmpty ? "No profiles yet" : "Select a profile")
                        .font(MontrTheme.Font.body)
                        .foregroundColor(MontrTheme.textPrimary)
                    if profileManager.profiles.isEmpty {
                        Text("Use + under Profiles in the menu bar to save your current setup.")
                            .font(MontrTheme.Font.caption)
                            .foregroundColor(MontrTheme.textSecondary)
                            .multilineTextAlignment(.center)
                    }
                    Spacer()
                }
                .frame(maxWidth: .infinity, minHeight: 300)
            }
        }
        .onAppear {
            if selectedProfile == nil {
                selectedProfile = profileManager.profiles.first
            }
        }
        .onChange(of: profileManager.profiles) { _, newProfiles in
            if let selected = selectedProfile {
                selectedProfile = newProfiles.first { $0.id == selected.id }
            }
        }
        .sheet(isPresented: $showingAddTrigger) {
            if let profile = selectedProfile {
                AddTriggerSheet(profile: profile)
            }
        }
    }
}

private struct ProfileListRow: View {
    let profile: Profile
    let isSelected: Bool
    let isActive: Bool
    let action: () -> Void

    @State private var isHovering = false

    var body: some View {
        Button(action: action) {
            HStack {
                Text(profile.name)
                    .font(.system(size: 13, weight: isSelected ? .medium : .regular))
                    .foregroundColor(isSelected ? .black : MontrTheme.textPrimary)
                    .lineLimit(1)

                Spacer()

                if isActive && !isSelected {
                    Image(systemName: "checkmark")
                        .font(.system(size: 10, weight: .bold))
                        .foregroundColor(MontrTheme.teal)
                }
            }
            .padding(.horizontal, 12)
            .padding(.vertical, 10)
            .background(
                RoundedRectangle(cornerRadius: 8)
                    .fill(
                        isSelected
                            ? MontrTheme.teal
                            : (isHovering ? MontrTheme.cardBackground : Color.clear))
            )
        }
        .buttonStyle(.plain)
        .onHover { hovering in
            isHovering = hovering
        }
    }
}

private struct ProfileDetailPanel: View {
    let profile: Profile
    let onAddTrigger: () -> Void

    @StateObject private var profileManager = ProfileManager.shared
    @State private var name: String
    @FocusState private var isNameFocused: Bool

    init(profile: Profile, onAddTrigger: @escaping () -> Void) {
        self.profile = profile
        self.onAddTrigger = onAddTrigger
        _name = State(initialValue: profile.name)
    }

    /// Save the name when editing ends (Return or focus leaving the field).
    /// Empty names are rejected and the field reverts.
    private func commitName() {
        let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else {
            name = profile.name
            return
        }
        name = trimmed
        if trimmed != profile.name {
            profileManager.renameProfile(profile, to: trimmed)
        }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            // NAME label and field
            VStack(alignment: .leading, spacing: 8) {
                Text("NAME")
                    .font(.system(size: 11, weight: .medium))
                    .foregroundColor(MontrTheme.textSecondary)
                    .tracking(0.5)

                TextField("Profile name", text: $name)
                    .textFieldStyle(.plain)
                    .font(.system(size: 13))
                    .foregroundColor(MontrTheme.textPrimary)
                    .focused($isNameFocused)
                    .padding(.horizontal, 14)
                    .padding(.vertical, 12)
                    .background(
                        RoundedRectangle(cornerRadius: 10)
                            .fill(MontrTheme.cardBackground)
                    )
                    .overlay(
                        RoundedRectangle(cornerRadius: 10)
                            .stroke(isNameFocused ? MontrTheme.teal : MontrTheme.divider, lineWidth: 1)
                    )
                    .onSubmit(commitName)
                    .onChange(of: isNameFocused) { _, focused in
                        if !focused { commitName() }
                    }
                    .accessibilityLabel("Profile name")
            }

            // Auto-activation header
            HStack(spacing: MontrTheme.Spacing.m) {
                ZStack {
                    RoundedRectangle(cornerRadius: 8)
                        .fill(MontrTheme.iconBackground)
                        .frame(width: 32, height: 32)

                    Image(systemName: "bolt.fill")
                        .font(.system(size: 13))
                        .foregroundColor(MontrTheme.teal)
                }
                .accessibilityHidden(true)

                VStack(alignment: .leading, spacing: 2) {
                    Text("Auto-Activation")
                        .font(MontrTheme.Font.body)
                        .foregroundColor(MontrTheme.textPrimary)
                    Text(
                        profile.triggers.isEmpty
                            ? "Add a trigger to switch to this profile automatically."
                            : "Montr switches to this profile when a trigger matches."
                    )
                    .font(MontrTheme.Font.caption)
                    .foregroundColor(MontrTheme.textSecondary)
                }
            }

            // Triggers card
            Group {
                VStack(spacing: 0) {
                    // Existing triggers
                    ForEach(profile.triggers) { trigger in
                        TriggerRow(trigger: trigger) {
                            profileManager.removeTrigger(from: profile, triggerId: trigger.id)
                        }

                        if trigger.id != profile.triggers.last?.id {
                            Rectangle()
                                .fill(MontrTheme.divider)
                                .frame(height: 1)
                        }
                    }

                    // Add Trigger button
                    if !profile.triggers.isEmpty {
                        Rectangle()
                            .fill(MontrTheme.divider)
                            .frame(height: 1)
                            .padding(.bottom, 6)
                    }

                    Button(action: onAddTrigger) {
                        Label("Add Trigger…", systemImage: "plus")
                            .font(MontrTheme.Font.calloutMedium)
                            .foregroundColor(MontrTheme.teal)
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .padding(.vertical, 6)
                    }
                    .buttonStyle(MontrPlainButtonStyle())
                }
                .padding(12)
                .background(
                    RoundedRectangle(cornerRadius: 12)
                        .fill(MontrTheme.cardBackground)
                )
                .overlay(
                    RoundedRectangle(cornerRadius: 12)
                        .stroke(MontrTheme.divider, lineWidth: 1)
                )
            }

            Spacer()

            // Action buttons
            VStack(spacing: 10) {
                // Apply Profile - teal filled button
                Button {
                    Task {
                        await profileManager.applyProfile(profile)
                    }
                } label: {
                    Text("Apply Profile")
                        .font(.system(size: 13, weight: .semibold))
                        .foregroundColor(.black)
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 14)
                        .background(
                            RoundedRectangle(cornerRadius: 12)
                                .fill(MontrTheme.teal)
                        )
                        .contentShape(RoundedRectangle(cornerRadius: 12))
                }
                .buttonStyle(.plain)

                // Update with Current Settings - outlined button
                Button {
                    Task {
                        await profileManager.updateProfile(profile)
                    }
                } label: {
                    Text("Update with Current Settings")
                        .font(.system(size: 12))
                        .foregroundColor(MontrTheme.textSecondary)
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 12)
                        .background(
                            RoundedRectangle(cornerRadius: 10)
                                .stroke(MontrTheme.divider, lineWidth: 1)
                        )
                }
                .buttonStyle(MontrPlainButtonStyle(cornerRadius: 10, padding: EdgeInsets()))
                .help("Replace this profile's saved values with the current display settings")
            }
        }
        .onChange(of: profile.id) { _, _ in
            name = profile.name
        }
    }
}

private struct TriggerRow: View {
    let trigger: AutoActivationTrigger
    let onRemove: () -> Void

    var body: some View {
        HStack(spacing: 10) {
            Image(systemName: symbolForTrigger)
                .font(.system(size: 12))
                .foregroundColor(MontrTheme.textSecondary)
                .frame(width: 16)
                .accessibilityHidden(true)

            Text(descriptionForTrigger)
                .font(MontrTheme.Font.callout)
                .foregroundColor(MontrTheme.textPrimary)

            Spacer()

            Button(action: onRemove) {
                Image(systemName: "xmark")
                    .font(.system(size: 10, weight: .medium))
                    .foregroundColor(MontrTheme.textSecondary)
            }
            .buttonStyle(MontrPlainButtonStyle())
            .help("Remove trigger")
            .accessibilityLabel("Remove trigger: \(descriptionForTrigger)")
        }
        .padding(.vertical, 6)
    }

    private var symbolForTrigger: String {
        switch trigger.type {
        case .connectedDisplays: return "display.2"
        case .timeOfDay: return "clock"
        case .powerSource: return trigger.requiresBattery == true ? "battery.75percent" : "powerplug"
        }
    }

    private var descriptionForTrigger: String {
        switch trigger.type {
        case .connectedDisplays:
            if let displays = trigger.requiredDisplayIds, !displays.isEmpty {
                return displays.count == 1
                    ? "When a specific display is connected"
                    : "When \(displays.count) specific displays are connected"
            }
            return "When specific displays are connected"
        case .timeOfDay:
            if let range = trigger.timeRange {
                return "Between \(String(format: "%02d:00", range.start.hour)) and \(String(format: "%02d:00", range.end.hour))"
            }
            return "At a time of day"
        case .powerSource:
            return trigger.requiresBattery == true ? "When on battery" : "When plugged in"
        }
    }
}

// MARK: - Add Trigger Sheet

private struct AddTriggerSheet: View {
    let profile: Profile

    @Environment(\.dismiss) private var dismiss
    @StateObject private var profileManager = ProfileManager.shared
    @StateObject private var displayManager = DisplayManager.shared

    @State private var selectedType: AutoActivationTrigger.TriggerType = .timeOfDay
    @State private var startHour = 22
    @State private var endHour = 7
    @State private var requiresBattery = true
    @State private var selectedDisplayIds: Set<String> = []

    var body: some View {
        VStack(spacing: 0) {
            // Header
            HStack {
                Button("Cancel") {
                    dismiss()
                }
                .keyboardShortcut(.cancelAction)

                Spacer()

                Text("Add Trigger")
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundColor(MontrTheme.textPrimary)

                Spacer()

                Button("Add") {
                    addTrigger()
                    dismiss()
                }
                .keyboardShortcut(.defaultAction)
                .disabled(!canAdd)
                .help(addDisabledReason ?? "Add this trigger")
            }
            .padding()

            Divider()
                .background(MontrTheme.divider)

            VStack(alignment: .leading, spacing: 16) {
                // Trigger type
                VStack(alignment: .leading, spacing: 6) {
                    Text("Trigger Type")
                        .font(.system(size: 11))
                        .foregroundColor(MontrTheme.textSecondary)

                    Picker("Trigger type", selection: $selectedType) {
                        Text("Time").tag(AutoActivationTrigger.TriggerType.timeOfDay)
                        Text("Power").tag(AutoActivationTrigger.TriggerType.powerSource)
                        Text("Displays").tag(AutoActivationTrigger.TriggerType.connectedDisplays)
                    }
                    .pickerStyle(.segmented)
                    .labelsHidden()
                }

                // Type-specific options
                switch selectedType {
                case .timeOfDay:
                    HStack(spacing: 16) {
                        VStack(alignment: .leading, spacing: 4) {
                            Text("Start")
                                .font(.system(size: 10))
                                .foregroundColor(MontrTheme.textSecondary)
                            Picker("Start", selection: $startHour) {
                                ForEach(0..<24) { hour in
                                    Text(String(format: "%02d:00", hour)).tag(hour)
                                }
                            }
                            .labelsHidden()
                            .frame(width: 90)
                        }

                        VStack(alignment: .leading, spacing: 4) {
                            Text("End")
                                .font(.system(size: 10))
                                .foregroundColor(MontrTheme.textSecondary)
                            Picker("End", selection: $endHour) {
                                ForEach(0..<24) { hour in
                                    Text(String(format: "%02d:00", hour)).tag(hour)
                                }
                            }
                            .labelsHidden()
                            .frame(width: 90)
                        }
                    }

                case .powerSource:
                    VStack(alignment: .leading, spacing: 6) {
                        Text("Activate when")
                            .font(.system(size: 11))
                            .foregroundColor(MontrTheme.textSecondary)

                        Picker("Activate when", selection: $requiresBattery) {
                            Text("On Battery").tag(true)
                            Text("Plugged In").tag(false)
                        }
                        .pickerStyle(.segmented)
                        .labelsHidden()
                    }

                case .connectedDisplays:
                    VStack(alignment: .leading, spacing: 6) {
                        Text("Required displays")
                            .font(.system(size: 11))
                            .foregroundColor(MontrTheme.textSecondary)

                        if displayManager.displays.isEmpty {
                            Text("No displays connected")
                                .font(.system(size: 11))
                                .foregroundColor(MontrTheme.textSecondary)
                        } else {
                            ForEach(displayManager.displays) { display in
                                Toggle(
                                    display.displayName,
                                    isOn: Binding(
                                        get: { selectedDisplayIds.contains(display.stableIdentifier) },
                                        set: { isOn in
                                            if isOn {
                                                selectedDisplayIds.insert(display.stableIdentifier)
                                            } else {
                                                selectedDisplayIds.remove(display.stableIdentifier)
                                            }
                                        }
                                    )
                                )
                                .toggleStyle(.checkbox)
                                .font(MontrTheme.Font.callout)
                                .foregroundColor(MontrTheme.textPrimary)
                            }
                        }
                    }
                }

                Spacer()
            }
            .padding()
        }
        .frame(width: 340, height: 300)
        .background(MontrTheme.background)
        .preferredColorScheme(.dark)
    }

    private var addDisabledReason: String? {
        switch selectedType {
        case .timeOfDay where startHour == endHour:
            return "Start and end times must be different"
        case .connectedDisplays where selectedDisplayIds.isEmpty:
            return "Select at least one display"
        default:
            return nil
        }
    }

    private var canAdd: Bool { addDisabledReason == nil }

    private func addTrigger() {
        let trigger: AutoActivationTrigger

        switch selectedType {
        case .timeOfDay:
            trigger = AutoActivationTrigger(
                type: .timeOfDay,
                timeRange: TimeRange(
                    start: TimeOfDay(hour: startHour, minute: 0),
                    end: TimeOfDay(hour: endHour, minute: 0)
                )
            )
        case .powerSource:
            trigger = AutoActivationTrigger(
                type: .powerSource,
                requiresBattery: requiresBattery
            )
        case .connectedDisplays:
            trigger = AutoActivationTrigger(
                type: .connectedDisplays,
                requiredDisplayIds: selectedDisplayIds
            )
        }

        profileManager.addTrigger(to: profile, trigger: trigger)
    }
}

// MARK: - Shortcuts Settings

struct ShortcutsSettingsView: View {
    @StateObject private var hotkeyManager = HotkeyManager.shared
    @StateObject private var mediaKeyManager = MediaKeyManager.shared
    @State private var mediaKeysEnabled = SettingsManager.shared.mediaKeysEnabled

    var body: some View {
        VStack(spacing: 12) {
            // Media Keys Card
            SettingsRow(icon: "keyboard", iconColor: MontrTheme.teal) {
                HStack {
                    VStack(alignment: .leading, spacing: 2) {
                        Text("Use media keys for external displays")
                            .font(.system(size: 13, weight: .medium))
                            .foregroundColor(MontrTheme.textPrimary)
                        Text("Control brightness and volume with F-keys")
                            .font(.system(size: 11))
                            .foregroundColor(MontrTheme.textSecondary)
                    }
                    Spacer()
                    MontrSwitch(label: "Use media keys for external displays", isOn: $mediaKeysEnabled)
                        .onChange(of: mediaKeysEnabled) { _, newValue in
                            mediaKeyManager.setEnabled(newValue)
                        }
                }
            }

            SettingsCard(icon: "command", iconColor: MontrTheme.teal, title: "Global Shortcuts")
            {
                VStack(spacing: 8) {
                    ForEach(HotkeyManager.HotkeyAction.allCases, id: \.self) { action in
                        HStack {
                            Text(action.rawValue)
                                .font(.system(size: 12))
                                .foregroundColor(MontrTheme.textPrimary)

                            Spacer()

                            if let hotkey = hotkeyManager.registeredHotkeys[action] {
                                Text(hotkey.displayString)
                                    .font(.system(size: 10, weight: .medium))
                                    .foregroundColor(MontrTheme.textPrimary)
                                    .padding(.horizontal, 8)
                                    .padding(.vertical, 4)
                                    .background(
                                        RoundedRectangle(cornerRadius: 4)
                                            .fill(MontrTheme.inputBackground)
                                    )
                            } else {
                                Text("Not set")
                                    .font(.system(size: 10))
                                    .foregroundColor(MontrTheme.textSecondary)
                            }
                        }
                    }
                }
            }

            SettingsCard(icon: "hand.raised", iconColor: MontrTheme.teal, title: "Permissions") {
                VStack(alignment: .leading, spacing: 10) {
                    Text("Global shortcuts require Accessibility permission")
                        .font(.system(size: 11))
                        .foregroundColor(MontrTheme.textSecondary)

                    Button {
                        NSWorkspace.shared.open(
                            URL(
                                string:
                                    "x-apple.systempreferences:com.apple.preference.security?Privacy_Accessibility"
                            )!)
                    } label: {
                        Label("Open Accessibility Settings", systemImage: "arrow.up.forward.app")
                            .font(MontrTheme.Font.caption)
                            .foregroundColor(MontrTheme.teal)
                    }
                    .buttonStyle(MontrPlainButtonStyle())
                    .padding(.leading, -6)
                }
            }

            HStack {
                Button {
                    hotkeyManager.resetToDefaults()
                } label: {
                    Text("Reset to Defaults")
                        .font(.system(size: 11, weight: .medium))
                        .foregroundColor(MontrTheme.textPrimary)
                        .padding(.horizontal, 14)
                        .padding(.vertical, 8)
                        .background(
                            RoundedRectangle(cornerRadius: 6)
                                .fill(MontrTheme.cardBackground)
                        )
                }
                .buttonStyle(MontrPlainButtonStyle(padding: EdgeInsets()))
                .help("Restore the default keyboard shortcuts")

                Spacer()
            }
        }
    }
}

// MARK: - Advanced Settings

struct AdvancedSettingsView: View {
    @State private var contrastEnabled = SettingsManager.shared.contrastEnabled
    @State private var confirmingReset = false

    var body: some View {
        VStack(spacing: 12) {
            SettingsRow(icon: "slider.horizontal.below.rectangle", iconColor: MontrTheme.teal) {
                HStack {
                    VStack(alignment: .leading, spacing: 2) {
                        Text("Enable contrast control")
                            .font(.system(size: 13, weight: .medium))
                            .foregroundColor(MontrTheme.textPrimary)
                        Text("Shows contrast slider for DDC/CI displays")
                            .font(.system(size: 11))
                            .foregroundColor(MontrTheme.textSecondary)
                    }
                    Spacer()
                    MontrSwitch(label: "Enable contrast control", isOn: $contrastEnabled)
                }
            }
            .onChange(of: contrastEnabled) { _, newValue in
                SettingsManager.shared.contrastEnabled = newValue
            }

            SettingsCard(icon: "ladybug", iconColor: MontrTheme.teal, title: "Debug") {
                VStack(alignment: .leading, spacing: 10) {
                    Button {
                        Task {
                            await DisplayManager.shared.refreshDisplays()
                        }
                    } label: {
                        HStack(spacing: 6) {
                            Image(systemName: "arrow.clockwise")
                                .font(.system(size: 10))
                            Text("Refresh Displays")
                                .font(.system(size: 11))
                        }
                        .foregroundColor(MontrTheme.teal)
                    }
                    .buttonStyle(MontrPlainButtonStyle())
                    .padding(.leading, -6)

                    Button {
                        confirmingReset = true
                    } label: {
                        HStack(spacing: 6) {
                            Image(systemName: "trash")
                                .font(.system(size: 10))
                            Text("Reset All Settings…")
                                .font(.system(size: 11))
                        }
                        .foregroundColor(MontrTheme.destructive)
                    }
                    .buttonStyle(MontrPlainButtonStyle())
                    .padding(.leading, -6)
                }
            }
            .confirmationDialog(
                "Reset all Montr settings?",
                isPresented: $confirmingReset
            ) {
                Button("Reset All Settings", role: .destructive) {
                    SettingsManager.shared.resetAllSettings()
                }
                Button("Cancel", role: .cancel) {}
            } message: {
                Text("This deletes your profiles, display names, Night Shift schedule, shortcuts and preferences. It can't be undone.")
            }

            SettingsCard(icon: "info.circle", iconColor: MontrTheme.teal, title: "About") {
                VStack(alignment: .leading, spacing: 8) {
                    HStack {
                        Text("Montr")
                            .font(.system(size: 12, weight: .medium))
                            .foregroundColor(MontrTheme.textPrimary)
                        Spacer()
                        Text(
                            "Version \(Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "1.0")"
                        )
                        .font(.system(size: 11))
                        .foregroundColor(MontrTheme.textSecondary)
                    }

                    Divider()
                        .background(MontrTheme.divider)

                    Link(destination: URL(string: "https://montr.iamngoni.dev")!) {
                        HStack(spacing: 6) {
                            Image(systemName: "link")
                                .font(.system(size: 10))
                            Text("Website")
                                .font(.system(size: 11))
                        }
                        .foregroundColor(MontrTheme.teal)
                    }
                    .buttonStyle(MontrPlainButtonStyle())
                    .padding(.leading, -6)

                    Link(destination: URL(string: "mailto:ngmangudya@codecraftsolutions.co.za")!) {
                        HStack(spacing: 6) {
                            Image(systemName: "exclamationmark.bubble")
                                .font(.system(size: 10))
                            Text("Report an Issue")
                                .font(.system(size: 11))
                        }
                        .foregroundColor(MontrTheme.teal)
                    }
                }
            }
        }
    }
}

// MARK: - Reusable Components

private struct SettingsRow<Content: View>: View {
    let icon: String
    var iconColor: Color = MontrTheme.teal
    var badge: String? = nil
    @ViewBuilder let content: Content

    var body: some View {
        HStack(spacing: 14) {
            // Icon with background
            ZStack {
                RoundedRectangle(cornerRadius: 10)
                    .fill(MontrTheme.iconBackground)
                    .frame(width: 40, height: 40)

                Image(systemName: icon)
                    .font(.system(size: 16, weight: .medium))
                    .foregroundColor(iconColor)
            }
            .overlay(alignment: .topLeading) {
                if let badge = badge {
                    Text(badge)
                        .font(.system(size: 8, weight: .bold))
                        .foregroundColor(MontrTheme.textPrimary)
                        .padding(.horizontal, 5)
                        .padding(.vertical, 3)
                        .background(
                            RoundedRectangle(cornerRadius: 4)
                                .fill(MontrTheme.cardBackground)
                                .overlay(
                                    RoundedRectangle(cornerRadius: 4)
                                        .stroke(MontrTheme.divider, lineWidth: 1)
                                )
                        )
                        .offset(x: -12, y: -6)
                }
            }

            content
        }
        .padding(14)
        .background(
            RoundedRectangle(cornerRadius: 12)
                .fill(MontrTheme.cardBackground)
        )
        .overlay(
            RoundedRectangle(cornerRadius: 12)
                .stroke(MontrTheme.divider, lineWidth: 1)
        )
    }
}

// Row content without background - for use in grouped cards with dividers
private struct SettingsRowContent<Content: View>: View {
    let icon: String
    var iconColor: Color = MontrTheme.teal
    var badge: String? = nil
    @ViewBuilder let content: Content

    var body: some View {
        HStack(spacing: 14) {
            // Icon with background
            ZStack {
                RoundedRectangle(cornerRadius: 10)
                    .fill(MontrTheme.iconBackground)
                    .frame(width: 40, height: 40)

                Image(systemName: icon)
                    .font(.system(size: 16, weight: .medium))
                    .foregroundColor(iconColor)
            }
            .overlay(alignment: .topLeading) {
                if let badge = badge {
                    Text(badge)
                        .font(.system(size: 8, weight: .bold))
                        .foregroundColor(MontrTheme.textPrimary)
                        .padding(.horizontal, 5)
                        .padding(.vertical, 3)
                        .background(
                            RoundedRectangle(cornerRadius: 4)
                                .fill(MontrTheme.cardBackground)
                                .overlay(
                                    RoundedRectangle(cornerRadius: 4)
                                        .stroke(MontrTheme.divider, lineWidth: 1)
                                )
                        )
                        .offset(x: -12, y: -6)
                }
            }

            content
        }
        .padding(14)
    }
}

private struct SettingsCard<Content: View>: View {
    let icon: String
    var iconColor: Color = MontrTheme.teal
    let title: String
    @ViewBuilder let content: Content

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            // Header
            HStack(spacing: 12) {
                ZStack {
                    RoundedRectangle(cornerRadius: 10)
                        .fill(MontrTheme.iconBackground)
                        .frame(width: 36, height: 36)

                    Image(systemName: icon)
                        .font(.system(size: 15, weight: .medium))
                        .foregroundColor(iconColor)
                }

                Text(title)
                    .font(.system(size: 14, weight: .semibold))
                    .foregroundColor(MontrTheme.textPrimary)
            }

            // Content
            content
        }
        .padding(16)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(
            RoundedRectangle(cornerRadius: 12)
                .fill(MontrTheme.cardBackground)
        )
        .overlay(
            RoundedRectangle(cornerRadius: 12)
                .stroke(MontrTheme.divider, lineWidth: 1)
        )
    }
}

// MARK: - Preview

#Preview {
    SettingsView()
}
