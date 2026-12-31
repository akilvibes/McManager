// SPDX-License-Identifier: MIT
import Foundation

/// USB VID:PID quirk profile describing OEM MTP firmware behaviors and safe workarounds.
public struct MTPDeviceQuirkProfile: Identifiable, Sendable, Equatable, Codable {
    public var id: String {
        let vid = Self.formatHex(vendorID)
        if let productID {
            return "\(vid):\(Self.formatHex(productID))"
        }
        return "\(vid):*"
    }

    public let vendorID: UInt16
    public let productID: UInt16?
    public let vendorName: String
    public let modelName: String?
    public let requiresShortTimeout: Bool
    public let skipPartialRead: Bool
    public let preferADBFallback: Bool
    public let screenLockDropsSession: Bool
    public let notes: String

    public init(
        vendorID: UInt16,
        productID: UInt16? = nil,
        vendorName: String,
        modelName: String? = nil,
        requiresShortTimeout: Bool = false,
        skipPartialRead: Bool = false,
        preferADBFallback: Bool = false,
        screenLockDropsSession: Bool = false,
        notes: String = ""
    ) {
        self.vendorID = vendorID
        self.productID = productID
        self.vendorName = vendorName
        self.modelName = modelName
        self.requiresShortTimeout = requiresShortTimeout
        self.skipPartialRead = skipPartialRead
        self.preferADBFallback = preferADBFallback
        self.screenLockDropsSession = screenLockDropsSession
        self.notes = notes
    }

    private enum CodingKeys: String, CodingKey {
        case vendorID
        case productID
        case vendorName
        case modelName
        case requiresShortTimeout
        case skipPartialRead
        case preferADBFallback
        case screenLockDropsSession
        case notes
    }

    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        self.vendorID = try Self.decodeUInt16Flexible(from: container, forKey: .vendorID)
        self.productID = try Self.decodeOptionalUInt16Flexible(from: container, forKey: .productID)
        self.vendorName = try container.decode(String.self, forKey: .vendorName)
        self.modelName = try container.decodeIfPresent(String.self, forKey: .modelName)
        self.requiresShortTimeout = try container.decodeIfPresent(Bool.self, forKey: .requiresShortTimeout) ?? false
        self.skipPartialRead = try container.decodeIfPresent(Bool.self, forKey: .skipPartialRead) ?? false
        self.preferADBFallback = try container.decodeIfPresent(Bool.self, forKey: .preferADBFallback) ?? false
        self.screenLockDropsSession = try container.decodeIfPresent(Bool.self, forKey: .screenLockDropsSession) ?? false
        self.notes = try container.decodeIfPresent(String.self, forKey: .notes) ?? ""
    }

    public func encode(to encoder: Encoder) throws {
        var container = encoder.container(keyedBy: CodingKeys.self)
        try container.encode("0x\(Self.formatHex(vendorID))", forKey: .vendorID)
        if let productID {
            try container.encode("0x\(Self.formatHex(productID))", forKey: .productID)
        } else {
            try container.encodeNil(forKey: .productID)
        }
        try container.encode(vendorName, forKey: .vendorName)
        try container.encodeIfPresent(modelName, forKey: .modelName)
        try container.encode(requiresShortTimeout, forKey: .requiresShortTimeout)
        try container.encode(skipPartialRead, forKey: .skipPartialRead)
        try container.encode(preferADBFallback, forKey: .preferADBFallback)
        try container.encode(screenLockDropsSession, forKey: .screenLockDropsSession)
        try container.encode(notes, forKey: .notes)
    }

    /// Parses a hex string (`"0x04E8"` or `"04E8"`) or decimal integer (`"1256"` / `1256`).
    static func parseUInt16(_ raw: String) -> UInt16? {
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return nil }
        if trimmed.hasPrefix("0x") || trimmed.hasPrefix("0X") {
            return UInt16(trimmed.dropFirst(2), radix: 16)
        }
        if let decimal = UInt16(trimmed, radix: 10) {
            return decimal
        }
        return UInt16(trimmed, radix: 16)
    }

    private static func decodeUInt16Flexible(
        from container: KeyedDecodingContainer<CodingKeys>,
        forKey key: CodingKeys
    ) throws -> UInt16 {
        if let intValue = try? container.decode(UInt16.self, forKey: key) {
            return intValue
        }
        let stringValue = try container.decode(String.self, forKey: key)
        guard let parsed = parseUInt16(stringValue) else {
            throw DecodingError.dataCorruptedError(
                forKey: key,
                in: container,
                debugDescription: "Invalid USB ID value: '\(stringValue)'"
            )
        }
        return parsed
    }

    private static func decodeOptionalUInt16Flexible(
        from container: KeyedDecodingContainer<CodingKeys>,
        forKey key: CodingKeys
    ) throws -> UInt16? {
        guard container.contains(key) else { return nil }
        if try container.decodeNil(forKey: key) {
            return nil
        }
        if let intValue = try? container.decode(UInt16.self, forKey: key) {
            return intValue
        }
        let stringValue = try container.decode(String.self, forKey: key)
            .trimmingCharacters(in: .whitespacesAndNewlines)
        if stringValue.isEmpty || stringValue == "*" {
            return nil
        }
        guard let parsed = parseUInt16(stringValue) else {
            throw DecodingError.dataCorruptedError(
                forKey: key,
                in: container,
                debugDescription: "Invalid optional USB productID value: '\(stringValue)'"
            )
        }
        return parsed
    }

    private static func formatHex(_ value: UInt16) -> String {
        let hex = String(value, radix: 16, uppercase: true)
        return String(repeating: "0", count: max(0, 4 - hex.count)) + hex
    }
}

