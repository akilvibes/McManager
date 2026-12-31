// SPDX-License-Identifier: MIT
#if os(macOS)
import CoreServices
#endif
#if canImport(Darwin)
import Darwin
#elseif canImport(Glibc)
import Glibc
#endif
import Foundation
import McFilesCore

/// Cross-platform `(device, inode)` identity used to guard against symlink and hardlink loops.
public struct FileNodeID: Hashable, Sendable {
    public let device: UInt64
    public let inode: UInt64

    public init(device: UInt64, inode: UInt64) {
        self.device = device
        self.inode = inode
    }
}

/// Errors emitted by `LocalFileSystemProvider`.
public enum LocalFileSystemError: LocalizedError, Sendable, Equatable {
    case notFound(URL)
    case notADirectory(URL)
    case alreadyExists(URL)
    case invalidName(String)
    case trashUnsupported(URL)
    case operationFailed(String)

    public var errorDescription: String? {
        switch self {
        case .notFound(let url):
            return "Item does not exist: \(url.path)"
        case .notADirectory(let url):
            return "Path is not a directory: \(url.path)"
        case .alreadyExists(let url):
            return "An item already exists at: \(url.path)"
        case .invalidName(let name):
            return "Invalid filename: \(name)"
        case .trashUnsupported(let url):
            return "Moving items to Trash is not supported on this platform: \(url.path)"
        case .operationFailed(let message):
            return message
        }
    }
}

/// Streaming local disk `FileSystemProvider` backed by `FileManager` and POSIX `lstat`.
public struct LocalFileSystemProvider: FileSystemProvider {
    public let scheme: String = "file"
    public let batchSize: Int

    public var capabilities: FileSystemCapabilities {
        #if os(macOS) || os(iOS)
        return [.read, .write, .trash, .watch, .atomicRename, .byteRangeRead]
        #else
        return [.read, .write, .atomicRename, .byteRangeRead]
        #endif
    }

    public init(batchSize: Int = 250) {
        self.batchSize = max(1, batchSize)
    }

    public func listDirectory(
        at url: URL,
        includeHidden: Bool
    ) -> AsyncThrowingStream<[FileItem], Error> {
        let configuredBatchSize = batchSize
        return AsyncThrowingStream { continuation in
            let task = Task.detached(priority: .userInitiated) {
                do {
                    try Self.streamEntries(
                        at: url,
                        includeHidden: includeHidden,
                        batchSize: configuredBatchSize,
                        yield: { batch in continuation.yield(batch) }
                    )
                    continuation.finish()
                } catch is CancellationError {
                    continuation.finish()
                } catch {
                    continuation.finish(throwing: error)
                }
            }
            continuation.onTermination = { _ in
                task.cancel()
            }
        }
    }

    public func stat(at url: URL) async throws -> FileItem {
        let fileManager = FileManager()
        guard Self.entryExists(at: url, fileManager: fileManager) else {
            throw LocalFileSystemError.notFound(url)
        }
        return Self.makeFileItem(at: url, fileManager: fileManager)
    }

    public func createDirectory(at url: URL) async throws {
        let fileManager = FileManager()
        try fileManager.createDirectory(at: url, withIntermediateDirectories: true, attributes: nil)
    }

    public func createFile(at url: URL, contents: Data?) async throws {
        let fileManager = FileManager()
        if Self.entryExists(at: url, fileManager: fileManager) {
            throw LocalFileSystemError.alreadyExists(url)
        }
        let payload = contents ?? Data()
        try payload.write(to: url, options: .atomic)
    }

