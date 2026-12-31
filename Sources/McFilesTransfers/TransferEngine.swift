// SPDX-License-Identifier: MIT
#if canImport(Darwin)
import Darwin
#elseif canImport(Glibc)
import Glibc
#endif
import Dispatch
import Foundation
import McFilesCore
import McFilesFileSystem

/// Errors emitted by `TransferEngine`.
public enum TransferError: LocalizedError, Sendable, Equatable {
    case jobNotFound(UUID)
    case sourceNotFound(URL)
    case destinationAlreadyExists(URL)
    case byteCountMismatch(expected: Int64, actual: Int64)
    case verificationFailed(expected: String, actual: String)
    case fsyncFailed(path: String, code: Int32)
    case ioFailed(String)
    case cancelled

    public var errorDescription: String? {
        switch self {
        case .jobNotFound(let id):
            return "Transfer job not found: \(id.uuidString)"
        case .sourceNotFound(let url):
            return "Source item does not exist: \(url.path)"
        case .destinationAlreadyExists(let url):
            return "Destination already exists: \(url.path)"
        case .byteCountMismatch(let expected, let actual):
            return "Copy byte count mismatch (expected \(expected), wrote \(actual))"
        case .verificationFailed(let expected, let actual):
            return "Checksum verification failed (expected \(expected), got \(actual))"
        case .fsyncFailed(let path, let code):
            return "fsync failed for \(path) (errno \(code))"
        case .ioFailed(let message):
            return message
        case .cancelled:
            return "Transfer was cancelled"
        }
    }
}

/// Configuration options for copy and move jobs.
public struct TransferOptions: Sendable, Equatable {
    public var conflictResolution: ConflictResolution
    public var skipMacMetadata: Bool
    public var verifyChecksum: Bool
    public var checksumAlgorithm: ChecksumAlgorithm
    public var preferredBufferSize: Int?
    /// Forces the full cross-volume verified move pipeline even when source and destination share a device.
    public var forceCrossVolumeMove: Bool

    public init(
        conflictResolution: ConflictResolution = .keepBoth,
        skipMacMetadata: Bool = true,
        verifyChecksum: Bool = false,
        checksumAlgorithm: ChecksumAlgorithm = .sha256,
        preferredBufferSize: Int? = nil,
        forceCrossVolumeMove: Bool = false
    ) {
        self.conflictResolution = conflictResolution
        self.skipMacMetadata = skipMacMetadata
        self.verifyChecksum = verifyChecksum
        self.checksumAlgorithm = checksumAlgorithm
        self.preferredBufferSize = preferredBufferSize
        self.forceCrossVolumeMove = forceCrossVolumeMove
    }
}

/// Summary returned when a transfer job completes.
public struct TransferResult: Sendable, Equatable {
    public let jobID: UUID
    public let finalURLs: [URL]
    public let skippedURLs: [URL]
    public let bytesTransferred: Int64
    public let itemsCompleted: Int
    public let state: TransferState

    public init(
        jobID: UUID,
        finalURLs: [URL],
        skippedURLs: [URL],
        bytesTransferred: Int64,
        itemsCompleted: Int,
        state: TransferState
    ) {
        self.jobID = jobID
        self.finalURLs = finalURLs
        self.skippedURLs = skippedURLs
        self.bytesTransferred = bytesTransferred
        self.itemsCompleted = itemsCompleted
        self.state = state
    }
}

