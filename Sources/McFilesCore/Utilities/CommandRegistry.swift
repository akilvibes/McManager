// SPDX-License-Identifier: MIT
import Foundation

/// Grouping category displayed in menus and the Command Palette.
public enum CommandCategory: String, Sendable, Codable, Equatable, CaseIterable {
    case navigation = "Navigation"
    case fileOperations = "File Operations"
    case view = "View"
    case tools = "Tools"
    case drives = "Drives"
    case settings = "Settings"
}

/// Stable identifiers for every user-invocable action in McFiles.
public enum AppCommandID: String, Sendable, Codable, Equatable, CaseIterable {
    case newFolder
    case newFile
    case open
    case rename
    case cut
    case copy
    case paste
    case undo
    case redo
    case moveToTrash
    case permanentDelete
    case copyPath
    case getInfo
    case batchRename
    case focusOmnibar
    case goToPath
    case goBack
    case goForward
    case goUp
    case refresh
    case newTab
    case closeTab
    case reopenClosedTab
    case quickLook
    case togglePreviewPane
    case toggleDualPane
    case toggleHiddenFiles
    case commandPalette
    case search
    case openInTerminal
    case openDriveDoctor
    case openTransferQueue
    case openSettings
}

/// Metadata descriptor for a command rendered in toolbars, menus, and the Command Palette.
public struct AppCommand: Identifiable, Sendable, Codable, Equatable {
    public let id: AppCommandID
    public let title: String
    public let category: CommandCategory
    public let symbolName: String
    public let macShortcut: String?
    public let windowsShortcut: String?

    public init(
        id: AppCommandID,
        title: String,
        category: CommandCategory,
        symbolName: String,
        macShortcut: String? = nil,
        windowsShortcut: String? = nil
    ) {
        self.id = id
        self.title = title
        self.category = category
        self.symbolName = symbolName
        self.macShortcut = macShortcut
        self.windowsShortcut = windowsShortcut
    }

    /// Returns the human-readable shortcut hint for the active keybinding preset.
    public func shortcutHint(for preset: KeybindingPreset) -> String? {
        switch preset {
        case .macNative:
            return macShortcut
        case .windowsExplorer:
            return windowsShortcut
        }
    }
}

/// Canonical catalog of McFiles commands and preset-specific shortcut hints.
public enum CommandRegistry {
    public static let allCommands: [AppCommand] = navigationCommands
        + fileOperationCommands
        + viewCommands
        + toolAndSystemCommands

    private static let navigationCommands: [AppCommand] = [
        AppCommand(
            id: .focusOmnibar,
            title: "Focus Address Bar",
            category: .navigation,
            symbolName: "text.cursor",
            macShortcut: "⌘L",
            windowsShortcut: "Alt+D"
        ),
        AppCommand(
            id: .goToPath,
            title: "Go to Folder…",
            category: .navigation,
            symbolName: "arrow.right.doc.on.clipboard",
            macShortcut: "⌘⇧G",
            windowsShortcut: "⌘L"
        ),
        AppCommand(
            id: .goBack,
            title: "Back",
            category: .navigation,
            symbolName: "chevron.left",
            macShortcut: "⌘[",
            windowsShortcut: "Alt+←"
        ),
        AppCommand(
            id: .goForward,
            title: "Forward",
            category: .navigation,
            symbolName: "chevron.right",
            macShortcut: "⌘]",
            windowsShortcut: "Alt+→"
        ),
        AppCommand(
            id: .goUp,
            title: "Enclosing Folder",
            category: .navigation,
            symbolName: "chevron.up",
            macShortcut: "⌘↑",
            windowsShortcut: "Alt+↑"
        ),
        AppCommand(
            id: .refresh,
            title: "Refresh",
            category: .navigation,
            symbolName: "arrow.clockwise",
            macShortcut: "⌘R",
            windowsShortcut: "F5"
        ),
        AppCommand(
            id: .newTab,
            title: "New Tab",
            category: .navigation,
            symbolName: "plus.square.on.square",
            macShortcut: "⌘T",
            windowsShortcut: "⌘T"
        ),
        AppCommand(
            id: .closeTab,
            title: "Close Tab",
            category: .navigation,
            symbolName: "xmark.square",
            macShortcut: "⌘W",
            windowsShortcut: "⌘W"
        ),
        AppCommand(
            id: .reopenClosedTab,
            title: "Reopen Closed Tab",
            category: .navigation,
            symbolName: "arrow.uturn.left.square",
            macShortcut: "⌘⇧T",
            windowsShortcut: "⌘⇧T"
        )
    ]

