// SPDX-License-Identifier: MIT
#if os(macOS)
import AppKit
import Foundation

/// Supported terminal emulators for safe "Open in Terminal" dispatch (zero shell injection).
enum PreferredTerminal: String, CaseIterable, Identifiable, Sendable {
    case terminal = "Terminal"
    case iTerm = "iTerm"
    case ghostty = "Ghostty"
    case warp = "Warp"
    case kitty = "Kitty"

    var id: String { rawValue }

    var bundleIdentifiers: [String] {
        switch self {
        case .terminal: return ["com.apple.Terminal"]
        case .iTerm: return ["com.googlecode.iterm2"]
        case .ghostty: return ["com.mitchellh.ghostty"]
        case .warp: return ["dev.warp.Warp-Stable", "dev.warp.Warp"]
        case .kitty: return ["net.kovidgoyal.kitty"]
        }
    }
}

/// Opens a directory URL in the user's preferred installed terminal emulator using `NSWorkspace`.
@MainActor
enum TerminalLauncher {
    static func open(directoryURL: URL, preferred: PreferredTerminal = .terminal) {
        let targetDir = directoryURL.standardizedFileURL
        let orderedCandidates = [preferred] + PreferredTerminal.allCases.filter { $0 != preferred }

        for candidate in orderedCandidates {
            if let appURL = installedAppURL(for: candidate) {
                let config = NSWorkspace.OpenConfiguration()
                config.activates = true
                NSWorkspace.shared.open([targetDir], withApplicationAt: appURL, configuration: config) { _, _ in }
                return
            }
        }

        // Fallback: reveal directory in Finder if no terminal app bundle was located.
        NSWorkspace.shared.activateFileViewerSelecting([targetDir])
    }

    static func installedTerminals() -> [PreferredTerminal] {
        PreferredTerminal.allCases.filter { installedAppURL(for: $0) != nil }
    }

    private static func installedAppURL(for terminal: PreferredTerminal) -> URL? {
        for bundleID in terminal.bundleIdentifiers {
            if let url = NSWorkspace.shared.urlForApplication(withBundleIdentifier: bundleID) {
                return url
            }
        }
        return nil
    }
}
#endif
