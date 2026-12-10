import Combine
import Foundation

@MainActor
final class DisplayLinkTransportService: ObservableObject {
    static let shared = DisplayLinkTransportService()

    @Published private(set) var statusMessage = "Native DL3 transport idle"
    @Published private(set) var endpointSummary = ""
    @Published private(set) var plaintextInitStatusMessage = "DL3 bring-up not run"
    @Published private(set) var cryptoSelfTestMessage = "CP crypto self-test not run"

    private var monitorTimer: Timer?
    private var lastProbeSummary = ""
    private var automaticInitSignature = ""
    private var isRunningPlaintextInitProbe = false

    private init() {}

    func startMonitoring() {
        guard monitorTimer == nil else { return }
        runControlPlaneCryptoSelfTest()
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
        guard DisplayLinkDeviceService.shared.hasDevices else {
            statusMessage = "No DL3 USB transport device connected"
            endpointSummary = ""
            lastProbeSummary = ""
            automaticInitSignature = ""
            return
        }

        #if SWIFT_PACKAGE
        statusMessage = "Native DL3 USB bridge is available in the Xcode app build"
        endpointSummary = ""
        #else
        do {
            let probe = try DisplayLinkUSBTransportBridge.probeDL6950()
            let summary = probe.summary
            endpointSummary = summary
            lastProbeSummary = summary
            statusMessage = String(
                format: "DL-6950 USB video interface ready (%04X:%04X, iface %ld)",
                probe.vendorID,
                probe.productID,
                probe.interfaceNumber
            )

            if !summary.isEmpty,
               automaticInitSignature != summary,
               !isRunningPlaintextInitProbe {
                automaticInitSignature = summary
                plaintextInitStatusMessage = "Starting DL3 HDCP/control-plane bring-up"
                runDisplayLinkBringUpProbe(refreshAfter: false)
            }
        } catch {
            statusMessage = error.localizedDescription
            endpointSummary = lastProbeSummary
        }
        #endif
    }

    func runPlaintextInitProbe() {
        runDisplayLinkBringUpProbe(refreshAfter: true)
    }

    /// Runs the DL3 control-plane crypto known-answer tests. Device-independent — proves our CP
    /// seal/framing reproduces DisplayLink Manager's real captured `msg0` wire byte-for-byte, so
    /// the CP-engagement wall can be attributed to the dock, not our crypto.
    func runControlPlaneCryptoSelfTest() {
        #if SWIFT_PACKAGE
        cryptoSelfTestMessage = "CP crypto self-test available in the Xcode app build"
        #else
        cryptoSelfTestMessage = DisplayLinkUSBTransportBridge.runControlPlaneCryptoSelfTest()
        #endif
    }

    private func runDisplayLinkBringUpProbe(refreshAfter: Bool) {
        guard !isRunningPlaintextInitProbe else { return }

        guard DisplayLinkDeviceService.shared.hasDevices else {
            plaintextInitStatusMessage = "No DL-6950 connected"
            return
        }

        isRunningPlaintextInitProbe = true
        plaintextInitStatusMessage = "Starting DL3 HDCP/control-plane bring-up"

        #if SWIFT_PACKAGE
        plaintextInitStatusMessage = "DL3 bring-up probe is available in the Xcode app build"
        isRunningPlaintextInitProbe = false
        #else
        Task.detached(priority: .userInitiated) { [weak self, refreshAfter] in
            let message = Self.performDisplayLinkBringUpProbe()
            await MainActor.run {
                guard let self else { return }
                self.plaintextInitStatusMessage = message
                self.isRunningPlaintextInitProbe = false
                if refreshAfter {
                    self.refresh()
                }
            }
        }
        #endif
    }

    nonisolated private static func performDisplayLinkBringUpProbe() -> String {
        do {
            let session = try DisplayLinkUSBVideoInterfaceSession.openDL6950()
            defer {
                session.close()
            }

            let frames = try session.runHDCPAkeStartProbe()
            let encryptedReplies = frames.filter { $0.dl3WireSubID == 0x45 }.count
            let streamReadySeen = frames.contains { $0.hdcpMessageID == 0x11 }
            let capAckCount = frames.filter {
                $0.dl3WireSubID == 0x25 && $0.innerMessageID == 0x14 && $0.innerSubID == 0x10
            }.count

            if encryptedReplies > 0 {
                return "DL3 CP engaged: \(encryptedReplies) encrypted reply frame(s)"
            }

            let streamReadyStatus = streamReadySeen ? "seen" : "missing"
            return "DL3 authenticated; Stream_Ready \(streamReadyStatus), cap ACKs \(capAckCount), no encrypted CP reply after msg0"
        } catch {
            return error.localizedDescription
        }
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

    var dl3WireSubID: UInt16? {
        le16(at: 8)
    }

    var hdcpMessageID: UInt8? {
        byte(at: 25)
    }

    var innerMessageID: UInt16? {
        le16(at: 16)
    }

    var innerSubID: UInt16? {
        le16(at: 18)
    }

    func prefixHexString(maxBytes: Int) -> String {
        prefix(maxBytes)
            .map { String(format: "%02X", $0) }
            .joined(separator: " ")
    }
}
