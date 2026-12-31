// SPDX-License-Identifier: MIT
#if canImport(SwiftUI)
import Foundation
import McFilesCore
import McFilesFileSystem
import McFilesTransfers
import Observation

/// Aggregated multi-algorithm checksum digest result computed via `ChecksumService`.
public struct FileChecksumBundle: Sendable, Codable, Equatable {
    public let url: URL
    public let sha256: String?
    public let sha1: String?
    public let md5: String?
    public let crc32: String?
    public let unavailableAlgorithms: [ChecksumAlgorithm]

    public init(
        url: URL,
        sha256: String? = nil,
        sha1: String? = nil,
        md5: String? = nil,
        crc32: String? = nil,
        unavailableAlgorithms: [ChecksumAlgorithm] = []
    ) {
        self.url = url
        self.sha256 = sha256
        self.sha1 = sha1
        self.md5 = md5
        self.crc32 = crc32
        self.unavailableAlgorithms = unavailableAlgorithms
    }

    /// Returns the computed digest for a specific algorithm, if available.
    public func digest(for algorithm: ChecksumAlgorithm) -> String? {
        switch algorithm {
        case .sha256: return sha256
        case .sha1: return sha1
        case .md5: return md5
        case .crc32: return crc32
        }
    }
}

/// Main-actor coordinator bridging `McFilesUI` views and `ExplorerStore` to the real
/// `McFilesFileSystem`, `McFilesTransfers`, and `McFilesCore` services.
///
/// Note: `ChecksumService` and `ArchiveService` are caseless static-method enums in their
/// respective modules, so this coordinator exposes async facade methods backed by them.
@Observable
@MainActor
public final class ExplorerBackendCoordinator {
    // MARK: - Backend Services
    public let localFS: LocalFileSystemProvider
    public let transferEngine: TransferEngine
    public let undoJournal: UndoJournal
    public let searchEngine: RecursiveSearchEngine

    // MARK: - Observable State
    public private(set) var canUndo: Bool = false
    public private(set) var canRedo: Bool = false
    public private(set) var nextUndoDescription: String?
    public private(set) var nextRedoDescription: String?
    public private(set) var lastHygieneScan: HygieneScanResult?
    public private(set) var preferences: AppPreferences
    public private(set) var activeTransferSnapshots: [TransferJobSnapshot] = []
    public private(set) var lastErrorMessage: String?

    private let preferencesDefaultsKey: String
    private let userDefaults: UserDefaults
    private var transferObserverTasks: [UUID: Task<Void, Never>] = [:]

    public init(
        localFS: LocalFileSystemProvider = LocalFileSystemProvider(),
        transferEngine: TransferEngine = TransferEngine(),
        undoJournal: UndoJournal = UndoJournal(),
        searchEngine: RecursiveSearchEngine = RecursiveSearchEngine(),
        preferencesDefaultsKey: String = "org.mcfiles.appPreferences",
        userDefaults: UserDefaults = .standard
    ) {
        self.localFS = localFS
        self.transferEngine = transferEngine
        self.undoJournal = undoJournal
        self.searchEngine = searchEngine
        self.preferencesDefaultsKey = preferencesDefaultsKey
        self.userDefaults = userDefaults
        self.preferences = Self.readPreferences(from: userDefaults, key: preferencesDefaultsKey)
    }

    // MARK: - Local Directory Loading & Watching

    /// Streams directory entries from `LocalFileSystemProvider`, optionally forwarding each batch to the UI.
    @discardableResult
    public func loadDirectory(
        at url: URL,
        includeHidden: Bool = false,
        onBatch: @MainActor ([FileItem]) -> Void = { _ in }
    ) async throws -> [FileItem] {
        var collected: [FileItem] = []
        do {
            for try await batch in localFS.listDirectory(at: url, includeHidden: includeHidden) {
                try Task.checkCancellation()
                collected.append(contentsOf: batch)
                onBatch(batch)
            }
            lastErrorMessage = nil
            return collected
        } catch is CancellationError {
            return collected
        } catch {
            lastErrorMessage = error.localizedDescription
            throw error
        }
    }

