// SPDX-License-Identifier: MIT
import Foundation
import McFilesCore

/// Transport mode used to access an Android device, tablet, controller, or camera.
public enum MTPConnectionMode: String, Sendable, Codable, Equatable, CaseIterable {
    case mtp
    case adbUSB
    case adbWiFi
}

/// Sanitized metadata describing a connected MTP or ADB device.
public struct MTPDeviceInfo: Identifiable, Hashable, Sendable, Codable {
    public let id: String
    public let vendorID: UInt16
    public let productID: UInt16
    public let manufacturer: String
    public let model: String
    public let serialRedacted: String
    public let storageTotalBytes: Int64
    public let storageFreeBytes: Int64
    public let connectionMode: MTPConnectionMode
    public let needsUnlockOrFileTransferPrompt: Bool

    public var storageUsedBytes: Int64 {
        max(0, storageTotalBytes - storageFreeBytes)
    }

    /// Canonical uppercase USB identifier pair, e.g. `"04E8:6860"`.
    public var vendorProductKey: String {
        Self.formatVIDPID(vendorID: vendorID, productID: productID)
    }

    /// Human-readable device label combining manufacturer and model without duplicating vendor names.
    public var displayName: String {
        let trimmedVendor = manufacturer.trimmingCharacters(in: .whitespacesAndNewlines)
        let trimmedModel = model.trimmingCharacters(in: .whitespacesAndNewlines)
        if trimmedModel.isEmpty {
            return trimmedVendor.isEmpty ? "Android Device" : trimmedVendor
        }
        if trimmedVendor.isEmpty || trimmedModel.localizedCaseInsensitiveContains(trimmedVendor) {
            return trimmedModel
        }
        return "\(trimmedVendor) \(trimmedModel)"
    }

    public init(
        id: String,
        vendorID: UInt16,
        productID: UInt16,
        manufacturer: String,
        model: String,
        serialRedacted: String,
        storageTotalBytes: Int64 = 0,
        storageFreeBytes: Int64 = 0,
        connectionMode: MTPConnectionMode = .mtp,
        needsUnlockOrFileTransferPrompt: Bool = false
    ) {
        self.id = id
        self.vendorID = vendorID
        self.productID = productID
        self.manufacturer = manufacturer
        self.model = model
        self.serialRedacted = serialRedacted
        self.storageTotalBytes = max(0, storageTotalBytes)
        self.storageFreeBytes = max(0, storageFreeBytes)
        self.connectionMode = connectionMode
        self.needsUnlockOrFileTransferPrompt = needsUnlockOrFileTransferPrompt
    }

    /// Masks most of a device serial so logs and diagnostics never leak raw hardware identifiers.
    public static func redactSerial(_ raw: String) -> String {
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return "••••" }
        if trimmed.count <= 4 {
            return String(repeating: "•", count: trimmed.count)
        }
        let suffix = trimmed.suffix(4)
        return "••••\(suffix)"
    }

    /// Formats a 16-bit USB vendor/product ID pair as `"VVVV:PPPP"`.
    public static func formatVIDPID(vendorID: UInt16, productID: UInt16) -> String {
        let vid = String(vendorID, radix: 16, uppercase: true)
        let pid = String(productID, radix: 16, uppercase: true)
        let paddedVID = String(repeating: "0", count: max(0, 4 - vid.count)) + vid
        let paddedPID = String(repeating: "0", count: max(0, 4 - pid.count)) + pid
        return "\(paddedVID):\(paddedPID)"
    }
}

/// Single file or directory entry returned by an MTP or ADB backend.
/// `sizeBytes` uses 64-bit signed integers to support files larger than 4 GB cleanly.
public struct MTPDirectoryEntry: Identifiable, Hashable, Sendable, Codable {
    public var id: String { path }
    public let name: String
    public let path: String
    public let isDirectory: Bool
    public let sizeBytes: Int64
    public let modifiedAt: Date?
    public let isHidden: Bool
    public let permissions: Int?
    public let mimeType: String?
    public let objectID: UInt32?

