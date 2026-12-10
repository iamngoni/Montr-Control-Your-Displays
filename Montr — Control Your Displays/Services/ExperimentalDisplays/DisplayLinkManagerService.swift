import AppKit
import Combine
import Foundation

@MainActor
final class DisplayLinkManagerService: ObservableObject {
    static let shared = DisplayLinkManagerService()

    @Published private(set) var isInstalled = false
    @Published private(set) var isRunning = false
    @Published private(set) var statusMessage = "DisplayLink Manager state unknown"

    private let bundleIdentifier = "com.displaylink.DisplayLinkUserAgent"
    private let applicationURL = URL(fileURLWithPath: "/Applications/DisplayLink Manager.app")
    private var monitorTimer: Timer?
    private var hasAutoStoppedReferenceDriver = false

    private init() {}

    func startMonitoring() {
        guard monitorTimer == nil else { return }
        refresh()
        monitorTimer = Timer.scheduledTimer(withTimeInterval: 3, repeats: true) { [weak self] _ in
            Task { @MainActor in
                self?.refresh()
            }
        }
    }

    func stopMonitoring() {
        monitorTimer?.invalidate()
        monitorTimer = nil
    }

    func refresh() {
        isInstalled = FileManager.default.fileExists(atPath: applicationURL.path)
        isRunning = !NSRunningApplication.runningApplications(withBundleIdentifier: bundleIdentifier).isEmpty
            || ProcessInfo.processInfo.isProcessRunning(named: "DisplayLinkUserAgent")

        if DisplayLinkDeviceService.shared.hasDevices, isRunning, !hasAutoStoppedReferenceDriver {
            hasAutoStoppedReferenceDriver = true
            stopManager(reason: "Closing DisplayLink Manager so Montr can claim DL-6950 USB transport")
            return
        }

        if !DisplayLinkDeviceService.shared.hasDevices || !isRunning {
            hasAutoStoppedReferenceDriver = false
        }

        statusMessage = makeStatusMessage()
    }

    func startManager() {
        guard isInstalled else {
            statusMessage = "DisplayLink Manager is not installed"
            return
        }

        let configuration = NSWorkspace.OpenConfiguration()
        configuration.activates = false

        NSWorkspace.shared.openApplication(at: applicationURL, configuration: configuration) { [weak self] _, error in
            Task { @MainActor in
                guard let self else { return }
                if let error {
                    self.statusMessage = "Could not start DisplayLink Manager: \(error.localizedDescription)"
                    return
                }

                self.statusMessage = "Starting DisplayLink Manager"
                DispatchQueue.main.asyncAfter(deadline: .now() + 2) {
                    Task { @MainActor in
                        self.refresh()
                        await DisplayManager.shared.refreshDisplays()
                        DisplayLinkTransportService.shared.refresh()
                    }
                }
            }
        }
    }

    func stopManager() {
        stopManager(reason: "Stopping DisplayLink Manager reference driver")
    }

    private func stopManager(reason: String) {
        for app in NSRunningApplication.runningApplications(withBundleIdentifier: bundleIdentifier) {
            app.terminate()
        }

        ProcessInfo.processInfo.terminateProcesses(matching: "DisplayLinkUserAgent")
        ProcessInfo.processInfo.terminateProcesses(matching: "DisplayLinkXpcService")

        statusMessage = reason
        DispatchQueue.main.asyncAfter(deadline: .now() + 2) {
            Task { @MainActor in
                self.refresh()
                DisplayLinkTransportService.shared.refresh()
            }
        }
    }

    private func makeStatusMessage() -> String {
        if !isInstalled {
            return "DisplayLink Manager is not installed"
        }

        if !DisplayLinkDeviceService.shared.hasDevices {
            return "DisplayLink Manager \(isRunning ? "running" : "installed"); no DisplayLink adapter detected"
        }

        return isRunning
            ? "DisplayLink Manager running; close it before Montr claims DL-6950 USB transport"
            : "DisplayLink adapter detected; Montr can try to claim DL-6950 USB transport"
    }
}

private extension ProcessInfo {
    func isProcessRunning(named processName: String) -> Bool {
        let task = Process()
        task.executableURL = URL(fileURLWithPath: "/usr/bin/pgrep")
        task.arguments = ["-x", processName]
        task.standardOutput = Pipe()
        task.standardError = Pipe()

        do {
            try task.run()
            task.waitUntilExit()
            return task.terminationStatus == 0
        } catch {
            return false
        }
    }

    func terminateProcesses(matching processName: String) {
        let task = Process()
        task.executableURL = URL(fileURLWithPath: "/usr/bin/pkill")
        task.arguments = ["-f", processName]
        task.standardOutput = Pipe()
        task.standardError = Pipe()

        do {
            try task.run()
            task.waitUntilExit()
        } catch {}
    }
}