    private static let fileOperationCommands: [AppCommand] = [
        AppCommand(
            id: .newFolder,
            title: "New Folder",
            category: .fileOperations,
            symbolName: "folder.badge.plus",
            macShortcut: "⌘⇧N",
            windowsShortcut: "⌘⇧N"
        ),
        AppCommand(
            id: .newFile,
            title: "New File",
            category: .fileOperations,
            symbolName: "doc.badge.plus",
            macShortcut: "⌥⌘N",
            windowsShortcut: "⌥⌘N"
        ),
        AppCommand(
            id: .open,
            title: "Open",
            category: .fileOperations,
            symbolName: "arrow.up.forward.square",
            macShortcut: "⌘O",
            windowsShortcut: "Return"
        ),
        AppCommand(
            id: .rename,
            title: "Rename",
            category: .fileOperations,
            symbolName: "pencil",
            macShortcut: "Return",
            windowsShortcut: "F2"
        ),
        AppCommand(
            id: .cut,
            title: "Cut",
            category: .fileOperations,
            symbolName: "scissors",
            macShortcut: "⌘X",
            windowsShortcut: "⌘X"
        ),
        AppCommand(
            id: .copy,
            title: "Copy",
            category: .fileOperations,
            symbolName: "doc.on.doc",
            macShortcut: "⌘C",
            windowsShortcut: "⌘C"
        ),
        AppCommand(
            id: .paste,
            title: "Paste",
            category: .fileOperations,
            symbolName: "doc.on.clipboard",
            macShortcut: "⌘V",
            windowsShortcut: "⌘V"
        ),
        AppCommand(
            id: .undo,
            title: "Undo",
            category: .fileOperations,
            symbolName: "arrow.uturn.backward",
            macShortcut: "⌘Z",
            windowsShortcut: "⌘Z"
        ),
        AppCommand(
            id: .redo,
            title: "Redo",
            category: .fileOperations,
            symbolName: "arrow.uturn.forward",
            macShortcut: "⌘⇧Z",
            windowsShortcut: "⌘⇧Z"
        ),
        AppCommand(
            id: .moveToTrash,
            title: "Move to Trash",
            category: .fileOperations,
            symbolName: "trash",
            macShortcut: "⌘⌫",
            windowsShortcut: "Delete"
        ),
        AppCommand(
            id: .permanentDelete,
            title: "Delete Permanently",
            category: .fileOperations,
            symbolName: "trash.slash",
            macShortcut: "⌥⌘⌫",
            windowsShortcut: "⇧Delete"
        ),
        AppCommand(
            id: .copyPath,
            title: "Copy Path",
            category: .fileOperations,
            symbolName: "link",
            macShortcut: "⌥⌘C",
            windowsShortcut: "⌘⇧C"
        ),
        AppCommand(
            id: .getInfo,
            title: "Properties / Get Info",
            category: .fileOperations,
            symbolName: "info.circle",
            macShortcut: "⌘I",
            windowsShortcut: "Alt+Return"
        ),
        AppCommand(
            id: .batchRename,
            title: "Batch Rename…",
            category: .fileOperations,
            symbolName: "rectangle.and.pencil.and.ellipsis"
        )
    ]

    private static let viewCommands: [AppCommand] = [
        AppCommand(
            id: .quickLook,
            title: "Quick Look",
            category: .view,
            symbolName: "eye",
            macShortcut: "Space",
            windowsShortcut: "Space"
        ),
        AppCommand(
            id: .togglePreviewPane,
            title: "Toggle Preview Pane",
            category: .view,
            symbolName: "sidebar.right",
            macShortcut: "⌥⌘P",
            windowsShortcut: "Alt+P"
        ),
        AppCommand(
            id: .toggleDualPane,
            title: "Toggle Dual Pane",
            category: .view,
            symbolName: "rectangle.split.2x1",
            macShortcut: "⌘⇧D",
            windowsShortcut: "F3"
        ),
        AppCommand(
            id: .toggleHiddenFiles,
            title: "Toggle Hidden Files",
            category: .view,
            symbolName: "eye.slash",
            macShortcut: "⌘⇧.",
            windowsShortcut: "⌘⇧."
        )
    ]

    private static let toolAndSystemCommands: [AppCommand] = [
        AppCommand(
            id: .commandPalette,
            title: "Command Palette",
            category: .tools,
            symbolName: "command",
            macShortcut: "⌘⇧P",
            windowsShortcut: "⌘⇧P"
        ),
        AppCommand(
            id: .search,
            title: "Search / Filter",
            category: .tools,
            symbolName: "magnifyingglass",
            macShortcut: "⌘F",
            windowsShortcut: "⌘F"
        ),
        AppCommand(
            id: .openInTerminal,
            title: "Open in Terminal",
            category: .tools,
            symbolName: "terminal",
            macShortcut: "⌘⇧'",
            windowsShortcut: "⌘⇧'"
        ),
        AppCommand(
            id: .openDriveDoctor,
            title: "Open Drive Doctor",
            category: .drives,
            symbolName: "stethoscope"
        ),
        AppCommand(
            id: .openTransferQueue,
            title: "Show Transfer Queue",
            category: .tools,
            symbolName: "arrow.left.arrow.right.circle"
        ),
        AppCommand(
            id: .openSettings,
            title: "Settings…",
            category: .settings,
            symbolName: "gearshape",
            macShortcut: "⌘,",
            windowsShortcut: "⌘,"
        )
    ]

    public static func command(for id: AppCommandID) -> AppCommand? {
        allCommands.first { $0.id == id }
    }

    public static func shortcutHint(for id: AppCommandID, preset: KeybindingPreset) -> String? {
        command(for: id)?.shortcutHint(for: preset)
    }

    public static func commands(in category: CommandCategory) -> [AppCommand] {
        allCommands.filter { $0.category == category }
    }

    public static func search(_ query: String) -> [AppCommand] {
        let trimmed = query.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return allCommands }

        return allCommands.filter { command in
            command.title.range(of: trimmed, options: [.caseInsensitive, .diacriticInsensitive]) != nil
                || command.category.rawValue.range(
                    of: trimmed,
                    options: [.caseInsensitive, .diacriticInsensitive]
                ) != nil
        }
    }
}