    /// Watches `url` for filesystem changes and delivers events on `@MainActor`.
    /// Cancel the returned `Task` when navigating away or closing the pane.
    public func watchDirectory(
        at url: URL,
        onChange: @escaping @MainActor (DirectoryChangeEvent) -> Void
    ) -> Task<Void, Never> {
        let provider = localFS
        return Task { @MainActor in
            for await event in provider.watchDirectory(at: url) {
                guard !Task.isCancelled else { break }
                onChange(event)
            }
        }
    }

    /// Reads fresh metadata for a single URL.
    public func stat(at url: URL) async throws -> FileItem {
        try await localFS.stat(at: url)
    }

    /// Creates a directory (with intermediate directories) at `url`.
    public func createDirectory(at url: URL) async throws {
        try await localFS.createDirectory(at: url)
    }

    /// Creates a new file at `url` with optional initial contents.
    public func createFile(at url: URL, contents: Data? = nil) async throws {
        try await localFS.createFile(at: url, contents: contents)
    }

    /// Renames the item at `url` to `newName`, returning its new URL.
    public func rename(at url: URL, to newName: String) async throws -> URL {
        try await localFS.rename(at: url, to: newName)
    }

    /// Moves an item to Trash (where supported) or removes it permanently.
    public func remove(at url: URL, moveToTrash: Bool) async throws {
        try await localFS.remove(at: url, moveToTrash: moveToTrash)
    }

    /// Calculates logical directory size safely (guards against symlink/hardlink loops).
    public func calculateDirectorySize(at url: URL) async throws -> Int64 {
        try await localFS.calculateDirectorySize(at: url)
    }

    // MARK: - Metadata Hygiene Guard

    /// Recursively scans a directory for macOS sidecar clutter and filesystem compatibility issues.
    @discardableResult
    public func scanHygiene(
        at url: URL,
        targetFilesystem: FilesystemType,
        maxDepth: Int = 64
    ) async throws -> HygieneScanResult {
        do {
            let result = try await MetadataHygieneGuard.scanDirectory(
                at: url,
                targetFilesystem: targetFilesystem,
                maxDepth: maxDepth
            )
            lastHygieneScan = result
            lastErrorMessage = nil
            return result
        } catch {
            lastErrorMessage = error.localizedDescription
            throw error
        }
    }

    /// Performs a synchronous in-memory hygiene scan over loaded `FileItem` entries.
    @discardableResult
    public func scanHygiene(
        items: [FileItem],
        targetFilesystem: FilesystemType
    ) -> HygieneScanResult {
        let result = MetadataHygieneGuard.scan(items: items, targetFilesystem: targetFilesystem)
        lastHygieneScan = result
        return result
    }

    /// Filters out macOS metadata sidecars (`._*`, `.DS_Store`, etc.) for non-Apple destinations.
    public func filterMetadataItems(
        _ items: [FileItem],
        targetFilesystem: FilesystemType,
        skipMacMetadata: Bool = true
    ) -> [FileItem] {
        MetadataHygieneGuard.filterItems(
            items,
            targetFilesystem: targetFilesystem,
            skipMacMetadata: skipMacMetadata
        )
    }

    // MARK: - Recursive Search

    /// Streams recursive search hits beneath `rootURL` without requiring Spotlight indexing.
    @discardableResult
    public func search(
        in rootURL: URL,
        query: SearchQuery,
        maxContentBytesPerFile: Int = RecursiveSearchEngine.defaultMaxContentBytesPerFile,
        maxResults: Int? = nil,
        onResult: @MainActor (SearchResult) -> Void = { _ in }
    ) async throws -> [SearchResult] {
        var results: [SearchResult] = []
        do {
            for try await match in searchEngine.search(
                in: rootURL,
                query: query,
                maxContentBytesPerFile: maxContentBytesPerFile,
                maxResults: maxResults
            ) {
                try Task.checkCancellation()
                results.append(match)
                onResult(match)
            }
            lastErrorMessage = nil
            return results
        } catch is CancellationError {
            return results
        } catch {
            lastErrorMessage = error.localizedDescription
            throw error
        }
    }