/// Non-blocking transfer orchestrator providing adaptive chunked I/O, throttled progress streams,
/// cooperative pause/resume/cancel, conflict resolution, and verified cross-volume moves.
public actor TransferEngine {
    public static let minBufferSize = 1_048_576
    public static let maxBufferSize = 4_194_304
    public static let partialSuffix = "mcfiles-partial"
    private static let throttleIntervalNanos: UInt64 = 66_666_667

    private struct JobRecord {
        var snapshot: TransferJobSnapshot
        var isPaused = false
        var isCancelled = false
        var resumeContinuations: [CheckedContinuation<Void, Never>] = []
        var activePartialURLs: Set<URL> = []
        var subscribers: [UUID: AsyncStream<TransferJobSnapshot>.Continuation] = [:]
        var lastEmitNanos: UInt64 = 0
        var lastSpeedSampleNanos: UInt64 = DispatchTime.now().uptimeNanoseconds
        var lastSpeedSampleBytes: Int64 = 0
        var task: Task<TransferResult, Error>?
    }

    private enum EntryOutcome {
        case transferred(URL)
        case skipped(URL)
    }

    private var jobs: [UUID: JobRecord] = [:]

    public init() {}

    /// Computes an adaptive buffer size clamped between 1 MB and 4 MB.
    public static func adaptiveBufferSize(forFileSize bytes: Int64, preferred: Int? = nil) -> Int {
        if let preferred {
            return min(max(preferred, minBufferSize), maxBufferSize)
        }
        if bytes >= 256 * 1_048_576 {
            return maxBufferSize
        }
        if bytes >= 16 * 1_048_576 {
            return 2 * 1_048_576
        }
        return minBufferSize
    }

    /// Returns the temporary `.mcfiles-partial` URL paired with `destinationURL`.
    public static func partialURL(for destinationURL: URL) -> URL {
        destinationURL.appendingPathExtension(partialSuffix)
    }

    /// Produces a collision-free destination URL using `"file (2).ext"` numbering.
    public static func uniqueDestinationURL(for destinationURL: URL) -> URL {
        TransferIO.uniqueDestinationURL(for: destinationURL)
    }

    /// Starts a background copy job and immediately returns its `UUID` for progress/control calls.
    public func startCopy(
        sources: [URL],
        to destinationDirectory: URL,
        options: TransferOptions = TransferOptions()
    ) -> UUID {
        enqueue(operation: .copy, sources: sources, destinationDirectory: destinationDirectory, options: options)
    }

    /// Starts a background move job and immediately returns its `UUID` for progress/control calls.
    public func startMove(
        sources: [URL],
        to destinationDirectory: URL,
        options: TransferOptions = TransferOptions()
    ) -> UUID {
        enqueue(operation: .move, sources: sources, destinationDirectory: destinationDirectory, options: options)
    }

    /// Copies `sources` into `destinationDirectory` and awaits completion.
    public func copy(
        sources: [URL],
        to destinationDirectory: URL,
        options: TransferOptions = TransferOptions()
    ) async throws -> TransferResult {
        let jobID = startCopy(sources: sources, to: destinationDirectory, options: options)
        return try await wait(for: jobID)
    }

    /// Moves `sources` into `destinationDirectory` using atomic same-volume moves or verified cross-volume moves.
    public func move(
        sources: [URL],
        to destinationDirectory: URL,
        options: TransferOptions = TransferOptions()
    ) async throws -> TransferResult {
        let jobID = startMove(sources: sources, to: destinationDirectory, options: options)
        return try await wait(for: jobID)
    }

    /// Awaits the result of an already-started transfer job.
    public func wait(for jobID: UUID) async throws -> TransferResult {
        guard let task = jobs[jobID]?.task else {
            throw TransferError.jobNotFound(jobID)
        }
        return try await task.value
    }

    /// Returns a throttled (<= 15 Hz) stream of snapshots for `jobID`.
    public func progressStream(for jobID: UUID) -> AsyncStream<TransferJobSnapshot> {
        AsyncStream { continuation in
            guard var job = jobs[jobID] else {
                continuation.finish()
                return
            }
            let subscriberID = UUID()
            continuation.yield(job.snapshot)
            if TransferIO.isTerminal(job.snapshot.state) {
                continuation.finish()
                return
            }
            job.subscribers[subscriberID] = continuation
            jobs[jobID] = job
            continuation.onTermination = { [weak self] _ in
                Task {
                    await self?.removeSubscriber(subscriberID, from: jobID)
                }
            }
        }
    }

    /// Returns the latest snapshot for `jobID`, if present.
    public func snapshot(for jobID: UUID) -> TransferJobSnapshot? {
        jobs[jobID]?.snapshot
    }

    /// Returns snapshots for all tracked jobs.
    public func allSnapshots() -> [TransferJobSnapshot] {
        jobs.values.map(\.snapshot)
    }

    /// Cooperatively pauses an active job at its next chunk boundary.
    public func pause(jobID: UUID) {
        guard var job = jobs[jobID], !job.isCancelled, !TransferIO.isTerminal(job.snapshot.state) else { return }
        job.isPaused = true
        job.snapshot = TransferIO.copySnapshot(job.snapshot, state: .paused, speedBytesPerSecond: 0)
        jobs[jobID] = job
        emit(jobID: jobID, force: true)
    }

    /// Resumes a paused job immediately.
    public func resume(jobID: UUID) {
        guard var job = jobs[jobID], job.isPaused, !job.isCancelled else { return }
        job.isPaused = false
        let continuations = job.resumeContinuations
        job.resumeContinuations.removeAll()
        job.snapshot = TransferIO.copySnapshot(job.snapshot, state: .running)
        jobs[jobID] = job
        for continuation in continuations {
            continuation.resume()
        }
        emit(jobID: jobID, force: true)
    }

    /// Cancels a job, wakes paused waiters, and deletes any in-flight `.mcfiles-partial` files.
    public func cancel(jobID: UUID) {
        guard var job = jobs[jobID], !TransferIO.isTerminal(job.snapshot.state) else { return }
        job.isCancelled = true
        job.isPaused = false
        let continuations = job.resumeContinuations
        job.resumeContinuations.removeAll()
        let partials = job.activePartialURLs
        job.activePartialURLs.removeAll()
        job.snapshot = TransferIO.copySnapshot(job.snapshot, state: .cancelled, speedBytesPerSecond: 0)
        job.task?.cancel()
        jobs[jobID] = job

        for continuation in continuations {
            continuation.resume()
        }
        TransferIO.cleanupPartialFiles(partials)
        emit(jobID: jobID, force: true)
        finishSubscribers(for: jobID)
    }

    private func enqueue(
        operation: TransferOperation,
        sources: [URL],
        destinationDirectory: URL,
        options: TransferOptions
    ) -> UUID {
        let jobID = UUID()
        let snapshot = TransferJobSnapshot(
            id: jobID,
            operation: operation,
            title: TransferIO.buildJobTitle(operation: operation, sources: sources),
            state: .queued,
            bytesCompleted: 0,
            bytesTotal: TransferIO.estimateTotalBytes(for: sources, skipMacMetadata: options.skipMacMetadata),
            itemsCompleted: 0,
            itemsTotal: sources.count,
            speedBytesPerSecond: 0,
            skipMacMetadata: options.skipMacMetadata,
            verifyChecksum: options.verifyChecksum
        )
        var record = JobRecord(snapshot: snapshot)
        let task = Task.detached(priority: .userInitiated) { [weak self] in
            guard let self else {
                throw TransferError.cancelled
            }
            return try await self.runJob(
                jobID: jobID,
                operation: operation,
                sources: sources,
                destinationDirectory: destinationDirectory,
                options: options
            )
        }
        record.task = task
        jobs[jobID] = record
        return jobID
    }

    private func runJob(
        jobID: UUID,
        operation: TransferOperation,
        sources: [URL],
        destinationDirectory: URL,
        options: TransferOptions
    ) async throws -> TransferResult {
        updateState(jobID: jobID, state: .running)
        do {
            try FileManager().createDirectory(
                at: destinationDirectory,
                withIntermediateDirectories: true,
                attributes: nil
            )
            var finalURLs: [URL] = []
            var skippedURLs: [URL] = []
            var bytesCompleted: Int64 = 0
            var itemsCompleted = 0

            for source in sources {
                try await checkpoint(jobID: jobID)
                let outcome = try await transferSingleEntry(
                    jobID: jobID,
                    operation: operation,
                    source: source,
                    destinationDirectory: destinationDirectory,
                    options: options,
                    runningBytes: &bytesCompleted
                )
                switch outcome {
                case .transferred(let url):
                    finalURLs.append(url)
                case .skipped(let url):
                    skippedURLs.append(url)
                }
                itemsCompleted += 1
                recordItemCompleted(jobID: jobID, itemsCompleted: itemsCompleted, bytesCompleted: bytesCompleted)
            }

            finalizeJob(jobID: jobID, bytesCompleted: bytesCompleted, itemsCompleted: itemsCompleted)
            return TransferResult(
                jobID: jobID,
                finalURLs: finalURLs,
                skippedURLs: skippedURLs,
                bytesTransferred: bytesCompleted,
                itemsCompleted: itemsCompleted,
                state: .completed
            )
        } catch is CancellationError {
            handleJobFailure(jobID: jobID, state: .cancelled, errorMessage: nil)
            throw TransferError.cancelled
        } catch TransferError.cancelled {
            handleJobFailure(jobID: jobID, state: .cancelled, errorMessage: nil)
            throw TransferError.cancelled
        } catch {
            handleJobFailure(jobID: jobID, state: .failed, errorMessage: error.localizedDescription)
            throw error
        }
    }

    private func transferSingleEntry(
        jobID: UUID,
        operation: TransferOperation,
        source: URL,
        destinationDirectory: URL,
        options: TransferOptions,
        runningBytes: inout Int64
    ) async throws -> EntryOutcome {
        let fileManager = FileManager()
        guard fileManager.fileExists(atPath: source.path) else {
            throw TransferError.sourceNotFound(source)
        }
        let name = source.lastPathComponent
        if options.skipMacMetadata && WindowsFilenameSanitizer.isMacMetadataFile(named: name) {
            return .skipped(source)
        }
        let requestedDestination = destinationDirectory.appendingPathComponent(name)
        guard let targetURL = TransferIO.resolveConflict(
            source: source,
            destination: requestedDestination,
            policy: options.conflictResolution,
            fileManager: fileManager
        ) else {
            return .skipped(requestedDestination)
        }

        var isDir: ObjCBool = false
        fileManager.fileExists(atPath: source.path, isDirectory: &isDir)
        if isDir.boolValue {
            try await transferDirectory(
                jobID: jobID,
                operation: operation,
                sourceDir: source,
                destinationDir: targetURL,
                options: options,
                runningBytes: &runningBytes
            )
            return .transferred(targetURL)
        }

        if operation == .move && TransferIO.canUseAtomicSameVolumeMove(
            source: source,
            destinationParent: destinationDirectory,
            options: options
        ) {
            try TransferIO.performSameVolumeMove(source: source, destination: targetURL, fileManager: fileManager)
            runningBytes += TransferIO.fileSize(at: targetURL)
            recordProgress(jobID: jobID, bytesCompleted: runningBytes)
            return .transferred(targetURL)
        }

        try await transferFileSafely(
            jobID: jobID,
            source: source,
            destination: targetURL,
            deleteSourceAfterVerify: operation == .move,
            options: options,
            runningBytes: &runningBytes
        )
        return .transferred(targetURL)
    }

    private func transferDirectory(
        jobID: UUID,
        operation: TransferOperation,
        sourceDir: URL,
        destinationDir: URL,
        options: TransferOptions,
        runningBytes: inout Int64
    ) async throws {
        let fileManager = FileManager()
        if operation == .move && TransferIO.canUseAtomicSameVolumeMove(
            source: sourceDir,
            destinationParent: destinationDir.deletingLastPathComponent(),
            options: options
        ) {
            try TransferIO.performSameVolumeMove(
                source: sourceDir,
                destination: destinationDir,
                fileManager: fileManager
            )
            return
        }

        try fileManager.createDirectory(at: destinationDir, withIntermediateDirectories: true, attributes: nil)
        let children = try fileManager.contentsOfDirectory(
            at: sourceDir,
            includingPropertiesForKeys: nil,
            options: []
        )
        for child in children {
            try await checkpoint(jobID: jobID)
            _ = try await transferSingleEntry(
                jobID: jobID,
                operation: operation,
                source: child,
                destinationDirectory: destinationDir,
                options: options,
                runningBytes: &runningBytes
            )
        }

        if operation == .move {
            let remaining = (try? fileManager.contentsOfDirectory(atPath: sourceDir.path)) ?? []
            if remaining.isEmpty {
                try? fileManager.removeItem(at: sourceDir)
            }
        }
    }

    /// Executes copy-to-`.mcfiles-partial` → `fsync` → byte-count check → optional checksum verify
    /// → atomic rename → optional source unlink (strict cross-volume move safety invariant).
    private func transferFileSafely(
        jobID: UUID,
        source: URL,
        destination: URL,
        deleteSourceAfterVerify: Bool,
        options: TransferOptions,
        runningBytes: inout Int64
    ) async throws {
        let fileManager = FileManager()
        let expectedSize = TransferIO.fileSize(at: source)
        let partial = Self.partialURL(for: destination)
        let bufferSize = Self.adaptiveBufferSize(forFileSize: expectedSize, preferred: options.preferredBufferSize)

        registerPartial(partial, for: jobID)
        defer { unregisterPartial(partial, for: jobID) }

        do {
            try? fileManager.removeItem(at: partial)
            let sourceDigest = try await TransferIO.streamCopyWithFsync(
                source: source,
                partial: partial,
                bufferSize: bufferSize,
                algorithm: options.verifyChecksum ? options.checksumAlgorithm : nil,
                initialBytes: runningBytes,
                onCheckpoint: { [self] in try await self.checkpoint(jobID: jobID) },
                onProgress: { [self] completed in await self.recordProgress(jobID: jobID, bytesCompleted: completed) }
            )
            runningBytes += expectedSize

            let writtenSize = TransferIO.fileSize(at: partial)
            guard writtenSize == expectedSize else {
                throw TransferError.byteCountMismatch(expected: expectedSize, actual: writtenSize)
            }

            if let expectedDigest = sourceDigest {
                updateState(jobID: jobID, state: .verifying)
                let actualDigest = try await ChecksumService.digest(
                    ofFileAt: partial,
                    algorithm: options.checksumAlgorithm,
                    chunkSize: bufferSize
                )
                guard actualDigest == expectedDigest else {
                    throw TransferError.verificationFailed(expected: expectedDigest, actual: actualDigest)
                }
                updateState(jobID: jobID, state: .running)
            }

            try TransferIO.atomicRename(from: partial, to: destination)

            // Cross-volume Move Safety Invariant: delete source ONLY after 100% verified rename!
            if deleteSourceAfterVerify {
                try fileManager.removeItem(at: source)
            }
        } catch {
            try? fileManager.removeItem(at: partial)
            throw error
        }
    }

    private func checkpoint(jobID: UUID) async throws {
        if Task.isCancelled || jobs[jobID]?.isCancelled == true {
            throw TransferError.cancelled
        }
        while let job = jobs[jobID], job.isPaused && !job.isCancelled {
            await withCheckedContinuation { continuation in
                jobs[jobID]?.resumeContinuations.append(continuation)
            }
            if Task.isCancelled || jobs[jobID]?.isCancelled == true {
                throw TransferError.cancelled
            }
        }
    }

    private func registerPartial(_ url: URL, for jobID: UUID) {
        jobs[jobID]?.activePartialURLs.insert(url)
    }

    private func unregisterPartial(_ url: URL, for jobID: UUID) {
        jobs[jobID]?.activePartialURLs.remove(url)
    }

    private func updateState(jobID: UUID, state: TransferState) {
        guard var job = jobs[jobID], !TransferIO.isTerminal(job.snapshot.state) else { return }
        job.snapshot = TransferIO.copySnapshot(job.snapshot, state: state)
        jobs[jobID] = job
        emit(jobID: jobID, force: true)
    }

    private func recordProgress(jobID: UUID, bytesCompleted: Int64) {
        guard var job = jobs[jobID], !TransferIO.isTerminal(job.snapshot.state) else { return }
        let now = DispatchTime.now().uptimeNanoseconds
        let elapsedSeconds = Double(now &- job.lastSpeedSampleNanos) / 1_000_000_000.0
        var speed = job.snapshot.speedBytesPerSecond
        if elapsedSeconds >= 0.25 {
            let deltaBytes = bytesCompleted - job.lastSpeedSampleBytes
            speed = elapsedSeconds > 0 ? max(0, Double(deltaBytes) / elapsedSeconds) : 0
            job.lastSpeedSampleNanos = now
            job.lastSpeedSampleBytes = bytesCompleted
        }
        job.snapshot = TransferIO.copySnapshot(
            job.snapshot,
            bytesCompleted: bytesCompleted,
            speedBytesPerSecond: speed
        )
        jobs[jobID] = job
        emit(jobID: jobID, force: false)
    }

    private func recordItemCompleted(jobID: UUID, itemsCompleted: Int, bytesCompleted: Int64) {
        guard var job = jobs[jobID], !TransferIO.isTerminal(job.snapshot.state) else { return }
        job.snapshot = TransferIO.copySnapshot(
            job.snapshot,
            bytesCompleted: bytesCompleted,
            itemsCompleted: itemsCompleted
        )
        jobs[jobID] = job
        emit(jobID: jobID, force: true)
    }

    private func finalizeJob(jobID: UUID, bytesCompleted: Int64, itemsCompleted: Int) {
        guard var job = jobs[jobID] else { return }
        let partials = job.activePartialURLs
        job.activePartialURLs.removeAll()
        job.snapshot = TransferIO.copySnapshot(
            job.snapshot,
            state: .completed,
            bytesCompleted: bytesCompleted,
            itemsCompleted: itemsCompleted,
            speedBytesPerSecond: 0
        )
        jobs[jobID] = job
        TransferIO.cleanupPartialFiles(partials)
        emit(jobID: jobID, force: true)
        finishSubscribers(for: jobID)
    }

    private func handleJobFailure(jobID: UUID, state: TransferState, errorMessage: String?) {
        guard var job = jobs[jobID] else { return }
        let partials = job.activePartialURLs
        job.activePartialURLs.removeAll()
        if !TransferIO.isTerminal(job.snapshot.state) {
            job.snapshot = TransferIO.copySnapshot(
                job.snapshot,
                state: state,
                speedBytesPerSecond: 0,
                errorMessage: errorMessage
            )
            jobs[jobID] = job
            emit(jobID: jobID, force: true)
        }
        TransferIO.cleanupPartialFiles(partials)
        finishSubscribers(for: jobID)
    }

    private func emit(jobID: UUID, force: Bool) {
        guard var job = jobs[jobID] else { return }
        let now = DispatchTime.now().uptimeNanoseconds
        if !force && now &- job.lastEmitNanos < Self.throttleIntervalNanos {
            return
        }
        job.lastEmitNanos = now
        jobs[jobID] = job
        let snapshot = job.snapshot
        for continuation in job.subscribers.values {
            continuation.yield(snapshot)
        }
    }

    private func finishSubscribers(for jobID: UUID) {
        guard var job = jobs[jobID] else { return }
        let subscribers = job.subscribers.values
        job.subscribers.removeAll()
        jobs[jobID] = job
        for continuation in subscribers {
            continuation.finish()
        }
    }

    private func removeSubscriber(_ subscriberID: UUID, from jobID: UUID) {
        jobs[jobID]?.subscribers.removeValue(forKey: subscriberID)
    }
}

