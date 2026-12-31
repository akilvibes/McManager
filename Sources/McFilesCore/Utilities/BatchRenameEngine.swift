// SPDX-License-Identifier: MIT
import Foundation

/// Case transformation applied to the filename stem during batch renaming.
public enum RenameCaseTransform: String, Sendable, Codable, Equatable, CaseIterable {
    case none
    case lowercase
    case uppercase
    case titleCase
    case kebab
    case snake
}

/// Placement of a sequential counter relative to the filename stem.
public enum NumberingPosition: String, Sendable, Codable, Equatable, CaseIterable {
    case prefix
    case suffix
}

/// Sequential numbering configuration for batch renaming.
public struct NumberingSequence: Sendable, Codable, Equatable {
    public var start: Int
    public var step: Int
    public var zeroPadding: Int
    public var separator: String
    public var position: NumberingPosition

    public init(
        start: Int = 1,
        step: Int = 1,
        zeroPadding: Int = 3,
        separator: String = "_",
        position: NumberingPosition = .suffix
    ) {
        self.start = start
        self.step = step
        self.zeroPadding = max(0, zeroPadding)
        self.separator = separator
        self.position = position
    }
}

/// Declarative rule describing how each selected filename stem and extension should be transformed.
public struct BatchRenameRule: Sendable, Codable, Equatable {
    public var findText: String
    public var replaceText: String
    public var useRegex: Bool
    public var caseSensitiveFind: Bool
    public var prefix: String
    public var suffix: String
    public var numbering: NumberingSequence?
    public var caseTransform: RenameCaseTransform
    /// Replaces the file extension when non-nil and non-empty (leading dots ignored).
    public var extensionOverride: String?

    public init(
        findText: String = "",
        replaceText: String = "",
        useRegex: Bool = false,
        caseSensitiveFind: Bool = false,
        prefix: String = "",
        suffix: String = "",
        numbering: NumberingSequence? = nil,
        caseTransform: RenameCaseTransform = .none,
        extensionOverride: String? = nil
    ) {
        self.findText = findText
        self.replaceText = replaceText
        self.useRegex = useRegex
        self.caseSensitiveFind = caseSensitiveFind
        self.prefix = prefix
        self.suffix = suffix
        self.numbering = numbering
        self.caseTransform = caseTransform
        self.extensionOverride = extensionOverride
    }
}

/// Live preview row produced by `BatchRenameEngine.preview(urls:rule:)`.
public struct BatchRenamePreviewItem: Identifiable, Sendable, Codable, Equatable {
    public let id: URL
    public let originalURL: URL
    public let originalName: String
    public let newName: String
    public let hasCollision: Bool
    public let windowsIssues: [String]

    public var isChanged: Bool {
        originalName != newName
    }

    public var isValid: Bool {
        !newName.isEmpty && !hasCollision && windowsIssues.isEmpty
    }

    public init(
        originalURL: URL,
        originalName: String,
        newName: String,
        hasCollision: Bool,
        windowsIssues: [String]
    ) {
        self.id = originalURL
        self.originalURL = originalURL
        self.originalName = originalName
        self.newName = newName
        self.hasCollision = hasCollision
        self.windowsIssues = windowsIssues
    }
}

/// Pure, deterministic batch-rename preview generator with case-insensitive collision detection.
public enum BatchRenameEngine {
    private struct DraftRename {
        let originalURL: URL
        let parentKey: String
        let originalName: String
        let newName: String
        let windowsIssues: [String]
    }

    /// Computes renamed previews preserving input order, detecting collisions per parent directory.
    ///
    /// Pass `existingNames` (sibling names already in the target folder) to flag conflicts with
    /// non-selected items; swap renames within the batch (e.g., `A -> B` and `B -> A`) are allowed.
    public static func preview(
        urls: [URL],
        rule: BatchRenameRule,
        existingNames: Set<String> = []
    ) -> [BatchRenamePreviewItem] {
        guard !urls.isEmpty else { return [] }

        let drafts = urls.enumerated().map { index, url in
            makeDraft(url: url, index: index, rule: rule)
        }
        return detectCollisions(in: drafts, existingNames: existingNames)
    }

    private static func makeDraft(url: URL, index: Int, rule: BatchRenameRule) -> DraftRename {
        let originalName = url.lastPathComponent
        let parentKey = url.deletingLastPathComponent().standardizedFileURL.path
        let parts = splitNameAndExtension(originalName)

        var stem = applyFindReplace(to: parts.stem, rule: rule)
        stem = applyCaseTransform(rule.caseTransform, to: stem)
        stem = "\(rule.prefix)\(stem)\(rule.suffix)"
        if let numbering = rule.numbering {
            stem = applyNumbering(numbering, index: index, to: stem)
        }

        let resolvedExt = resolveExtension(original: parts.ext, override: rule.extensionOverride)
        let newName = resolvedExt.isEmpty ? stem : "\(stem).\(resolvedExt)"
        let issues = WindowsFilenameSanitizer.issues(for: newName)

        return DraftRename(
            originalURL: url,
            parentKey: parentKey,
            originalName: originalName,
            newName: newName,
            windowsIssues: issues
        )
    }