    /// Pure metadata matching check for instant folder filtering.
    public func matchesSearch(item: FileItem, query: SearchQuery) -> Bool {
        SearchFilter.matches(item: item, query: query)
    }

    #if os(macOS)
    /// Runs an optional Spotlight `mdfind` query using strict `Process` argument arrays.
    public func spotlightSearch(
        in rootURL: URL,
        query: SearchQuery,
        maxResults: Int? = nil
    ) async throws -> [URL] {
        try await searchEngine.spotlightSearch(in: rootURL, query: query, maxResults: maxResults)
    }
    #endif

    // MARK: - Archive Service (Zip-Slip Guarded)

    /// Lists entries inside a `.zip` archive via `ArchiveService`.
    public func listArchive(at archiveURL: URL) async throws -> [ArchiveEntry] {
        do {
            let entries = try await ArchiveService.listEntries(in: archiveURL)
            lastErrorMessage = nil
            return entries
        } catch {
            lastErrorMessage = error.localizedDescription
            throw error
        }
    }

    /// Safely extracts a `.zip` archive after `ArchiveService` verifies every entry against zip-slip traversal.
    public func extractArchive(at archiveURL: URL, to destinationURL: URL) async throws {
        do {
            try await ArchiveService.extract(archiveURL: archiveURL, to: destinationURL)
            lastErrorMessage = nil
        } catch {
            lastErrorMessage = error.localizedDescription
            throw error
        }
    }

    /// Compresses `sources` into a `.zip` archive at `destination` via `ArchiveService`.
    public func compressToZip(sources: [URL], destination: URL) async throws {
        do {
            try await ArchiveService.createZip(from: sources, to: destination)
            lastErrorMessage = nil
        } catch {
            lastErrorMessage = error.localizedDescription
            throw error
        }
    }

    // MARK: - Transfer Engine

    /// Enqueues a background `.copy` or `.move` job on `TransferEngine` and begins streaming progress snapshots.
    @discardableResult
    public func enqueueTransfer(
        operation: TransferOperation,
        sources: [URL],
        to destinationDirectory: URL,
        options: TransferOptions = TransferOptions(),
        onSnapshot: (@MainActor (TransferJobSnapshot) -> Void)? = nil
    ) async throws -> UUID {
        let jobID: UUID
        switch operation {
        case .copy:
            jobID = await transferEngine.startCopy(
                sources: sources,
                to: destinationDirectory,
                options: options
            )
        case .move:
            jobID = await transferEngine.startMove(
                sources: sources,
                to: destinationDirectory,
                options: options
            )
        default:
            let error = TransferError.ioFailed(
                "Operation '\(operation.rawValue)' is not supported by enqueueTransfer; use .copy or .move."
            )
            lastErrorMessage = error.localizedDescription
            throw error
        }

        observeTransfer(jobID: jobID, onSnapshot: onSnapshot)
        await refreshTransferSnapshots()
        return jobID
    }

    /// Cooperatively pauses an active transfer job.
    public func pauseTransfer(id: UUID) async {
        await transferEngine.pause(jobID: id)
        await refreshTransferSnapshots()
    }

    /// Resumes a paused transfer job.
    public func resumeTransfer(id: UUID) async {
        await transferEngine.resume(jobID: id)
        await refreshTransferSnapshots()
    }

    /// Cancels a transfer job and cleans up its observer task and partial files.
    public func cancelTransfer(id: UUID) async {
        await transferEngine.cancel(jobID: id)
        transferObserverTasks[id]?.cancel()
        transferObserverTasks.removeValue(forKey: id)
        await refreshTransferSnapshots()
    }

    /// Awaits completion of an enqueued transfer job.
    public func waitForTransfer(id: UUID) async throws -> TransferResult {
        try await transferEngine.wait(for: id)
    }

    /// Refreshes `activeTransferSnapshots` from `TransferEngine`.
    public func refreshTransferSnapshots() async {
        activeTransferSnapshots = await transferEngine.allSnapshots()
    }

