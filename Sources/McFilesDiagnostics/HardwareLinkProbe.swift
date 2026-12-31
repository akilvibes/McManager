// SPDX-License-Identifier: MIT
import Foundation

/// Negotiated USB link speed tier reported by macOS USB diagnostics.
public enum USBLinkSpeedTier: String, Sendable, Codable, Equatable {
    case lowFullSpeed
    case usb2HighSpeed
    case usb3SuperSpeed
    case usb3SuperSpeedPlus
    case usb3x2OrUSB4
    case unknown
}

/// Snapshot of a single USB device parsed from `system_profiler SPUSBDataType -json`.
public struct USBDeviceSnapshot: Identifiable, Sendable, Codable, Equatable {
    public let id: String
    public let name: String
    public let vendorID: String?
    public let productID: String?
    public let manufacturer: String?
    public let serialNumber: String?
    public let linkSpeedMbps: Int?
    public let speedDescription: String?
    public let busPowerMA: Int?
    public let busPowerRequiredMA: Int?
    public let extraOperatingCurrentMA: Int?
    public let bsdName: String?
    public let mediaNames: [String]
    public let bridgeChipsetHint: String?
    public let isLikelySSDOrNVMeBridge: Bool

    public init(
        id: String,
        name: String,
        vendorID: String? = nil,
        productID: String? = nil,
        manufacturer: String? = nil,
        serialNumber: String? = nil,
        linkSpeedMbps: Int? = nil,
        speedDescription: String? = nil,
        busPowerMA: Int? = nil,
        busPowerRequiredMA: Int? = nil,
        extraOperatingCurrentMA: Int? = nil,
        bsdName: String? = nil,
        mediaNames: [String] = [],
        bridgeChipsetHint: String? = nil,
        isLikelySSDOrNVMeBridge: Bool = false
    ) {
        self.id = id
        self.name = name
        self.vendorID = vendorID
        self.productID = productID
        self.manufacturer = manufacturer
        self.serialNumber = serialNumber
        self.linkSpeedMbps = linkSpeedMbps
        self.speedDescription = speedDescription
        self.busPowerMA = busPowerMA
        self.busPowerRequiredMA = busPowerRequiredMA
        self.extraOperatingCurrentMA = extraOperatingCurrentMA
        self.bsdName = bsdName
        self.mediaNames = mediaNames
        self.bridgeChipsetHint = bridgeChipsetHint
        self.isLikelySSDOrNVMeBridge = isLikelySSDOrNVMeBridge
    }
}

/// Categories of physical link issues surfaced by `HardwareLinkProbe`.
public enum USBLinkWarningKind: String, Sendable, Codable, Equatable {
    case usb2CableDowngrade
    case lowSpeedFallback
    case highBusPowerDraw
    case insufficientBusPower
    case knownSensitiveBridgeChipset
}

/// Actionable hardware warning attached to a `USBLinkHealth` evaluation.
public struct USBLinkWarning: Identifiable, Sendable, Codable, Equatable {
    public let id: String
    public let kind: USBLinkWarningKind
    public let title: String
    public let detail: String

    public init(id: String, kind: USBLinkWarningKind, title: String, detail: String) {
        self.id = id
        self.kind = kind
        self.title = title
        self.detail = detail
    }
}

/// Evaluated physical link health for a USB storage device or enclosure.
public struct USBLinkHealth: Identifiable, Sendable, Codable, Equatable {
    public var id: String { device.id }
    public let device: USBDeviceSnapshot
    public let speedTier: USBLinkSpeedTier
    public let isDowngradedToUSB2: Bool
    public let hasBusPowerWarning: Bool
    public let warnings: [USBLinkWarning]
    public let summary: String

    public var isHealthy: Bool {
        warnings.isEmpty
    }

    public init(
        device: USBDeviceSnapshot,
        speedTier: USBLinkSpeedTier,
        isDowngradedToUSB2: Bool,
        hasBusPowerWarning: Bool,
        warnings: [USBLinkWarning],
        summary: String
    ) {
        self.device = device
        self.speedTier = speedTier
        self.isDowngradedToUSB2 = isDowngradedToUSB2
        self.hasBusPowerWarning = hasBusPowerWarning
        self.warnings = warnings
        self.summary = summary
    }
}

/// Errors produced when reading or parsing USB link diagnostics.
public enum HardwareLinkProbeError: Error, Sendable, LocalizedError, Equatable {
    case invalidJSON(String)
    case commandFailed(exitCode: Int32, message: String)
    case unsupportedPlatform