    private static func detectCollisions(
        in drafts: [DraftRename],
        existingNames: Set<String>
    ) -> [BatchRenamePreviewItem] {
        let existingLower = Set(existingNames.map { $0.lowercased() })
        var targetCountsByDir: [String: [String: Int]] = [:]
        var originalNamesByDir: [String: Set<String>] = [:]

        for draft in drafts {
            let targetKey = draft.newName.lowercased()
            let origKey = draft.originalName.lowercased()
            targetCountsByDir[draft.parentKey, default: [:]][targetKey, default: 0] += 1
            originalNamesByDir[draft.parentKey, default: []].insert(origKey)
        }

        return drafts.map { draft in
            let targetKey = draft.newName.lowercased()
            let origKey = draft.originalName.lowercased()
            let countInBatch = targetCountsByDir[draft.parentKey]?[targetKey] ?? 0
            let batchOriginals = originalNamesByDir[draft.parentKey] ?? []
            let untouchedExisting = existingLower.subtracting(batchOriginals)

            let collidesWithinBatch = countInBatch > 1
            let collidesWithExisting = targetKey != origKey && untouchedExisting.contains(targetKey)
            return BatchRenamePreviewItem(
                originalURL: draft.originalURL,
                originalName: draft.originalName,
                newName: draft.newName,
                hasCollision: collidesWithinBatch || collidesWithExisting,
                windowsIssues: draft.windowsIssues
            )
        }
    }

    private static func splitNameAndExtension(_ filename: String) -> (stem: String, ext: String) {
        guard let dotIndex = filename.lastIndex(of: "."), dotIndex != filename.startIndex else {
            return (filename, "")
        }
        let stem = String(filename[..<dotIndex])
        let ext = String(filename[filename.index(after: dotIndex)...])
        return (stem, ext)
    }

    private static func resolveExtension(original: String, override: String?) -> String {
        guard let override else { return original }
        var cleaned = override.trimmingCharacters(in: .whitespacesAndNewlines)
        while cleaned.hasPrefix(".") {
            cleaned.removeFirst()
        }
        return cleaned.isEmpty ? original : cleaned
    }

    private static func applyFindReplace(to stem: String, rule: BatchRenameRule) -> String {
        guard !rule.findText.isEmpty else { return stem }

        if rule.useRegex {
            let options: NSRegularExpression.Options = rule.caseSensitiveFind ? [] : [.caseInsensitive]
            guard let regex = try? NSRegularExpression(pattern: rule.findText, options: options) else {
                return stem
            }
            let range = NSRange(stem.startIndex..<stem.endIndex, in: stem)
            return regex.stringByReplacingMatches(in: stem, options: [], range: range, withTemplate: rule.replaceText)
        }

        let options: String.CompareOptions = rule.caseSensitiveFind ? [] : [.caseInsensitive]
        return stem.replacingOccurrences(of: rule.findText, with: rule.replaceText, options: options)
    }

    private static func applyCaseTransform(_ transform: RenameCaseTransform, to stem: String) -> String {
        switch transform {
        case .none:
            return stem
        case .lowercase:
            return stem.lowercased()
        case .uppercase:
            return stem.uppercased()
        case .titleCase:
            return stem.capitalized
        case .kebab:
            return splitIntoWords(stem).joined(separator: "-")
        case .snake:
            return splitIntoWords(stem).joined(separator: "_")
        }
    }

    private static func applyNumbering(_ numbering: NumberingSequence, index: Int, to stem: String) -> String {
        let value = numbering.start + (index * numbering.step)
        let formatted = formatPaddedNumber(value, padding: numbering.zeroPadding)
        switch numbering.position {
        case .prefix:
            return "\(formatted)\(numbering.separator)\(stem)"
        case .suffix:
            return "\(stem)\(numbering.separator)\(formatted)"
        }
    }

    private static func formatPaddedNumber(_ value: Int, padding: Int) -> String {
        let sign = value < 0 ? "-" : ""
        let digits = String(value.magnitude)
        if digits.count >= padding {
            return sign + digits
        }
        let zeros = String(repeating: "0", count: padding - digits.count)
        return sign + zeros + digits
    }

    private static func splitIntoWords(_ text: String) -> [String] {
        let chars = Array(text)
        var words: [String] = []
        var current = ""

        for (index, char) in chars.enumerated() {
            if char == "-" || char == "_" || char == "." || char.isWhitespace {
                if !current.isEmpty {
                    words.append(current.lowercased())
                    current = ""
                }
                continue
            }

            if index > 0 && shouldSplitCamelBoundary(chars: chars, at: index) && !current.isEmpty {
                words.append(current.lowercased())
                current = ""
            }
            current.append(char)
        }

        if !current.isEmpty {
            words.append(current.lowercased())
        }
        return words
    }

    private static func shouldSplitCamelBoundary(chars: [Character], at index: Int) -> Bool {
        let prev = chars[index - 1]
        let curr = chars[index]
        guard curr.isUppercase else { return false }

        if prev.isLowercase || prev.isNumber {
            return true
        }
        if prev.isUppercase && index + 1 < chars.count && chars[index + 1].isLowercase {
            return true
        }
        return false
    }
}
