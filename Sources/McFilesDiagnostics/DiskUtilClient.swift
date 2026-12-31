// SPDX-License-Identifier: MIT
import Foundation
import McFilesCore

/// Parsed representation of a disk, partition, or APFS volume from `diskutil list -plist`.
public struct DiskPartitionInfo: Identifiable, Hashable, Sendable, Codable {
    public var id: String { deviceIdentifier }
    public let deviceIdentifier: String
    public let wholeDiskIdentifier: String?
    public let volumeName: String?
    public let mountPoint: String?
    public let content: String?
    public let sizeBytes: Int64
    public let isWholeDisk: Bool
    public let isExternal: Bool?
    public let isInternal: Bool?
    public let isEjectable: Bool?
    public let isAPFSVolume: Bool

    public init(
        deviceIdentifier: String,
        wholeDiskIdentifier: String? = nil,
        volumeName: String? = nil,
        mountPoint: String? = nil,
        content: String? = nil,
        sizeBytes: Int64 = 0,
        isWholeDisk: Bool = false,
        isExternal: Bool? = nil,
        isInternal: Bool? = nil,
        isEjectable: Bool? = nil,
        isAPFSVolume: Bool = false
    ) {
        self.deviceIdentifier = deviceIdentifier
        self.wholeDiskIdentifier = wholeDiskIdentifier
        self.volumeName = volumeName
        self.mountPoint = mountPoint
        self.content = content
        self.sizeBytes = sizeBytes
        self.isWholeDisk = isWholeDisk
        self.isExternal = isExternal
        self.isInternal = isInternal
        self.isEjectable = isEjectable
        self.isAPFSVolume = isAPFSVolume
    }
}

/// Errors produced while validating BSD device names, parsing diskutil plists, or invoking diskutil.
public enum DiskUtilError: Error, Sendable, LocalizedError, Equatable {
    case invalidPlist(String)
    case invalidBSDIdentifier(String)
    case commandFailed(exitCode: Int32, message: String)
    case unsupportedPlatform

    public var errorDescription: String? {
        switch self {
        case .invalidPlist(let detail):
            return "Could not parse diskutil plist output: \(detail)"
        case .invalidBSDIdentifier(let identifier):
            return "Invalid BSD disk identifier: \(identifier)"
        case .commandFailed(let exitCode, let message):
            return "diskutil failed (exit \(exitCode)): \(message)"
        case .unsupportedPlatform:
            return "diskutil is only available on macOS."
        }
    }
}