private enum TransferIO {
    static func uniqueDestinationURL(for destinationURL: URL) -> URL {
        let fileManager = FileManager()
        guard fileManager.fileExists(atPath: destinationURL.path) else {
            return destinationURL
        }
        let parent = destinationURL.deletingLastPathComponent()
        let name = destinationURL.lastPathComponent
        let ext = destinationURL.pathExtension
        let stem = ext.isEmpty ? name : destinationURL.deletingPathExtension().lastPathComponent

        var counter = 2
        while true {
            let candidateName = ext.isEmpty ? "\(stem) (\(counter))" : "\(stem) (\(counter)).\(ext)"
            let candidate = parent.appendingPathComponent(candidateName)
            if !fileManager.fileExists(atPath: candidate.path) {
                return candidate
            }
            counter += 1
        }
    }

    static func streamCopyWithFsync(
        source: URL,
        partial: URL,
        bufferSize: Int,
        algorithm: ChecksumAlgorithm?,
        initialBytes: Int64,
        onCheckpoint: @Sendable () async throws -> Void,
        onProgress: @Sendable (Int64) async -> Void
    ) async throws -> String? {
        let fileManager = FileManager()
        guard fileManager.createFile(atPath: partial.path, contents: nil, attributes: nil) else {
            throw TransferError.ioFailed("Could not create partial file: \(partial.path)")
        }
        let reader = try FileHandle(forReadingFrom: source)
        defer { try? reader.close() }
        let writer = try FileHandle(forWritingTo: partial)
        defer { try? writer.close() }

        var hasher = try algorithm.map { try StreamingHasher(algorithm: $0) }
        var writtenTotal = initialBytes

        while true {
            try await onCheckpoint()
            guard let chunk = try reader.read(upToCount: bufferSize), !chunk.isEmpty else {
                break
            }
            try writer.write(contentsOf: chunk)
            hasher?.update(with: chunk)
            writtenTotal += Int64(chunk.count)
            await onProgress(writtenTotal)
        }

        try syncFileDescriptor(writer.fileDescriptor, path: partial.path)
        return hasher?.finalizeHex()
    }

