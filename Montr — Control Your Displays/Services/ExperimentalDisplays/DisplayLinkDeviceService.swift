import Combine
import Foundation
import IOKit

struct DisplayLinkUSBDevice: Identifiable, Hashable {
    let id: String
    let vendorID: Int
    let productID: Int
    let vendorName: String
    let productName: String
    let serialNumber: String?

    var displayName: String {
        let name = productName.isEmpty ? "USB device" : productName
        return "\(name) (\(hex(vendorID)):\(hex(productID)))"
    }

    private func hex(_ value: Int) -> String {
        String(format: "0x%04X", value)
    }
}

@MainActor
final class DisplayLinkDeviceService: ObservableObject {
    static let shared = DisplayLinkDeviceService()

    @Published private(set) var devices: [DisplayLinkUSBDevice] = []
    @Published private(set) var statusMessage = "Watching for DisplayLink USB devices"
    @Published private(set) var transportStatusMessage = "Native DisplayLink video transport is not active"

    var hasDevices: Bool {
        !devices.isEmpty
    }

    private let likelyDisplayLinkVendorIDs: Set<Int> = [
        0x17E9, // DisplayLink
        0x06CB  // Synaptics
    ]
    private var monitorTimer: Timer?

    private init() {}

    func startMonitoring() {
        guard monitorTimer == nil else { return }
        scan()
        monitorTimer = Timer.scheduledTimer(withTimeInterval: 3, repeats: true) { [weak self] _ in
            Task { @MainActor in
                self?.scan()
            }
        }
    }

    func stopMonitoring() {
        monitorTimer?.invalidate()
        monitorTimer = nil
    }

    func scan() {
        let hostDevices = enumerateDevices(matchingClass: "IOUSBHostDevice")
        let legacyDevices = enumerateDevices(matchingClass: "IOUSBDevice")
        let merged = Dictionary(
            grouping: hostDevices + legacyDevices,
            by: \.id
        ).compactMap { $0.value.first }
            .sorted { lhs, rhs in
                lhs.displayName.localizedCaseInsensitiveCompare(rhs.displayName) == .orderedAscending
            }

        devices = merged
        if merged.isEmpty {
            statusMessage = "No DisplayLink/Cudy USB device connected"
            transportStatusMessage = "Connect a DisplayLink adapter to continue"
        } else {
            let names = merged.map(\.displayName).joined(separator: ", ")
            statusMessage = "Detected \(names)"
            transportStatusMessage = "Native DL3 USB transport probe is active"
        }
    }

    private func enumerateDevices(matchingClass: String) -> [DisplayLinkUSBDevice] {
        guard let matching = IOServiceMatching(matchingClass) else { return [] }

        var iterator: io_iterator_t = 0
        let result = IOServiceGetMatchingServices(kIOMainPortDefault, matching, &iterator)
        guard result == KERN_SUCCESS else { return [] }
        defer { IOObjectRelease(iterator) }

        var matches: [DisplayLinkUSBDevice] = []
        var service = IOIteratorNext(iterator)
        while service != 0 {
            defer {
                IOObjectRelease(service)
                service = IOIteratorNext(iterator)
            }

            guard let device = makeDevice(from: service), isLikelyDisplayLink(device) else {
                continue
            }
            matches.append(device)
        }

        return matches
    }

    private func makeDevice(from service: io_object_t) -> DisplayLinkUSBDevice? {
        let vendorID = intProperty("idVendor", service: service)
            ?? intProperty("vendor-id", service: service)
            ?? 0
        let productID = intProperty("idProduct", service: service)
            ?? intProperty("product-id", service: service)
            ?? 0
        let productName = stringProperty("USB Product Name", service: service)
            ?? stringProperty("Product Name", service: service)
            ?? stringProperty("product", service: service)
            ?? ""
        let vendorName = stringProperty("USB Vendor Name", service: service)
            ?? stringProperty("Manufacturer", service: service)
            ?? stringProperty("manufacturer", service: service)
            ?? ""
        let serialNumber = stringProperty("USB Serial Number", service: service)
            ?? stringProperty("Serial Number", service: service)
            ?? stringProperty("serial", service: service)

        guard vendorID != 0 || productID != 0 || !productName.isEmpty || !vendorName.isEmpty else {
            return nil
        }

        let id = [
            String(vendorID),
            String(productID),
            serialNumber ?? productName,
            vendorName
        ].joined(separator: "-")

        return DisplayLinkUSBDevice(
            id: id,
            vendorID: vendorID,
            productID: productID,
            vendorName: vendorName,
            productName: productName,
            serialNumber: serialNumber
        )
    }

    private func isLikelyDisplayLink(_ device: DisplayLinkUSBDevice) -> Bool {
        if likelyDisplayLinkVendorIDs.contains(device.vendorID) {
            return true
        }

        let haystack = [
            device.vendorName,
            device.productName,
            device.serialNumber ?? ""
        ].joined(separator: " ").lowercased()

        return haystack.contains("displaylink")
            || haystack.contains("synaptics")
            || haystack.contains("cudy")
            || haystack.contains("dl-")
    }

    private func intProperty(_ key: String, service: io_object_t) -> Int? {
        guard let value = registryProperty(key, service: service) else { return nil }
        if let number = value as? NSNumber {
            return number.intValue
        }
        if let data = value as? Data {
            return data.withUnsafeBytes { buffer in
                if let value = buffer.bindMemory(to: UInt16.self).first {
                    return Int(UInt16(littleEndian: value))
                }
                if let value = buffer.bindMemory(to: UInt32.self).first {
                    return Int(UInt32(littleEndian: value))
                }
                return nil
            }
        }
        return nil
    }

    private func stringProperty(_ key: String, service: io_object_t) -> String? {
        registryProperty(key, service: service) as? String
    }

    private func registryProperty(_ key: String, service: io_object_t) -> Any? {
        let value = IORegistryEntryCreateCFProperty(
            service,
            key as CFString,
            kCFAllocatorDefault,
            0
        )
        return value?.takeRetainedValue()
    }
}
