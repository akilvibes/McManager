// SPDX-License-Identifier: MIT
import Foundation

/// Column fields supported for Explorer Details sorting.
public enum SortField: String, Sendable, Codable, CaseIterable {
    case name
    case modifiedAt
    case createdAt
    case typeDescription
    case sizeBytes
    case fileExtension
}

/// Sort direction for directory listings.
public enum SortDirection: String, Sendable, Codable {
    case ascending
    case descending

    public var toggled: SortDirection {
        self == .ascending ? .descending : .ascending
    }
}

/// Persisted sort configuration per tab/folder.
public struct FileSortDescriptor: Sendable, Codable, Equatable {
    public var field: SortField
    public var direction: SortDirection
    /// Windows File Explorer default: folders grouped above files.
    public var foldersFirst: Bool

    public init(
        field: SortField = .name,
        direction: SortDirection = .ascending,
        foldersFirst: Bool = true
    ) {
        self.field = field
        self.direction = direction
        self.foldersFirst = foldersFirst
    }
}

/// Locale-aware natural sorter matching Windows File Explorer habits.
public enum FileSorter {
    public static func sort(_ items: [FileItem], using descriptor: FileSortDescriptor) -> [FileItem] {
        items.sorted { lhs, rhs in
            if descriptor.foldersFirst && lhs.isDirectoryLike != rhs.isDirectoryLike {
                return lhs.isDirectoryLike
            }

            let primary = compareField(lhs, rhs, field: descriptor.field)
            if primary != .orderedSame {
                return descriptor.direction == .ascending
                    ? primary == .orderedAscending
                    : primary == .orderedDescending
            }

            // Stable tie-breaker by natural filename.
            let tie = lhs.name.localizedStandardCompare(rhs.name)
            return tie == .orderedAscending
        }
    }

    private static func compareField(_ lhs: FileItem, _ rhs: FileItem, field: SortField) -> ComparisonResult {
        switch field {
        case .name:
            return lhs.name.localizedStandardCompare(rhs.name)
        case .sizeBytes:
            return compareComparable(lhs.sizeBytes, rhs.sizeBytes)
        case .modifiedAt:
            return compareComparable(lhs.modifiedAt ?? .distantPast, rhs.modifiedAt ?? .distantPast)
        case .createdAt:
            return compareComparable(lhs.createdAt ?? .distantPast, rhs.createdAt ?? .distantPast)
        case .typeDescription:
            return lhs.typeDescription.localizedStandardCompare(rhs.typeDescription)
        case .fileExtension:
            return lhs.fileExtension.localizedStandardCompare(rhs.fileExtension)
        }
    }

    private static func compareComparable<T: Comparable>(_ lhs: T, _ rhs: T) -> ComparisonResult {
        if lhs < rhs { return .orderedAscending }
        if lhs > rhs { return .orderedDescending }
        return .orderedSame
    }
}