/// Optional wrapper schema for crowdsourced quirk registry JSON files.
private struct MTPQuirkFileEnvelope: Codable, Sendable {
    let version: Int?
    let profiles: [MTPDeviceQuirkProfile]
}

/// Registry of USB VID:PID MTP device quirks with crowdsourced JSON loading and merging.
public struct MTPDeviceQuirkDB: Sendable, Equatable {
    private struct LookupKey: Hashable, Sendable {
        let vendorID: UInt16
        let productID: UInt16?
    }

    private let entries: [LookupKey: MTPDeviceQuirkProfile]

    public var count: Int {
        entries.count
    }

    public var allProfiles: [MTPDeviceQuirkProfile] {
        entries.values.sorted { lhs, rhs in
            if lhs.vendorID != rhs.vendorID {
                return lhs.vendorID < rhs.vendorID
            }
            switch (lhs.productID, rhs.productID) {
            case (nil, nil):
                return false
            case (nil, _):
                return false
            case (_, nil):
                return true
            case let (left?, right?):
                return left < right
            }
        }
    }

    public init(profiles: [MTPDeviceQuirkProfile]) {
        var map: [LookupKey: MTPDeviceQuirkProfile] = [:]
        for profile in profiles {
            let key = LookupKey(vendorID: profile.vendorID, productID: profile.productID)
            map[key] = profile
        }
        self.entries = map
    }