    private func observeTransfer(
        jobID: UUID,
        onSnapshot: (@MainActor (TransferJobSnapshot) -> Void)?
    ) {
        transferObserverTasks[jobID]?.cancel()
        let engine = transferEngine
        transferObserverTasks[jobID] = Task { @MainActor [weak self] in
            for await snapshot in await engine.progressStream(for: jobID) {
                guard let self, !Task.isCancelled else { break }
                self.upsertTransferSnapshot(snapshot)
                onSnapshot?(snapshot)
            }
            guard let self else { return }
            self.transferObserverTasks.removeValue(forKey: jobID)
        }
    }

    private func upsertTransferSnapshot(_ snapshot: TransferJobSnapshot) {
        if let index = activeTransferSnapshots.firstIndex(where: { $0.id == snapshot.id }) {
            activeTransferSnapshots[index] = snapshot
        } else {
            activeTransferSnapshots.append(snapshot)
        }
    }

    // MARK: - Checksum Service

    /// Computes SHA-256, MD5, CRC-32, and SHA-1 digests for `url` using streaming `ChecksumService`.
    /// Platforms lacking `CryptoKit` gracefully record unsupported algorithms in `unavailableAlgorithms`.
    public func computeChecksums(
        for url: URL,
        algorithms: [ChecksumAlgorithm] = [.sha256, .md5, .crc32, .sha1]
    ) async throws -> FileChecksumBundle {
        var sha256: String?
        var sha1: String?
        var md5: String?
        var crc32: String?
        var unavailable: [ChecksumAlgorithm] = []

        for algorithm in algorithms {
            try Task.checkCancellation()
            do {
                let hex = try await ChecksumService.digest(ofFileAt: url, algorithm: algorithm)
                switch algorithm {
                case .sha256: sha256 = hex
                case .sha1: sha1 = hex
                case .md5: md5 = hex
                case .crc32: crc32 = hex
                }
            } catch ChecksumError.unavailableAlgorithm(let missing) {
                unavailable.append(missing)
            } catch {
                lastErrorMessage = error.localizedDescription
                throw error
            }
        }

        lastErrorMessage = nil
        return FileChecksumBundle(
            url: url,
            sha256: sha256,
            sha1: sha1,
            md5: md5,
            crc32: crc32,
            unavailableAlgorithms: unavailable
        )
    }

    /// Computes a single streaming digest for `url`.
    public func computeChecksum(
        for url: URL,
        algorithm: ChecksumAlgorithm = .sha256,
        progress: (@Sendable (Int64, Int64) -> Void)? = nil
    ) async throws -> String {
        try await ChecksumService.digest(ofFileAt: url, algorithm: algorithm, progress: progress)
    }

    /// Verifies that the file at `url` matches `expectedDigest` (case-insensitive).
    public func verifyChecksum(
        for url: URL,
        matches expectedDigest: String,
        algorithm: ChecksumAlgorithm = .sha256
    ) async throws -> Bool {
        try await ChecksumService.verify(fileAt: url, matches: expectedDigest, algorithm: algorithm)
    }

    // MARK: - Undo / Redo Journal

    /// Records a reversible filesystem operation and refreshes observable undo/redo state.
    public func recordUndo(_ record: UndoRecord) async {
        await undoJournal.push(record)
        await syncUndoState()
    }

    /// Undoes the most recent reversible action using `localFS`.
    @discardableResult
    public func undo() async throws -> UndoRecord {
        do {
            let record = try await undoJournal.undo(using: localFS)
            await syncUndoState()
            lastErrorMessage = nil
            return record
        } catch {
            lastErrorMessage = error.localizedDescription
            throw error
        }
    }

    /// Redoes the most recently undone action using `localFS`.
    @discardableResult
    public func redo() async throws -> UndoRecord {
        do {
            let record = try await undoJournal.redo(using: localFS)
            await syncUndoState()
            lastErrorMessage = nil
            return record
        } catch {
            lastErrorMessage = error.localizedDescription
            throw error
        }
    }

