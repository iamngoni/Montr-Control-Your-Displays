import AppKit
import SwiftUI
import Combine
import Darwin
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
        if maybeRunDisplayLinkDiagnostic() {
            return
        }

        // Initialize Sentry for crash reporting (if enabled)
        initializeSentry()

        // Hide dock icon
        NSApp.setActivationPolicy(.accessory)

        // Initialize services
        initializeServices()

        // Setup menu bar
        menuBarController = MenuBarController()

        // Setup HUD
        brightnessHUDController = BrightnessHUDController.shared

        // Capture original display settings for restoration
        BrightnessController.shared.captureOriginalSettings()

        // Keep DisplayLink/Cudy USB device state fresh without requiring a debug button click.
        DisplayLinkDeviceService.shared.startMonitoring()
        DisplayLinkManagerService.shared.startMonitoring()
        DisplayLinkTransportService.shared.startMonitoring()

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
        DisplayLinkDeviceService.shared.stopMonitoring()
        DisplayLinkManagerService.shared.stopMonitoring()
        DisplayLinkTransportService.shared.stopMonitoring()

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

    private func maybeRunDisplayLinkDiagnostic() -> Bool {
        guard ProcessInfo.processInfo.environment["MONTR_DISPLAYLINK_DIAGNOSTIC"] == "1" else {
            return false
        }

        Task.detached(priority: .userInitiated) {
            let result = Self.runDisplayLinkDiagnostic()
            print(result)
            await MainActor.run {
                NSApp.terminate(nil)
            }
        }

        return true
    }

    nonisolated private static func runDisplayLinkDiagnostic() -> String {
        #if SWIFT_PACKAGE
        return "DisplayLink diagnostic is available in the Xcode app build."
        #else
        do {
            var lines = ["Montr DisplayLink diagnostic: starting"]
            lines.append("stream payload mode: \(ProcessInfo.processInfo.environment["MONTR_DL_STREAM_PAYLOAD_MODE"] ?? "default")")
            let probe = try DisplayLinkUSBTransportBridge.probeDL6950()
            lines.append(
                String(
                    format: "probe: vendor=%04X product=%04X iface=%ld endpoints=%@",
                    probe.vendorID,
                    probe.productID,
                    probe.interfaceNumber,
                    probe.summary
                )
            )

            let scenarios: [(name: String, useAsync: Bool, pipeline: Bool, clearEP02BeforeArm: Bool, forceHeartbeatAfterMsg0: Bool, paceHDCPAcks: Bool)] = [
                ("default async reader + pipelined writer", true, true, false, false, false),
                ("async reader + synchronous writer", true, false, false, false, false),
                ("synchronous retry loop", false, false, false, false, false),
                ("clear EP02 toggle before async arm", true, true, true, false, false),
                ("force sealed heartbeat after msg0", true, true, false, true, false),
                ("pace HDCP control ACKs", true, true, false, false, true)
            ]

            for scenario in scenarios {
                Thread.sleep(forTimeInterval: 0.25)
                if scenario.clearEP02BeforeArm {
                    setenv("MONTR_DL_CLEAR_EP02_BEFORE_ARM", "1", 1)
                } else {
                    unsetenv("MONTR_DL_CLEAR_EP02_BEFORE_ARM")
                }
                if scenario.forceHeartbeatAfterMsg0 {
                    setenv("MONTR_DL_FORCE_HEARTBEAT_AFTER_MSG0", "1", 1)
                } else {
                    unsetenv("MONTR_DL_FORCE_HEARTBEAT_AFTER_MSG0")
                }
                if scenario.paceHDCPAcks {
                    setenv("MONTR_DL_PACE_HDCP_ACKS", "1", 1)
                } else {
                    unsetenv("MONTR_DL_PACE_HDCP_ACKS")
                }
                do {
                    let session = try DisplayLinkUSBVideoInterfaceSession.openDL6950()
                    defer { session.close() }

                    let frames = try session.runHDCPAkeStartProbe(
                        withCPRivXorMask: 0x00,
                        useAsyncControlPipe: scenario.useAsync,
                        pipelineControlWrites: scenario.pipeline
                    )
                    lines.append("scenario: \(scenario.name)")
                    lines.append(Self.classifyDisplayLinkFrames(frames))
                    for (index, frame) in frames.enumerated() {
                        let prefix = frame.prefix(32).map { String(format: "%02X", $0) }.joined(separator: " ")
                        lines.append(
                            String(
                                format: "frame %ld: len=%ld sub=%04X inner=%04X/%04X msg=%02X %@",
                                index,
                                frame.count,
                                frame.le16(at: 8) ?? 0,
                                frame.le16(at: 16) ?? 0,
                                frame.le16(at: 18) ?? 0,
                                frame.byte(at: 25) ?? 0,
                                prefix
                            )
                        )
                    }
                } catch {
                    lines.append("scenario: \(scenario.name)")
                    lines.append("failed: \(error.localizedDescription)")
                }
                unsetenv("MONTR_DL_CLEAR_EP02_BEFORE_ARM")
                unsetenv("MONTR_DL_FORCE_HEARTBEAT_AFTER_MSG0")
                unsetenv("MONTR_DL_PACE_HDCP_ACKS")
            }

            return lines.joined(separator: "\n")
        } catch {
            return "Montr DisplayLink diagnostic failed: \(error.localizedDescription)"
        }
        #endif
    }

    nonisolated private static func classifyDisplayLinkFrames(_ frames: [Data]) -> String {
        let encryptedReplies = frames.filter { $0.le16(at: 8) == 0x45 }.count
        let streamReadySeen = frames.contains { $0.byte(at: 25) == 0x11 }
        let capAckCount = frames.filter {
            $0.le16(at: 8) == 0x25 && $0.le16(at: 16) == 0x14 && $0.le16(at: 18) == 0x10
        }.count
        return "classification: frames=\(frames.count) encryptedReplies=\(encryptedReplies) streamReady=\(streamReadySeen ? "yes" : "no") capAcks=\(capAckCount)"
    }
}

private extension Data {
    func byte(at offset: Int) -> UInt8? {
        guard offset >= 0, count > offset else { return nil }
        return self[index(startIndex, offsetBy: offset)]
    }

    func le16(at offset: Int) -> UInt16? {
        guard let low = byte(at: offset), let high = byte(at: offset + 1) else { return nil }
        return UInt16(low) | (UInt16(high) << 8)
    }
}
