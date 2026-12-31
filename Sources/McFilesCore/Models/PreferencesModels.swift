// SPDX-License-Identifier: MIT
import Foundation

/// Supported terminal applications for the "Open in Terminal" command.
public enum TerminalApp: String, Sendable, Codable, Equatable, CaseIterable, Identifiable {
    case terminal
    case iTerm2
    case ghostty
    case warp
    case kitty

    public var id: String { rawValue }

    public var displayName: String {
        switch self {
        case .terminal:
            return "Terminal"
        case .iTerm2:
            return "iTerm2"
        case .ghostty:
            return "Ghostty"
        case .warp:
            return "Warp"
        case .kitty:
            return "Kitty"
        }
    }

    public var bundleIdentifier: String {
        switch self {
        case .terminal:
            return "com.apple.Terminal"
        case .iTerm2:
            return "com.googlecode.iterm2"
        case .ghostty:
            return "com.mitchellh.ghostty"
        case .warp:
            return "dev.warp.Warp-Stable"
        case .kitty:
            return "net.kovidgoyal.kitty"
        }
    }
}

/// Persisted user preferences shared across McFiles windows and platforms.
public struct AppPreferences: Sendable, Codable, Equatable {
    public static let `default` = AppPreferences()

    public var keybindingPreset: KeybindingPreset
    public var foldersFirst: Bool
    public var showHiddenFiles: Bool
    public var skipMacMetadataOnWindowsDrives: Bool
    public var defaultViewMode: FileViewMode
    public var restoreSessionOnLaunch: Bool
    public var confirmPermanentDelete: Bool
    public var preferredTerminal: TerminalApp
    public var themeID: AppThemeID
    public var appearanceMode: AppAppearanceMode
    public var launchOnHome: Bool
    public var defaultFolderViewMode: FileViewMode

    public init(
        keybindingPreset: KeybindingPreset = .macNative,
        foldersFirst: Bool = true,
        showHiddenFiles: Bool = false,
        skipMacMetadataOnWindowsDrives: Bool = true,
        defaultViewMode: FileViewMode = .details,
        restoreSessionOnLaunch: Bool = true,
        confirmPermanentDelete: Bool = true,
        preferredTerminal: TerminalApp = .terminal,
        themeID: AppThemeID = .azure,
        appearanceMode: AppAppearanceMode = .system,
        launchOnHome: Bool = true,
        defaultFolderViewMode: FileViewMode = .details
    ) {
        self.keybindingPreset = keybindingPreset
        self.foldersFirst = foldersFirst
        self.showHiddenFiles = showHiddenFiles
        self.skipMacMetadataOnWindowsDrives = skipMacMetadataOnWindowsDrives
        self.defaultViewMode = defaultViewMode
        self.restoreSessionOnLaunch = restoreSessionOnLaunch
        self.confirmPermanentDelete = confirmPermanentDelete
        self.preferredTerminal = preferredTerminal
        self.themeID = themeID
        self.appearanceMode = appearanceMode
        self.launchOnHome = launchOnHome
        self.defaultFolderViewMode = defaultFolderViewMode
    }

    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        self.keybindingPreset = try container.decode(KeybindingPreset.self, forKey: .keybindingPreset)
        self.foldersFirst = try container.decode(Bool.self, forKey: .foldersFirst)
        self.showHiddenFiles = try container.decode(Bool.self, forKey: .showHiddenFiles)
        self.skipMacMetadataOnWindowsDrives = try container.decode(Bool.self, forKey: .skipMacMetadataOnWindowsDrives)
        self.defaultViewMode = try container.decode(FileViewMode.self, forKey: .defaultViewMode)
        self.restoreSessionOnLaunch = try container.decode(Bool.self, forKey: .restoreSessionOnLaunch)
        self.confirmPermanentDelete = try container.decode(Bool.self, forKey: .confirmPermanentDelete)
        self.preferredTerminal = try container.decode(TerminalApp.self, forKey: .preferredTerminal)
        self.themeID = try container.decodeIfPresent(AppThemeID.self, forKey: .themeID) ?? .azure
        self.appearanceMode = try container.decodeIfPresent(AppAppearanceMode.self, forKey: .appearanceMode) ?? .system
        self.launchOnHome = try container.decodeIfPresent(Bool.self, forKey: .launchOnHome) ?? true
        self.defaultFolderViewMode = try container.decodeIfPresent(FileViewMode.self, forKey: .defaultFolderViewMode) ?? .details
    }
}

/// User-pinned entry displayed in the Quick Access section of the sidebar.
public struct SidebarBookmark: Identifiable, Hashable, Sendable, Codable {
    public var id: UUID
    public var label: String
    public var url: URL
    public var bookmarkData: Data?
    public var iconName: String
    public var order: Int

    public init(
        id: UUID = UUID(),
        label: String,
        url: URL,
        bookmarkData: Data? = nil,
        iconName: String = "folder",
        order: Int = 0
    ) {
        self.id = id
        self.label = label
        self.url = url
        self.bookmarkData = bookmarkData
        self.iconName = iconName
        self.order = order
    }
}

/// Serializable state of a single Explorer tab for session restore and workspaces.
public struct TabSnapshot: Identifiable, Sendable, Codable, Equatable {
    public var id: UUID
    public var url: URL
    public var viewMode: FileViewMode
    public var sortDescriptor: FileSortDescriptor
    public var filterText: String

    public init(
        id: UUID = UUID(),
        url: URL,
        viewMode: FileViewMode = .details,
        sortDescriptor: FileSortDescriptor = FileSortDescriptor(),
        filterText: String = ""
    ) {
        self.id = id
        self.url = url
        self.viewMode = viewMode
        self.sortDescriptor = sortDescriptor
        self.filterText = filterText
    }
}

/// Named layout snapshot capturing tabs and pane mode for session restore or saved workspaces.
public struct WorkspaceSnapshot: Identifiable, Sendable, Codable, Equatable {
    public var id: UUID
    public var name: String
    public var tabs: [TabSnapshot]
    public var isDualPane: Bool

    public init(
        id: UUID = UUID(),
        name: String,
        tabs: [TabSnapshot] = [],
        isDualPane: Bool = false
    ) {
        self.id = id
        self.name = name
        self.tabs = tabs
        self.isDualPane = isDualPane
    }
}
