// SPDX-License-Identifier: MIT
import Foundation

/// Kind of entry displayed in McFiles panes.
public enum FileKind: String, Sendable, Codable, Equatable {
    case file
    case directory
    case symlink
    case package
    case alias
}

/// Lightweight Git status marker surfaced when inside a repository (P2).
public enum GitFileState: String, Sendable, Codable, Equatable {
    case clean
    case modified
    case staged
    case untracked
    case conflicted
    case ignored
}

/// Canonical filesystem item model shared across macOS and iOS/iPadOS.
public struct FileItem: Identifiable, Hashable, Sendable, Codable {
    public let id: URL
    public let url: URL
    public let name: String
    public let displayName: String
    public let kind: FileKind
    public let sizeBytes: Int64
    public let allocatedSizeBytes: Int64
    public let createdAt: Date?
    public let modifiedAt: Date?
    public let fileExtension: String
    public let typeDescription: String
    public let isHidden: Bool
    public let isReadOnly: Bool
    public let isWritable: Bool
    public let posixPermissions: Int?
    public let tags: [String]
    public let gitState: GitFileState?
    public var isCutGhost: Bool

    public var isDirectoryLike: Bool {
        kind == .directory
    }

    public init(
        url: URL,
        name: String? = nil,
        displayName: String? = nil,
        kind: FileKind,
        sizeBytes: Int64 = 0,
        allocatedSizeBytes: Int64 = 0,
        createdAt: Date? = nil,
        modifiedAt: Date? = nil,
        typeDescription: String = "",
        isHidden: Bool = false,
        isReadOnly: Bool = false,
        isWritable: Bool = true,
        posixPermissions: Int? = nil,
        tags: [String] = [],
        gitState: GitFileState? = nil,
        isCutGhost: Bool = false
    ) {
        let resolvedName = name ?? url.lastPathComponent
        self.id = url
        self.url = url
        self.name = resolvedName
        self.displayName = displayName ?? resolvedName
        self.kind = kind
        self.sizeBytes = sizeBytes
        self.allocatedSizeBytes = allocatedSizeBytes
        self.createdAt = createdAt
        self.modifiedAt = modifiedAt
        self.fileExtension = kind == .directory ? "" : url.pathExtension.lowercased()
        self.typeDescription = typeDescription
        self.isHidden = isHidden
        self.isReadOnly = isReadOnly
        self.isWritable = isWritable
        self.posixPermissions = posixPermissions
        self.tags = tags
        self.gitState = gitState
        self.isCutGhost = isCutGhost
    }
}
