// SPDX-License-Identifier: MIT
#if canImport(Darwin)
import Darwin
#elseif canImport(Glibc)
import Glibc
#endif
import Foundation
import McFilesCore
import McFilesFileSystem

/// Confirmed group of byte-identical duplicate files.
public struct DuplicateGroup: Identifiable, Sendable, Equatable {
    public let id: String
    public let sha256Hex: String
    public let fileSizeBytes: Int64
    public let files: [URL]

    /// Reclaimable bytes if one copy in `files` is retained.
    public var wastedBytes: Int64 {
        fileSizeBytes * Int64(max(0, files.count - 1))
    }

    public init(
        id: String? = nil,
        sha256Hex: String,
        fileSizeBytes: Int64,
        files: [URL]
    ) {
        self.id = id ?? sha256Hex
        self.sha256Hex = sha256Hex
        self.fileSizeBytes = fileSizeBytes
        self.files = files
    }
}

/// Active phase of the 3-stage duplicate detection pipeline.
public enum DuplicateScanPhase: String, Sendable, Equatable {
    case enumerating
    case partialHashing
    case fullHashing
    case completed
}

/// Progress snapshot emitted during duplicate scanning.
public struct DuplicateScanProgress: Sendable, Equatable {
    public let phase: DuplicateScanPhase
    public let filesScanned: Int
    public let candidateGroups: Int
    public let duplicatesFound: Int
    public let potentialSavingsBytes: Int64

    public init(
        phase: DuplicateScanPhase,
        filesScanned: Int,
        candidateGroups: Int,
        duplicatesFound: Int,
        potentialSavingsBytes: Int64
    ) {
        self.phase = phase
        self.filesScanned = filesScanned
        self.candidateGroups = candidateGroups
        self.duplicatesFound = duplicatesFound
        self.potentialSavingsBytes = potentialSavingsBytes
    }
}

/// Configuration for `DuplicateFinderService`.
public struct DuplicateScanOptions: Sendable, Equatable {
    public static let defaultPartialHashSampleBytes = 65_536

    /// Default checksum algorithm (SHA-256 where CryptoKit is available, CRC-32 fallback on Linux).
    public static var defaultAlgorithm: ChecksumAlgorithm {
        #if canImport(CryptoKit)
        return .sha256
        #else
        return .crc32
        #endif
    }

    public var includeEmptyFiles: Bool
    public var skipMacMetadata: Bool
    public var includeHiddenFiles: Bool
    public var minimumFileSizeBytes: Int64
    public var partialHashSampleBytes: Int
    public var algorithm: ChecksumAlgorithm

    public init(
        includeEmptyFiles: Bool = false,
        skipMacMetadata: Bool = true,
        includeHiddenFiles: Bool = true,
        minimumFileSizeBytes: Int64 = 0,
        partialHashSampleBytes: Int = defaultPartialHashSampleBytes,
        algorithm: ChecksumAlgorithm = defaultAlgorithm
    ) {
        self.includeEmptyFiles = includeEmptyFiles
        self.skipMacMetadata = skipMacMetadata
        self.includeHiddenFiles = includeHiddenFiles
        self.minimumFileSizeBytes = max(0, minimumFileSizeBytes)
        self.partialHashSampleBytes = max(1_024, partialHashSampleBytes)
        self.algorithm = algorithm
    }
}

