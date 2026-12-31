// SPDX-License-Identifier: MIT
import Foundation
import McFilesCore

/// Capabilities exposed by a browsing backend (local disk, Companion LAN, SMB, SFTP, archive).
public struct FileSystemCapabilities: OptionSet, Sendable {
    public let rawValue: Int

    public static let read = FileSystemCapabilities(rawValue: 1 << 0)
    public static let write = FileSystemCapabilities(rawValue: 1 << 1)
    public static let trash = FileSystemCapabilities(rawValue: 1 << 2)
    public static let watch = FileSystemCapabilities(rawValue: 1 << 3)
    public static let atomicRename = FileSystemCapabilities(rawValue: 1 << 4)
    public static let byteRangeRead = FileSystemCapabilities(rawValue: 1 << 5)

    public init(rawValue: Int) {
        self.rawValue = rawValue
    }
}

/// Event emitted when a watched directory changes.
public enum DirectoryChangeEvent: Sendable {
    case modified(URL)
    case renamed(URL)
    case removed(URL)
    case volumeUnmounted(URL)
}

/// Unified async virtual filesystem protocol backing every McFiles pane.
public protocol FileSystemProvider: Sendable {
    var scheme: String { get }
    var capabilities: FileSystemCapabilities { get }

    func listDirectory(
        at url: URL,
        includeHidden: Bool
    ) -> AsyncThrowingStream<[FileItem], Error>

    func stat(at url: URL) async throws -> FileItem
    func createDirectory(at url: URL) async throws
    func createFile(at url: URL, contents: Data?) async throws
    func rename(at url: URL, to newName: String) async throws -> URL
    func remove(at url: URL, moveToTrash: Bool) async throws
    func watchDirectory(at url: URL) -> AsyncStream<DirectoryChangeEvent>
}
