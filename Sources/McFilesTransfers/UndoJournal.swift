// SPDX-License-Identifier: MIT
import Foundation
import McFilesFileSystem

/// Type of filesystem mutation recorded in the Undo/Redo journal.
public enum UndoOperationKind: String, Sendable, Codable, Equatable {
    case createDirectory
    case createFile
    case rename
    case move
    case copy
}

/// Reversible mutation record persisted in `UndoJournal`.
public struct UndoRecord: Identifiable, Sendable, Codable, Equatable {
    public let id: UUID
    public let kind: UndoOperationKind
    public let sourceURL: URL?
    public let destinationURL: URL
    public let timestamp: Date
    public let description: String

    public init(
        id: UUID = UUID(),
        kind: UndoOperationKind,
        sourceURL: URL? = nil,
        destinationURL: URL,
        timestamp: Date = Date(),
        description: String? = nil
    ) {
        self.id = id
        self.kind = kind
        self.sourceURL = sourceURL
        self.destinationURL = destinationURL
        self.timestamp = timestamp
        self.description = description ?? Self.defaultDescription(
            kind: kind,
            sourceURL: sourceURL,
            destinationURL: destinationURL
        )
    }

    private static func defaultDescription(
        kind: UndoOperationKind,
        sourceURL: URL?,
        destinationURL: URL
    ) -> String {
        switch kind {
        case .createDirectory:
            return "Create folder '\(destinationURL.lastPathComponent)'"
        case .createFile:
            return "Create file '\(destinationURL.lastPathComponent)'"
        case .rename:
            let fromName = sourceURL?.lastPathComponent ?? "item"
            return "Rename '\(fromName)' to '\(destinationURL.lastPathComponent)'"
        case .move:
            return "Move '\(destinationURL.lastPathComponent)'"
        case .copy:
            return "Copy '\(destinationURL.lastPathComponent)'"
        }
    }
}

/// Errors thrown by `UndoJournal` when stacks are empty or records lack required metadata.
public enum UndoJournalError: LocalizedError, Sendable, Equatable {
    case nothingToUndo
    case nothingToRedo
    case missingSourceURL(UndoRecord)
    case unsupportedCrossDirectoryMove(source: URL, destination: URL)

    public var errorDescription: String? {
        switch self {
        case .nothingToUndo:
            return "There are no actions to undo"
        case .nothingToRedo:
            return "There are no actions to redo"
        case .missingSourceURL(let record):
            return "Undo record '\(record.description)' is missing its source URL"
        case .unsupportedCrossDirectoryMove(let source, let destination):
            return "Cannot move between directories on this provider: \(source.path) -> \(destination.path)"
        }
    }
}

/// Capped Undo/Redo journal for reversible Explorer operations.
public actor UndoJournal {
    public let maxCapacity: Int

    private var undoStack: [UndoRecord] = []
    private var redoStack: [UndoRecord] = []

    public var undoCount: Int {
        undoStack.count
    }

    public var redoCount: Int {
        redoStack.count
    }

    public var canUndo: Bool {
        !undoStack.isEmpty
    }

    public var canRedo: Bool {
        !redoStack.isEmpty
    }

    public var nextUndoRecord: UndoRecord? {
        undoStack.last
    }

    public var nextRedoRecord: UndoRecord? {
        redoStack.last
    }

    public init(maxCapacity: Int = 100) {
        self.maxCapacity = max(1, maxCapacity)
    }

    /// Pushes a new reversible record onto the undo stack, clears redo history, and enforces the cap.
    public func push(_ record: UndoRecord) {
        undoStack.append(record)
        redoStack.removeAll()
        if undoStack.count > maxCapacity {
            undoStack.removeFirst(undoStack.count - maxCapacity)
        }
    }

    /// Pops the most recent record from the undo stack and moves it to the redo stack.
    public func popUndo() -> UndoRecord? {
        guard let record = undoStack.popLast() else {
            return nil
        }
        redoStack.append(record)
        return record
    }

    /// Pops the most recent record from the redo stack and moves it back to the undo stack.
    public func popRedo() -> UndoRecord? {
        guard let record = redoStack.popLast() else {
            return nil
        }
        undoStack.append(record)
        return record
    }

    /// Removes all undo and redo entries.
    public func clear() {
        undoStack.removeAll()
        redoStack.removeAll()
    }

    /// Reverts the top undo record using `provider` and only updates stacks if the operation succeeds.
    @discardableResult
    public func undo(using provider: any FileSystemProvider) async throws -> UndoRecord {
        guard let record = undoStack.last else {
            throw UndoJournalError.nothingToUndo
        }
        switch record.kind {
        case .createDirectory, .createFile, .copy:
            try await provider.remove(at: record.destinationURL, moveToTrash: false)
        case .rename:
            guard let source = record.sourceURL else {
                throw UndoJournalError.missingSourceURL(record)
            }
            _ = try await provider.rename(at: record.destinationURL, to: source.lastPathComponent)
        case .move:
            guard let source = record.sourceURL else {
                throw UndoJournalError.missingSourceURL(record)
            }
            try await moveItem(from: record.destinationURL, to: source, using: provider)
        }
        undoStack.removeLast()
        redoStack.append(record)
        return record
    }

    /// Re-applies the top redo record using `provider` and only updates stacks if the operation succeeds.
    @discardableResult
    public func redo(using provider: any FileSystemProvider) async throws -> UndoRecord {
        guard let record = redoStack.last else {
            throw UndoJournalError.nothingToRedo
        }
        switch record.kind {
        case .createDirectory:
            try await provider.createDirectory(at: record.destinationURL)
        case .createFile:
            try await provider.createFile(at: record.destinationURL, contents: nil)
        case .rename:
            guard let source = record.sourceURL else {
                throw UndoJournalError.missingSourceURL(record)
            }
            _ = try await provider.rename(at: source, to: record.destinationURL.lastPathComponent)
        case .move:
            guard let source = record.sourceURL else {
                throw UndoJournalError.missingSourceURL(record)
            }
            try await moveItem(from: source, to: record.destinationURL, using: provider)
        case .copy:
            guard let source = record.sourceURL else {
                throw UndoJournalError.missingSourceURL(record)
            }
            try FileManager().copyItem(at: source, to: record.destinationURL)
        }
        redoStack.removeLast()
        undoStack.append(record)
        return record
    }

    private func moveItem(
        from source: URL,
        to destination: URL,
        using provider: any FileSystemProvider
    ) async throws {
        let sameParent = source.deletingLastPathComponent().standardizedFileURL
            == destination.deletingLastPathComponent().standardizedFileURL
        if sameParent {
            _ = try await provider.rename(at: source, to: destination.lastPathComponent)
            return
        }
        guard source.isFileURL && destination.isFileURL && provider.scheme == "file" else {
            throw UndoJournalError.unsupportedCrossDirectoryMove(source: source, destination: destination)
        }
        let fileManager = FileManager()
        let parent = destination.deletingLastPathComponent()
        try fileManager.createDirectory(at: parent, withIntermediateDirectories: true, attributes: nil)
        try fileManager.moveItem(at: source, to: destination)
    }
}
