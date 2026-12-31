// SPDX-License-Identifier: MIT
import Foundation

/// Pure path autocomplete helper for the editable Omnibar supporting `~` expansion
/// and case-insensitive prefix matching.
public enum PathAutocomplete {
    /// Returns matching candidate URLs sorted naturally, deduplicated by standardized path.
    public static func suggestions(
        for rawInput: String,
        candidates: [URL],
        homeDirectory: URL,
        limit: Int = 20
    ) -> [URL] {
        let trimmed = rawInput.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty, limit > 0 else { return [] }

        let isBareTilde = trimmed == "~"
        guard let prefix = expandPrefix(trimmed, homeDirectory: homeDirectory) else {
            return []
        }

        let lowerPrefix = prefix.lowercased()
        let boundaryPrefix = lowerPrefix == "/" ? "/" : lowerPrefix + "/"
        var seen: Set<String> = []
        var matches: [URL] = []

        for candidate in candidates {
            let standardized = candidate.standardizedFileURL
            let candidatePath = standardized.path
            let lowerCandidate = candidatePath.lowercased()

            let isMatch: Bool
            if isBareTilde {
                isMatch = lowerCandidate == lowerPrefix || lowerCandidate.hasPrefix(boundaryPrefix)
            } else {
                isMatch = lowerCandidate.hasPrefix(lowerPrefix)
            }

            if isMatch && seen.insert(candidatePath).inserted {
                matches.append(standardized)
            }
        }

        matches.sort { lhs, rhs in
            lhs.path.localizedStandardCompare(rhs.path) == .orderedAscending
        }
        return Array(matches.prefix(limit))
    }

    private static func expandPrefix(_ trimmed: String, homeDirectory: URL) -> String? {
        let homePath = normalizedPathWithoutTrailingSlash(homeDirectory.standardizedFileURL.path)

        if trimmed == "~" {
            return homePath
        }
        if trimmed.hasPrefix("~/") {
            let suffix = String(trimmed.dropFirst(1))
            let combined = homePath == "/" ? suffix : homePath + suffix
            return collapseDuplicateSlashes(combined)
        }
        if trimmed.hasPrefix("/") {
            return collapseDuplicateSlashes(trimmed)
        }
        return nil
    }

    private static func normalizedPathWithoutTrailingSlash(_ path: String) -> String {
        var result = collapseDuplicateSlashes(path)
        while result.count > 1 && result.hasSuffix("/") {
            result.removeLast()
        }
        return result
    }

    private static func collapseDuplicateSlashes(_ path: String) -> String {
        var result = ""
        var previousWasSlash = false
        for char in path {
            if char == "/" {
                if !previousWasSlash {
                    result.append(char)
                    previousWasSlash = true
                }
            } else {
                result.append(char)
                previousWasSlash = false
            }
        }
        return result
    }
}
