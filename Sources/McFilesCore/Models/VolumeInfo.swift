// SPDX-License-Identifier: MIT
import Foundation

/// Detected filesystem format for a mounted or unmounted volume.
public enum FilesystemType: String, Sendable, Codable, Equatable, CaseIterable {
    case apfs = "APFS"
    case hfsPlus = "HFS+"
    case exFAT = "exFAT"
    case fat32 = "FAT32"
    case ntfs = "NTFS"
    case ext4 = "ext4"
    case btrfs = "Btrfs"
    case xfs = "XFS"
    case refs = "ReFS"
    case bitLocker = "BitLocker"
    case luks = "LUKS"
    case raw = "RAW"
    case unknown = "Unknown"

    /// True for Windows/removable filesystems where macOS `._*` and `.DS_Store` files are unwelcome.
    public var prefersMetadataHygiene: Bool {
        switch self {
        case .ntfs, .exFAT, .fat32:
            return true
        default:
            return false
        }
    }

    /// Maximum single-file size limit in bytes (FAT32 = 4 GiB - 1).
    public var maxSingleFileBytes: Int64? {
        switch self {
        case .fat32:
            return 4_294_967_295
        default:
            return nil
        }
    }
}

/// Mount read/write state explaining *why* a volume may be read-only or unavailable.
public enum VolumeMountAccess: String, Sendable, Codable, Equatable {
    case readWrite
    case readOnlyNativeNTFS
    case readOnlyHibernated
    case readOnlyDirty
    case readOnlyWriteProtected
    case readOnlyPermissions
    case unmounted
    case unsupported
}

/// Physical media classification shown in Sidebar and Drive Doctor.
public enum VolumeMediaKind: String, Sendable, Codable, Equatable {
    case internalSSD
    case externalSSD
    case externalHDD
    case flashDrive
    case sdCard
    case diskImage
    case networkShare
    case companionBridge
}

/// Representation of a local, removable, unmounted, or bridged storage volume.
public struct VolumeInfo: Identifiable, Hashable, Sendable, Codable {
    public let id: String
    public let name: String
    public let mountURL: URL?
    public let bsdIdentifier: String?
    public let filesystemType: FilesystemType
    public let mountAccess: VolumeMountAccess
    public let mediaKind: VolumeMediaKind
    public let busDescription: String?
    public let totalBytes: Int64
    public let freeBytes: Int64
    public let isEjectable: Bool
    public let ignoreOwnershipEnabled: Bool?

    public var usedBytes: Int64 {
        max(0, totalBytes - freeBytes)
    }

    public var needsAttention: Bool {
        switch mountAccess {
        case .readWrite:
            return false
        case .readOnlyNativeNTFS,
             .readOnlyHibernated,
             .readOnlyDirty,
             .readOnlyWriteProtected,
             .readOnlyPermissions,
             .unmounted,
             .unsupported:
            return true
        }
    }

    public init(
        id: String,
        name: String,
        mountURL: URL?,
        bsdIdentifier: String? = nil,
        filesystemType: FilesystemType,
        mountAccess: VolumeMountAccess,
        mediaKind: VolumeMediaKind,
        busDescription: String? = nil,
        totalBytes: Int64 = 0,
        freeBytes: Int64 = 0,
        isEjectable: Bool = false,
        ignoreOwnershipEnabled: Bool? = nil
    ) {
        self.id = id
        self.name = name
        self.mountURL = mountURL
        self.bsdIdentifier = bsdIdentifier
        self.filesystemType = filesystemType
        self.mountAccess = mountAccess
        self.mediaKind = mediaKind
        self.busDescription = busDescription
        self.totalBytes = totalBytes
        self.freeBytes = freeBytes
        self.isEjectable = isEjectable
        self.ignoreOwnershipEnabled = ignoreOwnershipEnabled
    }
}