    /// Built-in registry covering major Android, camera, and controller vendors.
    public static let builtIn = MTPDeviceQuirkDB(profiles: [
        // Samsung (0x04E8)
        MTPDeviceQuirkProfile(
            vendorID: 0x04E8,
            productID: nil,
            vendorName: "Samsung",
            requiresShortTimeout: false,
            skipPartialRead: true,
            preferADBFallback: false,
            screenLockDropsSession: true,
            notes: "Samsung Smart Switch and macOS ptpcamerad frequently contend for Galaxy USB interfaces. Keep the screen unlocked during > 4 GB video copies."
        ),
        MTPDeviceQuirkProfile(
            vendorID: 0x04E8,
            productID: 0x6860,
            vendorName: "Samsung",
            modelName: "Galaxy (MTP)",
            requiresShortTimeout: false,
            skipPartialRead: true,
            preferADBFallback: false,
            screenLockDropsSession: true,
            notes: "Standard Galaxy MTP mode (0x04E8:0x6860). Avoid partial object reads; use streaming whole-file pulls."
        ),

        // Google Pixel (0x18D1)
        MTPDeviceQuirkProfile(
            vendorID: 0x18D1,
            productID: nil,
            vendorName: "Google",
            requiresShortTimeout: false,
            skipPartialRead: false,
            preferADBFallback: false,
            screenLockDropsSession: true,
            notes: "Pixel devices default to Charging mode on attach; tap the USB notification and select File Transfer."
        ),
        MTPDeviceQuirkProfile(
            vendorID: 0x18D1,
            productID: 0x4EE1,
            vendorName: "Google",
            modelName: "Pixel (MTP)",
            requiresShortTimeout: false,
            skipPartialRead: false,
            preferADBFallback: false,
            screenLockDropsSession: true,
            notes: "Pixel MTP interface (0x18D1:0x4EE1). Supports > 4 GB files cleanly via go-mtpx."
        ),
        MTPDeviceQuirkProfile(
            vendorID: 0x18D1,
            productID: 0x4EE2,
            vendorName: "Google",
            modelName: "Pixel (MTP + ADB)",
            requiresShortTimeout: false,
            skipPartialRead: false,
            preferADBFallback: true,
            screenLockDropsSession: true,
            notes: "USB Debugging is active alongside MTP (0x18D1:0x4EE2); ADB mode offers faster and more resilient transfers."
        ),

        // OnePlus (0x2A70)
        MTPDeviceQuirkProfile(
            vendorID: 0x2A70,
            productID: nil,
            vendorName: "OnePlus",
            requiresShortTimeout: true,
            skipPartialRead: true,
            preferADBFallback: false,
            screenLockDropsSession: true,
            notes: "OxygenOS aggressively suspends idle USB-MTP endpoints; use shorter command timeouts and auto-retry on sleep."
        ),
        MTPDeviceQuirkProfile(
            vendorID: 0x2A70,
            productID: 0x4EE7,
            vendorName: "OnePlus",
            modelName: "OnePlus Device (MTP + ADB)",
            requiresShortTimeout: true,
            skipPartialRead: true,
            preferADBFallback: true,
            screenLockDropsSession: true,
            notes: "OnePlus composite MTP+ADB interface; prefer ADB fallback for large folder backups."
        ),

        // Xiaomi (0x2717)
        MTPDeviceQuirkProfile(
            vendorID: 0x2717,
            productID: nil,
            vendorName: "Xiaomi",
            requiresShortTimeout: true,
            skipPartialRead: true,
            preferADBFallback: true,
            screenLockDropsSession: true,
            notes: "MIUI/HyperOS MTP sessions may stall on large directory listings or screen lock. ADB mode is recommended for multi-GB batches."
        ),
        MTPDeviceQuirkProfile(
            vendorID: 0x2717,
            productID: 0xFF40,
            vendorName: "Xiaomi",
            modelName: "Redmi / Mi / POCO (MTP)",
            requiresShortTimeout: true,
            skipPartialRead: true,
            preferADBFallback: true,
            screenLockDropsSession: true,
            notes: "Xiaomi MTP PID (0x2717:0xFF40). Skip partial reads and retry if the phone sleeps mid-transfer."
        ),

        // Nothing (0x2DC8)
        MTPDeviceQuirkProfile(
            vendorID: 0x2DC8,
            productID: nil,
            vendorName: "Nothing",
            requiresShortTimeout: false,
            skipPartialRead: false,
            preferADBFallback: false,
            screenLockDropsSession: true,
            notes: "Nothing OS devices expose standard Android MTP; unlock screen before selecting File Transfer."
        ),

        // Sony (0x054C)
        MTPDeviceQuirkProfile(
            vendorID: 0x054C,
            productID: nil,
            vendorName: "Sony",
            requiresShortTimeout: true,
            skipPartialRead: true,
            preferADBFallback: false,
            screenLockDropsSession: false,
            notes: "Sony Xperia phones and Alpha cameras are sensitive to concurrent ptpcamerad/Photos probes. Quit Photos and Image Capture first."
        ),

        // DJI (0x2CA3)
        MTPDeviceQuirkProfile(
            vendorID: 0x2CA3,
            productID: nil,
            vendorName: "DJI",
            requiresShortTimeout: true,
            skipPartialRead: true,
            preferADBFallback: false,
            screenLockDropsSession: false,
            notes: "DJI controllers and drones may take a few seconds to enumerate storage; avoid partial reads on large 4K/RAW clips."
        )
    ])

    /// Looks up the most specific profile: exact `(vendorID, productID)` first, then vendor-wide `(vendorID, nil)`.
    public func lookup(vendorID: UInt16, productID: UInt16) -> MTPDeviceQuirkProfile? {
        if let exact = entries[LookupKey(vendorID: vendorID, productID: productID)] {
            return exact
        }
        return entries[LookupKey(vendorID: vendorID, productID: nil)]
    }

    /// Convenience lookup using an `MTPDeviceInfo` record.
    public func lookup(for device: MTPDeviceInfo) -> MTPDeviceQuirkProfile? {
        lookup(vendorID: device.vendorID, productID: device.productID)
    }

    /// Returns a new database with `profiles` merged in, overriding matching `(vendorID, productID)` keys.
    public func merging(profiles: [MTPDeviceQuirkProfile]) -> MTPDeviceQuirkDB {
        var merged = entries
        for profile in profiles {
            let key = LookupKey(vendorID: profile.vendorID, productID: profile.productID)
            merged[key] = profile
        }
        return MTPDeviceQuirkDB(profiles: Array(merged.values))
    }

    /// Parses crowdsourced JSON quirk profiles (accepts either `{ "profiles": [...] }` or a top-level array `[...]`).
    public static func loadProfiles(from jsonData: Data) throws -> [MTPDeviceQuirkProfile] {
        let decoder = JSONDecoder()
        if let envelope = try? decoder.decode(MTPQuirkFileEnvelope.self, from: jsonData) {
            return envelope.profiles
        }
        return try decoder.decode([MTPDeviceQuirkProfile].self, from: jsonData)
    }

    /// Parses `data` and merges any profiles over the current registry.
    public func mergingJSON(_ data: Data) throws -> MTPDeviceQuirkDB {
        let profiles = try Self.loadProfiles(from: data)
        return merging(profiles: profiles)
    }

    /// Reads a local JSON quirk file and merges its profiles over the current registry.
    public func mergingJSON(contentsOf url: URL) throws -> MTPDeviceQuirkDB {
        let data = try Data(contentsOf: url)
        return try mergingJSON(data)
    }
}