/// High-speed 3-stage duplicate file finder:
/// 1. Group regular files by exact byte size (skipping symlinks, symlink loops, and hardlink duplicates).
/// 2. Compute partial head + tail hash (first 64 KB + last 64 KB) for size-colliding groups.
/// 3. Compute full streaming digest for partial-hash matches to confirm byte-for-byte duplicates.
public actor DuplicateFinderService {
    public init() {}

    /// Scans one or more root directories (or files) and returns confirmed duplicate groups
    /// sorted descending by `wastedBytes`.
    public func findDuplicates(
        in roots: [URL],
        options: DuplicateScanOptions = DuplicateScanOptions(),
        onProgress: (@Sendable (DuplicateScanProgress) -> Void)? = nil
    ) async throws -> [DuplicateGroup] {
        let sizeBuckets = try collectSizeBuckets(
            in: roots,
            options: options,
            onProgress: onProgress
        )

        let filesScanned = sizeBuckets.values.reduce(0) { $0 + $1.count }
        let sizeCandidates = sizeBuckets
            .filter { $0.value.count >= 2 }
            .sorted { $0.key > $1.key }

        if sizeCandidates.isEmpty {
            onProgress?(
                DuplicateScanProgress(
                    phase: .completed,
                    filesScanned: filesScanned,
                    candidateGroups: 0,
                    duplicatesFound: 0,
                    potentialSavingsBytes: 0
                )
            )
            return []
        }

        onProgress?(
            DuplicateScanProgress(
                phase: .partialHashing,
                filesScanned: filesScanned,
                candidateGroups: sizeCandidates.count,
                duplicatesFound: 0,
                potentialSavingsBytes: 0
            )
        )

        // Stage 2: partial hash (first N + last N bytes).
        // For files <= 2 * N bytes, the partial read covers the entire file, so we also record
        // the full digest to avoid hashing small files twice.
        struct PartialCandidateGroup: Sendable {
            let fileSizeBytes: Int64
            let files: [URL]
            let alreadyFullHash: String?
        }

        var partialCandidateGroups: [PartialCandidateGroup] = []
        let sampleBytes = max(1_024, options.partialHashSampleBytes)

        for (fileSize, urls) in sizeCandidates {
            try Task.checkCancellation()
            let coversFullFile = fileSize <= Int64(sampleBytes) * 2
            var byPartialHash: [String: [URL]] = [:]

            for url in urls {
                try Task.checkCancellation()
                guard let partialDigest = try? Self.partialDigest(
                    ofFileAt: url,
                    fileSizeBytes: fileSize,
                    sampleBytes: sampleBytes,
                    algorithm: options.algorithm
                ) else {
                    continue
                }
                byPartialHash[partialDigest, default: []].append(url)
            }

            for (digest, matches) in byPartialHash where matches.count >= 2 {
                partialCandidateGroups.append(
                    PartialCandidateGroup(
                        fileSizeBytes: fileSize,
                        files: matches,
                        alreadyFullHash: coversFullFile ? digest : nil
                    )
                )
            }
        }

        onProgress?(
            DuplicateScanProgress(
                phase: .fullHashing,
                filesScanned: filesScanned,
                candidateGroups: partialCandidateGroups.count,
                duplicatesFound: 0,
                potentialSavingsBytes: 0
            )
        )

        // Stage 3: full streaming digest confirmation.
        var confirmedGroups: [DuplicateGroup] = []
        var duplicatesFound = 0
        var potentialSavingsBytes: Int64 = 0

        for candidate in partialCandidateGroups {
            try Task.checkCancellation()
            if let fullDigest = candidate.alreadyFullHash {
                let sortedFiles = candidate.files.sorted { $0.path < $1.path }
                let group = DuplicateGroup(
                    sha256Hex: fullDigest,
                    fileSizeBytes: candidate.fileSizeBytes,
                    files: sortedFiles
                )
                confirmedGroups.append(group)
                duplicatesFound += sortedFiles.count - 1
                potentialSavingsBytes += group.wastedBytes
                onProgress?(
                    DuplicateScanProgress(
                        phase: .fullHashing,
                        filesScanned: filesScanned,
                        candidateGroups: partialCandidateGroups.count,
                        duplicatesFound: duplicatesFound,
                        potentialSavingsBytes: potentialSavingsBytes
                    )
                )
                continue
            }

            var byFullHash: [String: [URL]] = [:]
            for url in candidate.files {
                try Task.checkCancellation()
                guard let fullDigest = try? await ChecksumService.digest(
                    ofFileAt: url,
                    algorithm: options.algorithm
                ) else {
                    continue
                }
                byFullHash[fullDigest, default: []].append(url)
            }

            for (fullDigest, matches) in byFullHash where matches.count >= 2 {
                let sortedFiles = matches.sorted { $0.path < $1.path }
                let group = DuplicateGroup(
                    sha256Hex: fullDigest,
                    fileSizeBytes: candidate.fileSizeBytes,
                    files: sortedFiles
                )
                confirmedGroups.append(group)
                duplicatesFound += sortedFiles.count - 1
                potentialSavingsBytes += group.wastedBytes
                onProgress?(
                    DuplicateScanProgress(
                        phase: .fullHashing,
                        filesScanned: filesScanned,
                        candidateGroups: partialCandidateGroups.count,
                        duplicatesFound: duplicatesFound,
                        potentialSavingsBytes: potentialSavingsBytes
                    )
                )
            }
        }

        confirmedGroups.sort { lhs, rhs in
            if lhs.wastedBytes != rhs.wastedBytes {
                return lhs.wastedBytes > rhs.wastedBytes
            }
            if lhs.fileSizeBytes != rhs.fileSizeBytes {
                return lhs.fileSizeBytes > rhs.fileSizeBytes
            }
            return lhs.sha256Hex < rhs.sha256Hex
        }

        onProgress?(
            DuplicateScanProgress(
                phase: .completed,
                filesScanned: filesScanned,
                candidateGroups: partialCandidateGroups.count,
                duplicatesFound: duplicatesFound,
                potentialSavingsBytes: potentialSavingsBytes
            )
        )

        return confirmedGroups
    }

    // MARK: - Stage 1: Enumeration & Size Grouping

    private func collectSizeBuckets(
        in roots: [URL],
        options: DuplicateScanOptions,
        onProgress: (@Sendable (DuplicateScanProgress) -> Void)?
    ) throws -> [Int64: [URL]] {
        let fileManager = FileManager()
        var visitedDirectories: Set<FileNodeID> = []
        var visitedFiles: Set<FileNodeID> = []
        var pendingDirectories: [URL] = []
        var sizeBuckets: [Int64: [URL]] = [:]
        var filesScanned = 0

        let effectiveMinSize = options.includeEmptyFiles
            ? max(0, options.minimumFileSizeBytes)
            : max(1, options.minimumFileSizeBytes)

        for root in roots {
            try Task.checkCancellation()
            guard let info = Self.lstatInfo(at: root) else { continue }
            if info.isSymlink { continue }
            if info.isDirectory {
                if visitedDirectories.insert(info.nodeID).inserted {
                    pendingDirectories.append(root)
                }
            } else if info.isRegularFile {
                let name = root.lastPathComponent
                if options.skipMacMetadata && WindowsFilenameSanitizer.isMacMetadataFile(named: name) {
                    continue
                }
                if !options.includeHiddenFiles && name.hasPrefix(".") {
                    continue
                }
                guard info.sizeBytes >= effectiveMinSize else { continue }
                guard visitedFiles.insert(info.nodeID).inserted else { continue }
                sizeBuckets[info.sizeBytes, default: []].append(root)
                filesScanned += 1
            }
        }

        while let directory = pendingDirectories.popLast() {
            try Task.checkCancellation()
            let children: [URL]
            do {
                children = try fileManager.contentsOfDirectory(
                    at: directory,
                    includingPropertiesForKeys: nil,
                    options: []
                )
            } catch {
                continue
            }

            for child in children {
                try Task.checkCancellation()
                let name = child.lastPathComponent
                if options.skipMacMetadata && WindowsFilenameSanitizer.isMacMetadataFile(named: name) {
                    continue
                }
                if !options.includeHiddenFiles && name.hasPrefix(".") {
                    continue
                }
                guard let info = Self.lstatInfo(at: child) else { continue }
                if info.isSymlink { continue }

                if info.isDirectory {
                    if visitedDirectories.insert(info.nodeID).inserted {
                        pendingDirectories.append(child)
                    }
                } else if info.isRegularFile {
                    guard info.sizeBytes >= effectiveMinSize else { continue }
                    guard visitedFiles.insert(info.nodeID).inserted else { continue }
                    sizeBuckets[info.sizeBytes, default: []].append(child)
                    filesScanned += 1
                    if filesScanned % 250 == 0 {
                        let candidateGroups = sizeBuckets.values.reduce(0) { $0 + ($1.count >= 2 ? 1 : 0) }
                        onProgress?(
                            DuplicateScanProgress(
                                phase: .enumerating,
                                filesScanned: filesScanned,
                                candidateGroups: candidateGroups,
                                duplicatesFound: 0,
                                potentialSavingsBytes: 0
                            )
                        )
                    }
                }
            }
        }

        return sizeBuckets
    }

    // MARK: - Stage 2: Partial Hashing

    private static func partialDigest(
        ofFileAt url: URL,
        fileSizeBytes: Int64,
        sampleBytes: Int,
        algorithm: ChecksumAlgorithm
    ) throws -> String {
        let handle = try FileHandle(forReadingFrom: url)
        defer { try? handle.close() }

        var hasher = try StreamingHasher(algorithm: algorithm)
        if fileSizeBytes <= 0 {
            return hasher.finalizeHex()
        }

        if fileSizeBytes <= Int64(sampleBytes) * 2 {
            while true {
                try Task.checkCancellation()
                guard let chunk = try handle.read(upToCount: sampleBytes), !chunk.isEmpty else {
                    break
                }
                hasher.update(with: chunk)
            }
            return hasher.finalizeHex()
        }

        if let head = try handle.read(upToCount: sampleBytes), !head.isEmpty {
            hasher.update(with: head)
        }
        try Task.checkCancellation()

        let tailOffset = UInt64(max(0, fileSizeBytes - Int64(sampleBytes)))
        try handle.seek(toOffset: tailOffset)
        if let tail = try handle.read(upToCount: sampleBytes), !tail.isEmpty {
            hasher.update(with: tail)
        }
        return hasher.finalizeHex()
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
