import AppKit
import Combine
import CoreGraphics
import Darwin
import Foundation
import ObjectiveC

struct VirtualDisplayConfiguration {
    var name = "Montr Virtual Display"
    var width: UInt32 = 1920
    var height: UInt32 = 1080
    var refreshRate: CGFloat = 60
    var hiDPI = true
    var ppi = 110
    var serial = "montr-displaylink-spike-1"
}

struct VirtualDisplaySession {
    let displayID: CGDirectDisplayID

    fileprivate let previousLayout: [DisplayLayoutSnapshot]
    fileprivate let display: AnyObject
    fileprivate let descriptor: AnyObject
    fileprivate let settings: AnyObject
}

private struct DisplayLayoutSnapshot {
    let displayID: CGDirectDisplayID
    let origin: CGPoint
    let mirrorMaster: CGDirectDisplayID
}

enum VirtualDisplayError: LocalizedError {
    case unavailable
    case invalidObject(String)
    case creationFailed
    case settingsFailed

    var errorDescription: String? {
        switch self {
        case .unavailable:
            return "CGVirtualDisplay private API is unavailable on this macOS build."
        case .invalidObject(let name):
            return "Could not create \(name)."
        case .creationFailed:
            return "macOS did not create the virtual display."
        case .settingsFailed:
            return "macOS created the display, but rejected its mode settings."
        }
    }
}

@MainActor
final class VirtualDisplayService: ObservableObject {
    static let shared = VirtualDisplayService()

    @Published private(set) var activeSession: VirtualDisplaySession?
    @Published private(set) var statusMessage = "Software display idle"

    var isAvailable: Bool {
        VirtualDisplayBridge.isAvailable
    }

    private let bridge = VirtualDisplayBridge()

    private init() {}

    func createTestDisplay() {
        guard activeSession == nil else {
            statusMessage = "Software display already active"
            return
        }

        do {
            let session = try bridge.createDisplay(configuration: VirtualDisplayConfiguration())
            activeSession = session
            statusMessage = "Created software display \(session.displayID); not connected to Cudy output"
            refreshDisplayListSoon()
        } catch {
            statusMessage = error.localizedDescription
        }
    }

    func destroyTestDisplay() {
        guard let session = activeSession else {
            statusMessage = "No software display to destroy"
            return
        }

        let displayID = session.displayID
        let previousLayout = session.previousLayout
        FrameCaptureService.shared.stopPreview(for: displayID)
        activeSession = nil
        statusMessage = "Destroyed software display \(displayID)"
        restoreDisplayLayoutSoon(previousLayout)
        refreshDisplayListSoon()
    }

    private func restoreDisplayLayoutSoon(_ layout: [DisplayLayoutSnapshot]) {
        Task { @MainActor in
            try? await Task.sleep(nanoseconds: 300_000_000)
            bridge.restoreLayout(layout)
        }
    }

    private func refreshDisplayListSoon() {
        Task { @MainActor in
            try? await Task.sleep(nanoseconds: 300_000_000)
            await DisplayManager.shared.refreshDisplays()
        }
    }
}

private final class VirtualDisplayBridge {
    static var isAvailable: Bool {
        NSClassFromString("CGVirtualDisplay") != nil
            && NSClassFromString("CGVirtualDisplayDescriptor") != nil
            && NSClassFromString("CGVirtualDisplaySettings") != nil
            && NSClassFromString("CGVirtualDisplayMode") != nil
    }

    private let messageSend = ObjCMessageSend()

    func createDisplay(configuration: VirtualDisplayConfiguration) throws -> VirtualDisplaySession {
        guard Self.isAvailable else {
            throw VirtualDisplayError.unavailable
        }

        let previousLayout = captureLayout()
        guard let descriptor = messageSend.newObject(className: "CGVirtualDisplayDescriptor") else {
            throw VirtualDisplayError.invalidObject("CGVirtualDisplayDescriptor")
        }
        configureDescriptor(descriptor, configuration: configuration)

        guard
            let displayClass = NSClassFromString("CGVirtualDisplay"),
            let display = messageSend.initObject(
                classObject: displayClass,
                selector: "initWithDescriptor:",
                object: descriptor
            )
        else {
            throw VirtualDisplayError.creationFailed
        }

        guard let settings = messageSend.newObject(className: "CGVirtualDisplaySettings") else {
            throw VirtualDisplayError.invalidObject("CGVirtualDisplaySettings")
        }
        try configureSettings(settings, configuration: configuration)

        let applied = messageSend.sendBool(
            display,
            selector: "applySettings:",
            object: settings
        )
        guard applied else {
            throw VirtualDisplayError.settingsFailed
        }

        let displayID = messageSend.sendDisplayID(display, selector: "displayID")
        guard displayID != 0 else {
            throw VirtualDisplayError.creationFailed
        }

        arrangeVirtualDisplay(displayID, after: previousLayout)

        return VirtualDisplaySession(
            displayID: displayID,
            previousLayout: previousLayout,
            display: display,
            descriptor: descriptor,
            settings: settings
        )
    }