    static func syncFileDescriptor(_ fd: Int32, path: String) throws {
        #if canImport(Darwin)
        guard Darwin.fsync(fd) == 0 else {
            throw TransferError.fsyncFailed(path: path, code: Darwin.errno)
        }
        #elseif canImport(Glibc)
        guard Glibc.fsync(fd) == 0 else {
            throw TransferError.fsyncFailed(path: path, code: Glibc.errno)
        }
        #endif
    }

    static func atomicRename(from partial: URL, to destination: URL) throws {
        #if canImport(Darwin)
        let status = partial.path.withCString { src in
            destination.path.withCString { dst in
                Darwin.rename(src, dst)
            }
        }
        guard status == 0 else {
            throw TransferError.ioFailed("Atomic rename failed (errno \(Darwin.errno)): \(destination.path)")
        }
        #elseif canImport(Glibc)
        let status = partial.path.withCString { src in
            destination.path.withCString { dst in
                Glibc.rename(src, dst)
            }
        }
        guard status == 0 else {
            throw TransferError.ioFailed("Atomic rename failed (errno \(Glibc.errno)): \(destination.path)")
        }
        #else
        let fileManager = FileManager()
        if fileManager.fileExists(atPath: destination.path) {
            try fileManager.removeItem(at: destination)
        }
        try fileManager.moveItem(at: partial, to: destination)
        #endif
    }

