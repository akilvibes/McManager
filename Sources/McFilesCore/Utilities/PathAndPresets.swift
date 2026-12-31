// SPDX-License-Identifier: MIT
import Foundation

/// Default keyboard presets so users get Windows Explorer layout with native Mac shortcuts
/// by default, plus an optional classic Windows shortcut preset.
public enum KeybindingPreset: String, Sendable, Codable, CaseIterable {
    /// Default: Native macOS shortcuts (Return Rename, ⌘O Open, ⌘⌫ Trash, ⌘R Refresh)
    /// plus real ⌘X / ⌘V Cut & Paste (ghosted items) inside a Windows Explorer layout.
    case macNative
    /// Optional: Classic Windows Explorer keys (F2 Rename, Return Open, Delete Trash, F5 Refresh).
    case windowsExplorer
}

/// View layout options shared by macOS and iOS/iPadOS.
public enum FileViewMode: String, Sendable, Codable, CaseIterable {
    case details
    case grid
    case list
    case compact
    case columns
    case gallery
}

/// Single breadcrumb segment displayed in the unified Omnibar.
public struct PathBreadcrumb: Identifiable, Hashable, Sendable {
    public let id: URL
    public let title: String
    public let url: URL

    public init(title: String, url: URL) {
        self.id = url
        self.title = title
        self.url = url
    }
}

/// Pure path utilities for the editable Omnibar (breadcrumbs + `~` expansion).
public enum PathTokenizer {
    public static func expandUserPath(_ raw: String, homeDirectory: URL) -> URL {
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        if trimmed == "~" {
            return homeDirectory
        }
        if trimmed.hasPrefix("~/") {
            let suffix = String(trimmed.dropFirst(2))
            return homeDirectory.appendingPathComponent(suffix)
        }
        return URL(fileURLWithPath: trimmed)
    }

    public static func breadcrumbs(for url: URL) -> [PathBreadcrumb] {
        let standardized = url.standardizedFileURL
        let components = standardized.pathComponents
        var result: [PathBreadcrumb] = []
        var current = URL(fileURLWithPath: "/")

        for (index, part) in components.enumerated() {
            if index == 0 && part == "/" {
                result.append(PathBreadcrumb(title: "This Mac", url: current))
            } else if part != "/" {
                current = current.appendingPathComponent(part)
                result.append(PathBreadcrumb(title: part, url: current))
            }
        }
        return result
    }
}
