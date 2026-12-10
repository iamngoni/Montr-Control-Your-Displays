import SwiftUI
import AppKit

/// Brightness overlay shown when a display's brightness changes: a lit monitor glyph,
/// the display's name, a segmented level and the value. Follows the system appearance.
struct BrightnessHUDView: View {
    let brightness: Int
    let displayName: String
    var kelvin: Double = 6500
    var isLaptop = false

    private static let segments = 16

    private var litSegments: Int {
        Int((Double(brightness) / 100 * Double(Self.segments)).rounded())
    }

    var body: some View {
        HStack(spacing: 14) {
            LumenMonitor(
                brightness: Double(brightness), kelvin: kelvin, isLaptop: isLaptop, width: 44,
                showsWindows: false
            )
            .background(
                RadialGradient(
                    colors: [Lumen.glow(kelvin: kelvin).opacity(0.45 * Double(brightness) / 100), .clear],
                    center: .center, startRadius: 0, endRadius: 36)
                .frame(width: 80, height: 70)
            )

            VStack(alignment: .leading, spacing: 8) {
                Text(displayName)
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundStyle(Lumen.fg3)
                    .lineLimit(1)
                    .truncationMode(.middle)

                HStack(spacing: 3) {
                    ForEach(0..<Self.segments, id: \.self) { index in
                        RoundedRectangle(cornerRadius: 1.5)
                            .fill(index < litSegments ? Lumen.fg : Lumen.track)
                            .frame(height: 6)
                    }
                }
            }

            HStack(alignment: .top, spacing: 1) {
                Text("\(brightness)")
                    .font(.system(size: 30, weight: .light))
                    .monospacedDigit()
                    .foregroundStyle(Lumen.fg)
                Text("%")
                    .font(.system(size: 12))
                    .foregroundStyle(Lumen.fg2)
                    .padding(.top, 5)
            }
            .frame(width: 58, alignment: .trailing)
        }
        .padding(.horizontal, 18)
        .frame(width: 320, height: 76)
        .background(VisualEffectBlur(material: .popover, blendingMode: .behindWindow))
        .clipShape(RoundedRectangle(cornerRadius: 24, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 24, style: .continuous)
                .strokeBorder(Lumen.cardStroke, lineWidth: 1)
        )
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("\(displayName) brightness")
        .accessibilityValue("\(brightness) percent")
    }
}

// MARK: - Visual Effect Blur

struct VisualEffectBlur: NSViewRepresentable {
    let material: NSVisualEffectView.Material
    let blendingMode: NSVisualEffectView.BlendingMode

    func makeNSView(context: Context) -> NSVisualEffectView {
        let view = NSVisualEffectView()
        view.material = material
        view.blendingMode = blendingMode
        view.state = .active
        return view
    }

    func updateNSView(_ nsView: NSVisualEffectView, context: Context) {
        nsView.material = material
        nsView.blendingMode = blendingMode
    }
}

// MARK: - HUD Window Controller

@MainActor
final class BrightnessHUDController {
    static let shared = BrightnessHUDController()

    private var hudWindow: NSWindow?
    private var hideTimer: Timer?
    /// Incremented on every show so a fade-out that finishes late doesn't hide a newer HUD.
    private var hideGeneration = 0

    private init() {
        setupNotificationObserver()
    }

    private func setupNotificationObserver() {
        NotificationCenter.default.addObserver(
            forName: .brightnessDidChange,
            object: nil,
            queue: .main
        ) { [weak self] notification in
            guard let brightness = notification.userInfo?["brightness"] as? Int,
                  let displayId = notification.userInfo?["displayId"] as? String else {
                return
            }

            Task { @MainActor in
                self?.showHUD(brightness: brightness, displayId: displayId)
            }
        }
    }

    func showHUD(brightness: Int, displayId: String) {
        let display = DisplayManager.shared.displays.first { $0.stableIdentifier == displayId }
        let displayName = display?.displayName ?? "Display"
        let colorTemp = ColorTemperatureController.shared
        let kelvin = display.map { colorTemp.isEnabled ? Double(colorTemp.getTemperature(for: $0)) : 6500 } ?? 6500

        // Create or update window
        if hudWindow == nil {
            createHUDWindow()
        }

        // Update content
        let hudView = BrightnessHUDView(
            brightness: brightness, displayName: displayName, kelvin: kelvin,
            isLaptop: display?.isBuiltIn ?? false)
        let hostingView = NSHostingView(rootView: hudView)
        hudWindow?.contentView = hostingView
        hudWindow?.setContentSize(hostingView.fittingSize)
        hudWindow?.invalidateShadow()

        // Position on the display that changed, falling back to the main screen
        positionHUDWindow(on: display.flatMap { screen(for: $0.id) })

        // Show window (cancels any in-flight fade-out)
        hideGeneration += 1
        hudWindow?.alphaValue = 1
        hudWindow?.orderFrontRegardless()

        // Auto-hide after delay
        hideTimer?.invalidate()
        hideTimer = Timer.scheduledTimer(withTimeInterval: 1.5, repeats: false) { [weak self] _ in
            Task { @MainActor in
                self?.hideHUD()
            }
        }
    }

    private func createHUDWindow() {
        let window = NSWindow(
            contentRect: NSRect(x: 0, y: 0, width: 320, height: 76),
            styleMask: [.borderless],
            backing: .buffered,
            defer: false
        )

        window.level = .floating
        window.backgroundColor = .clear
        window.isOpaque = false
        window.hasShadow = true
        window.ignoresMouseEvents = true
        window.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary]

        hudWindow = window
    }

    private func screen(for displayId: CGDirectDisplayID) -> NSScreen? {
        NSScreen.screens.first {
            ($0.deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")] as? NSNumber)?.uint32Value
                == displayId
        }
    }

    private func positionHUDWindow(on targetScreen: NSScreen?) {
        guard let window = hudWindow,
              let screen = targetScreen ?? NSScreen.main else { return }

        let screenFrame = screen.visibleFrame
        let windowSize = window.frame.size

        let x = screenFrame.midX - windowSize.width / 2
        let y = screenFrame.minY + 100 // Position near bottom of screen

        window.setFrameOrigin(NSPoint(x: x, y: y))
    }

    private func hideHUD() {
        guard let window = hudWindow else { return }
        let generation = hideGeneration
        let reduceMotion = NSWorkspace.shared.accessibilityDisplayShouldReduceMotion

        NSAnimationContext.runAnimationGroup { context in
            context.duration = reduceMotion ? 0 : 0.3
            window.animator().alphaValue = 0
        } completionHandler: { [weak self] in
            Task { @MainActor in
                guard let self, self.hideGeneration == generation else { return }
                window.orderOut(nil)
                window.alphaValue = 1
            }
        }
    }
}

// MARK: - Preview

#Preview {
    BrightnessHUDView(brightness: 72, displayName: "LG UltraFine", kelvin: 4200)
        .padding(40)
}
