import AppKit
import SwiftUI
import Combine
import Sentry

/// App delegate handling lifecycle and menu bar
@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate {
    // MARK: - Properties

    private var menuBarController: MenuBarController?
    private var brightnessHUDController: BrightnessHUDController?
    private var cancellables = Set<AnyCancellable>()

    // MARK: - Lifecycle

    func applicationDidFinishLaunching(_ notification: Notification) {
        // Initialize Sentry for crash reporting (if enabled)
        initializeSentry()

        // Hide dock icon
        NSApp.setActivationPolicy(.accessory)

        // Initialize services
        initializeServices()

        // Start Sparkle so scheduled update checks run all session
        _ = AppUpdater.shared

        // Setup menu bar
        menuBarController = MenuBarController()

        // Setup HUD
        brightnessHUDController = BrightnessHUDController.shared

        // Capture original display settings for restoration
        BrightnessController.shared.captureOriginalSettings()

        // Check for location permission for sunrise/sunset
        if SettingsManager.shared.nightShiftSchedule.mode == .sunsetToSunrise {
            SunriseSunsetService.shared.requestLocationPermission()
        }

        // Show onboarding if needed
        if !SettingsManager.shared.hasCompletedOnboarding {
            // Could show onboarding window here
            SettingsManager.shared.hasCompletedOnboarding = true
        }
    }

    func applicationWillTerminate(_ notification: Notification) {
        // Restore original display settings if configured
        if SettingsManager.shared.restoreOnQuit {
            BrightnessController.shared.restoreOriginalSettings()
        }
    }

    func applicationSupportsSecureRestorableState(_ app: NSApplication) -> Bool {
        return true
    }

    // MARK: - Private Methods

    private func initializeSentry() {
        // Only initialize Sentry if user has enabled crash reporting
        guard SettingsManager.shared.sentryEnabled else { return }
        guard let dsn = sentryDSN() else { return }

        SentrySDK.start { options in
            options.dsn = dsn
            options.debug = false

            // Set sample rate for performance monitoring
            options.tracesSampleRate = 0.1

            // Enable automatic breadcrumbs
            options.enableAutoBreadcrumbTracking = true

            // Set environment
            #if DEBUG
            options.environment = "development"
            #else
            options.environment = "production"
            #endif

            // Set release version
            if let version = Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String,
               let build = Bundle.main.infoDictionary?["CFBundleVersion"] as? String {
                options.releaseName = "montr@\(version)+\(build)"
            }
        }
    }

    private func sentryDSN() -> String? {
        if let dsn = ProcessInfo.processInfo.environment["SENTRY_DSN"], !dsn.isEmpty {
            return dsn
        }

        if let url = Bundle.main.url(forResource: "Secrets", withExtension: "plist"),
           let data = try? Data(contentsOf: url),
           let plist = try? PropertyListSerialization.propertyList(from: data, options: [], format: nil) as? [String: Any],
           let dsn = plist["SENTRY_DSN"] as? String,
           !dsn.isEmpty {
            return dsn
        }

        return nil
    }

    private func initializeServices() {
        // Touch singletons to initialize them
        _ = DisplayManager.shared
        _ = BrightnessController.shared
        _ = ColorTemperatureController.shared
        _ = ProfileManager.shared
        _ = HotkeyManager.shared
        _ = SunriseSunsetService.shared
        _ = MediaKeyManager.shared
    }
}