    private func configureDescriptor(
        _ descriptor: AnyObject,
        configuration: VirtualDisplayConfiguration
    ) {
        messageSend.sendVoid(
            descriptor,
            selector: "setDispatchQueue:",
            object: DispatchQueue.main as AnyObject
        )

        let physicalSize = physicalSizeInMillimeters(
            width: configuration.width,
            height: configuration.height,
            ppi: configuration.ppi
        )

        guard let object = descriptor as? NSObject else { return }
        object.setValue(configuration.name, forKey: "name")
        object.setValue(NSNumber(value: configuration.width), forKey: "maxPixelsWide")
        object.setValue(NSNumber(value: configuration.height), forKey: "maxPixelsHigh")
        object.setValue(NSValue(size: physicalSize), forKey: "sizeInMillimeters")
        object.setValue(NSNumber(value: stableUInt32Hash(configuration.serial)), forKey: "serialNum")
        object.setValue(NSNumber(value: UInt32(0xeeee)), forKey: "vendorID")
        object.setValue(NSNumber(value: UInt32(0x1001)), forKey: "productID")
    }

    private func configureSettings(
        _ settings: AnyObject,
        configuration: VirtualDisplayConfiguration
    ) throws {
        guard let primaryMode = makeMode(
            width: configuration.width,
            height: configuration.height,
            refreshRate: configuration.refreshRate
        ) else {
            throw VirtualDisplayError.invalidObject("CGVirtualDisplayMode")
        }

        var modes = [primaryMode]
        if configuration.hiDPI,
           let lowResolutionMode = makeMode(
               width: max(configuration.width / 2, 1),
               height: max(configuration.height / 2, 1),
               refreshRate: configuration.refreshRate
           ) {
            modes.append(lowResolutionMode)
        }

        guard let object = settings as? NSObject else {
            throw VirtualDisplayError.invalidObject("CGVirtualDisplaySettings")
        }
        object.setValue(NSNumber(value: configuration.hiDPI), forKey: "hiDPI")
        object.setValue(modes, forKey: "modes")
    }

    private func makeMode(width: UInt32, height: UInt32, refreshRate: CGFloat) -> AnyObject? {
        guard let modeClass = NSClassFromString("CGVirtualDisplayMode") else { return nil }
        return messageSend.initObject(
            classObject: modeClass,
            selector: "initWithWidth:height:refreshRate:",
            width: UInt(width),
            height: UInt(height),
            refreshRate: refreshRate
        )
    }

    func restoreLayout(_ layout: [DisplayLayoutSnapshot]) {
        guard !layout.isEmpty else { return }

        var config: CGDisplayConfigRef?
        guard CGBeginDisplayConfiguration(&config) == .success, let config else { return }
        restoreMirroringAndOrigins(config, layout: layout)
        CGCompleteDisplayConfiguration(config, .forAppOnly)
    }

    private func arrangeVirtualDisplay(
        _ displayID: CGDirectDisplayID,
        after previousLayout: [DisplayLayoutSnapshot]
    ) {
        var config: CGDisplayConfigRef?
        guard CGBeginDisplayConfiguration(&config) == .success, let config else { return }

        for display in onlineDisplayIDs() {
            CGConfigureDisplayMirrorOfDisplay(config, display, kCGNullDirectDisplay)
        }

        for snapshot in previousLayout {
            CGConfigureDisplayOrigin(
                config,
                snapshot.displayID,
                Int32(snapshot.origin.x),
                Int32(snapshot.origin.y)
            )
        }

        let rightEdge = previousLayout
            .map { CGDisplayBounds($0.displayID).maxX }
            .max() ?? 0
        CGConfigureDisplayOrigin(config, displayID, Int32(rightEdge), 0)
        CGCompleteDisplayConfiguration(config, .forAppOnly)
    }

    private func restoreMirroringAndOrigins(
        _ config: CGDisplayConfigRef,
        layout: [DisplayLayoutSnapshot]
    ) {
        for snapshot in layout {
            CGConfigureDisplayMirrorOfDisplay(
                config,
                snapshot.displayID,
                snapshot.mirrorMaster
            )
            CGConfigureDisplayOrigin(
                config,
                snapshot.displayID,
                Int32(snapshot.origin.x),
                Int32(snapshot.origin.y)
            )
        }
    }