    public func rename(at url: URL, to newName: String) async throws -> URL {
        guard Self.isValidSingleName(newName) else {
            throw LocalFileSystemError.invalidName(newName)
        }
        let fileManager = FileManager()
        guard Self.entryExists(at: url, fileManager: fileManager) else {
            throw LocalFileSystemError.notFound(url)
        }
        let destination = url.deletingLastPathComponent().appendingPathComponent(newName)
        let sourcePath = url.standardizedFileURL.path
        let destPath = destination.standardizedFileURL.path
        if sourcePath == destPath {
            return destination
        }
        let isCaseOnlyRename = sourcePath.lowercased() == destPath.lowercased()
        if !isCaseOnlyRename && Self.entryExists(at: destination, fileManager: fileManager) {
            throw LocalFileSystemError.alreadyExists(destination)
        }
        try fileManager.moveItem(at: url, to: destination)
        return destination
    }

    public func remove(at url: URL, moveToTrash: Bool) async throws {
        let fileManager = FileManager()
        guard Self.entryExists(at: url, fileManager: fileManager) else {
            throw LocalFileSystemError.notFound(url)
        }
        if moveToTrash {
            #if os(macOS) || os(iOS)
            try fileManager.trashItem(at: url, resultingItemURL: nil)
            #else
            throw LocalFileSystemError.trashUnsupported(url)
            #endif
        } else {
            try fileManager.removeItem(at: url)
        }
    }

    public func watchDirectory(at url: URL) -> AsyncStream<DirectoryChangeEvent> {
        #if os(macOS)
        return FSEventWatcher.makeStream(for: url)
        #elseif os(iOS)
        return DispatchSourceWatcher.makeStream(for: url)
        #else
        return AsyncStream { continuation in
            continuation.finish()
        }
        #endif
    }

    /// Recursively computes total logical byte size under `url`, guarding against symlink loops
    /// and duplicate hardlinks via `(device, inode)` tracking.
    public func calculateDirectorySize(at url: URL) async throws -> Int64 {
        let fileManager = FileManager()
        guard let rootStat = Self.lstatInfo(at: url) else {
            throw LocalFileSystemError.notFound(url)
        }
        if rootStat.isRegularFile {
            return rootStat.sizeBytes
        }
        guard rootStat.isDirectory else {
            return 0
        }

        var visited: Set<FileNodeID> = [rootStat.nodeID]
        var pending: [URL] = [url]
        var totalBytes: Int64 = 0

        while let directory = pending.popLast() {
            try Task.checkCancellation()
            let children = try fileManager.contentsOfDirectory(
                at: directory,
                includingPropertiesForKeys: nil,
                options: []
            )
            for child in children {
                try Task.checkCancellation()
                guard let info = Self.lstatInfo(at: child) else { continue }
                if info.isSymlink { continue }
                guard visited.insert(info.nodeID).inserted else { continue }
                if info.isDirectory {
                    pending.append(child)
                } else if info.isRegularFile {
                    totalBytes += info.sizeBytes
                }
            }
        }
        return totalBytes
    }

    /// Reads `(device, inode)` without following symlinks.
    public static func fileNodeID(at url: URL) -> FileNodeID? {
        lstatInfo(at: url)?.nodeID
    }

    /// Reads POSIX permission bits (`0o0000...0o7777`) without following symlinks.
    public static func posixPermissions(at url: URL) -> Int? {
        lstatInfo(at: url)?.permissions
    }

    /// Builds a `FileItem` using POSIX `lstat` plus Foundation resource metadata.
    public static func makeFileItem(at url: URL, fileManager: FileManager = FileManager()) -> FileItem {
        let info = lstatInfo(at: url)
        let values = try? url.resourceValues(forKeys: resourceKeys)
        let name = url.lastPathComponent
        let kind = resolveKind(info: info, values: values)
        let sizeBytes: Int64 = kind == .directory ? 0 : (info?.sizeBytes ?? Int64(values?.fileSize ?? 0))
        let allocated = resolveAllocatedSize(kind: kind, sizeBytes: sizeBytes, values: values)
        let isHidden = values?.isHidden ?? name.hasPrefix(".")
        let isWritable = values?.isWritable ?? fileManager.isWritableFile(atPath: url.path)
        let tags = extractTags(from: values)
        let typeDescription = extractTypeDescription(kind: kind, url: url, values: values)

        return FileItem(
            url: url,
            name: name,
            displayName: name,
            kind: kind,
            sizeBytes: sizeBytes,
            allocatedSizeBytes: allocated,
            createdAt: values?.creationDate,
            modifiedAt: values?.contentModificationDate,
            typeDescription: typeDescription,
            isHidden: isHidden,
            isReadOnly: !isWritable,
            isWritable: isWritable,
            posixPermissions: info?.permissions,
            tags: tags
        )
    }

