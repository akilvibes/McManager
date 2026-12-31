// SPDX-License-Identifier: MIT
import Foundation
import McFilesCore

/// Category of cross-platform compatibility or clutter issue detected by `MetadataHygieneGuard`.
public enum HygieneIssueKind: String, Sendable, Codable, Equatable {
    case macMetadata
    case windowsIllegalName
    case exceedsFileSizeLimit
}

/// Single pre-flight hygiene finding for a file or folder before copying to removable media.
public struct HygieneIssue: Identifiable, Sendable, Codable, Equatable {
    public let id: String
    public let url: URL
    public let name: String
    public let kind: HygieneIssueKind
    public let reasons: [String]
    public let suggestedName: String?
    public let sizeBytes: Int64

    public init(
        url: URL,
        name: String? = nil,
        kind: HygieneIssueKind,
        reasons: [String],
        suggestedName: String? = nil,
        sizeBytes: Int64 = 0
    ) {
        let resolvedName = name ?? url.lastPathComponent
        self.id = "\(kind.rawValue):\(url.path)"
        self.url = url
        self.name = resolvedName
        self.kind = kind
        self.reasons = reasons
        self.suggestedName = suggestedName
        self.sizeBytes = sizeBytes
    }
}

/// Aggregated pre-flight compatibility report produced before writing to NTFS, exFAT, or FAT32 drives.
public struct HygieneScanResult: Sendable, Codable, Equatable {
    public let scannedItemCount: Int
    public let targetFilesystem: FilesystemType
    public let issues: [HygieneIssue]

    public var isClean: Bool {
        issues.isEmpty
    }

    public var metadataIssues: [HygieneIssue] {
        issues.filter { $0.kind == .macMetadata }
    }

    public var illegalNameIssues: [HygieneIssue] {
        issues.filter { $0.kind == .windowsIllegalName }
    }

    public var fileSizeLimitIssues: [HygieneIssue] {
        issues.filter { $0.kind == .exceedsFileSizeLimit }
    }

    public var reclaimableMetadataBytes: Int64 {
        metadataIssues.reduce(0) { $0 + $1.sizeBytes }
    }

    public init(
        scannedItemCount: Int,
        targetFilesystem: FilesystemType,
        issues: [HygieneIssue]
    ) {
        self.scannedItemCount = scannedItemCount
        self.targetFilesystem = targetFilesystem
        self.issues = issues
    }
}

/// Detects and filters macOS sidecar clutter (`._*`, `.DS_Store`, `.Spotlight-V100`, `.Trashes`)
/// and Windows-illegal filenames using `WindowsFilenameSanitizer`.
public enum MetadataHygieneGuard {
    /// Returns `true` when `name` is macOS metadata clutter that should be skipped on the target filesystem.
    public static func shouldSkipMetadataFile(named name: String, targetFilesystem: FilesystemType) -> Bool {
        targetFilesystem.prefersMetadataHygiene && WindowsFilenameSanitizer.isMacMetadataFile(named: name)
    }

    /// Returns `true` when `name` is macOS metadata clutter regardless of target filesystem.
    public static func isMacMetadataFile(named name: String) -> Bool {
        WindowsFilenameSanitizer.isMacMetadataFile(named: name)
    }

    /// Filters out macOS metadata items when `skipMacMetadata` is enabled and the target prefers hygiene.
    public static func filterItems(
        _ items: [FileItem],
        targetFilesystem: FilesystemType,
        skipMacMetadata: Bool = true
    ) -> [FileItem] {
        guard skipMacMetadata && targetFilesystem.prefersMetadataHygiene else {
            return items
        }
        return items.filter { !WindowsFilenameSanitizer.isMacMetadataFile(named: $0.name) }
    }

    /// Evaluates a single `FileItem` against macOS clutter, Windows filename rules, and filesystem size limits.
    public static func inspect(item: FileItem, targetFilesystem: FilesystemType) -> [HygieneIssue] {
        var found: [HygieneIssue] = []

        if WindowsFilenameSanitizer.isMacMetadataFile(named: item.name) {
            found.append(
                HygieneIssue(
                    url: item.url,
                    name: item.name,
                    kind: .macMetadata,
                    reasons: ["macOS sidecar metadata file cluttering non-Apple volumes"],
                    suggestedName: nil,
                    sizeBytes: item.sizeBytes
                )
            )
        }

        if targetFilesystem.prefersMetadataHygiene {
            let nameIssues = WindowsFilenameSanitizer.issues(for: item.name)
            if !nameIssues.isEmpty {
                found.append(
                    HygieneIssue(
                        url: item.url,
                        name: item.name,
                        kind: .windowsIllegalName,
                        reasons: nameIssues,
                        suggestedName: WindowsFilenameSanitizer.sanitize(item.name),
                        sizeBytes: item.sizeBytes
                    )
                )
            }
        }

        if item.kind != .directory,
           let maxBytes = targetFilesystem.maxSingleFileBytes,
           item.sizeBytes > maxBytes {
            found.append(
                HygieneIssue(
                    url: item.url,
                    name: item.name,
                    kind: .exceedsFileSizeLimit,
                    reasons: [
                        "File exceeds \(targetFilesystem.rawValue) maximum single-file size limit (\(maxBytes) bytes)"
                    ],
                    suggestedName: nil,
                    sizeBytes: item.sizeBytes
                )
            )
        }

        return found
    }

    /// Produces a pre-flight `HygieneScanResult` for an in-memory array of items.
    public static func scan(items: [FileItem], targetFilesystem: FilesystemType) -> HygieneScanResult {
        var issues: [HygieneIssue] = []
        for item in items {
            issues.append(contentsOf: inspect(item: item, targetFilesystem: targetFilesystem))
        }
        return HygieneScanResult(
            scannedItemCount: items.count,
            targetFilesystem: targetFilesystem,
            issues: issues
        )
    }

    /// Recursively scans a local directory tree (symlink-loop safe) to build a pre-flight hygiene report.
    public static func scanDirectory(
        at url: URL,
        targetFilesystem: FilesystemType,
        maxDepth: Int = 64
    ) async throws -> HygieneScanResult {
        let fileManager = FileManager()
        guard let rootNode = LocalFileSystemProvider.fileNodeID(at: url) else {
            throw LocalFileSystemError.notFound(url)
        }

        var visited: Set<FileNodeID> = [rootNode]
        var pending: [(URL, Int)] = [(url, 0)]
        var scannedCount = 0
        var issues: [HygieneIssue] = []

        while let (currentURL, depth) = pending.popLast() {
            try Task.checkCancellation()
            let children = try fileManager.contentsOfDirectory(
                at: currentURL,
                includingPropertiesForKeys: nil,
                options: []
            )
            for child in children {
                try Task.checkCancellation()
                let item = LocalFileSystemProvider.makeFileItem(at: child, fileManager: fileManager)
                scannedCount += 1
                issues.append(contentsOf: inspect(item: item, targetFilesystem: targetFilesystem))

                guard item.kind == .directory, depth < maxDepth else { continue }
                guard let node = LocalFileSystemProvider.fileNodeID(at: child),
                      visited.insert(node).inserted else {
                    continue
                }
                pending.append((child, depth + 1))
            }
        }

        return HygieneScanResult(
            scannedItemCount: scannedCount,
            targetFilesystem: targetFilesystem,
            issues: issues
        )
    }
}
