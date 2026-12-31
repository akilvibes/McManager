// SPDX-License-Identifier: MIT
import Foundation
import McFilesCore

/// Pure, read-only magic-byte classifier for raw partition headers (max 128 KB).
/// Used by Drive Doctor to identify *why* macOS calls an SSD "not readable"
/// without ever writing a single byte to the device.
public enum DriveSignatureProbe {
    /// Classifies a partition's leading bytes into a known `FilesystemType`.
    public static func detectFilesystem(from header: Data) -> FilesystemType {
        // Order checks carefully so more specific OEM IDs match before generic ones.
        if matches(header, offset: 3, ascii: "-FVE-FS-") { return .bitLocker }
        if matches(header, offset: 0, bytes: [0x4C, 0x55, 0x4B, 0x53, 0xBA, 0xBE]) { return .luks }
        if matches(header, offset: 3, ascii: "NTFS    ") { return .ntfs }
        if matches(header, offset: 3, ascii: "EXFAT   ") { return .exFAT }
        if matches(header, offset: 3, ascii: "ReFS") { return .refs }
        if matches(header, offset: 82, ascii: "FAT32   ") { return .fat32 }
        if matches(header, offset: 32, ascii: "NXSB") { return .apfs }
        if matches(header, offset: 1024, ascii: "H+") || matches(header, offset: 1024, ascii: "HX") {
            return .hfsPlus
        }
        // ext2/3/4 superblock magic 0xEF53 stored little-endian at offset 1080 (0x438).
        if matches(header, offset: 1080, bytes: [0x53, 0xEF]) { return .ext4 }
        if matches(header, offset: 65_600, ascii: "_BHRfS_M") { return .btrfs }
        if matches(header, offset: 0, ascii: "XFSB") { return .xfs }
        return .unknown
    }

    /// Checks whether LBA 1 (offset 512) contains a valid GUID Partition Table header ("EFI PART").
    public static func hasValidGPTHeader(in header: Data) -> Bool {
        matches(header, offset: 512, ascii: "EFI PART")
    }

    private static func matches(_ data: Data, offset: Int, ascii: String) -> Bool {
        matches(data, offset: offset, bytes: Array(ascii.utf8))
    }

    private static func matches(_ data: Data, offset: Int, bytes: [UInt8]) -> Bool {
        guard offset >= 0, data.count >= offset + bytes.count else {
            return false
        }
        let start = data.index(data.startIndex, offsetBy: offset)
        let end = data.index(start, offsetBy: bytes.count)
        return data[start..<end].elementsEqual(bytes)
    }
}