    private static var resourceKeys: Set<URLResourceKey> {
        var keys: Set<URLResourceKey> = [
            .creationDateKey,
            .contentModificationDateKey,
            .fileSizeKey,
            .isHiddenKey,
            .isWritableKey
        ]
        #if os(macOS) || os(iOS)
        keys.insert(.fileAllocatedSizeKey)
        keys.insert(.totalFileAllocatedSizeKey)
        keys.insert(.isPackageKey)
        keys.insert(.isAliasFileKey)
        keys.insert(.localizedTypeDescriptionKey)
        #endif
        #if os(macOS)
        keys.insert(.tagNamesKey)
        #endif
        return keys
    }

    private static func streamEntries(
        at url: URL,
        includeHidden: Bool,
        batchSize: Int,
        yield: ([FileItem]) -> Void
    ) throws {
        let fileManager = FileManager()
        guard let rootInfo = lstatInfo(at: url) else {
            throw LocalFileSystemError.notFound(url)
        }
        guard rootInfo.isDirectory || isDirectoryFollowingSymlink(at: url, fileManager: fileManager) else {
            throw LocalFileSystemError.notADirectory(url)
        }
        var options: FileManager.DirectoryEnumerationOptions = [.skipsSubdirectoryDescendants]
        if !includeHidden {
            options.insert(.skipsHiddenFiles)
        }
        guard let enumerator = fileManager.enumerator(
            at: url,
            includingPropertiesForKeys: Array(resourceKeys),
            options: options
        ) else {
            throw LocalFileSystemError.operationFailed("Could not enumerate directory: \(url.path)")
        }

        var batch: [FileItem] = []
        batch.reserveCapacity(batchSize)

        while let entry = enumerator.nextObject() as? URL {
            try Task.checkCancellation()
            let item = makeFileItem(at: entry, fileManager: fileManager)
            if !includeHidden && (item.isHidden || item.name.hasPrefix(".")) {
                continue
            }
            batch.append(item)
            if batch.count >= batchSize {
                yield(batch)
                batch.removeAll(keepingCapacity: true)
            }
        }
        if !batch.isEmpty {
            yield(batch)
        }
    }

    private static func isValidSingleName(_ name: String) -> Bool {
        guard !name.isEmpty, name != ".", name != ".." else { return false }
        return !name.contains("/") && !name.contains("\0")
    }

    private static func entryExists(at url: URL, fileManager: FileManager) -> Bool {
        lstatInfo(at: url) != nil || fileManager.fileExists(atPath: url.path)
    }

    private static func isDirectoryFollowingSymlink(at url: URL, fileManager: FileManager) -> Bool {
        var isDir: ObjCBool = false
        let exists = fileManager.fileExists(atPath: url.path, isDirectory: &isDir)
        return exists && isDir.boolValue
    }

    private static func resolveKind(info: StatMetadata?, values: URLResourceValues?) -> FileKind {
        if info?.isSymlink == true {
            return .symlink
        }
        #if os(macOS) || os(iOS)
        if values?.isAliasFile == true {
            return .alias
        }
        if values?.isPackage == true {
            return .package
        }
        #endif
        if info?.isDirectory == true {
            return .directory
        }
        return .file
    }

    private static func resolveAllocatedSize(
        kind: FileKind,
        sizeBytes: Int64,
        values: URLResourceValues?
    ) -> Int64 {
        guard kind != .directory else { return 0 }
        #if os(macOS) || os(iOS)
        let allocated = values?.totalFileAllocatedSize ?? values?.fileAllocatedSize
        return allocated.map(Int64.init) ?? sizeBytes
        #else
        return sizeBytes
        #endif
    }

