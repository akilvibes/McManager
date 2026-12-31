// SPDX-License-Identifier: MIT
import Foundation

/// Operation types scheduled through the non-blocking `TransferEngine` actor.
public enum TransferOperation: String, Sendable, Codable {
    case copy
    case move
    case moveToTrash
    case permanentDelete
    case compress
    case extract
    case verifyChecksum
}

/// Lifecycle states rendered in the Status Bar pill and Transfer Queue sheet.
public enum TransferState: String, Sendable, Codable, Equatable {
    case queued
    case running
    case paused
    case awaitingConflict
    case verifying
    case completed
    case failed
    case cancelled
}

/// User choice when a destination file already exists.
public enum ConflictResolution: String, Sendable, Codable, Equatable {
    case replace
    case skip
    case keepBoth
    case replaceIfNewer
}

/// Immutable snapshot streamed from the Transfer Engine to the UI (throttled <= 15 Hz).
public struct TransferJobSnapshot: Identifiable, Sendable, Equatable {
    public let id: UUID
    public let operation: TransferOperation
    public let title: String
    public let state: TransferState
    public let bytesCompleted: Int64
    public let bytesTotal: Int64
    public let itemsCompleted: Int
    public let itemsTotal: Int
    public let speedBytesPerSecond: Double
    public let skipMacMetadata: Bool
    public let verifyChecksum: Bool
    public let errorMessage: String?

    public var fractionCompleted: Double {
        guard bytesTotal > 0 else { return itemsTotal > 0 ? Double(itemsCompleted) / Double(itemsTotal) : 0 }
        return min(1.0, max(0.0, Double(bytesCompleted) / Double(bytesTotal)))
    }

    public init(
        id: UUID = UUID(),
        operation: TransferOperation,
        title: String,
        state: TransferState = .queued,
        bytesCompleted: Int64 = 0,
        bytesTotal: Int64 = 0,
        itemsCompleted: Int = 0,
        itemsTotal: Int = 1,
        speedBytesPerSecond: Double = 0,
        skipMacMetadata: Bool = true,
        verifyChecksum: Bool = false,
        errorMessage: String? = nil
    ) {
        self.id = id
        self.operation = operation
        self.title = title
        self.state = state
        self.bytesCompleted = bytesCompleted
        self.bytesTotal = bytesTotal
        self.itemsCompleted = itemsCompleted
        self.itemsTotal = itemsTotal
        self.speedBytesPerSecond = speedBytesPerSecond
        self.skipMacMetadata = skipMacMetadata
        self.verifyChecksum = verifyChecksum
        self.errorMessage = errorMessage
    }
}

/// Pre-flight helper ensuring destination compatibility before any write starts.
public enum TransferPreflight {
    public static func validateFreeSpace(requiredBytes: Int64, availableBytes: Int64) -> Bool {
        availableBytes >= requiredBytes
    }

    public static func exceedsFAT32Limit(fileSizeBytes: Int64, maxBytes: Int64?) -> Bool {
        guard let maxBytes else { return false }
        return fileSizeBytes > maxBytes
    }
}
