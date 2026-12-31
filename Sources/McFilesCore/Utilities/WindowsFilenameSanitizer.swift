// SPDX-License-Identifier: MIT
import Foundation

/// Detects and sanitizes Windows-illegal filenames and macOS metadata clutter
/// before writing to NTFS, exFAT, or FAT32 drives.
public enum WindowsFilenameSanitizer {
    public static let illegalCharacters = CharacterSet(charactersIn: "<>:\"/\\|?*")

    public static let reservedDeviceNames: Set<String> = [
        "CON", "PRN", "AUX", "NUL",
        "COM1", "COM2", "COM3", "COM4", "COM5", "COM6", "COM7", "COM8", "COM9",
        "LPT1", "LPT2", "LPT3", "LPT4", "LPT5", "LPT6", "LPT7", "LPT8", "LPT9"
    ]

    public static let macMetadataNames: Set<String> = [
        ".DS_Store",
        ".Spotlight-V100",
        ".Trashes",
        ".fseventsd",
        ".TemporaryItems"
    ]

    /// True if the entry is macOS sidecar metadata that pollutes Windows/exFAT/NTFS drives.
    public static func isMacMetadataFile(named name: String) -> Bool {
        name.hasPrefix("._") || macMetadataNames.contains(name)
    }

    /// Returns human-readable compatibility issues for Windows filesystems (empty = safe).
    public static func issues(for filename: String) -> [String] {
        var found: [String] = []
        if filename.unicodeScalars.contains(where: { illegalCharacters.contains($0) || $0.value < 0x20 }) {
            found.append("Contains characters not allowed on Windows (< > : \" / \\ | ? * or control chars)")
        }
        if filename.hasSuffix(" ") || filename.hasSuffix(".") {
            found.append("Ends with a trailing space or period")
        }
        let stem = (filename as NSString).deletingPathExtension.uppercased()
        if reservedDeviceNames.contains(stem) {
            found.append("Uses a Windows reserved device name (\(stem))")
        }
        return found
    }

    /// Produces a safe Windows/exFAT/NTFS-compatible filename.
    public static func sanitize(_ filename: String, replacement: String = "_") -> String {
        var cleaned = String(filename.unicodeScalars.map { scalar -> Character in
            if illegalCharacters.contains(scalar) || scalar.value < 0x20 {
                return Character(replacement)
            }
            return Character(scalar)
        })

        while cleaned.hasSuffix(" ") || cleaned.hasSuffix(".") {
            cleaned.removeLast()
        }

        if cleaned.isEmpty {
            cleaned = "unnamed_file"
        }

        let ns = cleaned as NSString
        let stem = ns.deletingPathExtension
        let ext = ns.pathExtension
        if reservedDeviceNames.contains(stem.uppercased()) {
            cleaned = ext.isEmpty ? "\(stem)_file" : "\(stem)_file.\(ext)"
        }
        return cleaned
    }
}