    private static func extractTags(from values: URLResourceValues?) -> [String] {
        #if os(macOS)
        return values?.tagNames ?? []
        #else
        return []
        #endif
    }

    private static func extractTypeDescription(
        kind: FileKind,
        url: URL,
        values: URLResourceValues?
    ) -> String {
        #if os(macOS) || os(iOS)
        if let localized = values?.localizedTypeDescription, !localized.isEmpty {
            return localized
        }
        #endif
        switch kind {
        case .directory: return "Folder"
        case .symlink: return "Symbolic Link"
        case .package: return "Package"
        case .alias: return "Alias"
        case .file:
            let ext = url.pathExtension.uppercased()
            return ext.isEmpty ? "Document" : "\(ext) File"
        }
    }

    private static func lstatInfo(at url: URL) -> StatMetadata? {
        #if canImport(Darwin)
        var raw = Darwin.stat()
        guard url.path.withCString({ lstat($0, &raw) }) == 0 else {
            return nil
        }
        let fileType = raw.st_mode & S_IFMT
        let device = UInt64(truncatingIfNeeded: raw.st_dev)
        let inode = UInt64(truncatingIfNeeded: raw.st_ino)
        return StatMetadata(
            nodeID: FileNodeID(device: device, inode: inode),
            sizeBytes: Int64(raw.st_size),
            permissions: Int(raw.st_mode & 0o7777),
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
        return StatMetadata(
            nodeID: FileNodeID(device: device, inode: inode),
            sizeBytes: Int64(raw.st_size),
            permissions: Int(raw.st_mode & 0o7777),
            isDirectory: fileType == S_IFDIR,
            isRegularFile: fileType == S_IFREG,
            isSymlink: fileType == S_IFLNK
        )
        #else
        return nil
        #endif
    }
}

private struct StatMetadata: Sendable {
    let nodeID: FileNodeID
    let sizeBytes: Int64
    let permissions: Int
    let isDirectory: Bool
    let isRegularFile: Bool
    let isSymlink: Bool
}

#if os(macOS)
private final class FSEventContext: @unchecked Sendable {
    let continuation: AsyncStream<DirectoryChangeEvent>.Continuation
    let watchedURL: URL

    init(continuation: AsyncStream<DirectoryChangeEvent>.Continuation, watchedURL: URL) {
        self.continuation = continuation
        self.watchedURL = watchedURL
    }
}

private final class FSEventWatcher: @unchecked Sendable {
    private let queue = DispatchQueue(label: "org.mcfiles.fsevents", qos: .utility)
    private var streamRef: FSEventStreamRef?

    static func makeStream(for url: URL) -> AsyncStream<DirectoryChangeEvent> {
        AsyncStream { continuation in
            let watcher = FSEventWatcher()
            guard watcher.start(url: url, continuation: continuation) else {
                DispatchSourceWatcher.attach(to: url, continuation: continuation)
                return
            }
            continuation.onTermination = { _ in
                watcher.stop()
            }
        }
    }

    private func start(
        url: URL,
        continuation: AsyncStream<DirectoryChangeEvent>.Continuation
    ) -> Bool {
        let context = FSEventContext(continuation: continuation, watchedURL: url)
        var streamContext = FSEventStreamContext(
            version: 0,
            info: Unmanaged.passRetained(context).toOpaque(),
            retain: nil,
            release: { info in
                guard let info else { return }
                Unmanaged<FSEventContext>.fromOpaque(info).release()
            },
            copyDescription: nil
        )
        let flags = FSEventStreamCreateFlags(
            kFSEventStreamCreateFlagUseCFTypes
                | kFSEventStreamCreateFlagFileEvents
                | kFSEventStreamCreateFlagNoDefer
        )
        let paths = [url.path] as CFArray
        guard let stream = FSEventStreamCreate(
            nil,
            Self.eventCallback,
            &streamContext,
            paths,
            FSEventStreamEventId(kFSEventStreamEventIdSinceNow),
            0.15,
            flags
        ) else {
            if let info = streamContext.info {
                Unmanaged<FSEventContext>.fromOpaque(info).release()
            }
            return false
        }
        streamRef = stream
        FSEventStreamSetDispatchQueue(stream, queue)
        guard FSEventStreamStart(stream) else {
            FSEventStreamInvalidate(stream)
            FSEventStreamRelease(stream)
            streamRef = nil
            return false
        }
        return true
    }