/// Safe wrapper and pure XML plist parser for `/usr/sbin/diskutil` (strict read-only operations).
public actor DiskUtilClient {
    public static let executablePath = "/usr/sbin/diskutil"

    public init() {}

    /// Validates a BSD identifier (e.g. `disk4s1`, `/dev/disk4s1`, `/dev/rdisk4s1`)
    /// to reject flags, path traversal, whitespace, or shell metacharacters.
    public static func validateBSDIdentifier(_ identifier: String) throws -> String {
        let trimmed = identifier.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else {
            throw DiskUtilError.invalidBSDIdentifier(identifier)
        }
        let pattern = #"^(/dev/r?)?disk[0-9]+(s[0-9]+)*$"#
        guard trimmed.range(of: pattern, options: .regularExpression) != nil else {
            throw DiskUtilError.invalidBSDIdentifier(identifier)
        }
        return trimmed
    }

    /// Parses the XML plist output of `diskutil list -plist` into structured partition records.
    public static func parseListPlist(_ data: Data) throws -> [DiskPartitionInfo] {
        guard let root = try? PropertyListSerialization.propertyList(
            from: data,
            options: [],
            format: nil
        ) as? [String: Any] else {
            throw DiskUtilError.invalidPlist("Root object is not a dictionary.")
        }

        guard let wholeDisks = root["AllDisksAndPartitions"] as? [[String: Any]] else {
            throw DiskUtilError.invalidPlist("Missing 'AllDisksAndPartitions' array.")
        }

        var results: [DiskPartitionInfo] = []
        for diskDict in wholeDisks {
            guard let wholeID = stringValue(diskDict["DeviceIdentifier"]) else {
                continue
            }

            let isExternal = boolValue(diskDict["External"])
            let isInternal = boolValue(diskDict["Internal"])
            let isEjectable = boolValue(diskDict["Ejectable"])

            results.append(
                DiskPartitionInfo(
                    deviceIdentifier: wholeID,
                    wholeDiskIdentifier: wholeID,
                    volumeName: stringValue(diskDict["VolumeName"]),
                    mountPoint: stringValue(diskDict["MountPoint"]),
                    content: stringValue(diskDict["Content"]),
                    sizeBytes: int64Value(diskDict["Size"]) ?? 0,
                    isWholeDisk: true,
                    isExternal: isExternal,
                    isInternal: isInternal,
                    isEjectable: isEjectable,
                    isAPFSVolume: false
                )
            )

            if let partitions = diskDict["Partitions"] as? [[String: Any]] {
                for partitionDict in partitions {
                    guard let partID = stringValue(partitionDict["DeviceIdentifier"]) else {
                        continue
                    }
                    results.append(
                        DiskPartitionInfo(
                            deviceIdentifier: partID,
                            wholeDiskIdentifier: wholeID,
                            volumeName: stringValue(partitionDict["VolumeName"]),
                            mountPoint: stringValue(partitionDict["MountPoint"]),
                            content: stringValue(partitionDict["Content"]),
                            sizeBytes: int64Value(partitionDict["Size"]) ?? 0,
                            isWholeDisk: false,
                            isExternal: boolValue(partitionDict["External"]) ?? isExternal,
                            isInternal: boolValue(partitionDict["Internal"]) ?? isInternal,
                            isEjectable: boolValue(partitionDict["Ejectable"]) ?? isEjectable,
                            isAPFSVolume: false
                        )
                    )
                }
            }

            if let apfsVolumes = diskDict["APFSVolumes"] as? [[String: Any]] {
                for apfsDict in apfsVolumes {
                    guard let apfsID = stringValue(apfsDict["DeviceIdentifier"]) else {
                        continue
                    }
                    results.append(
                        DiskPartitionInfo(
                            deviceIdentifier: apfsID,
                            wholeDiskIdentifier: wholeID,
                            volumeName: stringValue(apfsDict["VolumeName"]),
                            mountPoint: stringValue(apfsDict["MountPoint"]),
                            content: stringValue(apfsDict["Content"]) ?? "Apple_APFS",
                            sizeBytes: int64Value(apfsDict["Size"]) ?? 0,
                            isWholeDisk: false,
                            isExternal: boolValue(apfsDict["External"]) ?? isExternal,
                            isInternal: boolValue(apfsDict["Internal"]) ?? isInternal,
                            isEjectable: boolValue(apfsDict["Ejectable"]) ?? isEjectable,
                            isAPFSVolume: true
                        )
                    )
                }
            }
        }

        return results
    }

    /// Parses the XML plist output of `diskutil info -plist <bsd>` into a `VolumeInfo`.
    public static func parseInfoPlist(_ data: Data) throws -> VolumeInfo {
        guard let dict = try? PropertyListSerialization.propertyList(
            from: data,
            options: [],
            format: nil
        ) as? [String: Any] else {
            throw DiskUtilError.invalidPlist("Root object is not a dictionary.")
        }

        let deviceID = stringValue(dict["DeviceIdentifier"])
        let deviceNode = stringValue(dict["DeviceNode"])
        guard let resolvedID = deviceID ?? deviceNode?.components(separatedBy: "/").last, !resolvedID.isEmpty else {
            throw DiskUtilError.invalidPlist("Missing 'DeviceIdentifier' and 'DeviceNode'.")
        }

        let bsdIdentifier = deviceNode ?? "/dev/\(resolvedID)"
        let volumeUUID = stringValue(dict["VolumeUUID"])
        let mediaName = stringValue(dict["MediaName"])
        let volumeName = stringValue(dict["VolumeName"]) ?? mediaName ?? resolvedID
        let mountPoint = stringValue(dict["MountPoint"])
        let mountURL: URL? = mountPoint.map { URL(fileURLWithPath: $0) }

        let filesystemType = mapFilesystemType(
            filesystemType: stringValue(dict["FilesystemType"]),
            filesystemName: stringValue(dict["FilesystemName"]) ?? stringValue(dict["FilesystemUserVisibleName"]),
            content: stringValue(dict["Content"])
        )

        let totalBytes = int64Value(dict["TotalSize"])
            ?? int64Value(dict["VolumeSize"])
            ?? int64Value(dict["Size"])
            ?? 0

        let freeBytes = int64Value(dict["FreeSpace"])
            ?? int64Value(dict["VolumeAvailableSpace"])
            ?? int64Value(dict["APFSContainerFree"])
            ?? 0

        let isInternal = boolValue(dict["Internal"]) ?? false
        let isEjectable = boolValue(dict["Ejectable"]) ?? boolValue(dict["Removable"]) ?? false
        let isSolidState = boolValue(dict["SolidState"])
        let busProtocol = stringValue(dict["BusProtocol"])
        let virtualOrPhysical = stringValue(dict["VirtualOrPhysical"])
        let isWritableMedia = boolValue(dict["WritableMedia"]) ?? boolValue(dict["Writable"])
        let isWritableVolume = boolValue(dict["WritableVolume"])
        let isVolumeReadOnly = boolValue(dict["VolumeReadOnly"])
        let globalPermissionsEnabled = boolValue(dict["GlobalPermissionsEnabled"])
        let ignoreOwnershipEnabled = globalPermissionsEnabled.map { !$0 }

        let mountAccess = classifyMountAccess(
            mountPoint: mountPoint,
            filesystemType: filesystemType,
            isWritableMedia: isWritableMedia,
            isWritableVolume: isWritableVolume,
            isVolumeReadOnly: isVolumeReadOnly
        )

        let mediaKind = classifyMediaKind(
            isInternal: isInternal,
            isSolidState: isSolidState,
            isEjectable: isEjectable,
            busProtocol: busProtocol,
            mediaName: mediaName,
            virtualOrPhysical: virtualOrPhysical
        )

        let busDescription: String? = {
            if let bus = busProtocol, let media = mediaName, !bus.isEmpty, !media.isEmpty {
                return "\(bus) · \(media)"
            }
            return busProtocol ?? mediaName
        }()

        return VolumeInfo(
            id: (volumeUUID?.isEmpty == false ? volumeUUID! : resolvedID),
            name: volumeName,
            mountURL: mountURL,
            bsdIdentifier: bsdIdentifier,
            filesystemType: filesystemType,
            mountAccess: mountAccess,
            mediaKind: mediaKind,
            busDescription: busDescription,
            totalBytes: totalBytes,
            freeBytes: freeBytes,
            isEjectable: isEjectable,
            ignoreOwnershipEnabled: ignoreOwnershipEnabled
        )
    }

    /// Maps `diskutil` filesystem identifiers and partition content strings to `FilesystemType`.
    public static func mapFilesystemType(
        filesystemType: String?,
        filesystemName: String?,
        content: String?
    ) -> FilesystemType {
        let candidates = [filesystemType, filesystemName, content]
            .compactMap { $0?.trimmingCharacters(in: .whitespacesAndNewlines).lowercased() }
            .filter { !$0.isEmpty }

        for value in candidates {
            if value.contains("apfs") { return .apfs }
            if value.contains("hfs") || value.contains("mac os extended") { return .hfsPlus }
            if value.contains("exfat") { return .exFAT }
            if value.contains("fat32") || value == "msdos" || value.contains("ms-dos fat32") { return .fat32 }
            if value.contains("ntfs") { return .ntfs }
            if value.contains("ext4") || value.contains("ext3") || value.contains("ext2") || value.contains("linux filesystem") {
                return .ext4
            }
            if value.contains("btrfs") { return .btrfs }
            if value.contains("xfs") { return .xfs }
            if value.contains("refs") { return .refs }
            if value.contains("bitlocker") || value.contains("fve") { return .bitLocker }
            if value.contains("luks") { return .luks }
        }
        return .unknown
    }

    /// Lists disks and partitions by running `/usr/sbin/diskutil list -plist` (macOS only).
    public func listDisks() async throws -> [DiskPartitionInfo] {
        #if os(macOS)
        let output = try await DiagnosticsCommandRunner.run(
            executable: Self.executablePath,
            arguments: ["list", "-plist"]
        )
        guard output.exitCode == 0 else {
            let errText = String(data: output.stderr, encoding: .utf8)?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
            throw DiskUtilError.commandFailed(exitCode: output.exitCode, message: errText)
        }
        return try Self.parseListPlist(output.stdout)
        #else
        throw DiskUtilError.unsupportedPlatform
        #endif
    }

    /// Inspects a single partition/volume via `/usr/sbin/diskutil info -plist <bsd>` (macOS only).
    public func info(for bsdIdentifier: String) async throws -> VolumeInfo {
        let sanitized = try Self.validateBSDIdentifier(bsdIdentifier)
        #if os(macOS)
        let output = try await DiagnosticsCommandRunner.run(
            executable: Self.executablePath,
            arguments: ["info", "-plist", sanitized]
        )
        guard output.exitCode == 0 else {
            let errText = String(data: output.stderr, encoding: .utf8)?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
            throw DiskUtilError.commandFailed(exitCode: output.exitCode, message: errText)
        }
        return try Self.parseInfoPlist(output.stdout)
        #else
        throw DiskUtilError.unsupportedPlatform
        #endif
    }

    /// Runs a strictly read-only First Aid verification (`diskutil verifyVolume <bsd>`) on macOS.
    public func verifyVolume(for bsdIdentifier: String) async throws -> String {
        let sanitized = try Self.validateBSDIdentifier(bsdIdentifier)
        #if os(macOS)
        let output = try await DiagnosticsCommandRunner.run(
            executable: Self.executablePath,
            arguments: ["verifyVolume", sanitized]
        )
        let combined = [
            String(data: output.stdout, encoding: .utf8) ?? "",
            String(data: output.stderr, encoding: .utf8) ?? ""
        ]
        .filter { !$0.isEmpty }
        .joined(separator: "\n")
        .trimmingCharacters(in: .whitespacesAndNewlines)

        guard output.exitCode == 0 else {
            throw DiskUtilError.commandFailed(exitCode: output.exitCode, message: combined)
        }
        return combined
        #else
        throw DiskUtilError.unsupportedPlatform
        #endif
    }

    // MARK: - Private Classification & Plist Helpers

    private static func classifyMountAccess(
        mountPoint: String?,
        filesystemType: FilesystemType,
        isWritableMedia: Bool?,
        isWritableVolume: Bool?,
        isVolumeReadOnly: Bool?
    ) -> VolumeMountAccess {
        guard let mountPoint, !mountPoint.isEmpty else {
            return .unmounted
        }

        if isVolumeReadOnly == false || isWritableVolume == true {
            return .readWrite
        }

        if isWritableMedia == false {
            return .readOnlyWriteProtected
        }

        if isVolumeReadOnly == true || isWritableVolume == false {
            if filesystemType == .ntfs {
                return .readOnlyNativeNTFS
            }
            return .readOnlyPermissions
        }

        if filesystemType == .ntfs {
            return .readOnlyNativeNTFS
        }

        return .readWrite
    }

    private static func classifyMediaKind(
        isInternal: Bool,
        isSolidState: Bool?,
        isEjectable: Bool,
        busProtocol: String?,
        mediaName: String?,
        virtualOrPhysical: String?
    ) -> VolumeMediaKind {
        let lowerBus = busProtocol?.lowercased() ?? ""
        let lowerMedia = mediaName?.lowercased() ?? ""
        let lowerVP = virtualOrPhysical?.lowercased() ?? ""

        if lowerBus.contains("disk image") || lowerVP == "virtual" {
            return .diskImage
        }
        if isInternal {
            return .internalSSD
        }
        if lowerBus.contains("sd") || lowerMedia.contains("sd card") || lowerMedia.contains("card reader") {
            return .sdCard
        }
        if isSolidState == true {
            return .externalSSD
        }
        if isEjectable && (lowerMedia.contains("flash") || lowerMedia.contains("thumb") || lowerMedia.contains("cruzer")) {
            return .flashDrive
        }
        return .externalHDD
    }

    private static func stringValue(_ raw: Any?) -> String? {
        guard let str = raw as? String else { return nil }
        let trimmed = str.trimmingCharacters(in: .whitespacesAndNewlines)
        return trimmed.isEmpty ? nil : trimmed
    }

    private static func boolValue(_ raw: Any?) -> Bool? {
        if let value = raw as? Bool { return value }
        return nil
    }

    private static func int64Value(_ raw: Any?) -> Int64? {
        if raw is Bool { return nil }
        if let value = raw as? Int64 { return value }
        if let value = raw as? Int { return Int64(value) }
        if let value = raw as? UInt64 { return Int64(clamping: value) }
        if let value = raw as? NSNumber { return value.int64Value }
        return nil
    }
}

