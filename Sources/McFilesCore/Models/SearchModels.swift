// SPDX-License-Identifier: MIT
import Foundation

/// Filter restricting search results by entry kind.
public enum SearchKindFilter: String, Sendable, Codable, Equatable, CaseIterable {
    case any
    case file
    case directory
    case symlink
    case package
    case alias

    public func matches(_ kind: FileKind) -> Bool {
        switch self {
        case .any:
            return true
        case .file:
            return kind == .file
        case .directory:
            return kind == .directory
        case .symlink:
            return kind == .symlink
        case .package:
            return kind == .package
        case .alias:
            return kind == .alias
        }
    }
}

/// Structured query for instant folder filtering and recursive scoped search.
public struct SearchQuery: Sendable, Codable, Equatable {
    public var text: String
    public var useRegex: Bool
    /// Normalized lowercase file extensions without leading dots (e.g. `["pdf", "md"]`).
    public var extensions: Set<String>
    public var kind: SearchKindFilter
    public var minBytes: Int64?
    public var maxBytes: Int64?
    public var modifiedAfter: Date?
    public var modifiedBefore: Date?
    public var includeHidden: Bool
    public var matchContent: Bool
    public var maxDepth: Int?

    public var isEmpty: Bool {
        text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
            && extensions.isEmpty
            && kind == .any
            && minBytes == nil
            && maxBytes == nil
            && modifiedAfter == nil
            && modifiedBefore == nil
    }

    public init(
        text: String = "",
        useRegex: Bool = false,
        extensions: Set<String> = [],
        kind: SearchKindFilter = .any,
        minBytes: Int64? = nil,
        maxBytes: Int64? = nil,
        modifiedAfter: Date? = nil,
        modifiedBefore: Date? = nil,
        includeHidden: Bool = false,
        matchContent: Bool = false,
        maxDepth: Int? = nil
    ) {
        self.text = text
        self.useRegex = useRegex
        self.extensions = Set(extensions.compactMap { Self.normalizeExtension($0) })
        self.kind = kind
        self.minBytes = minBytes
        self.maxBytes = maxBytes
        self.modifiedAfter = modifiedAfter
        self.modifiedBefore = modifiedBefore
        self.includeHidden = includeHidden
        self.matchContent = matchContent
        self.maxDepth = maxDepth
    }

    static func normalizeExtension(_ raw: String) -> String? {
        var normalized = raw.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        while normalized.hasPrefix(".") {
            normalized.removeFirst()
        }
        return normalized.isEmpty ? nil : normalized
    }
}

/// Single hit returned by directory search providers.
public struct SearchResult: Identifiable, Sendable, Codable, Equatable {
    public let id: URL
    public let item: FileItem
    public let matchedContentSnippet: String?
    public let relativeDepth: Int

    public init(
        item: FileItem,
        matchedContentSnippet: String? = nil,
        relativeDepth: Int = 0
    ) {
        self.id = item.id
        self.item = item
        self.matchedContentSnippet = matchedContentSnippet
        self.relativeDepth = relativeDepth
    }
}

/// Pure metadata matching helper for `SearchQuery` against `FileItem`.
///
/// Content matching (`SearchQuery.matchContent`) requires reading file contents and is
/// intentionally performed by search providers in `McFilesFileSystem`.
public enum SearchFilter {
    public static func isValidRegex(_ pattern: String) -> Bool {
        (try? NSRegularExpression(pattern: pattern, options: [.caseInsensitive])) != nil
    }

    public static func matches(item: FileItem, query: SearchQuery) -> Bool {
        if !query.includeHidden && item.isHidden {
            return false
        }
        if !query.kind.matches(item.kind) {
            return false
        }
        if !matchesExtension(item: item, allowedExtensions: query.extensions) {
            return false
        }
        if !matchesSize(item: item, minBytes: query.minBytes, maxBytes: query.maxBytes) {
            return false
        }
        if !matchesModifiedDate(item: item, after: query.modifiedAfter, before: query.modifiedBefore) {
            return false
        }
        return matchesText(item: item, rawQuery: query.text, useRegex: query.useRegex)
    }

    private static func matchesExtension(item: FileItem, allowedExtensions: Set<String>) -> Bool {
        guard !allowedExtensions.isEmpty else { return true }
        let normalizedItemExt = SearchQuery.normalizeExtension(item.fileExtension) ?? ""
        return allowedExtensions.contains(normalizedItemExt)
    }

    private static func matchesSize(item: FileItem, minBytes: Int64?, maxBytes: Int64?) -> Bool {
        if let minBytes, item.sizeBytes < minBytes {
            return false
        }
        if let maxBytes, item.sizeBytes > maxBytes {
            return false
        }
        return true
    }

    private static func matchesModifiedDate(item: FileItem, after: Date?, before: Date?) -> Bool {
        if after == nil && before == nil {
            return true
        }
        guard let modifiedAt = item.modifiedAt else {
            return false
        }
        if let after, modifiedAt < after {
            return false
        }
        if let before, modifiedAt > before {
            return false
        }
        return true
    }

    private static func matchesText(item: FileItem, rawQuery: String, useRegex: Bool) -> Bool {
        let trimmed = rawQuery.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return true }

        if useRegex {
            guard let regex = try? NSRegularExpression(pattern: trimmed, options: [.caseInsensitive]) else {
                return false
            }
            if matchesRegex(regex, in: item.name) {
                return true
            }
            if item.displayName != item.name {
                return matchesRegex(regex, in: item.displayName)
            }
            return false
        }

        let options: String.CompareOptions = [.caseInsensitive, .diacriticInsensitive]
        if item.name.range(of: trimmed, options: options) != nil {
            return true
        }
        if item.displayName != item.name {
            return item.displayName.range(of: trimmed, options: options) != nil
        }
        return false
    }

    private static func matchesRegex(_ regex: NSRegularExpression, in text: String) -> Bool {
        let fullRange = NSRange(text.startIndex..<text.endIndex, in: text)
        return regex.firstMatch(in: text, options: [], range: fullRange) != nil
    }
}