    public init(
        name: String,
        path: String,
        isDirectory: Bool,
        sizeBytes: Int64 = 0,
        modifiedAt: Date? = nil,
        isHidden: Bool? = nil,
        permissions: Int? = nil,
        mimeType: String? = nil,
        objectID: UInt32? = nil
    ) {
        self.name = name
        self.path = path
        self.isDirectory = isDirectory
        self.sizeBytes = max(0, sizeBytes)
        self.modifiedAt = modifiedAt
        self.isHidden = isHidden ?? name.hasPrefix(".")
        self.permissions = permissions
        self.mimeType = mimeType
        self.objectID = objectID
    }

    /// Converts this entry into McFiles' shared `FileItem` model for Explorer panes.
    public func toFileItem(scheme: String, deviceID: String) -> FileItem {
        let itemURL = MTPURI.makeURL(scheme: scheme, deviceID: deviceID, path: path)
        return FileItem(
            url: itemURL,
            name: name,
            displayName: name,
            kind: isDirectory ? .directory : .file,
            sizeBytes: isDirectory ? 0 : sizeBytes,
            allocatedSizeBytes: isDirectory ? 0 : sizeBytes,
            modifiedAt: modifiedAt,
            typeDescription: isDirectory ? "Folder" : (mimeType ?? ""),
            isHidden: isHidden,
            isReadOnly: false,
            isWritable: true,
            posixPermissions: permissions
        )
    }
}

/// Typed, plain-English error surface for MTP and ADB device operations.
public enum MTPError: Error, Sendable, Equatable, LocalizedError {
    case deviceLocked
    case transferModeNotSelected
    case usbInterfaceBusy(holders: [String])
    case chargeOnlyCableSuspected
    case helperNotInstalled
    case disconnectedMidTransfer
    case unsupportedOperation
    case invalidURL(String)
    case deviceNotFound(String)
    case pathNotFound(String)
    case helperFailed(exitCode: Int32, message: String)

    public var errorDescription: String? {
        switch self {
        case .deviceLocked:
            return "The device is locked. Unlock the screen and try again."
        case .transferModeNotSelected:
            return "The device is not in File Transfer (MTP) mode. Tap the USB notification on the device and select File Transfer."
        case .usbInterfaceBusy(let holders):
            if holders.isEmpty {
                return "Another macOS process is currently holding the USB interface."
            }
            let list = holders.joined(separator: ", ")
            return "USB interface is busy — held by: \(list)."
        case .chargeOnlyCableSuspected:
            return "No data connection detected. You may be using a charge-only USB cable or a faulty port."
        case .helperNotInstalled:
            return "The lightweight MTP helper (go-mtpx / Kalam) is not installed. McManager uses an isolated, $0 open-source helper instead of Electron."
        case .disconnectedMidTransfer:
            return "The device disconnected during the transfer. Keep the screen awake, check the cable, and retry."
        case .unsupportedOperation:
            return "This operation is not supported by the connected device backend."
        case .invalidURL(let raw):
            return "Invalid device URL: \(raw)"
        case .deviceNotFound(let id):
            return "Device not found or disconnected: \(id)"
        case .pathNotFound(let path):
            return "Path not found on device: \(path)"
        case .helperFailed(let exitCode, let message):
            let trimmed = message.trimmingCharacters(in: .whitespacesAndNewlines)
            if trimmed.isEmpty {
                return "Device helper exited with code \(exitCode)."
            }
            return "Device helper exited with code \(exitCode): \(trimmed)"
        }
    }

    /// True when retrying after a short delay is likely to recover (e.g., phone briefly slept).
    public var isTransientRetryable: Bool {
        switch self {
        case .deviceLocked, .disconnectedMidTransfer:
            return true
        default:
            return false
        }
    }
}

/// Pure URI builder and parser for `mtp://<deviceID>/<path>` and `adb://<deviceID>/<path>` URLs.
public enum MTPURI {
    public struct Location: Sendable, Equatable {
        public let scheme: String
        public let deviceID: String
        public let path: String

        public init(scheme: String, deviceID: String, path: String) {
            self.scheme = scheme
            self.deviceID = deviceID
            self.path = path
        }
    }