    private func captureLayout() -> [DisplayLayoutSnapshot] {
        onlineDisplayIDs().map { displayID in
            DisplayLayoutSnapshot(
                displayID: displayID,
                origin: CGDisplayBounds(displayID).origin,
                mirrorMaster: CGDisplayMirrorsDisplay(displayID)
            )
        }
    }

    private func onlineDisplayIDs() -> [CGDirectDisplayID] {
        var count: UInt32 = 0
        CGGetOnlineDisplayList(0, nil, &count)
        var displays = Array(repeating: CGDirectDisplayID(0), count: Int(count))
        CGGetOnlineDisplayList(count, &displays, &count)
        return displays
    }

    private func physicalSizeInMillimeters(width: UInt32, height: UInt32, ppi: Int) -> CGSize {
        let millimetersPerInch: CGFloat = 25.4
        let pixelsPerMillimeter = CGFloat(max(ppi, 1)) / millimetersPerInch
        return CGSize(
            width: CGFloat(width) / pixelsPerMillimeter,
            height: CGFloat(height) / pixelsPerMillimeter
        )
    }

    private func stableUInt32Hash(_ value: String) -> UInt32 {
        var hash: UInt32 = 5381
        for byte in value.utf8 {
            hash = ((hash << 5) &+ hash) &+ UInt32(byte)
        }
        return hash
    }
}

private final class ObjCMessageSend {
    private let symbol: UnsafeMutableRawPointer

    init() {
        symbol = dlsym(dlopen(nil, RTLD_NOW), "objc_msgSend")
    }

    func newObject(className: String) -> AnyObject? {
        guard let classObject = NSClassFromString(className) else { return nil }
        return initObject(classObject: classObject, selector: "init")
    }

    func initObject(classObject: AnyClass, selector: String) -> AnyObject? {
        typealias AllocIMP = @convention(c) (AnyClass, Selector) -> Unmanaged<AnyObject>
        typealias InitIMP = @convention(c) (AnyObject, Selector) -> Unmanaged<AnyObject>

        let alloc = unsafeBitCast(symbol, to: AllocIMP.self)
        let initializer = unsafeBitCast(symbol, to: InitIMP.self)
        let allocated = alloc(classObject, NSSelectorFromString("alloc")).takeUnretainedValue()
        return initializer(allocated, NSSelectorFromString(selector)).takeRetainedValue()
    }

    func initObject(classObject: AnyClass, selector: String, object: AnyObject) -> AnyObject? {
        typealias AllocIMP = @convention(c) (AnyClass, Selector) -> Unmanaged<AnyObject>
        typealias InitIMP = @convention(c) (AnyObject, Selector, AnyObject) -> Unmanaged<AnyObject>

        let alloc = unsafeBitCast(symbol, to: AllocIMP.self)
        let initializer = unsafeBitCast(symbol, to: InitIMP.self)
        let allocated = alloc(classObject, NSSelectorFromString("alloc")).takeUnretainedValue()
        return initializer(allocated, NSSelectorFromString(selector), object).takeRetainedValue()
    }

    func initObject(
        classObject: AnyClass,
        selector: String,
        width: UInt,
        height: UInt,
        refreshRate: CGFloat
    ) -> AnyObject? {
        typealias AllocIMP = @convention(c) (AnyClass, Selector) -> Unmanaged<AnyObject>
        typealias InitIMP = @convention(c) (
            AnyObject,
            Selector,
            UInt,
            UInt,
            CGFloat
        ) -> Unmanaged<AnyObject>

        let alloc = unsafeBitCast(symbol, to: AllocIMP.self)
        let initializer = unsafeBitCast(symbol, to: InitIMP.self)
        let allocated = alloc(classObject, NSSelectorFromString("alloc")).takeUnretainedValue()
        return initializer(
            allocated,
            NSSelectorFromString(selector),
            width,
            height,
            refreshRate
        ).takeRetainedValue()
    }

    func sendVoid(_ receiver: AnyObject, selector: String, object: AnyObject) {
        typealias IMP = @convention(c) (AnyObject, Selector, AnyObject) -> Void
        let function = unsafeBitCast(symbol, to: IMP.self)
        function(receiver, NSSelectorFromString(selector), object)
    }

    func sendBool(_ receiver: AnyObject, selector: String, object: AnyObject) -> Bool {
        typealias IMP = @convention(c) (AnyObject, Selector, AnyObject) -> ObjCBool
        let function = unsafeBitCast(symbol, to: IMP.self)
        return function(receiver, NSSelectorFromString(selector), object).boolValue
    }

    func sendDisplayID(_ receiver: AnyObject, selector: String) -> CGDirectDisplayID {
        typealias IMP = @convention(c) (AnyObject, Selector) -> CGDirectDisplayID
        let function = unsafeBitCast(symbol, to: IMP.self)
        return function(receiver, NSSelectorFromString(selector))
    }
}
