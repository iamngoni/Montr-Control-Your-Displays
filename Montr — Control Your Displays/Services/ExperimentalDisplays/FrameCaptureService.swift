import AppKit
import Combine
import CoreGraphics
import CoreVideo
import Foundation
import IOSurface

@MainActor
final class FrameCaptureService: ObservableObject {
    static let shared = FrameCaptureService()

    @Published private(set) var statusMessage = "Frame preview idle"

    private var previews: [CGDirectDisplayID: VirtualDisplayPreviewController] = [:]

    private init() {}

    func showPreview(for displayID: CGDirectDisplayID) {
        if let preview = previews[displayID] {
            preview.show()
            statusMessage = "Preview already active for display \(displayID)"
            return
        }

        guard CGDisplayIsActive(displayID) != 0 else {
            statusMessage = "Display \(displayID) is not active"
            return
        }

        let preview = VirtualDisplayPreviewController(displayID: displayID)
        do {
            try preview.start()
            previews[displayID] = preview
            statusMessage = "Preview active for display \(displayID)"
        } catch {
            statusMessage = error.localizedDescription
        }
    }

    func stopPreview(for displayID: CGDirectDisplayID) {
        previews[displayID]?.stop()
        previews[displayID] = nil
        statusMessage = "Preview stopped for display \(displayID)"
    }
}

private enum FrameCaptureError: LocalizedError {
    case missingDisplayMode
    case streamCreationFailed
    case streamStartFailed(CGError)

    var errorDescription: String? {
        switch self {
        case .missingDisplayMode:
            return "Could not read the display mode for preview."
        case .streamCreationFailed:
            return "Could not create a display stream for preview."
        case .streamStartFailed(let error):
            return "Display stream failed to start: \(error.rawValue)."
        }
    }
}

@MainActor
private final class VirtualDisplayPreviewController: NSObject, NSWindowDelegate {
    private let displayID: CGDirectDisplayID
    private var window: NSWindow?
    private var contentView: NSView?
    private var stream: CGDisplayStream?

    init(displayID: CGDirectDisplayID) {
        self.displayID = displayID
    }

    func start() throws {
        guard let mode = CGDisplayCopyDisplayMode(displayID) else {
            throw FrameCaptureError.missingDisplayMode
        }

        let displayBounds = CGDisplayBounds(displayID)
        let displayPixelWidth = mode.pixelWidth > 1 ? mode.pixelWidth : Int(displayBounds.width)
        let displayPixelHeight = mode.pixelHeight > 1 ? mode.pixelHeight : Int(displayBounds.height)
        let outputWidth = max(displayPixelWidth / 2, 480)
        let outputHeight = max(displayPixelHeight / 2, 270)

        let view = NSView(
            frame: NSRect(
                x: 0,
                y: 0,
                width: max(displayBounds.width / 2, 480),
                height: max(displayBounds.height / 2, 270)
            )
        )
        view.wantsLayer = true
        view.layer?.backgroundColor = NSColor.black.cgColor
        view.layer?.contentsGravity = .resizeAspect
        contentView = view

        let previewWindow = NSWindow(
            contentRect: view.frame,
            styleMask: [.titled, .closable, .resizable, .miniaturizable],
            backing: .buffered,
            defer: false
        )
        previewWindow.title = "Montr Virtual Display Preview \(displayID)"
        previewWindow.contentView = view
        previewWindow.delegate = self
        previewWindow.center()
        window = previewWindow

        guard let displayStream = CGDisplayStream(
            dispatchQueueDisplay: displayID,
            outputWidth: outputWidth,
            outputHeight: outputHeight,
            pixelFormat: Int32(kCVPixelFormatType_32BGRA),
            properties: [
                CGDisplayStream.showCursor: true
            ] as CFDictionary,
            queue: .main,
            handler: { [weak self] _, _, frameSurface, _ in
                guard let self, let frameSurface else { return }
                Task { @MainActor in
                    self.contentView?.layer?.contents = frameSurface
                }
            }
        ) else {
            throw FrameCaptureError.streamCreationFailed
        }

        stream = displayStream
        let startResult = displayStream.start()
        guard startResult == .success else {
            throw FrameCaptureError.streamStartFailed(startResult)
        }

        show()
    }

    func show() {
        window?.makeKeyAndOrderFront(nil)
        NSApp.activate(ignoringOtherApps: true)
    }

    func stop() {
        stream?.stop()
        stream = nil
        window?.orderOut(nil)
        window = nil
        contentView = nil
    }

    func windowWillClose(_ notification: Notification) {
        stream?.stop()
        stream = nil
    }
}
