// SPDX-License-Identifier: MIT
#if canImport(Darwin)
import Darwin
#elseif canImport(Glibc)
import Glibc
#endif
import Foundation
import McFilesCore
import McFilesFileSystem

/// High-level storage breakdown category mapped from file extensions.
public enum StorageCategory: String, Sendable, Codable, Equatable, Hashable, CaseIterable, Identifiable {
    case videos
    case images
    case audio
    case documents
    case archives
    case code
    case applications
    case other

    public var id: String { rawValue }

    public var displayName: String {
        switch self {
        case .videos:
            return "Videos"
        case .images:
            return "Images"
        case .audio:
            return "Audio"
        case .documents:
            return "Documents"
        case .archives:
            return "Archives"
        case .code:
            return "Code"
        case .applications:
            return "Applications"
        case .other:
            return "Other"
        }
    }

    public var colorHex: String {
        switch self {
        case .videos:
            return "#EF4444"
        case .images:
            return "#8B5CF6"
        case .audio:
            return "#F97316"
        case .documents:
            return "#2563EB"
        case .archives:
            return "#F59E0B"
        case .code:
            return "#10B981"
        case .applications:
            return "#06B6D4"
        case .other:
            return "#64748B"
        }
    }

    public var sfSymbol: String {
        switch self {
        case .videos:
            return "film.fill"
        case .images:
            return "photo.fill"
        case .audio:
            return "waveform"
        case .documents:
            return "doc.text.fill"
        case .archives:
            return "archivebox.fill"
        case .code:
            return "chevron.left.forwardslash.chevron.right"
        case .applications:
            return "app.fill"
        case .other:
            return "doc.fill"
        }
    }

    public var fileExtensions: Set<String> {
        switch self {
        case .videos:
            return [
                "mp4", "mov", "mkv", "avi", "wmv", "flv", "webm", "m4v",
                "mpg", "mpeg", "3gp", "mts", "m2ts", "vob", "ogv", "asf"
            ]
        case .images:
            return [
                "jpg", "jpeg", "png", "gif", "heic", "heif", "webp", "tiff",
                "tif", "bmp", "svg", "raw", "cr2", "cr3", "nef", "arw",
                "dng", "ico", "avif", "psd"
            ]
        case .audio:
            return [
                "mp3", "m4a", "aac", "wav", "flac", "alac", "aiff", "aif",
                "ogg", "opus", "wma", "mid", "midi"
            ]
        case .documents:
            return [
                "pdf", "doc", "docx", "xls", "xlsx", "ppt", "pptx", "txt",
                "rtf", "rtfd", "md", "markdown", "csv", "tsv", "pages",
                "numbers", "key", "odt", "ods", "odp", "epub", "log"
            ]
        case .archives:
            return [
                "zip", "tar", "gz", "tgz", "bz2", "xz", "7z", "rar",
                "dmg", "iso", "img", "pkg", "zst", "lz4"
            ]
        case .code:
            return [
                "swift", "py", "js", "ts", "jsx", "tsx", "java", "kt",
                "kts", "go", "rs", "c", "h", "cpp", "hpp", "cc",
                "m", "mm", "cs", "rb", "php", "sh", "bash", "zsh",
                "fish", "sql", "json", "yaml", "yml", "toml", "xml",
                "html", "css", "scss", "sass", "less", "plist", "gradle",
                "pbxproj", "vue", "svelte"
            ]
        case .applications:
            return [
                "app", "exe", "msi", "apk", "ipa", "deb", "rpm",
                "appimage", "framework", "kext", "bundle", "plugin",
                "dylib", "so", "dll"
            ]
        case .other:
            return []
        }
    }

    private static let extensionLookup: [String: StorageCategory] = {
        var map: [String: StorageCategory] = [:]
        for category in StorageCategory.allCases where category != .other {
            for ext in category.fileExtensions {
                map[ext] = category
            }
        }
        return map
    }()

    /// Maps a file extension (with or without leading `.`) to its `StorageCategory`.
    public static func category(forExtension fileExtension: String) -> StorageCategory {
        var normalized = fileExtension.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        if normalized.hasPrefix(".") {
            normalized.removeFirst()
        }
        return extensionLookup[normalized] ?? .other
    }

    /// Maps a file URL to its `StorageCategory` using its path extension.
    public static func category(for url: URL) -> StorageCategory {
        category(forExtension: url.pathExtension)
    }
}

/// Tree node representing a file or directory within a storage usage analysis.
public struct StorageNode: Identifiable, Sendable, Equatable, Codable {
    public let id: URL
    public let url: URL
    public let name: String
    public let isDirectory: Bool
    public let sizeBytes: Int64
    public let itemCount: Int
    /// Share of parent directory size in the range `0...100`.
    public let percentageOfParent: Double
    public let children: [StorageNode]