    static func canUseAtomicSameVolumeMove(
        source: URL,
        destinationParent: URL,
        options: TransferOptions
    ) -> Bool {
        if options.forceCrossVolumeMove || options.verifyChecksum {
            return false
        }
        guard let srcNode = LocalFileSystemProvider.fileNodeID(at: source),
              let dstNode = LocalFileSystemProvider.fileNodeID(at: destinationParent) else {
            return false
        }
        return srcNode.device == dstNode.device
    }

    static func performSameVolumeMove(
        source: URL,
        destination: URL,
        fileManager: FileManager
    ) throws {
        if fileManager.fileExists(atPath: destination.path) {
            try fileManager.removeItem(at: destination)
        }
        try fileManager.moveItem(at: source, to: destination)
    }

    static func resolveConflict(
        source: URL,
        destination: URL,
        policy: ConflictResolution,
        fileManager: FileManager
    ) -> URL? {
        guard fileManager.fileExists(atPath: destination.path) else {
            return destination
        }
        switch policy {
        case .replace:
            return destination
        case .skip:
            return nil
        case .keepBoth:
            return uniqueDestinationURL(for: destination)
        case .replaceIfNewer:
            let srcDate = (try? source.resourceValues(forKeys: [.contentModificationDateKey]))?.contentModificationDate
            let dstDate = (try? destination.resourceValues(
                forKeys: [.contentModificationDateKey]
            ))?.contentModificationDate
            guard let srcDate, let dstDate else {
                return destination
            }
            return srcDate > dstDate ? destination : nil
        }
    }