    private func stop() {
        queue.async { [weak self] in
            guard let self, let stream = self.streamRef else { return }
            self.streamRef = nil
            FSEventStreamStop(stream)
            FSEventStreamInvalidate(stream)
            FSEventStreamRelease(stream)
        }
    }

    private static let eventCallback: FSEventStreamCallback = { _, info, numEvents, eventPaths, eventFlags, _ in
        guard let info else { return }
        let context = Unmanaged<FSEventContext>.fromOpaque(info).takeUnretainedValue()
        let cfArray = Unmanaged<CFArray>.fromOpaque(eventPaths).takeUnretainedValue()
        guard let paths = cfArray as? [String] else { return }

        let count = min(numEvents, paths.count)
        for index in 0..<count {
            let itemURL = URL(fileURLWithPath: paths[index])
            let flags = eventFlags[index]
            if flags & UInt32(kFSEventStreamEventFlagUnmount) != 0 {
                context.continuation.yield(.volumeUnmounted(context.watchedURL))
            } else if flags & UInt32(kFSEventStreamEventFlagRootChanged) != 0 {
                context.continuation.yield(.removed(context.watchedURL))
            } else if flags & UInt32(kFSEventStreamEventFlagItemRemoved) != 0 {
                context.continuation.yield(.removed(itemURL))
            } else if flags & UInt32(kFSEventStreamEventFlagItemRenamed) != 0 {
                context.continuation.yield(.renamed(itemURL))
            } else {
                context.continuation.yield(.modified(itemURL))
            }
        }
    }
}
#endif

#if os(macOS) || os(iOS)
private final class DispatchSourceWatcher: @unchecked Sendable {
    private let queue = DispatchQueue(label: "org.mcfiles.dispatch-watcher", qos: .utility)
    private var source: DispatchSourceFileSystemObject?

    static func makeStream(for url: URL) -> AsyncStream<DirectoryChangeEvent> {
        AsyncStream { continuation in
            attach(to: url, continuation: continuation)
        }
    }

    static func attach(
        to url: URL,
        continuation: AsyncStream<DirectoryChangeEvent>.Continuation
    ) {
        let fd = url.path.withCString { open($0, O_EVTONLY) }
        guard fd >= 0 else {
            continuation.finish()
            return
        }
        let watcher = DispatchSourceWatcher()
        let eventMask: DispatchSource.FileSystemEvent = [
            .write, .delete, .rename, .extend, .attrib, .revoke
        ]
        let source = DispatchSource.makeFileSystemObjectSource(
            fileDescriptor: fd,
            eventMask: eventMask,
            queue: watcher.queue
        )
        source.setEventHandler { [weak source] in
            guard let source else { return }
            let data = source.data
            if data.contains(.revoke) {
                continuation.yield(.volumeUnmounted(url))
            } else if data.contains(.delete) {
                continuation.yield(.removed(url))
            } else if data.contains(.rename) {
                continuation.yield(.renamed(url))
            } else {
                continuation.yield(.modified(url))
            }
        }
        source.setCancelHandler {
            close(fd)
        }
        watcher.source = source
        source.resume()
        continuation.onTermination = { _ in
            watcher.cancel()
        }
    }

    private func cancel() {
        queue.async { [weak self] in
            guard let self, let source = self.source else { return }
            self.source = nil
            source.cancel()
        }
    }
}
#endif