    public init(
        id: URL? = nil,
        url: URL,
        name: String? = nil,
        isDirectory: Bool,
        sizeBytes: Int64,
        itemCount: Int,
        percentageOfParent: Double,
        children: [StorageNode] = []
    ) {
        self.id = id ?? url
        self.url = url
        self.name = name ?? url.lastPathComponent
        self.isDirectory = isDirectory
        self.sizeBytes = sizeBytes
        self.itemCount = itemCount
        self.percentageOfParent = percentageOfParent
        self.children = children
    }
}

/// Aggregated byte usage and file count for a single `StorageCategory`.
public struct StorageCategorySummary: Identifiable, Sendable, Equatable, Codable {
    public var id: StorageCategory { category }
    public let category: StorageCategory
    public let sizeBytes: Int64
    public let fileCount: Int
    /// Share of total analyzed bytes in the range `0...100`.
    public let percentage: Double

    public init(
        category: StorageCategory,
        sizeBytes: Int64,
        fileCount: Int,
        percentage: Double
    ) {
        self.category = category
        self.sizeBytes = sizeBytes
        self.fileCount = fileCount
        self.percentage = percentage
    }
}

/// Complete storage breakdown produced by `StorageUsageAnalyzer`.
public struct StorageAnalysisResult: Sendable, Equatable, Codable {
    public let rootURL: URL
    public let totalBytes: Int64
    public let totalFiles: Int
    public let topChildren: [StorageNode]
    public let categories: [StorageCategorySummary]
    public let largestFiles: [StorageNode]

    public init(
        rootURL: URL,
        totalBytes: Int64,
        totalFiles: Int,
        topChildren: [StorageNode],
        categories: [StorageCategorySummary],
        largestFiles: [StorageNode]
    ) {
        self.rootURL = rootURL
        self.totalBytes = totalBytes
        self.totalFiles = totalFiles
        self.topChildren = topChildren
        self.categories = categories
        self.largestFiles = largestFiles
    }
}

/// Errors thrown by `StorageUsageAnalyzer`.
public enum StorageAnalysisError: LocalizedError, Sendable, Equatable {
    case notFound(URL)
    case notADirectory(URL)

    public var errorDescription: String? {
        switch self {
        case .notFound(let url):
            return "Path not found for storage analysis: \(url.path)"
        case .notADirectory(let url):
            return "Storage analysis requires a directory: \(url.path)"
        }
    }
}