    static func cleanupPartialFiles(_ urls: Set<URL>) {
        let fileManager = FileManager()
        for url in urls where url.pathExtension == TransferEngine.partialSuffix {
            try? fileManager.removeItem(at: url)
        }
    }

    static func fileSize(at url: URL) -> Int64 {
        let attrs = try? FileManager().attributesOfItem(atPath: url.path)
        return (attrs?[.size] as? NSNumber)?.int64Value ?? 0
    }

    static func estimateTotalBytes(for sources: [URL], skipMacMetadata: Bool) -> Int64 {
        let fileManager = FileManager()
        var total: Int64 = 0
        for source in sources {
            if skipMacMetadata && WindowsFilenameSanitizer.isMacMetadataFile(named: source.lastPathComponent) {
                continue
            }
            var isDir: ObjCBool = false
            guard fileManager.fileExists(atPath: source.path, isDirectory: &isDir) else { continue }
            if !isDir.boolValue {
                total += fileSize(at: source)
                continue
            }
            guard let enumerator = fileManager.enumerator(at: source, includingPropertiesForKeys: nil) else {
                continue
            }
            while let entry = enumerator.nextObject() as? URL {
                if skipMacMetadata && WindowsFilenameSanitizer.isMacMetadataFile(named: entry.lastPathComponent) {
                    continue
                }
                total += fileSize(at: entry)
            }
        }
        return total
    }