#if os(macOS)
/// Internal strict-argument `Process` runner (zero shell interpolation, deadlock-free pipes).
struct DiagnosticsCommandOutput: Sendable {
    let stdout: Data
    let stderr: Data
    let exitCode: Int32
}

enum DiagnosticsCommandError: Error, Sendable, LocalizedError {
    case executableNotFound(String)
    case launchFailed(String)
    case cancelled

    var errorDescription: String? {
        switch self {
        case .executableNotFound(let path):
            return "Required executable not found: \(path)"
        case .launchFailed(let message):
            return "Failed to launch process: \(message)"
        case .cancelled:
            return "Diagnostic command was cancelled."
        }
    }
}

private final class LockedDataBox: @unchecked Sendable {
    private let lock = NSLock()
    private var storage = Data()

    func set(_ data: Data) {
        lock.lock()
        storage = data
        lock.unlock()
    }

    func get() -> Data {
        lock.lock()
        defer { lock.unlock() }
        return storage
    }
}

private final class SendableFileHandle: @unchecked Sendable {
    let handle: FileHandle

    init(_ handle: FileHandle) {
        self.handle = handle
    }
}

enum DiagnosticsCommandRunner {
    static func run(executable: String, arguments: [String]) async throws -> DiagnosticsCommandOutput {
        try Task.checkCancellation()
        return try await Task.detached(priority: .utility) {
            try Task.checkCancellation()
            guard FileManager.default.isExecutableFile(atPath: executable) else {
                throw DiagnosticsCommandError.executableNotFound(executable)
            }

            let process = Process()
            process.executableURL = URL(fileURLWithPath: executable)
            process.arguments = arguments
            process.standardInput = FileHandle.nullDevice

            let stdoutPipe = Pipe()
            let stderrPipe = Pipe()
            process.standardOutput = stdoutPipe
            process.standardError = stderrPipe

            do {
                try process.run()
            } catch {
                throw DiagnosticsCommandError.launchFailed(error.localizedDescription)
            }

            let stdoutHandle = SendableFileHandle(stdoutPipe.fileHandleForReading)
            let stderrHandle = SendableFileHandle(stderrPipe.fileHandleForReading)
            let stdoutBox = LockedDataBox()
            let stderrBox = LockedDataBox()

            let group = DispatchGroup()
            group.enter()
            DispatchQueue.global(qos: .utility).async {
                stdoutBox.set(stdoutHandle.handle.readDataToEndOfFile())
                group.leave()
            }

            group.enter()
            DispatchQueue.global(qos: .utility).async {
                stderrBox.set(stderrHandle.handle.readDataToEndOfFile())
                group.leave()
            }

            process.waitUntilExit()
            group.wait()

            return DiagnosticsCommandOutput(
                stdout: stdoutBox.get(),
                stderr: stderrBox.get(),
                exitCode: process.terminationStatus
            )
        }.value
    }
}
#endif