    /// Normalizes a device path to always start with `/`, collapse repeated slashes,
    /// and drop trailing slashes except for root `"/"`.
    public static func normalizePath(_ rawPath: String) -> String {
        let trimmed = rawPath.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty, trimmed != "/" else { return "/" }

        var segments: [String] = []
        for component in trimmed.split(separator: "/", omittingEmptySubsequences: true) {
            if component == "." {
                continue
            }
            segments.append(String(component))
        }
        guard !segments.isEmpty else { return "/" }
        return "/" + segments.joined(separator: "/")
    }

    /// Joins a parent device path with a child entry name cleanly.
    public static func appendingPathComponent(_ component: String, to parentPath: String) -> String {
        let cleanParent = normalizePath(parentPath)
        let cleanChild = component.trimmingCharacters(in: CharacterSet(charactersIn: "/"))
        guard !cleanChild.isEmpty else { return cleanParent }
        if cleanParent == "/" {
            return "/\(cleanChild)"
        }
        return "\(cleanParent)/\(cleanChild)"
    }

    /// Returns the parent directory path for a given normalized device path.
    public static func parentPath(of rawPath: String) -> String {
        let normalized = normalizePath(rawPath)
        guard normalized != "/" else { return "/" }
        let parts = normalized.split(separator: "/", omittingEmptySubsequences: true)
        guard parts.count > 1 else { return "/" }
        return "/" + parts.dropLast().joined(separator: "/")
    }

    /// Returns the last path component of a device path.
    public static func lastPathComponent(of rawPath: String) -> String {
        let normalized = normalizePath(rawPath)
        guard normalized != "/" else { return "" }
        return String(normalized.split(separator: "/", omittingEmptySubsequences: true).last ?? "")
    }

    /// Validates that a single filename used in `rename(at:to:)` cannot escape its parent directory.
    public static func validateSingleFilename(_ name: String) throws -> String {
        let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty,
              trimmed != ".",
              trimmed != "..",
              !trimmed.contains("/"),
              !trimmed.contains("\0") else {
            throw MTPError.invalidURL("Invalid filename '\(name)'")
        }
        return trimmed
    }

    /// Builds a canonical `mtp://` or `adb://` URL using `URLComponents`.
    public static func makeURL(scheme: String, deviceID: String, path: String) -> URL {
        var components = URLComponents()
        components.scheme = scheme
        applyDeviceID(deviceID, to: &components)
        components.path = normalizePath(path)
        return components.url ?? URL(string: "\(scheme)://device/")!
    }

    /// Parses and validates a URL for the expected scheme (`"mtp"` or `"adb"`).
    public static func parse(_ url: URL, expectedScheme: String) throws -> Location {
        guard let components = URLComponents(url: url, resolvingAgainstBaseURL: false),
              let scheme = components.scheme?.lowercased(),
              scheme == expectedScheme.lowercased(),
              let host = components.host,
              !host.isEmpty else {
            throw MTPError.invalidURL(url.absoluteString)
        }

        let deviceID: String
        if let port = components.port {
            deviceID = "\(host):\(port)"
        } else {
            deviceID = host
        }

        let normalized = normalizePath(components.path)
        return Location(scheme: scheme, deviceID: deviceID, path: normalized)
    }

    private static func applyDeviceID(_ deviceID: String, to components: inout URLComponents) {
        if deviceID.hasPrefix("["), let closeBracket = deviceID.firstIndex(of: "]") {
            let hostPart = String(deviceID[deviceID.index(after: deviceID.startIndex)..<closeBracket])
            components.host = hostPart
            let remainder = deviceID[deviceID.index(after: closeBracket)...]
            if remainder.hasPrefix(":"), let port = Int(remainder.dropFirst()) {
                components.port = port
            }
            return
        }

        if let colonIndex = deviceID.lastIndex(of: ":") {
            let portText = String(deviceID[deviceID.index(after: colonIndex)...])
            if let port = Int(portText), (1...65535).contains(port) {
                components.host = String(deviceID[..<colonIndex])
                components.port = port
                return
            }
        }

        components.host = deviceID
    }
}