    static func buildJobTitle(operation: TransferOperation, sources: [URL]) -> String {
        let verb = operation == .move ? "Moving" : "Copying"
        if sources.count == 1, let first = sources.first {
            return "\(verb) \(first.lastPathComponent)"
        }
        return "\(verb) \(sources.count) items"
    }

    static func isTerminal(_ state: TransferState) -> Bool {
        state == .completed || state == .failed || state == .cancelled
    }

    static func copySnapshot(
        _ base: TransferJobSnapshot,
        state: TransferState? = nil,
        bytesCompleted: Int64? = nil,
        itemsCompleted: Int? = nil,
        speedBytesPerSecond: Double? = nil,
        errorMessage: String? = nil
    ) -> TransferJobSnapshot {
        TransferJobSnapshot(
            id: base.id,
            operation: base.operation,
            title: base.title,
            state: state ?? base.state,
            bytesCompleted: bytesCompleted ?? base.bytesCompleted,
            bytesTotal: base.bytesTotal,
            itemsCompleted: itemsCompleted ?? base.itemsCompleted,
            itemsTotal: base.itemsTotal,
            speedBytesPerSecond: speedBytesPerSecond ?? base.speedBytesPerSecond,
            skipMacMetadata: base.skipMacMetadata,
            verifyChecksum: base.verifyChecksum,
            errorMessage: errorMessage ?? base.errorMessage
        )
    }
}