/// Analyzes directory trees to report folder sizes, category shares, and largest files.
/// Guards against symlink loops and hardlink double-counting via `(device, inode)` tracking.
public actor StorageUsageAnalyzer {
    public init() {}

    /// Scans `url` recursively up to `maxDepth` for materialized child trees while still
    /// accumulating exact byte totals, category summaries, and largest files for deeper entries.
    public func analyze(
        url rootURL: URL,
        maxDepth: Int = 3,
        maxChildrenPerNode: Int = 20,
        maxLargestFiles: Int = 25,
        includeHidden: Bool = true,
        skipMacMetadata: Bool = false
    ) async throws -> StorageAnalysisResult {
        guard let rootInfo = Self.lstatInfo(at: rootURL) else {
            throw StorageAnalysisError.notFound(rootURL)
        }
        guard rootInfo.isDirectory else {
            throw StorageAnalysisError.notADirectory(rootURL)
        }

        let fileManager = FileManager()
        var state = ScanState(
            visitedDirectories: [rootInfo.nodeID],
            visitedFiles: [],
            maxLargestFiles: max(0, maxLargestFiles)
        )

        let effectiveMaxDepth = max(1, maxDepth)
        let effectiveMaxChildren = maxChildrenPerNode > 0 ? maxChildrenPerNode : Int.max

        let rootBuild = try scanDirectory(
            url: rootURL,
            depth: 0,
            maxDepth: effectiveMaxDepth,
            maxChildrenPerNode: effectiveMaxChildren,
            includeHidden: includeHidden,
            skipMacMetadata: skipMacMetadata,
            fileManager: fileManager,
            state: &state
        )

        let totalBytes = rootBuild.sizeBytes
        let totalFiles = rootBuild.itemCount
        let topChildren = Self.finalizeChildren(
            rootBuild.children,
            parentBytes: totalBytes,
            limit: effectiveMaxChildren
        )

        let categories: [StorageCategorySummary] = state.categoryTotals
            .compactMap { category, bucket in
                guard bucket.fileCount > 0 else { return nil }
                let pct = Self.percentage(part: bucket.sizeBytes, total: totalBytes)
                return StorageCategorySummary(
                    category: category,
                    sizeBytes: bucket.sizeBytes,
                    fileCount: bucket.fileCount,
                    percentage: pct
                )
            }
            .sorted { lhs, rhs in
                if lhs.sizeBytes != rhs.sizeBytes {
                    return lhs.sizeBytes > rhs.sizeBytes
                }
                return lhs.category.displayName < rhs.category.displayName
            }

        let largestFiles = state.largestFiles
            .sorted { lhs, rhs in
                if lhs.sizeBytes != rhs.sizeBytes {
                    return lhs.sizeBytes > rhs.sizeBytes
                }
                return lhs.url.path < rhs.url.path
            }
            .map { file in
                StorageNode(
                    url: file.url,
                    name: file.url.lastPathComponent,
                    isDirectory: false,
                    sizeBytes: file.sizeBytes,
                    itemCount: 1,
                    percentageOfParent: Self.percentage(part: file.sizeBytes, total: totalBytes)
                )
            }

        return StorageAnalysisResult(
            rootURL: rootURL,
            totalBytes: totalBytes,
            totalFiles: totalFiles,
            topChildren: topChildren,
            categories: categories,
            largestFiles: largestFiles
        )
    }

    // MARK: - Internal Traversal

    private struct CategoryBucket {
        var sizeBytes: Int64 = 0
        var fileCount: Int = 0
    }

    private struct LargestFileEntry {
        let url: URL
        let sizeBytes: Int64
    }

    private struct ScanState {
        var visitedDirectories: Set<FileNodeID>
        var visitedFiles: Set<FileNodeID>
        var categoryTotals: [StorageCategory: CategoryBucket] = [:]
        var largestFiles: [LargestFileEntry] = []
        let maxLargestFiles: Int

        mutating func recordFile(url: URL, sizeBytes: Int64) {
            let category = StorageCategory.category(for: url)
            var bucket = categoryTotals[category] ?? CategoryBucket()
            bucket.sizeBytes += sizeBytes
            bucket.fileCount += 1
            categoryTotals[category] = bucket

            guard maxLargestFiles > 0 else { return }
            if largestFiles.count < maxLargestFiles {
                largestFiles.append(LargestFileEntry(url: url, sizeBytes: sizeBytes))
                largestFiles.sort { $0.sizeBytes > $1.sizeBytes }
            } else if let smallest = largestFiles.last, sizeBytes > smallest.sizeBytes {
                largestFiles[largestFiles.count - 1] = LargestFileEntry(url: url, sizeBytes: sizeBytes)
                largestFiles.sort { $0.sizeBytes > $1.sizeBytes }
            }
        }
    }

    private struct RawNode {
        let url: URL
        let isDirectory: Bool
        let sizeBytes: Int64
        let itemCount: Int
        let children: [RawNode]
    }

    private func scanDirectory(
        url: URL,
        depth: Int,
        maxDepth: Int,
        maxChildrenPerNode: Int,
        includeHidden: Bool,
        skipMacMetadata: Bool,
        fileManager: FileManager,
        state: inout ScanState
    ) throws -> RawNode {
        try Task.checkCancellation()
        let entries: [URL]
        do {
            entries = try fileManager.contentsOfDirectory(
                at: url,
                includingPropertiesForKeys: nil,
                options: []
            )
        } catch {
            return RawNode(url: url, isDirectory: true, sizeBytes: 0, itemCount: 0, children: [])
        }

        var totalBytes: Int64 = 0
        var totalFiles = 0
        var rawChildren: [RawNode] = []

        for child in entries {
            try Task.checkCancellation()
            let name = child.lastPathComponent
            if skipMacMetadata && WindowsFilenameSanitizer.isMacMetadataFile(named: name) {
                continue
            }
            if !includeHidden && name.hasPrefix(".") {
                continue
            }
            guard let info = Self.lstatInfo(at: child) else { continue }
            if info.isSymlink { continue }

            if info.isDirectory {
                guard state.visitedDirectories.insert(info.nodeID).inserted else { continue }
                let childNode: RawNode
                if depth + 1 < maxDepth {
                    childNode = try scanDirectory(
                        url: child,
                        depth: depth + 1,
                        maxDepth: maxDepth,
                        maxChildrenPerNode: maxChildrenPerNode,
                        includeHidden: includeHidden,
                        skipMacMetadata: skipMacMetadata,
                        fileManager: fileManager,
                        state: &state
                    )
                } else {
                    childNode = try accumulateSubtree(
                        url: child,
                        includeHidden: includeHidden,
                        skipMacMetadata: skipMacMetadata,
                        fileManager: fileManager,
                        state: &state
                    )
                }
                totalBytes += childNode.sizeBytes
                totalFiles += childNode.itemCount
                rawChildren.append(childNode)
            } else if info.isRegularFile {
                guard state.visitedFiles.insert(info.nodeID).inserted else { continue }
                state.recordFile(url: child, sizeBytes: info.sizeBytes)
                totalBytes += info.sizeBytes
                totalFiles += 1
                rawChildren.append(
                    RawNode(
                        url: child,
                        isDirectory: false,
                        sizeBytes: info.sizeBytes,
                        itemCount: 1,
                        children: []
                    )
                )
            }
        }

        rawChildren.sort { lhs, rhs in
            if lhs.sizeBytes != rhs.sizeBytes {
                return lhs.sizeBytes > rhs.sizeBytes
            }
            return lhs.url.lastPathComponent.lowercased() < rhs.url.lastPathComponent.lowercased()
        }

        return RawNode(
            url: url,
            isDirectory: true,
            sizeBytes: totalBytes,
            itemCount: totalFiles,
            children: rawChildren
        )
    }

    private func accumulateSubtree(
        url: URL,
        includeHidden: Bool,
        skipMacMetadata: Bool,
        fileManager: FileManager,
        state: inout ScanState
    ) throws -> RawNode {
        var pending: [URL] = [url]
        var totalBytes: Int64 = 0
        var totalFiles = 0

        while let directory = pending.popLast() {
            try Task.checkCancellation()
            let entries: [URL]
            do {
                entries = try fileManager.contentsOfDirectory(
                    at: directory,
                    includingPropertiesForKeys: nil,
                    options: []
                )
            } catch {
                continue
            }

            for child in entries {
                try Task.checkCancellation()
                let name = child.lastPathComponent
                if skipMacMetadata && WindowsFilenameSanitizer.isMacMetadataFile(named: name) {
                    continue
                }
                if !includeHidden && name.hasPrefix(".") {
                    continue
                }
                guard let info = Self.lstatInfo(at: child) else { continue }
                if info.isSymlink { continue }

                if info.isDirectory {
                    if state.visitedDirectories.insert(info.nodeID).inserted {
                        pending.append(child)
                    }
                } else if info.isRegularFile {
                    guard state.visitedFiles.insert(info.nodeID).inserted else { continue }
                    state.recordFile(url: child, sizeBytes: info.sizeBytes)
                    totalBytes += info.sizeBytes
                    totalFiles += 1
                }
            }
        }

        return RawNode(
            url: url,
            isDirectory: true,
            sizeBytes: totalBytes,
            itemCount: totalFiles,
            children: []
        )
    }

    private static func finalizeChildren(
        _ rawChildren: [RawNode],
        parentBytes: Int64,
        limit: Int
    ) -> [StorageNode] {
        rawChildren.prefix(limit).map { raw in
            let nested = finalizeChildren(raw.children, parentBytes: raw.sizeBytes, limit: limit)
            return StorageNode(
                url: raw.url,
                name: raw.url.lastPathComponent,
                isDirectory: raw.isDirectory,
                sizeBytes: raw.sizeBytes,
                itemCount: raw.itemCount,
                percentageOfParent: percentage(part: raw.sizeBytes, total: parentBytes),
                children: nested
            )
        }
    }

    private static func percentage(part: Int64, total: Int64) -> Double {
        guard total > 0, part > 0 else { return 0.0 }
        return (Double(part) / Double(total)) * 100.0
    }

    // MARK: - POSIX lstat

    private struct LocalStatInfo: Sendable {
        let nodeID: FileNodeID
        let sizeBytes: Int64
        let isDirectory: Bool
        let isRegularFile: Bool
        let isSymlink: Bool
    }

    private static func lstatInfo(at url: URL) -> LocalStatInfo? {
        #if canImport(Darwin)
        var raw = Darwin.stat()
        guard url.path.withCString({ lstat($0, &raw) }) == 0 else {
            return nil
        }
        let fileType = raw.st_mode & S_IFMT
        let device = UInt64(truncatingIfNeeded: raw.st_dev)
        let inode = UInt64(truncatingIfNeeded: raw.st_ino)
        return LocalStatInfo(
            nodeID: FileNodeID(device: device, inode: inode),
            sizeBytes: Int64(raw.st_size),
            isDirectory: fileType == S_IFDIR,
            isRegularFile: fileType == S_IFREG,
            isSymlink: fileType == S_IFLNK
        )
        #elseif canImport(Glibc)
        var raw = Glibc.stat()
        guard url.path.withCString({ lstat($0, &raw) }) == 0 else {
            return nil
        }
        let fileType = raw.st_mode & S_IFMT
        let device = UInt64(truncatingIfNeeded: raw.st_dev)
        let inode = UInt64(truncatingIfNeeded: raw.st_ino)
        return LocalStatInfo(
            nodeID: FileNodeID(device: device, inode: inode),
            sizeBytes: Int64(raw.st_size),
            isDirectory: fileType == S_IFDIR,
            isRegularFile: fileType == S_IFREG,
            isSymlink: fileType == S_IFLNK
        )
        #else
        return nil
        #endif
    }
}