    public var errorDescription: String? {
        switch self {
        case .invalidJSON(let detail):
            return "Could not parse system_profiler USB JSON: \(detail)"
        case .commandFailed(let exitCode, let message):
            return "system_profiler failed (exit \(exitCode)): \(message)"
        case .unsupportedPlatform:
            return "system_profiler is only available on macOS."
        }
    }
}

/// Pure USB link classifier and macOS `system_profiler SPUSBDataType -json` reader.
public actor HardwareLinkProbe {
    public static let executablePath = "/usr/sbin/system_profiler"

    public init() {}

    /// Parses the JSON output of `system_profiler SPUSBDataType -json` recursively.
    public static func parseUSBProfilerJSON(_ data: Data) throws -> [USBDeviceSnapshot] {
        guard let root = try? JSONSerialization.jsonObject(with: data, options: []) as? [String: Any] else {
            throw HardwareLinkProbeError.invalidJSON("Root object is not a dictionary.")
        }

        guard let buses = root["SPUSBDataType"] as? [[String: Any]] else {
            throw HardwareLinkProbeError.invalidJSON("Missing 'SPUSBDataType' array.")
        }

        var devices: [USBDeviceSnapshot] = []
        var index = 0
        for bus in buses {
            collectDevices(from: bus, into: &devices, nextIndex: &index)
        }
        return devices
    }

    /// Parses a speed string such as `"Up to 480 Mb/s"`, `"Up to 10 Gb/s"`, or `"480 Mbps"` into Mbps.
    public static func parseSpeedMbps(from description: String?) -> Int? {
        guard let description else { return nil }
        let lower = description.lowercased()

        let pattern = #"([0-9]+(?:\.[0-9]+)?)\s*(gb|mb|kb)"#
        guard let regex = try? NSRegularExpression(pattern: pattern, options: []),
              let match = regex.firstMatch(
                in: lower,
                options: [],
                range: NSRange(location: 0, length: (lower as NSString).length)
              ),
              match.numberOfRanges >= 3 else {
            return nil
        }

        let nsLower = lower as NSString
        guard let value = Double(nsLower.substring(with: match.range(at: 1))) else {
            return nil
        }
        let unit = nsLower.substring(with: match.range(at: 2))

        switch unit {
        case "gb":
            return Int((value * 1_000).rounded())
        case "mb":
            return Int(value.rounded())
        case "kb":
            return max(1, Int((value / 1_000).rounded()))
        default:
            return nil
        }
    }

    /// Parses a milliamps string such as `"900 mA"` or `"500"` into an integer mA count.
    public static func parseMilliamps(from description: String?) -> Int? {
        guard let description else { return nil }
        let pattern = #"([0-9]+)"#
        let nsDesc = description as NSString
        guard let regex = try? NSRegularExpression(pattern: pattern, options: []),
              let match = regex.firstMatch(
                in: description,
                options: [],
                range: NSRange(location: 0, length: nsDesc.length)
              ),
              match.numberOfRanges >= 2 else {
            return nil
        }
        return Int(nsDesc.substring(with: match.range(at: 1)))
    }

    /// Classifies negotiated USB speed in Mbps into a human-friendly tier.
    public static func classifySpeedTier(mbps: Int?) -> USBLinkSpeedTier {
        guard let mbps else { return .unknown }
        if mbps <= 12 { return .lowFullSpeed }
        if mbps <= 480 { return .usb2HighSpeed }
        if mbps <= 5_000 { return .usb3SuperSpeed }
        if mbps <= 10_000 { return .usb3SuperSpeedPlus }
        return .usb3x2OrUSB4
    }

    /// Evaluates a USB device snapshot for cable downgrades, bus power issues, and bridge quirks.
    public static func evaluateLinkHealth(for device: USBDeviceSnapshot) -> USBLinkHealth {
        let speedTier = classifySpeedTier(mbps: device.linkSpeedMbps)
        var warnings: [USBLinkWarning] = []
        var isDowngradedToUSB2 = false
        var hasBusPowerWarning = false

        if speedTier == .usb2HighSpeed && device.isLikelySSDOrNVMeBridge {
            isDowngradedToUSB2 = true
            warnings.append(
                USBLinkWarning(
                    id: "usb2-downgrade-\(device.id)",
                    kind: .usb2CableDowngrade,
                    title: "USB 2.0 downgrade detected (480 Mbps)",
                    detail: """
                    \(device.name) looks like an SSD/NVMe enclosure, but it is connected at USB 2.0 \
                    (480 Mbps). Swap to a certified 10 Gbps+ USB-C data cable — charge-only or faulty \
                    cables commonly force this downgrade and cause disconnects or unreadable mounts.
                    """
                )
            )
        } else if speedTier == .lowFullSpeed {
            warnings.append(
                USBLinkWarning(
                    id: "low-speed-\(device.id)",
                    kind: .lowSpeedFallback,
                    title: "Very slow USB link detected",
                    detail: "Connection negotiated at \(device.linkSpeedMbps ?? 0) Mbps, suggesting a damaged cable or port."
                )
            )
        }

        if let available = device.busPowerMA,
           let required = device.busPowerRequiredMA,
           required > available {
            hasBusPowerWarning = true
            warnings.append(
                USBLinkWarning(
                    id: "bus-power-insufficient-\(device.id)",
                    kind: .insufficientBusPower,
                    title: "Insufficient USB bus power",
                    detail: "Device requests \(required) mA, exceeding \(available) mA available on this port. Plug directly into the Mac or use a powered hub."
                )
            )
        } else if let required = device.busPowerRequiredMA, required >= 900 {
            hasBusPowerWarning = true
            warnings.append(
                USBLinkWarning(
                    id: "bus-power-high-\(device.id)",
                    kind: .highBusPowerDraw,
                    title: "High USB power draw (\(required) mA)",
                    detail: "Unpowered hubs or phones may drop this drive under load. Prefer a direct Mac port or a powered USB-C hub."
                )
            )
        }

        if let hint = device.bridgeChipsetHint, hint.uppercased().contains("JMS583") {
            warnings.append(
                USBLinkWarning(
                    id: "bridge-jms583-\(device.id)",
                    kind: .knownSensitiveBridgeChipset,
                    title: "JMicron JMS583 bridge detected",
                    detail: "Older JMS583 firmware revisions are known to disconnect or hang on macOS. Keep firmware updated if drops occur."
                )
            )
        }

        let summary: String
        if warnings.isEmpty {
            let speedLabel = device.speedDescription ?? (device.linkSpeedMbps.map { "\($0) Mbps" } ?? "Unknown speed")
            summary = "\(device.name) link looks healthy (\(speedLabel))."
        } else {
            summary = warnings.map(\.title).joined(separator: " · ")
        }

        return USBLinkHealth(
            device: device,
            speedTier: speedTier,
            isDowngradedToUSB2: isDowngradedToUSB2,
            hasBusPowerWarning: hasBusPowerWarning,
            warnings: warnings,
            summary: summary
        )
    }

    /// Parses `system_profiler SPUSBDataType -json` and classifies every discovered USB device.
    public static func inspectUSBLinks(fromJSON data: Data) throws -> [USBLinkHealth] {
        try parseUSBProfilerJSON(data).map(evaluateLinkHealth(for:))
    }

    /// Reads USB device snapshots via `/usr/sbin/system_profiler SPUSBDataType -json` (macOS only).
    public func readUSBDevices() async throws -> [USBDeviceSnapshot] {
        #if os(macOS)
        let output = try await DiagnosticsCommandRunner.run(
            executable: Self.executablePath,
            arguments: ["SPUSBDataType", "-json"]
        )
        guard output.exitCode == 0 else {
            let errText = String(data: output.stderr, encoding: .utf8)?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
            throw HardwareLinkProbeError.commandFailed(exitCode: output.exitCode, message: errText)
        }
        return try Self.parseUSBProfilerJSON(output.stdout)
        #else
        throw HardwareLinkProbeError.unsupportedPlatform
        #endif
    }

    /// Reads live USB topology on macOS and evaluates link health for every attached device.
    public func probeUSBLinkHealth() async throws -> [USBLinkHealth] {
        try await readUSBDevices().map(Self.evaluateLinkHealth(for:))
    }

    // MARK: - Private JSON Traversal & Classification

    private static func collectDevices(
        from node: [String: Any],
        into results: inout [USBDeviceSnapshot],
        nextIndex: inout Int
    ) {
        let name = (node["_name"] as? String)?.trimmingCharacters(in: .whitespacesAndNewlines)
        let hasDeviceAttributes = node["vendor_id"] != nil
            || node["product_id"] != nil
            || node["device_speed"] != nil
            || node["Media"] != nil

        if let name, !name.isEmpty, hasDeviceAttributes {
            let vendorID = node["vendor_id"] as? String
            let productID = node["product_id"] as? String
            let manufacturer = node["manufacturer"] as? String
            let serialNumber = node["serial_num"] as? String
            let speedDescription = node["device_speed"] as? String
            let linkSpeedMbps = parseSpeedMbps(from: speedDescription)
            let busPowerMA = parseMilliamps(from: node["bus_power"] as? String)
            let busPowerRequiredMA = parseMilliamps(from: node["bus_power_used"] as? String)
            let extraCurrentMA = parseMilliamps(from: node["extra_current_used"] as? String)

            let mediaArray = node["Media"] as? [[String: Any]] ?? []
            let mediaNames = mediaArray.compactMap { $0["_name"] as? String }
            let bsdName = mediaArray.compactMap { $0["bsd_name"] as? String }.first

            let bridgeHint = detectBridgeChipset(
                name: name,
                manufacturer: manufacturer,
                vendorID: vendorID,
                productID: productID
            )
            let isSSD = detectLikelySSDOrNVMe(
                name: name,
                manufacturer: manufacturer,
                mediaNames: mediaNames,
                bridgeHint: bridgeHint
            )

            let identifier = [vendorID, productID, bsdName, name]
                .compactMap { $0?.trimmingCharacters(in: .whitespacesAndNewlines) }
                .filter { !$0.isEmpty }
                .joined(separator: ":")
            let finalID = identifier.isEmpty ? "usb-\(nextIndex)" : "\(identifier)#\(nextIndex)"
            nextIndex += 1

            results.append(
                USBDeviceSnapshot(
                    id: finalID,
                    name: name,
                    vendorID: vendorID,
                    productID: productID,
                    manufacturer: manufacturer,
                    serialNumber: serialNumber,
                    linkSpeedMbps: linkSpeedMbps,
                    speedDescription: speedDescription,
                    busPowerMA: busPowerMA,
                    busPowerRequiredMA: busPowerRequiredMA,
                    extraOperatingCurrentMA: extraCurrentMA,
                    bsdName: bsdName,
                    mediaNames: mediaNames,
                    bridgeChipsetHint: bridgeHint,
                    isLikelySSDOrNVMeBridge: isSSD
                )
            )
        }

        if let children = node["_items"] as? [[String: Any]] {
            for child in children {
                collectDevices(from: child, into: &results, nextIndex: &nextIndex)
            }
        }
    }

    private static func detectBridgeChipset(
        name: String,
        manufacturer: String?,
        vendorID: String?,
        productID: String?
    ) -> String? {
        let combined = [name, manufacturer ?? "", vendorID ?? "", productID ?? ""]
            .joined(separator: " ")
            .uppercased()

        let knownBridges = ["RTL9210B", "RTL9210", "JMS583", "JMS580", "ASM2464", "ASM2364", "ASM2362", "VL716"]
        if let match = knownBridges.first(where: { combined.contains($0) }) {
            return match
        }
        if combined.contains("0X0BDA") && combined.contains("0X9210") {
            return "RTL9210"
        }
        if combined.contains("0X152D") && combined.contains("0X0583") {
            return "JMS583"
        }
        if combined.contains("0X174C") && combined.contains("0X2362") {
            return "ASM2362"
        }
        if combined.contains("0X174C") && combined.contains("0X2364") {
            return "ASM2364"
        }
        return nil
    }

    private static func detectLikelySSDOrNVMe(
        name: String,
        manufacturer: String?,
        mediaNames: [String],
        bridgeHint: String?
    ) -> Bool {
        if bridgeHint != nil {
            return true
        }
        let combined = ([name, manufacturer ?? ""] + mediaNames)
            .joined(separator: " ")
            .lowercased()

        let ssdKeywords = [
            "ssd",
            "nvme",
            "pcie",
            "portable t7",
            "portable t9",
            "samsung t5",
            "samsung t7",
            "samsung t9",
            "t7 shield",
            "extreme pro",
            "extreme portable",
            "sandisk extreme",
            "crucial x6",
            "crucial x8",
            "crucial x9",
            "crucial x10",
            "wd_black",
            "my passport ssd",
            "rocket nano",
            "m.2 enclosure"
        ]
        return ssdKeywords.contains(where: { combined.contains($0) })
    }
}