    /// Clears all undo and redo history.
    public func clearUndoHistory() async {
        await undoJournal.clear()
        await syncUndoState()
    }

    private func syncUndoState() async {
        canUndo = await undoJournal.canUndo
        canRedo = await undoJournal.canRedo
        nextUndoDescription = await undoJournal.nextUndoRecord?.description
        nextRedoDescription = await undoJournal.nextRedoRecord?.description
    }

    // MARK: - Batch Rename Engine

    /// Generates a deterministic live batch-rename preview with collision & Windows filename validation.
    public func previewBatchRename(
        urls: [URL],
        rule: BatchRenameRule,
        existingNames: Set<String> = []
    ) -> [BatchRenamePreviewItem] {
        BatchRenameEngine.preview(urls: urls, rule: rule, existingNames: existingNames)
    }

    // MARK: - Command Registry

    /// Returns the full catalog of McFiles commands.
    public func commandList() -> [AppCommand] {
        CommandRegistry.allCommands
    }

    /// Searches commands by title or category.
    public func searchCommands(_ query: String) -> [AppCommand] {
        CommandRegistry.search(query)
    }

    /// Looks up a single command descriptor by ID.
    public func command(for id: AppCommandID) -> AppCommand? {
        CommandRegistry.command(for: id)
    }

    /// Returns the preset-specific shortcut hint for a command ID.
    public func shortcutHint(for id: AppCommandID, preset: KeybindingPreset) -> String? {
        CommandRegistry.shortcutHint(for: id, preset: preset)
    }

    // MARK: - Path Autocomplete

    /// Returns naturally sorted path suggestions supporting `~` expansion and case-insensitive prefix matching.
    public func autocomplete(
        input: String,
        candidates: [URL],
        homeDirectory: URL? = nil,
        limit: Int = 20
    ) -> [URL] {
        let resolvedHome = homeDirectory ?? Self.defaultHomeDirectory()
        return PathAutocomplete.suggestions(
            for: input,
            candidates: candidates,
            homeDirectory: resolvedHome,
            limit: limit
        )
    }

    private static func defaultHomeDirectory() -> URL {
        #if os(macOS) || os(Linux)
        return FileManager.default.homeDirectoryForCurrentUser
        #else
        return URL(fileURLWithPath: NSHomeDirectory(), isDirectory: true)
        #endif
    }

    // MARK: - Preferences & Theme Resolution

    /// Loads persisted `AppPreferences` from `UserDefaults`, falling back to `.default` if absent or invalid.
    @discardableResult
    public func loadPreferences() -> AppPreferences {
        let loaded = Self.readPreferences(from: userDefaults, key: preferencesDefaultsKey)
        preferences = loaded
        return loaded
    }

    /// Persists `AppPreferences` to `UserDefaults` and updates observable state.
    public func savePreferences(_ newPreferences: AppPreferences) {
        preferences = newPreferences
        do {
            let encoded = try JSONEncoder().encode(newPreferences)
            userDefaults.set(encoded, forKey: preferencesDefaultsKey)
            lastErrorMessage = nil
        } catch {
            lastErrorMessage = "Failed to save preferences: \(error.localizedDescription)"
        }
    }

    /// Resolves the official `FileFlowPalette` for an appearance mode and environment polarity.
    public func resolvedPalette(
        for mode: AppAppearanceMode,
        isDark: Bool
    ) -> FileFlowPalette {
        FileFlowPalette.resolved(for: mode, isDarkEnvironment: isDark)
    }

    /// Convenience resolver using the currently persisted `preferences.appearanceMode`.
    public func resolvedPalette(isDark: Bool) -> FileFlowPalette {
        FileFlowPalette.resolved(for: preferences.appearanceMode, isDarkEnvironment: isDark)
    }

    private static func readPreferences(from defaults: UserDefaults, key: String) -> AppPreferences {
        guard let data = defaults.data(forKey: key),
              let decoded = try? JSONDecoder().decode(AppPreferences.self, from: data) else {
            return .default
        }
        return decoded
    }
}
#endif
