// SPDX-License-Identifier: MIT
#if canImport(SwiftUI)
import Foundation
import McFilesCore
import McFilesDiagnostics
import McFilesFileSystem
import McFilesMTP
import McFilesRemote
import McFilesTransfers
import Observation
import SwiftUI
import UniformTypeIdentifiers
#if os(macOS)
import AppKit
#elseif os(iOS)
import UIKit
#endif

/// Which pane currently has keyboard & toolbar focus.
public enum PaneSlot: String, Sendable, Equatable {
    case primary
    case secondary
}

/// Persisted remote server bookmark entry (SMB / SFTP / WebDAV).
public struct RemoteServerEntry: Identifiable, Hashable, Sendable, Codable {
    public let id: UUID
    public var displayName: String
    public var protocolScheme: String
    public var host: String
    public var port: Int
    public var sharePath: String
    public var username: String

    public var connectionURLString: String {
        let trimmedHost = host.trimmingCharacters(in: .whitespacesAndNewlines)
        let normalizedPath = sharePath.hasPrefix("/") || sharePath.isEmpty ? sharePath : "/\(sharePath)"
        let defaultPort: Int
        switch protocolScheme.lowercased() {
        case "smb": defaultPort = 445
        case "sftp": defaultPort = 22
        case "webdav", "http": defaultPort = 80
        case "webdavs", "https": defaultPort = 443
        default: defaultPort = port
        }
        let portSegment = (port > 0 && port != defaultPort) ? ":\(port)" : ""
        return "\(protocolScheme.lowercased())://\(trimmedHost)\(portSegment)\(normalizedPath)"
    }

    public init(
        id: UUID = UUID(),
        displayName: String,
        protocolScheme: String = "smb",
        host: String,
        port: Int = 445,
        sharePath: String = "",
        username: String = ""
    ) {
        self.id = id
        self.displayName = displayName
        self.protocolScheme = protocolScheme
        self.host = host
        self.port = port
        self.sharePath = sharePath
        self.username = username
    }
}

/// Independent navigation, listing, selection, sort, and filter state for one Explorer tab/pane.
public struct PaneState: Identifiable, Sendable, Equatable {
    public let id: UUID
    public var title: String
    public var currentURL: URL
    public var isHome: Bool
    public var backStack: [URL]
    public var forwardStack: [URL]
    public var items: [FileItem]
    public var selectedIDs: Set<URL>
    public var sortDescriptor: FileSortDescriptor
    public var filterText: String
    public var isLoading: Bool
    public var errorMessage: String?

    public var canGoBack: Bool { !backStack.isEmpty }
    public var canGoForward: Bool { !forwardStack.isEmpty }
    public var canGoUp: Bool {
        let parent = currentURL.standardizedFileURL.deletingLastPathComponent()
        return parent.path != currentURL.standardizedFileURL.path
    }

    public init(
        id: UUID = UUID(),
        url: URL,
        title: String? = nil,
        sortDescriptor: FileSortDescriptor = FileSortDescriptor(),
        isHome: Bool = false
    ) {
        let standardized = url.standardizedFileURL
        self.id = id
        self.currentURL = standardized
        self.isHome = isHome
        self.title = title ?? (isHome ? "Home" : Self.displayTitle(for: standardized))
        self.backStack = []
        self.forwardStack = []
        self.items = []
        self.selectedIDs = []
        self.sortDescriptor = sortDescriptor
        self.filterText = ""
        self.isLoading = false
        self.errorMessage = nil
    }

    public static func displayTitle(for url: URL) -> String {
        let standardized = url.standardizedFileURL
        if standardized.path == "/" {
            #if os(macOS)
            return "This Mac"
            #else
            return "On My Device"
            #endif
        }
        let component = standardized.lastPathComponent
        return component.isEmpty ? standardized.path : component
    }
}

/// Formatting and visual metadata helpers shared across Explorer views.
public enum ExplorerFormatting {
    public static func byteCount(_ bytes: Int64) -> String {
        ByteCountFormatter.string(fromByteCount: max(0, bytes), countStyle: .file)
    }

    public static func shortDate(_ date: Date?) -> String {
        guard let date else { return "—" }
        let calendar = Calendar.current
        if calendar.isDateInToday(date) {
            return "Today, " + date.formatted(date: .omitted, time: .shortened)
        }
        if calendar.isDateInYesterday(date) {
            return "Yesterday, " + date.formatted(date: .omitted, time: .shortened)
        }
        return date.formatted(date: .abbreviated, time: .shortened)
    }

    public static func relativeDate(_ date: Date?) -> String {
        guard let date else { return "—" }
        let interval = Date().timeIntervalSince(date)
        let calendar = Calendar.current
        if interval >= 0 && interval < 60 {
            return "Just now"
        }
        if interval >= 60 && interval < 3_600 {
            let mins = Int(interval / 60)
            return "\(mins)m ago"
        }
        if interval >= 3_600 && interval < 86_400 && calendar.isDateInToday(date) {
            let hrs = Int(interval / 3_600)
            return "\(hrs)h ago"
        }
        if calendar.isDateInYesterday(date) {
            return "Yesterday"
        }
        if interval >= 0 && interval < 7 * 86_400 {
            let days = max(2, Int(interval / 86_400))
            return "\(days) days ago"
        }
        return date.formatted(date: .abbreviated, time: .omitted)
    }

    public static func speed(_ bytesPerSecond: Double) -> String {
        guard bytesPerSecond > 0 else { return "—" }
        return "\(byteCount(Int64(bytesPerSecond)))/s"
    }

    public static func posixString(_ mode: Int?) -> String {
        guard let mode else { return "—" }
        let octal = String(mode & 0o777, radix: 8)
        let padded = String(repeating: "0", count: max(0, 3 - octal.count)) + octal
        return "\(padded) (\(symbolicPermissions(mode)))"
    }

    public static func symbolicPermissions(_ mode: Int) -> String {
        let bits = [
            (0o400, "r"), (0o200, "w"), (0o100, "x"),
            (0o040, "r"), (0o020, "w"), (0o010, "x"),
            (0o004, "r"), (0o002, "w"), (0o001, "x")
        ]
        return bits.map { (mode & $0.0) != 0 ? $0.1 : "-" }.joined()
    }

    public static func symbolName(for item: FileItem) -> String {
        if item.kind == .directory {
            switch item.name.lowercased() {
            case "desktop": return "menubar.dock.rectangle"
            case "downloads": return "arrow.down.circle.fill"
            case "documents": return "doc.on.doc.fill"
            case "pictures", "photos": return "photo.fill"
            case "music": return "music.note"
            case "movies", "videos": return "film.fill"
            case "applications": return "square.grid.2x2.fill"
            default: return "folder.fill"
            }
        }
        if item.kind == .symlink || item.kind == .alias {
            return "arrowshape.turn.up.right.fill"
        }
        switch item.fileExtension {
        case "png", "jpg", "jpeg", "heic", "gif", "webp", "svg", "tiff", "raw":
            return "photo"
        case "mp4", "mov", "mkv", "avi", "webm", "m4v":
            return "film"
        case "mp3", "m4a", "wav", "flac", "aac", "ogg":
            return "waveform"
        case "pdf":
            return "doc.richtext"
        case "md", "txt", "rtf", "log", "csv", "tsv":
            return "doc.text"
        case "swift", "rs", "go", "py", "js", "ts", "tsx", "jsx", "c", "cpp", "h", "json", "yaml", "yml", "toml", "xml", "html", "css", "sh":
            return "chevron.left.forwardslash.chevron.right"
        case "zip", "tar", "gz", "7z", "rar", "dmg", "iso", "pkg":
            return "archivebox"
        case "app":
            return "app.dashed"
        default:
            return "doc"
        }
    }

    public static func volumeBadgeLabel(for volume: VolumeInfo) -> String {
        switch volume.mountAccess {
        case .readWrite:
            if volume.filesystemType == .ntfs {
                return "NTFS RW"
            }
            return volume.filesystemType.rawValue
        case .readOnlyNativeNTFS:
            return "NTFS RO"
        case .readOnlyHibernated:
            return "NTFS ⚠"
        case .readOnlyDirty:
            return "\(volume.filesystemType.rawValue) ⚠"
        case .readOnlyWriteProtected:
            return "Locked"
        case .readOnlyPermissions:
            return "\(volume.filesystemType.rawValue) RO"
        case .unmounted:
            return "⚠ Check"
        case .unsupported:
            return volume.filesystemType.rawValue
        }
    }

    public static func badgeTone(for volume: VolumeInfo) -> FilesystemBadgeTone {
        switch volume.mountAccess {
        case .readWrite:
            return volume.filesystemType == .ntfs ? .positive : .neutral
        case .readOnlyNativeNTFS, .readOnlyPermissions, .readOnlyWriteProtected:
            return .warning
        case .readOnlyHibernated, .readOnlyDirty, .unmounted, .unsupported:
            return .critical
        }
    }

    public static func defaultHomeURL() -> URL {
        #if os(macOS)
        return FileManager.default.homeDirectoryForCurrentUser
        #else
        return FileManager.default.urls(for: .documentDirectory, in: .userDomainMask).first
            ?? URL(fileURLWithPath: NSHomeDirectory())
        #endif
    }

    public static func defaultBookmarks() -> [URL] {
        #if os(macOS)
        let home = FileManager.default.homeDirectoryForCurrentUser
        return [
            home.appendingPathComponent("Desktop"),
            home.appendingPathComponent("Downloads"),
            home.appendingPathComponent("Documents"),
            home.appendingPathComponent("Pictures")
        ]
        #else
        let docs = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask).first
            ?? URL(fileURLWithPath: NSHomeDirectory())
        return [docs]
        #endif
    }

    /// Standard 4 colorful Quick Access tile folders displayed on the Home Dashboard.
    public static func homeDashboardFolders() -> [(title: String, url: URL, hex: String, symbol: String)] {
        #if os(macOS)
        let home = FileManager.default.homeDirectoryForCurrentUser
        return [
            ("Documents", home.appendingPathComponent("Documents").standardizedFileURL, ExplorerTokens.tileDocumentsHex, "doc.text.fill"),
            ("Pictures", home.appendingPathComponent("Pictures").standardizedFileURL, ExplorerTokens.tilePicturesHex, "photo.fill"),
            ("Downloads", home.appendingPathComponent("Downloads").standardizedFileURL, ExplorerTokens.tileDownloadsHex, "arrow.down"),
            ("Music", home.appendingPathComponent("Music").standardizedFileURL, ExplorerTokens.tileMusicHex, "music.note")
        ]
        #else
        let docs = defaultHomeURL().standardizedFileURL
        return [
            ("Documents", docs, ExplorerTokens.tileDocumentsHex, "doc.text.fill"),
            ("Pictures", docs.appendingPathComponent("Pictures").standardizedFileURL, ExplorerTokens.tilePicturesHex, "photo.fill"),
            ("Downloads", docs.appendingPathComponent("Downloads").standardizedFileURL, ExplorerTokens.tileDownloadsHex, "arrow.down"),
            ("Music", docs.appendingPathComponent("Music").standardizedFileURL, ExplorerTokens.tileMusicHex, "music.note")
        ]
        #endif
    }

    public static func etaString(_ seconds: Double?) -> String {
        guard let seconds, seconds.isFinite, seconds > 0 else { return "Calculating…" }
        let rounded = Int(seconds.rounded())
        if rounded < 5 {
            return "A few seconds remaining"
        }
        if rounded < 60 {
            return "About \(rounded) seconds remaining"
        }
        let mins = rounded / 60
        let secs = rounded % 60
        if mins < 60 {
            return secs > 0 ? "About \(mins)m \(secs)s remaining" : "About \(mins) minute\(mins == 1 ? "" : "s") remaining"
        }
        let hrs = mins / 60
        return "About \(hrs)h \(mins % 60)m remaining"
    }
}

/// Visual tone for compact filesystem status badges.
public enum FilesystemBadgeTone: String, Sendable, Equatable {
    case neutral
    case positive
    case warning
    case critical
}

/// Per-folder view, sort, density, and grouping preference persisted across sessions.
public struct FolderViewPreference: Sendable, Codable, Equatable {
    public var viewMode: FileViewMode
    public var sortField: SortField
    public var sortDirection: SortDirection
    public var isCompactRowDensity: Bool
    public var groupingMode: String

    public init(
        viewMode: FileViewMode,
        sortField: SortField,
        sortDirection: SortDirection,
        isCompactRowDensity: Bool,
        groupingMode: String
    ) {
        self.viewMode = viewMode
        self.sortField = sortField
        self.sortDirection = sortDirection
        self.isCompactRowDensity = isCompactRowDensity
        self.groupingMode = groupingMode
    }
}

/// Shared `@Observable @MainActor` state store driving McManager across macOS and iOS/iPadOS.
@Observable
@MainActor
public final class ExplorerStore {
    private enum DefaultsKey {
        static let bookmarks = "io.mcfiles.bookmarks"
        static let showHiddenFiles = "io.mcfiles.showHiddenFiles"
        static let showFileExtensions = "io.mcfiles.showFileExtensions"
        static let showItemCheckboxes = "io.mcfiles.showItemCheckboxes"
        static let rememberViewPerFolder = "io.mcfiles.rememberViewPerFolder"
        static let perFolderViewPrefs = "io.mcfiles.perFolderViewPrefs"
        static let showPreviewPane = "io.mcfiles.showPreviewPane"
        static let viewMode = "io.mcfiles.viewMode"
        static let keybindingPreset = "io.mcfiles.keybindingPreset"
        static let foldersFirst = "io.mcfiles.foldersFirst"
        static let skipMacMetadata = "io.mcfiles.skipMacMetadata"
        static let remoteServers = "io.mcfiles.remoteServers"
        static let appearanceMode = "io.mcfiles.appearanceMode"
        static let accentThemeHex = "io.mcfiles.accentThemeHex"
        static let landingScreenMode = "io.mcfiles.landingScreenMode"
        static let lastVisitedPath = "io.mcfiles.lastVisitedPath"
        static let compactRowDensity = "io.mcfiles.compactRowDensity"
        static let groupingMode = "io.mcfiles.groupingMode"
        static let savedSearches = "io.mcfiles.savedSearches"
    }

    // MARK: - Backend Coordinators (34/34 Services Wired)
    public let backend: ExplorerBackendCoordinator
    public let hardwareDiagnostics: HardwareDiagnosticsCoordinator
    public let companion: CompanionCoordinator
    public let shortcutStore: CustomShortcutStore

    // MARK: - Tabs & Panes
    public var tabs: [PaneState]
    public var activeTabIndex: Int
    public var closedTabs: [PaneState] = []
    public var isDualPaneEnabled: Bool = false
    public var secondaryPane: PaneState
    public var focusedPaneSlot: PaneSlot = .primary

    // MARK: - Clipboard (Cut ghosts items!)
    public var clipboardURLs: [URL] = []
    public var clipboardIsCut: Bool = false

    // MARK: - View & Preferences
    public var showHiddenFiles: Bool {
        didSet {
            UserDefaults.standard.set(showHiddenFiles, forKey: DefaultsKey.showHiddenFiles)
            syncAppPreferences()
            refreshAllVisiblePanes()
        }
    }
    public var showFileExtensions: Bool {
        didSet {
            UserDefaults.standard.set(showFileExtensions, forKey: DefaultsKey.showFileExtensions)
        }
    }
    public var showItemCheckboxes: Bool {
        didSet {
            UserDefaults.standard.set(showItemCheckboxes, forKey: DefaultsKey.showItemCheckboxes)
        }
    }
    public var rememberViewPerFolder: Bool {
        didSet {
            UserDefaults.standard.set(rememberViewPerFolder, forKey: DefaultsKey.rememberViewPerFolder)
        }
    }
    public var showPreviewPane: Bool {
        didSet { UserDefaults.standard.set(showPreviewPane, forKey: DefaultsKey.showPreviewPane) }
    }
    public var viewMode: FileViewMode {
        didSet {
            UserDefaults.standard.set(viewMode.rawValue, forKey: DefaultsKey.viewMode)
            syncAppPreferences()
            saveCurrentFolderViewPreference()
        }
    }
    public var keybindingPreset: KeybindingPreset {
        didSet {
            UserDefaults.standard.set(keybindingPreset.rawValue, forKey: DefaultsKey.keybindingPreset)
            syncAppPreferences()
        }
    }
    public var foldersFirst: Bool {
        didSet {
            UserDefaults.standard.set(foldersFirst, forKey: DefaultsKey.foldersFirst)
            applyGlobalFoldersFirst(foldersFirst)
            syncAppPreferences()
        }
    }
    public var skipMacMetadataOnWindowsDrives: Bool {
        didSet {
            UserDefaults.standard.set(skipMacMetadataOnWindowsDrives, forKey: DefaultsKey.skipMacMetadata)
            syncAppPreferences()
        }
    }
    public var appearanceMode: AppearanceMode {
        didSet { UserDefaults.standard.set(appearanceMode.rawValue, forKey: DefaultsKey.appearanceMode) }
    }
    public var accentThemeHex: String {
        didSet { UserDefaults.standard.set(accentThemeHex, forKey: DefaultsKey.accentThemeHex) }
    }
    public var landingScreenMode: LandingScreenMode {
        didSet { UserDefaults.standard.set(landingScreenMode.rawValue, forKey: DefaultsKey.landingScreenMode) }
    }
    public var isCompactRowDensity: Bool {
        didSet {
            UserDefaults.standard.set(isCompactRowDensity, forKey: DefaultsKey.compactRowDensity)
            saveCurrentFolderViewPreference()
        }
    }
    public var groupingMode: FileGroupingMode {
        didSet {
            UserDefaults.standard.set(groupingMode.rawValue, forKey: DefaultsKey.groupingMode)
            saveCurrentFolderViewPreference()
        }
    }
    private var perFolderViewPrefs: [String: FolderViewPreference] = [:]
    private var isApplyingFolderViewPref: Bool = false

    public var accentColor: Color {
        Color(mcHex: accentThemeHex)
    }

    public var resolvedFileFlowPalette: FileFlowPalette {
        backend.resolvedPalette(for: accentThemeHex, isDark: appearanceMode == .dark)
    }

    // MARK: - Home Dashboard, Search & Tags
    public var homeTileCounts: [URL: Int] = [:]
    public var recentFiles: [RecentFileEntry] = []
    public var isLoadingHome: Bool = false

    public var isSearchMode: Bool = false
    public var searchQuery: String = ""
    public var searchTypeFilter: SearchTypeFilter = .all
    public var searchDateFilter: SearchDateFilter = .anyTime
    public var searchSizeFilter: SearchSizeFilter = .any
    public var searchResults: [SearchResultEntry] = []
    public var isSearching: Bool = false
    public var activeTagFilter: String?
    public var savedSearchPresets: [SavedSearchPreset] = SavedSearchPreset.defaults
    public var activeSavedSearchPresetID: UUID?

    public var cloudServices: [(name: String, url: URL, symbol: String)] = []

    // MARK: - Volumes, Diagnostics, Transfers, Remote
    public var volumes: [VolumeInfo] = []
    public var activeDiagnosticReport: DiagnosticReport?
    public var dismissedBannerVolumeIDs: Set<String> = []
    public var transferJobs: [TransferJobSnapshot] = []
    public var transferHUDInfoByID: [UUID: TransferHUDInfo] = [:]
    public var isTransferHUDDismissed: Bool = false
    public var companionHosts: [CompanionHostInfo] = []
    public var remoteServers: [RemoteServerEntry] = []
    public var bookmarks: [URL] = []

    // MARK: - Sheet & Dialog Flags
    public var showDriveDoctor: Bool = false
    public var showConvertWizard: Bool = false
    public var showCommandPalette: Bool = false
    public var showBatchRename: Bool = false
    public var showProperties: Bool = false
    public var showTransferQueue: Bool = false
    public var showCompanionPairing: Bool = false
    public var showSettings: Bool = false
    public var showRemoteConnect: Bool = false
    public var showDuplicateFinder: Bool = false
    public var showStorageUsage: Bool = false
    public var showMTPDevices: Bool = false
    public var showShortcutEditor: Bool = false
    public var showPermanentDeleteConfirmation: Bool = false
    public var showNewFolderDialog: Bool = false
    public var showNewFileDialog: Bool = false
    public var pendingNewFileExtension: String = "txt"
    public var quickLookURL: URL?
    public var activeConflictPrompt: ConflictPrompt?

    // MARK: - Focus / Action Request Tokens
    public var omnibarEditRequestToken: Int = 0
    public var searchFocusRequestToken: Int = 0
    public var renameRequestToken: Int = 0
    public var statusToastMessage: String?

    // MARK: - Platform Hooks (wired by macOS/iOS app targets)
    public var onOpenInTerminal: ((URL) -> Void)?
    public var onRevealInFinder: ((URL) -> Void)?
    public var onEjectVolume: ((VolumeInfo) -> Void)?
    public var onQuickLookToggle: (([URL]) -> Void)?
    public var onOpenWithApp: ((URL) -> Void)?
    public var nativeDetailsRenderer: ((PaneSlot, ExplorerStore) -> AnyView)?

    // MARK: - Companion Pairing Metadata
    public var companionPairingToken: String = String(UUID().uuidString.prefix(8)).uppercased()
    public var companionPort: Int = 8765

    // MARK: - Internal Task Tracking
    private var loadTasks: [UUID: Task<Void, Never>] = [:]
    private var homeLoadTask: Task<Void, Never>?
    private var searchTask: Task<Void, Never>?
    private var transferPausedIDs: Set<UUID> = []
    private var transferCancelledIDs: Set<UUID> = []
    private var toastTask: Task<Void, Never>?
    private var conflictContinuation: CheckedContinuation<ConflictResolutionDecision, Never>?

    // MARK: - Initialization
    public init(initialURL: URL? = nil, seedDefaultVolumes: Bool = true) {
        let defaults = UserDefaults.standard
        let resolvedHidden = defaults.object(forKey: DefaultsKey.showHiddenFiles) as? Bool ?? false
        let resolvedExtensions = defaults.object(forKey: DefaultsKey.showFileExtensions) as? Bool ?? true
        let resolvedCheckboxes = defaults.object(forKey: DefaultsKey.showItemCheckboxes) as? Bool ?? false
        let resolvedRememberFolder = defaults.object(forKey: DefaultsKey.rememberViewPerFolder) as? Bool ?? true
        let resolvedPreview = defaults.object(forKey: DefaultsKey.showPreviewPane) as? Bool ?? false
        let resolvedFoldersFirst = defaults.object(forKey: DefaultsKey.foldersFirst) as? Bool ?? true
        let resolvedSkipMeta = defaults.object(forKey: DefaultsKey.skipMacMetadata) as? Bool ?? true
        let resolvedViewMode = FileViewMode(rawValue: defaults.string(forKey: DefaultsKey.viewMode) ?? "") ?? .details
        let resolvedPreset = KeybindingPreset(rawValue: defaults.string(forKey: DefaultsKey.keybindingPreset) ?? "") ?? .macNative
        let resolvedAppearance = AppearanceMode(rawValue: defaults.string(forKey: DefaultsKey.appearanceMode) ?? "") ?? .system
        let resolvedAccentHex = defaults.string(forKey: DefaultsKey.accentThemeHex) ?? ExplorerTokens.accentLightHex
        let resolvedLanding = LandingScreenMode(rawValue: defaults.string(forKey: DefaultsKey.landingScreenMode) ?? "") ?? .home
        let resolvedCompact = defaults.object(forKey: DefaultsKey.compactRowDensity) as? Bool ?? true
        let resolvedGrouping = FileGroupingMode(rawValue: defaults.string(forKey: DefaultsKey.groupingMode) ?? "") ?? .none

        let defaultHome = ExplorerFormatting.defaultHomeURL().standardizedFileURL
        let lastVisitedURL: URL? = defaults.string(forKey: DefaultsKey.lastVisitedPath).flatMap { path in
            let url = URL(fileURLWithPath: path).standardizedFileURL
            var isDir: ObjCBool = false
            return FileManager.default.fileExists(atPath: url.path, isDirectory: &isDir) && isDir.boolValue ? url : nil
        }

        let startURL: URL
        let openHomeOnLaunch: Bool
        if let explicit = initialURL {
            startURL = explicit.standardizedFileURL
            openHomeOnLaunch = false
        } else if resolvedLanding == .lastFolder, let lastVisitedURL {
            startURL = lastVisitedURL
            openHomeOnLaunch = false
        } else {
            startURL = defaultHome
            openHomeOnLaunch = resolvedLanding == .home
        }

        let sort = FileSortDescriptor(field: .name, direction: .ascending, foldersFirst: resolvedFoldersFirst)
        let firstTab = PaneState(url: startURL, sortDescriptor: sort, isHome: openHomeOnLaunch)
        let secondTab = PaneState(url: startURL, sortDescriptor: sort, isHome: false)

        self.backend = ExplorerBackendCoordinator()
        self.hardwareDiagnostics = HardwareDiagnosticsCoordinator()
        self.companion = CompanionCoordinator()
        self.shortcutStore = CustomShortcutStore()

        self.showHiddenFiles = resolvedHidden
        self.showFileExtensions = resolvedExtensions
        self.showItemCheckboxes = resolvedCheckboxes
        self.rememberViewPerFolder = resolvedRememberFolder
        self.showPreviewPane = resolvedPreview
        self.viewMode = resolvedViewMode
        self.keybindingPreset = resolvedPreset
        self.foldersFirst = resolvedFoldersFirst
        self.skipMacMetadataOnWindowsDrives = resolvedSkipMeta
        self.appearanceMode = resolvedAppearance
        self.accentThemeHex = resolvedAccentHex
        self.landingScreenMode = resolvedLanding
        self.isCompactRowDensity = resolvedCompact
        self.groupingMode = resolvedGrouping
        if let rawPrefs = defaults.data(forKey: DefaultsKey.perFolderViewPrefs),
           let decoded = try? JSONDecoder().decode([String: FolderViewPreference].self, from: rawPrefs) {
            self.perFolderViewPrefs = decoded
        }

        self.tabs = [firstTab]
        self.activeTabIndex = 0
        self.secondaryPane = secondTab
        self.bookmarks = Self.loadBookmarks()
        self.remoteServers = Self.loadRemoteServers()
        self.cloudServices = Self.discoverCloudServices()

        if seedDefaultVolumes {
            self.volumes = Self.discoverInitialVolumes()
            Task { @MainActor [weak self] in
                await self?.refreshDiskInventoryFromDiagnostics()
            }
        }
        syncAppPreferences()
        loadHomeDashboard()
        if !openHomeOnLaunch {
            loadDirectory(for: .primary)
        }
    }

    // MARK: - Computed Helpers
    public var safeActiveTabIndex: Int {
        guard !tabs.isEmpty else { return 0 }
        return min(max(0, activeTabIndex), tabs.count - 1)
    }

    public var currentPane: PaneState {
        if isDualPaneEnabled && focusedPaneSlot == .secondary {
            return secondaryPane
        }
        return tabs[safeActiveTabIndex]
    }

    public var currentURL: URL {
        currentPane.currentURL
    }

    public var activeVolume: VolumeInfo? {
        volume(containing: currentURL)
    }

    public var attentionVolume: VolumeInfo? {
        volumes.first { $0.needsAttention && !dismissedBannerVolumeIDs.contains($0.id) }
    }

    public var attentionVolumeCount: Int {
        volumes.filter(\.needsAttention).count
    }

    public var activeTransferJobs: [TransferJobSnapshot] {
        transferJobs.filter { $0.state == .running || $0.state == .queued || $0.state == .paused || $0.state == .verifying }
    }

    public var selectedItems: [FileItem] {
        let pane = currentPane
        return pane.items.filter { pane.selectedIDs.contains($0.id) }
    }

    public var selectedTotalBytes: Int64 {
        selectedItems.reduce(0) { $0 + $1.sizeBytes }
    }

    public var primaryFilteredItems: [FileItem] {
        filteredItems(for: tabs[safeActiveTabIndex])
    }

    public var secondaryFilteredItems: [FileItem] {
        filteredItems(for: secondaryPane)
    }

    public var companionLocalURLString: String {
        #if os(macOS)
        let rawHost = Host.current().localizedName ?? ProcessInfo.processInfo.hostName
        #elseif os(iOS)
        let rawHost = UIDevice.current.name
        #else
        let rawHost = ProcessInfo.processInfo.hostName
        #endif
        let slug = rawHost
            .lowercased()
            .replacingOccurrences(of: " ", with: "-")
            .filter { $0.isLetter || $0.isNumber || $0 == "-" }
        let safeHost = slug.isEmpty ? "mac" : slug
        return "http://\(safeHost).local:\(companionPort)"
    }

    public func isCutURL(_ url: URL) -> Bool {
        clipboardIsCut && clipboardURLs.contains(url.standardizedFileURL)
    }

    public var filteredSearchResults: [SearchResultEntry] {
        searchResults.filter { entry in
            searchTypeFilter.matches(item: entry.item) &&
            searchDateFilter.matches(date: entry.item.modifiedAt) &&
            searchSizeFilter.matches(item: entry.item)
        }
    }

    public func filteredItems(for pane: PaneState) -> [FileItem] {
        let query = pane.filterText.trimmingCharacters(in: .whitespacesAndNewlines)
        var base: [FileItem]
        if query.isEmpty {
            base = pane.items
        } else {
            base = pane.items.filter {
                $0.name.localizedCaseInsensitiveContains(query) ||
                $0.typeDescription.localizedCaseInsensitiveContains(query)
            }
        }
        if let activeTag = activeTagFilter {
            base = base.filter { item in
                item.tags.contains { $0.caseInsensitiveCompare(activeTag) == .orderedSame }
            }
        }
        let sorted = FileSorter.sort(base, using: pane.sortDescriptor)
        let cutSet = clipboardIsCut ? Set(clipboardURLs.map(\.standardizedFileURL)) : []
        if cutSet.isEmpty {
            return sorted
        }
        return sorted.map { item in
            var copy = item
            copy.isCutGhost = cutSet.contains(item.url.standardizedFileURL)
            return copy
        }
    }

    public func volume(containing url: URL) -> VolumeInfo? {
        let targetPath = url.standardizedFileURL.path
        return volumes
            .compactMap { vol -> (VolumeInfo, Int)? in
                guard let mountPath = vol.mountURL?.standardizedFileURL.path else { return nil }
                if targetPath == mountPath || targetPath.hasPrefix(mountPath == "/" ? "/" : mountPath + "/") {
                    return (vol, mountPath.count)
                }
                return nil
            }
            .max(by: { $0.1 < $1.1 })?
            .0
    }

    // MARK: - Pane Mutation Helper
    private func mutatePane(slot: PaneSlot, _ body: (inout PaneState) -> Void) {
        if slot == .secondary && isDualPaneEnabled {
            body(&secondaryPane)
        } else {
            guard !tabs.isEmpty else { return }
            body(&tabs[safeActiveTabIndex])
        }
    }

    public func pane(for slot: PaneSlot) -> PaneState {
        if slot == .secondary {
            return secondaryPane
        }
        return tabs[safeActiveTabIndex]
    }

    // MARK: - Tabs & Dual Pane
    public func newTab(at url: URL? = nil) {
        let openHome = (url == nil && landingScreenMode == .home)
        let target = (url ?? ExplorerFormatting.defaultHomeURL()).standardizedFileURL
        let sort = FileSortDescriptor(
            field: currentPane.sortDescriptor.field,
            direction: currentPane.sortDescriptor.direction,
            foldersFirst: foldersFirst
        )
        let tab = PaneState(url: target, sortDescriptor: sort, isHome: openHome)
        tabs.append(tab)
        activeTabIndex = tabs.count - 1
        focusedPaneSlot = .primary
        isSearchMode = false
        if openHome {
            loadHomeDashboard()
        } else {
            loadDirectory(for: .primary)
        }
    }

    public func selectTab(at index: Int) {
        guard tabs.indices.contains(index) else { return }
        activeTabIndex = index
        focusedPaneSlot = .primary
        isSearchMode = false
        if tabs[index].isHome {
            if recentFiles.isEmpty && !isLoadingHome {
                loadHomeDashboard()
            }
        } else if tabs[index].items.isEmpty && !tabs[index].isLoading {
            loadDirectory(for: .primary)
        }
    }

    public func closeTab(at index: Int) {
        guard tabs.indices.contains(index) else { return }
        if tabs.count == 1 {
            // Keep at least one tab open; reset to Home dashboard.
            navigateHome(in: .primary)
            return
        }
        let removed = tabs.remove(at: index)
        loadTasks[removed.id]?.cancel()
        loadTasks[removed.id] = nil
        closedTabs.append(removed)
        if closedTabs.count > 20 {
            closedTabs.removeFirst(closedTabs.count - 20)
        }
        if activeTabIndex >= tabs.count {
            activeTabIndex = tabs.count - 1
        }
    }

    public func closeActiveTab() {
        closeTab(at: safeActiveTabIndex)
    }

    public func moveTab(from sourceIndex: Int, to destinationIndex: Int) {
        guard tabs.indices.contains(sourceIndex),
              tabs.indices.contains(destinationIndex),
              sourceIndex != destinationIndex else { return }
        let activeID = tabs[safeActiveTabIndex].id
        let item = tabs.remove(at: sourceIndex)
        tabs.insert(item, at: destinationIndex)
        if let updatedActive = tabs.firstIndex(where: { $0.id == activeID }) {
            activeTabIndex = updatedActive
        }
    }

    public func duplicateTab(at index: Int) {
        guard tabs.indices.contains(index) else { return }
        let source = tabs[index]
        if source.isHome {
            newTab()
        } else {
            newTab(at: source.currentURL)
        }
    }

    public func closeOtherTabs(keepingIndex: Int) {
        guard tabs.indices.contains(keepingIndex) else { return }
        let kept = tabs[keepingIndex]
        tabs = [kept]
        activeTabIndex = 0
        focusedPaneSlot = .primary
    }

    public func reopenClosedTab() {
        guard let restored = closedTabs.popLast() else { return }
        tabs.append(restored)
        activeTabIndex = tabs.count - 1
        focusedPaneSlot = .primary
        isSearchMode = false
        if restored.isHome {
            loadHomeDashboard()
        } else {
            loadDirectory(for: .primary)
        }
    }

    public func toggleDualPane() {
        isDualPaneEnabled.toggle()
        if isDualPaneEnabled {
            isSearchMode = false
            if secondaryPane.items.isEmpty && !secondaryPane.isLoading {
                secondaryPane.currentURL = currentURL
                secondaryPane.isHome = false
                secondaryPane.title = PaneState.displayTitle(for: currentURL)
                loadDirectory(for: .secondary)
            }
        } else {
            focusedPaneSlot = .primary
        }
    }

    // MARK: - Navigation
    public func navigateHome(in slot: PaneSlot? = nil) {
        let targetSlot = slot ?? focusedPaneSlot
        isSearchMode = false
        searchQuery = ""
        activeTagFilter = nil
        mutatePane(slot: targetSlot) { pane in
            if !pane.isHome {
                pane.backStack.append(pane.currentURL)
                pane.forwardStack.removeAll()
            }
            pane.isHome = true
            pane.title = "Home"
            pane.selectedIDs.removeAll()
            pane.filterText = ""
            pane.errorMessage = nil
        }
        loadHomeDashboard()
    }

    public func navigate(to url: URL, in slot: PaneSlot? = nil, recordHistory: Bool = true) {
        let targetSlot = slot ?? focusedPaneSlot
        let standardized = url.standardizedFileURL
        isSearchMode = false
        activeTagFilter = nil
        mutatePane(slot: targetSlot) { pane in
            if recordHistory && (!pane.isHome && pane.currentURL != standardized) {
                pane.backStack.append(pane.currentURL)
                pane.forwardStack.removeAll()
            }
            pane.isHome = false
            pane.currentURL = standardized
            pane.title = PaneState.displayTitle(for: standardized)
            pane.selectedIDs.removeAll()
            pane.filterText = ""
            pane.errorMessage = nil
        }
        applyFolderViewPreferenceIfRemembered(for: standardized, in: targetSlot)
        UserDefaults.standard.set(standardized.path, forKey: DefaultsKey.lastVisitedPath)
        loadDirectory(for: targetSlot)
    }

    public func navigateFromOmnibar(_ rawInput: String, in slot: PaneSlot? = nil) {
        let home = ExplorerFormatting.defaultHomeURL()
        let expanded = PathTokenizer.expandUserPath(rawInput, homeDirectory: home)
        var isDir: ObjCBool = false
        guard FileManager.default.fileExists(atPath: expanded.path, isDirectory: &isDir) else {
            showToast("Path not found: \(rawInput)")
            return
        }
        if isDir.boolValue {
            navigate(to: expanded, in: slot)
        } else {
            openFileExternally(expanded)
        }
    }

    public func goBack(in slot: PaneSlot? = nil) {
        let targetSlot = slot ?? focusedPaneSlot
        isSearchMode = false
        var destination: URL?
        mutatePane(slot: targetSlot) { pane in
            guard let prev = pane.backStack.popLast() else { return }
            pane.forwardStack.append(pane.currentURL)
            pane.isHome = false
            pane.currentURL = prev
            pane.title = PaneState.displayTitle(for: prev)
            pane.selectedIDs.removeAll()
            destination = prev
        }
        if destination != nil {
            loadDirectory(for: targetSlot)
        }
    }

    public func goForward(in slot: PaneSlot? = nil) {
        let targetSlot = slot ?? focusedPaneSlot
        isSearchMode = false
        var destination: URL?
        mutatePane(slot: targetSlot) { pane in
            guard let next = pane.forwardStack.popLast() else { return }
            pane.backStack.append(pane.currentURL)
            pane.isHome = false
            pane.currentURL = next
            pane.title = PaneState.displayTitle(for: next)
            pane.selectedIDs.removeAll()
            destination = next
        }
        if destination != nil {
            loadDirectory(for: targetSlot)
        }
    }

    public func goUp(in slot: PaneSlot? = nil) {
        let targetSlot = slot ?? focusedPaneSlot
        let current = pane(for: targetSlot).currentURL.standardizedFileURL
        let parent = current.deletingLastPathComponent()
        guard parent.path != current.path else { return }
        navigate(to: parent, in: targetSlot)
    }

    public func refresh(in slot: PaneSlot? = nil) {
        let targetSlot = slot ?? focusedPaneSlot
        if isSearchMode {
            performSearch(searchQuery)
        } else if pane(for: targetSlot).isHome {
            loadHomeDashboard()
        } else {
            loadDirectory(for: targetSlot)
        }
    }

    public func refreshAllVisiblePanes() {
        loadDirectory(for: .primary)
        if isDualPaneEnabled {
            loadDirectory(for: .secondary)
        }
    }

    public func openItem(_ item: FileItem, in slot: PaneSlot? = nil) {
        if item.isDirectoryLike {
            navigate(to: item.url, in: slot)
        } else {
            openFileExternally(item.url)
        }
    }

    public func openSelected() {
        let items = selectedItems
        guard let first = items.first else { return }
        if items.count == 1 {
            openItem(first)
        } else {
            for item in items where !item.isDirectoryLike {
                openFileExternally(item.url)
            }
        }
    }

    public func openFileExternally(_ url: URL) {
        #if os(macOS)
        NSWorkspace.shared.open(url)
        #elseif os(iOS)
        quickLookURL = url
        #endif
    }

    public func previewSelected() {
        toggleQuickLook()
    }

    public func toggleQuickLook() {
        let urls = selectedItems.map(\.url)
        guard !urls.isEmpty else { return }
        if let onQuickLookToggle {
            onQuickLookToggle(urls)
        } else if let first = urls.first {
            quickLookURL = first
        }
    }

    public func itemDisplayName(for item: FileItem) -> String {
        if showFileExtensions || item.isDirectoryLike {
            return item.displayName
        }
        let ext = item.fileExtension
        guard !ext.isEmpty else { return item.displayName }
        let suffix = ".\(ext)"
        if item.displayName.lowercased().hasSuffix(suffix.lowercased()) {
            return String(item.displayName.dropLast(suffix.count))
        }
        return item.displayName
    }

    public func isTrashFolder(_ url: URL) -> Bool {
        let standardized = url.standardizedFileURL.path
        let trashPath = ExplorerFormatting.defaultHomeURL().appendingPathComponent(".Trash").standardizedFileURL.path
        return standardized == trashPath || standardized.hasPrefix(trashPath + "/")
    }

    public func syncAppPreferences() {
        var prefs = backend.loadPreferences()
        prefs.defaultViewMode = viewMode
        prefs.showHiddenFiles = showHiddenFiles
        prefs.foldersFirst = foldersFirst
        prefs.skipMacMetadataOnWindowsDrives = skipMacMetadataOnWindowsDrives
        prefs.keybindingPreset = keybindingPreset
        prefs.defaultSort = currentPane.sortDescriptor
        backend.savePreferences(prefs)
    }

    public func undoLastOperation() {
        Task {
            do {
                let record = try await backend.undo()
                refreshAllVisiblePanes()
                showToast("Undid: \(record.description)")
            } catch {
                showToast("Nothing to undo")
            }
        }
    }

    public func redoLastOperation() {
        Task {
            do {
                let record = try await backend.redo()
                refreshAllVisiblePanes()
                showToast("Redid: \(record.description)")
            } catch {
                showToast("Nothing to redo")
            }
        }
    }

    public func openMTPDevices() {
        showMTPDevices = true
        Task {
            await hardwareDiagnostics.checkHelperAvailability()
            await hardwareDiagnostics.refreshAllMTPAndADB()
            _ = await hardwareDiagnostics.scanMTPConflicts()
        }
    }

    public func resolveConflict(_ decision: ConflictResolutionDecision) {
        activeConflictPrompt = nil
        conflictContinuation?.resume(returning: decision)
        conflictContinuation = nil
    }

    private func promptConflict(
        source: URL,
        destination: URL,
        remainingCount: Int
    ) async -> ConflictResolutionDecision {
        let srcItem = try? await backend.stat(at: source)
        let dstItem = try? await backend.stat(at: destination)
        let prompt = ConflictPrompt(
            source: srcItem.map(ConflictItemMetadata.init(fileItem:))
                ?? ConflictItemMetadata(url: source, name: source.lastPathComponent, sizeBytes: 0, modifiedAt: nil, isDirectory: false),
            destination: dstItem.map(ConflictItemMetadata.init(fileItem:))
                ?? ConflictItemMetadata(url: destination, name: destination.lastPathComponent, sizeBytes: 0, modifiedAt: nil, isDirectory: false),
            remainingCount: remainingCount
        )
        activeConflictPrompt = prompt
        return await withCheckedContinuation { continuation in
            conflictContinuation = continuation
        }
    }

    // MARK: - Selection, Filtering & Sorting
    public func setSelection(_ ids: Set<URL>, in slot: PaneSlot? = nil) {
        let targetSlot = slot ?? focusedPaneSlot
        mutatePane(slot: targetSlot) { pane in
            pane.selectedIDs = ids
        }
    }

    public func selectAll(in slot: PaneSlot? = nil) {
        let targetSlot = slot ?? focusedPaneSlot
        let items = filteredItems(for: pane(for: targetSlot))
        mutatePane(slot: targetSlot) { pane in
            pane.selectedIDs = Set(items.map(\.id))
        }
    }

    public func invertSelection(in slot: PaneSlot? = nil) {
        let targetSlot = slot ?? focusedPaneSlot
        let items = filteredItems(for: pane(for: targetSlot))
        mutatePane(slot: targetSlot) { pane in
            let allIDs = Set(items.map(\.id))
            pane.selectedIDs = allIDs.subtracting(pane.selectedIDs)
        }
    }

    public func clearSelection(in slot: PaneSlot? = nil) {
        let targetSlot = slot ?? focusedPaneSlot
        mutatePane(slot: targetSlot) { pane in
            pane.selectedIDs.removeAll()
        }
    }

    public func setFilterText(_ text: String, in slot: PaneSlot? = nil) {
        let targetSlot = slot ?? focusedPaneSlot
        mutatePane(slot: targetSlot) { pane in
            pane.filterText = text
        }
    }

    public func toggleSort(field: SortField, in slot: PaneSlot? = nil) {
        let targetSlot = slot ?? focusedPaneSlot
        mutatePane(slot: targetSlot) { pane in
            if pane.sortDescriptor.field == field {
                pane.sortDescriptor.direction = pane.sortDescriptor.direction.toggled
            } else {
                pane.sortDescriptor.field = field
                pane.sortDescriptor.direction = field == .sizeBytes || field == .modifiedAt || field == .createdAt
                    ? .descending
                    : .ascending
            }
        }
        saveCurrentFolderViewPreference(for: targetSlot)
    }

    public func setSort(field: SortField, direction: SortDirection, in slot: PaneSlot? = nil) {
        let targetSlot = slot ?? focusedPaneSlot
        mutatePane(slot: targetSlot) { pane in
            pane.sortDescriptor.field = field
            pane.sortDescriptor.direction = direction
        }
        saveCurrentFolderViewPreference(for: targetSlot)
    }

    private func saveCurrentFolderViewPreference(for slot: PaneSlot? = nil) {
        guard rememberViewPerFolder, !isApplyingFolderViewPref else { return }
        let targetSlot = slot ?? focusedPaneSlot
        let targetPane = pane(for: targetSlot)
        guard !targetPane.isHome else { return }
        let key = targetPane.currentURL.standardizedFileURL.path
        perFolderViewPrefs[key] = FolderViewPreference(
            viewMode: viewMode,
            sortField: targetPane.sortDescriptor.field,
            sortDirection: targetPane.sortDescriptor.direction,
            isCompactRowDensity: isCompactRowDensity,
            groupingMode: groupingMode.rawValue
        )
        if let data = try? JSONEncoder().encode(perFolderViewPrefs) {
            UserDefaults.standard.set(data, forKey: DefaultsKey.perFolderViewPrefs)
        }
    }

    private func applyFolderViewPreferenceIfRemembered(for url: URL, in slot: PaneSlot) {
        guard rememberViewPerFolder else { return }
        guard let saved = perFolderViewPrefs[url.standardizedFileURL.path] else { return }
        isApplyingFolderViewPref = true
        defer { isApplyingFolderViewPref = false }
        viewMode = saved.viewMode
        isCompactRowDensity = saved.isCompactRowDensity
        if let group = FileGroupingMode(rawValue: saved.groupingMode) {
            groupingMode = group
        }
        mutatePane(slot: slot) { pane in
            pane.sortDescriptor.field = saved.sortField
            pane.sortDescriptor.direction = saved.sortDirection
        }
    }

    public func toggleFoldersFirst() {
        foldersFirst.toggle()
    }

    private func applyGlobalFoldersFirst(_ value: Bool) {
        for idx in tabs.indices {
            tabs[idx].sortDescriptor.foldersFirst = value
        }
        secondaryPane.sortDescriptor.foldersFirst = value
    }

    // MARK: - Async Directory Enumeration
    public func loadDirectory(for slot: PaneSlot) {
        let targetPane = pane(for: slot)
        let paneID = targetPane.id
        let directoryURL = targetPane.currentURL
        let includeHidden = showHiddenFiles

        loadTasks[paneID]?.cancel()
        mutatePane(slot: slot) { pane in
            pane.isLoading = true
            pane.errorMessage = nil
        }

        let task = Task { [weak self] in
            guard let self else { return }
            do {
                let items = try await self.backend.loadDirectory(at: directoryURL, includeHidden: includeHidden)
                guard !Task.isCancelled else { return }
                self.updatePane(id: paneID) { pane in
                    pane.isLoading = false
                    pane.items = items
                    let validIDs = Set(items.map(\.id))
                    pane.selectedIDs.formIntersection(validIDs)
                    pane.errorMessage = nil
                }
            } catch {
                guard !Task.isCancelled else { return }
                self.updatePane(id: paneID) { pane in
                    pane.isLoading = false
                    pane.items = []
                    pane.errorMessage = error.localizedDescription
                }
            }
        }
        loadTasks[paneID] = task
    }

    private func updatePane(id: UUID, _ body: (inout PaneState) -> Void) {
        if secondaryPane.id == id {
            body(&secondaryPane)
            return
        }
        if let idx = tabs.firstIndex(where: { $0.id == id }) {
            body(&tabs[idx])
        }
    }

    private nonisolated static func enumerateLocalDirectory(
        at url: URL,
        includeHidden: Bool
    ) -> Result<[FileItem], Error> {
        let fm = FileManager.default
        let keys: [URLResourceKey] = [
            .nameKey,
            .localizedNameKey,
            .isDirectoryKey,
            .isSymbolicLinkKey,
            .isPackageKey,
            .isAliasFileKey,
            .isHiddenKey,
            .isWritableKey,
            .fileSizeKey,
            .fileAllocatedSizeKey,
            .creationDateKey,
            .contentModificationDateKey,
            .localizedTypeDescriptionKey,
            .tagNamesKey
        ]

        do {
            let options: FileManager.DirectoryEnumerationOptions = includeHidden ? [] : [.skipsHiddenFiles]
            let urls = try fm.contentsOfDirectory(
                at: url,
                includingPropertiesForKeys: keys,
                options: options
            )

            var items: [FileItem] = []
            items.reserveCapacity(urls.count)

            for childURL in urls {
                let values = try? childURL.resourceValues(forKeys: Set(keys))
                let isDir = values?.isDirectory ?? false
                let isSymlink = values?.isSymbolicLink ?? false
                let isPackage = values?.isPackage ?? false
                let isAlias = values?.isAliasFile ?? false
                let isHidden = (values?.isHidden ?? false) || childURL.lastPathComponent.hasPrefix(".")

                if !includeHidden && isHidden {
                    continue
                }

                let kind: FileKind
                if isSymlink {
                    kind = .symlink
                } else if isAlias {
                    kind = .alias
                } else if isPackage {
                    kind = .package
                } else if isDir {
                    kind = .directory
                } else {
                    kind = .file
                }

                let attrs = try? fm.attributesOfItem(atPath: childURL.path)
                let posix = (attrs?[.posixPermissions] as? NSNumber)?.intValue
                let isWritable = values?.isWritable ?? fm.isWritableFile(atPath: childURL.path)
                let size: Int64
                if let resourceSize = values?.fileSize {
                    size = Int64(resourceSize)
                } else {
                    size = (attrs?[.size] as? NSNumber)?.int64Value ?? 0
                }
                let allocated = Int64(values?.fileAllocatedSize ?? Int(min(size, Int64(Int.max))))
                let typeDesc = values?.localizedTypeDescription ?? (kind == .directory ? "Folder" : "File")
                let tags = values?.tagNames ?? []

                items.append(
                    FileItem(
                        url: childURL.standardizedFileURL,
                        name: values?.name ?? childURL.lastPathComponent,
                        displayName: values?.localizedName ?? childURL.lastPathComponent,
                        kind: kind,
                        sizeBytes: kind == .directory ? 0 : max(0, size),
                        allocatedSizeBytes: kind == .directory ? 0 : max(0, allocated),
                        createdAt: values?.creationDate,
                        modifiedAt: values?.contentModificationDate,
                        typeDescription: typeDesc,
                        isHidden: isHidden,
                        isReadOnly: !isWritable,
                        isWritable: isWritable,
                        posixPermissions: posix,
                        tags: tags
                    )
                )
            }
            return .success(items)
        } catch {
            return .failure(error)
        }
    }

    // MARK: - File Operations (with $0 DirectNTFSProvider Routing)
    public func directNTFSProviderIfNeeded(for url: URL) -> DirectNTFSProvider? {
        guard let vol = volume(containing: url),
              vol.filesystemType == .ntfs,
              vol.mountAccess == .readOnlyNativeNTFS,
              vol.bsdIdentifier != nil else {
            return nil
        }
        let status = hardwareDiagnostics.ntfsDriverStatus ?? hardwareDiagnostics.detectNTFSDrivers()
        guard status.ntfs3gPath != nil || !status.ntfsProgsAvailable.isEmpty else {
            return nil
        }
        return hardwareDiagnostics.makeDirectNTFSProvider(for: vol)
    }

    public func createFolder(named rawName: String) {
        let trimmed = rawName.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return }
        let dir = currentURL
        let sanitizeForWindows = activeVolume?.filesystemType.prefersMetadataHygiene ?? false
        let name = sanitizeForWindows ? WindowsFilenameSanitizer.sanitize(trimmed) : trimmed
        let target = Self.uniqueDestinationURL(in: dir, preferredName: name)

        Task {
            do {
                if let ntfs = directNTFSProviderIfNeeded(for: target) {
                    try await ntfs.createDirectory(at: target)
                } else {
                    try await backend.createDirectory(at: target)
                    await backend.recordUndo(UndoRecord(kind: .createDirectory, destinationURL: target))
                }
                refreshAllVisiblePanes()
                setSelection([target])
                showToast("Created folder \"\(target.lastPathComponent)\"")
            } catch {
                showToast("Could not create folder: \(error.localizedDescription)")
            }
        }
    }

    public func createFile(named rawName: String, contents: Data = Data()) {
        let trimmed = rawName.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return }
        let dir = currentURL
        let sanitizeForWindows = activeVolume?.filesystemType.prefersMetadataHygiene ?? false
        let name = sanitizeForWindows ? WindowsFilenameSanitizer.sanitize(trimmed) : trimmed
        let target = Self.uniqueDestinationURL(in: dir, preferredName: name)

        Task {
            do {
                if let ntfs = directNTFSProviderIfNeeded(for: target) {
                    try await ntfs.createFile(at: target, contents: contents)
                } else {
                    try await backend.createFile(at: target, contents: contents)
                    await backend.recordUndo(UndoRecord(kind: .createFile, destinationURL: target))
                }
                refreshAllVisiblePanes()
                setSelection([target])
                showToast("Created \"\(target.lastPathComponent)\"")
            } catch {
                showToast("Could not create file: \(error.localizedDescription)")
            }
        }
    }

    public func rename(item: FileItem, to rawNewName: String) {
        let trimmed = rawNewName.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty, trimmed != item.name else { return }
        let sanitizeForWindows = activeVolume?.filesystemType.prefersMetadataHygiene ?? false
        let finalName = sanitizeForWindows ? WindowsFilenameSanitizer.sanitize(trimmed) : trimmed
        let source = item.url

        Task {
            do {
                let destination: URL
                if let ntfs = directNTFSProviderIfNeeded(for: source) {
                    destination = try await ntfs.rename(at: source, to: finalName)
                } else {
                    destination = try await backend.rename(at: source, to: finalName)
                    await backend.recordUndo(UndoRecord(kind: .rename, sourceURL: source, destinationURL: destination))
                }
                refreshAllVisiblePanes()
                setSelection([destination.standardizedFileURL])
                showToast("Renamed to \"\(finalName)\"")
            } catch {
                showToast("Rename failed: \(error.localizedDescription)")
            }
        }
    }

    public func batchRename(_ pairs: [(source: URL, newName: String)]) {
        let filtered = pairs.filter { !$0.newName.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty && $0.source.lastPathComponent != $0.newName }
        guard !filtered.isEmpty else { return }

        Task {
            var count = 0
            var lastError: String?
            for pair in filtered {
                do {
                    let dest = try await backend.rename(at: pair.source, to: pair.newName)
                    await backend.recordUndo(UndoRecord(kind: .rename, sourceURL: pair.source, destinationURL: dest))
                    count += 1
                } catch {
                    lastError = error.localizedDescription
                }
            }
            refreshAllVisiblePanes()
            if let err = lastError {
                showToast("Renamed \(count)/\(filtered.count) items (error: \(err))")
            } else {
                showToast("Renamed \(count) item\(count == 1 ? "" : "s")")
            }
        }
    }

    public func duplicateSelected() {
        let sources = selectedItems.map(\.url)
        guard !sources.isEmpty else { return }

        Task {
            let count = await Task.detached(priority: .userInitiated) { () -> Int in
                let fm = FileManager.default
                var copied = 0
                for src in sources {
                    let parent = src.deletingLastPathComponent()
                    let ext = src.pathExtension
                    let stem = src.deletingPathExtension().lastPathComponent
                    let preferred = ext.isEmpty ? "\(stem) copy" : "\(stem) copy.\(ext)"
                    let dest = Self.uniqueDestinationURL(in: parent, preferredName: preferred)
                    if (try? fm.copyItem(at: src, to: dest)) != nil {
                        copied += 1
                    }
                }
                return copied
            }.value

            refreshAllVisiblePanes()
            showToast("Duplicated \(count) item\(count == 1 ? "" : "s")")
        }
    }

    public func cutSelected() {
        let urls = selectedItems.map(\.url.standardizedFileURL)
        guard !urls.isEmpty else { return }
        clipboardURLs = urls
        clipboardIsCut = true
        showToast("Cut \(urls.count) item\(urls.count == 1 ? "" : "s") — press ⌘V to move")
    }

    public func copySelected() {
        let urls = selectedItems.map(\.url.standardizedFileURL)
        guard !urls.isEmpty else { return }
        clipboardURLs = urls
        clipboardIsCut = false
        showToast("Copied \(urls.count) item\(urls.count == 1 ? "" : "s")")
    }

    /// Safe drag-and-drop handler used by SwiftUI `.dropDestination` and AppKit `NSTableView`.
    /// Blocks dropping a folder into itself or its own descendant, and copies non-destructively
    /// via `uniqueDestinationURL` so existing files are never silently overwritten.
    @discardableResult
    public func handleDrop(urls: [URL], to destinationDir: URL) -> Bool {
        let destStd = destinationDir.standardizedFileURL
        let validSources = urls
            .map(\.standardizedFileURL)
            .filter { src in
                guard src != destStd, src.deletingLastPathComponent() != destStd else { return false }
                let destPath = destStd.path.hasSuffix("/") ? destStd.path : destStd.path + "/"
                let srcPath = src.path.hasSuffix("/") ? src.path : src.path + "/"
                return !destPath.hasPrefix(srcPath)
            }
        guard !validSources.isEmpty else { return false }

        let prevClipboard = clipboardURLs
        let prevCut = clipboardIsCut
        clipboardURLs = validSources
        clipboardIsCut = false
        let destTabURL = tabs[safeActiveTabIndex].currentURL
        if destStd == destTabURL.standardizedFileURL {
            pasteIntoCurrentFolder()
        } else {
            // Non-blocking direct copy into dropped folder (sidebar/subfolder target).
            let targetVolume = volume(containing: destStd)
            let skipMeta = skipMacMetadataOnWindowsDrives && (targetVolume?.filesystemType.prefersMetadataHygiene ?? false)
            Task {
                var copied = 0
                for src in validSources {
                    if skipMeta && WindowsFilenameSanitizer.isMacMetadataFile(named: src.lastPathComponent) {
                        continue
                    }
                    let preferred = (targetVolume?.filesystemType.prefersMetadataHygiene ?? false)
                        ? WindowsFilenameSanitizer.sanitize(src.lastPathComponent)
                        : src.lastPathComponent
                    let dest = Self.uniqueDestinationURL(in: destStd, preferredName: preferred)
                    let ok: Bool = await Task.detached(priority: .userInitiated) {
                        do {
                            try FileManager.default.copyItem(at: src, to: dest)
                            return true
                        } catch {
                            return false
                        }
                    }.value
                    if ok { copied += 1 }
                }
                showToast("Copied \(copied) of \(validSources.count) item(s) to \(PaneState.displayTitle(for: destStd))")
                refresh()
            }
        }
        clipboardURLs = prevClipboard
        clipboardIsCut = prevCut
        return true
    }

    public func pasteIntoCurrentFolder() {
        guard !clipboardURLs.isEmpty else { return }
        let sources = clipboardURLs
        let isCut = clipboardIsCut
        let destinationDir = currentURL
        let skipMeta = skipMacMetadataOnWindowsDrives && (activeVolume?.filesystemType.prefersMetadataHygiene ?? false)

        if isCut {
            clipboardURLs = []
            clipboardIsCut = false
        }

        let op: TransferOperation = isCut ? .move : .copy
        let sourceLabel = sources.first.map { PaneState.displayTitle(for: $0.deletingLastPathComponent()) } ?? "Source"
        let destLabel = activeVolume?.name ?? PaneState.displayTitle(for: destinationDir)

        Task {
            // 1. Check destination conflicts interactively via ConflictResolutionSheet.
            var resolvedResolution: ConflictResolution = .keepBoth
            var applyAllDecision: ConflictResolution?
            var filteredSources: [URL] = []

            for (idx, src) in sources.enumerated() {
                if skipMeta && WindowsFilenameSanitizer.isMacMetadataFile(named: src.lastPathComponent) {
                    continue
                }
                let candidateDest = destinationDir.appendingPathComponent(src.lastPathComponent)
                if FileManager.default.fileExists(atPath: candidateDest.path) {
                    if let applyAllDecision {
                        resolvedResolution = applyAllDecision
                        if applyAllDecision != .skip {
                            filteredSources.append(src)
                        }
                        continue
                    }
                    let decision = await promptConflict(
                        source: src,
                        destination: candidateDest,
                        remainingCount: max(0, sources.count - idx - 1)
                    )
                    guard let res = decision.resolution else {
                        showToast("Transfer cancelled")
                        return
                    }
                    if decision.applyToAll {
                        applyAllDecision = res
                    }
                    resolvedResolution = res
                    if res != .skip {
                        filteredSources.append(src)
                    }
                } else {
                    filteredSources.append(src)
                }
            }

            guard !filteredSources.isEmpty else {
                showToast("No items to transfer")
                return
            }

            if let ntfs = directNTFSProviderIfNeeded(for: destinationDir) {
                var completed = 0
                var lastErr: String?
                for src in filteredSources {
                    let preferredName = WindowsFilenameSanitizer.sanitize(src.lastPathComponent)
                    let dest = Self.uniqueDestinationURL(in: destinationDir, preferredName: preferredName)
                    do {
                        try await ntfs.copyLocalFile(from: src, to: dest)
                        if isCut {
                            try await backend.remove(at: src, moveToTrash: false)
                        }
                        completed += 1
                    } catch {
                        lastErr = error.localizedDescription
                    }
                }
                refreshAllVisiblePanes()
                if let lastErr {
                    showToast("NTFS \(isCut ? "move" : "copy") finished with error: \(lastErr)")
                } else {
                    showToast("\(isCut ? "Moved" : "Copied") \(completed) item\(completed == 1 ? "" : "s") to NTFS")
                }
                return
            }

            let options = TransferOptions(
                conflictResolution: resolvedResolution,
                skipMacMetadata: skipMeta,
                verifyChecksum: activeVolume?.filesystemType.prefersMetadataHygiene ?? false
            )

            do {
                let jobID = try await backend.enqueueTransfer(
                    operation: op,
                    sources: filteredSources,
                    to: destinationDir,
                    options: options
                ) { [weak self] snapshot in
                    Task { @MainActor [weak self] in
                        guard let self else { return }
                        if let idx = self.transferJobs.firstIndex(where: { $0.id == snapshot.id }) {
                            self.transferJobs[idx] = snapshot
                        } else {
                            self.transferJobs.insert(snapshot, at: 0)
                        }
                        var hud = self.transferHUDInfoByID[snapshot.id] ?? TransferHUDInfo(
                            sourceLabel: sourceLabel,
                            destinationLabel: destLabel
                        )
                        if snapshot.speedBytesPerSecond > 0 {
                            hud.speedSamples.append(snapshot.speedBytesPerSecond)
                            if hud.speedSamples.count > 28 {
                                hud.speedSamples.removeFirst(hud.speedSamples.count - 28)
                            }
                            let remaining = max(0, snapshot.bytesTotal - snapshot.bytesCompleted)
                            hud.estimatedSecondsRemaining = Double(remaining) / snapshot.speedBytesPerSecond
                        }
                        self.transferHUDInfoByID[snapshot.id] = hud
                    }
                }

                isTransferHUDDismissed = false
                let result = try await backend.waitForTransfer(id: jobID)
                for destURL in result.finalURLs {
                    await backend.recordUndo(
                        UndoRecord(
                            kind: isCut ? .move : .copy,
                            sourceURL: filteredSources.first,
                            destinationURL: destURL
                        )
                    )
                }
                showToast("\(isCut ? "Moved" : "Copied") \(result.itemsCompleted) item\(result.itemsCompleted == 1 ? "" : "s")")
                refreshAllVisiblePanes()
            } catch {
                showToast("Transfer failed: \(error.localizedDescription)")
                refreshAllVisiblePanes()
            }
        }
    }

    public func moveSelectedToTrash() {
        let targets = selectedItems.map(\.url)
        guard !targets.isEmpty else { return }

        Task {
            var trashed = 0
            var lastErr: String?
            for url in targets {
                do {
                    if let ntfs = directNTFSProviderIfNeeded(for: url) {
                        try await ntfs.remove(at: url, moveToTrash: false)
                    } else {
                        try await backend.remove(at: url, moveToTrash: true)
                    }
                    trashed += 1
                } catch {
                    lastErr = error.localizedDescription
                }
            }
            refreshAllVisiblePanes()
            if let err = lastErr {
                showToast("Trash error: \(err)")
            } else {
                #if os(macOS)
                showToast("Moved \(trashed) item\(trashed == 1 ? "" : "s") to Trash")
                #else
                showToast("Deleted \(trashed) item\(trashed == 1 ? "" : "s")")
                #endif
            }
        }
    }

    public func permanentlyDeleteSelected() {
        let targets = selectedItems.map(\.url)
        guard !targets.isEmpty else { return }

        Task {
            var removed = 0
            var lastErr: String?
            for url in targets {
                do {
                    if let ntfs = directNTFSProviderIfNeeded(for: url) {
                        try await ntfs.remove(at: url, moveToTrash: false)
                    } else {
                        try await backend.remove(at: url, moveToTrash: false)
                    }
                    removed += 1
                } catch {
                    lastErr = error.localizedDescription
                }
            }
            refreshAllVisiblePanes()
            if let err = lastErr {
                showToast("Delete error: \(err)")
            } else {
                showToast("Permanently deleted \(removed) item\(removed == 1 ? "" : "s")")
            }
        }
    }

    public func copyPathOfSelected() {
        let path: String
        if let first = selectedItems.first {
            path = first.url.path
        } else {
            path = currentURL.path
        }
        #if os(macOS)
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(path, forType: .string)
        #elseif os(iOS)
        UIPasteboard.general.string = path
        #endif
        showToast("Copied path")
    }

    // MARK: - Transfer Queue Actions
    public func pauseTransfer(id: UUID) {
        transferPausedIDs.insert(id)
        updateTransfer(id: id, state: .paused, speed: 0)
        Task {
            await backend.pauseTransfer(id: id)
        }
    }

    public func resumeTransfer(id: UUID) {
        transferPausedIDs.remove(id)
        updateTransfer(id: id, state: .running)
        Task {
            await backend.resumeTransfer(id: id)
        }
    }

    public func cancelTransfer(id: UUID) {
        transferCancelledIDs.insert(id)
        transferPausedIDs.remove(id)
        updateTransfer(id: id, state: .cancelled)
        Task {
            await backend.cancelTransfer(id: id)
        }
    }

    public func clearFinishedTransfers() {
        transferJobs.removeAll { $0.state == .completed || $0.state == .cancelled || $0.state == .failed }
    }

    private func updateTransfer(
        id: UUID,
        state: TransferState,
        bytesCompleted: Int64? = nil,
        itemsCompleted: Int? = nil,
        speed: Double? = nil,
        errorMessage: String? = nil
    ) {
        guard let idx = transferJobs.firstIndex(where: { $0.id == id }) else { return }
        let old = transferJobs[idx]
        transferJobs[idx] = TransferJobSnapshot(
            id: old.id,
            operation: old.operation,
            title: old.title,
            state: state,
            bytesCompleted: bytesCompleted ?? old.bytesCompleted,
            bytesTotal: old.bytesTotal,
            itemsCompleted: itemsCompleted ?? old.itemsCompleted,
            itemsTotal: old.itemsTotal,
            speedBytesPerSecond: speed ?? old.speedBytesPerSecond,
            skipMacMetadata: old.skipMacMetadata,
            verifyChecksum: old.verifyChecksum,
            errorMessage: errorMessage ?? old.errorMessage
        )
    }

    // MARK: - Volumes & Drive Doctor
    public func updateVolumes(_ newVolumes: [VolumeInfo]) {
        volumes = newVolumes
        Task { @MainActor [weak self] in
            await self?.refreshDiskInventoryFromDiagnostics()
        }
    }

    /// Queries `DiskUtilClient` (`diskutil list`) so mounted volumes receive their BSD identifier
    /// (`disk2s1`) and unmounted/unreadable external SSDs/HDDs appear in Drive Doctor automatically.
    public func refreshDiskInventoryFromDiagnostics() async {
        _ = hardwareDiagnostics.detectNTFSDrivers()
        let partitions = await hardwareDiagnostics.refreshDiskInventory()
        guard !partitions.isEmpty else { return }

        var merged: [VolumeInfo] = []
        var matchedBSDs: Set<String> = []

        for vol in volumes {
            let mountPath = vol.mountURL?.standardizedFileURL.path
            let matchedPart = partitions.first { part in
                if let bsd = vol.bsdIdentifier, bsd == part.deviceIdentifier {
                    return true
                }
                if let mp = mountPath, let partMP = part.mountPoint {
                    return URL(fileURLWithPath: partMP).standardizedFileURL.path == mp
                }
                return false
            }
            if let matchedPart {
                matchedBSDs.insert(matchedPart.deviceIdentifier)
                let updated = VolumeInfo(
                    id: vol.id,
                    name: vol.name,
                    mountURL: vol.mountURL,
                    filesystemType: vol.filesystemType,
                    mountAccess: vol.mountAccess,
                    mediaKind: vol.mediaKind,
                    totalBytes: vol.totalBytes,
                    freeBytes: vol.freeBytes,
                    isEjectable: vol.isEjectable,
                    bsdIdentifier: matchedPart.deviceIdentifier,
                    busDescription: vol.busDescription
                )
                merged.append(updated)
            } else if vol.mountURL != nil {
                merged.append(vol)
            }
        }

        // Surface unmounted external partitions (e.g., unreadable 500GB SSD or unmounted NTFS)
        for part in partitions where !part.isWholeDisk && part.mountPoint == nil && !matchedBSDs.contains(part.deviceIdentifier) {
            let isExternal = (part.isExternal ?? false) || (part.isEjectable ?? false)
            guard isExternal else { continue }
            let rawContent = (part.content ?? "").lowercased()
            // Skip tiny EFI / Microsoft Reserved partitions
            if rawContent.contains("efi") || rawContent.contains("microsoft_reserved") || part.sizeBytes < 32_000_000 {
                continue
            }
            let guessedFS: FilesystemType
            if rawContent.contains("ntfs") || rawContent.contains("microsoft basic data") {
                guessedFS = .ntfs
            } else if rawContent.contains("exfat") {
                guessedFS = .exFAT
            } else if rawContent.contains("apfs") {
                guessedFS = .apfs
            } else {
                guessedFS = .unknown
            }
            let displayName = (part.volumeName?.isEmpty == false ? part.volumeName : nil) ?? "Unmounted Disk (\(part.deviceIdentifier))"
            merged.append(
                VolumeInfo(
                    id: "bsd-\(part.deviceIdentifier)",
                    name: displayName,
                    mountURL: nil,
                    filesystemType: guessedFS,
                    mountAccess: .unmounted,
                    mediaKind: .externalSSD,
                    totalBytes: max(0, part.sizeBytes),
                    freeBytes: 0,
                    isEjectable: true,
                    bsdIdentifier: part.deviceIdentifier,
                    busDescription: part.content
                )
            )
        }

        volumes = merged
    }

    public func openDriveDoctor(for volume: VolumeInfo? = nil) {
        let target = volume ?? activeVolume ?? volumes.first
        guard let target else { return }
        activeDiagnosticReport = DiagnosticRuleEvaluator.evaluate(volume: target)
        showDriveDoctor = true
    }

    public func dismissBanner(for volumeID: String) {
        dismissedBannerVolumeIDs.insert(volumeID)
    }

    // MARK: - Bookmarks & Remote Servers
    public func addBookmark(_ url: URL) {
        let standardized = url.standardizedFileURL
        guard !bookmarks.contains(standardized) else { return }
        bookmarks.append(standardized)
        saveBookmarks()
    }

    public func removeBookmark(_ url: URL) {
        let standardized = url.standardizedFileURL
        bookmarks.removeAll { $0.standardizedFileURL == standardized }
        saveBookmarks()
    }

    public func moveBookmark(from source: IndexSet, to destination: Int) {
        bookmarks.move(fromOffsets: source, toOffset: destination)
        saveBookmarks()
    }

    public func toggleBookmark(for url: URL) {
        if bookmarks.contains(url.standardizedFileURL) {
            removeBookmark(url)
            showToast("Removed from Quick Access")
        } else {
            addBookmark(url)
            showToast("Pinned to Quick Access")
        }
    }

    public func addRemoteServer(_ entry: RemoteServerEntry) {
        remoteServers.append(entry)
        saveRemoteServers()
        showToast("Saved server \"\(entry.displayName)\"")
    }

    public func removeRemoteServer(id: UUID) {
        remoteServers.removeAll { $0.id == id }
        saveRemoteServers()
    }

    public func regeneratePairingToken() {
        companionPairingToken = String(UUID().uuidString.prefix(8)).uppercased()
    }

    // MARK: - Focus Triggers
    public func requestOmnibarEdit() {
        omnibarEditRequestToken &+= 1
    }

    public func requestSearchFocus() {
        searchFocusRequestToken &+= 1
    }

    public func requestRenameSelected() {
        guard !selectedItems.isEmpty else { return }
        renameRequestToken &+= 1
    }

    public func showToast(_ message: String) {
        statusToastMessage = message
        toastTask?.cancel()
        toastTask = Task { [weak self] in
            try? await Task.sleep(for: .seconds(3))
            guard !Task.isCancelled else { return }
            self?.statusToastMessage = nil
        }
    }

    // MARK: - Home Dashboard & Recent Files
    public func loadHomeDashboard() {
        homeLoadTask?.cancel()
        isLoadingHome = true
        let tiles = ExplorerFormatting.homeDashboardFolders()
        let includeHidden = showHiddenFiles

        homeLoadTask = Task { [weak self] in
            let (counts, recents) = await Task.detached(priority: .userInitiated) {
                Self.gatherHomeDashboardData(tiles: tiles, includeHidden: includeHidden)
            }.value
            guard !Task.isCancelled, let self else { return }
            self.homeTileCounts = counts
            self.recentFiles = recents
            self.isLoadingHome = false
        }
    }

    private nonisolated static func gatherHomeDashboardData(
        tiles: [(title: String, url: URL, hex: String, symbol: String)],
        includeHidden: Bool
    ) -> ([URL: Int], [RecentFileEntry]) {
        let fm = FileManager.default
        let keys: [URLResourceKey] = [
            .nameKey,
            .localizedNameKey,
            .isDirectoryKey,
            .isSymbolicLinkKey,
            .isPackageKey,
            .isAliasFileKey,
            .isHiddenKey,
            .isWritableKey,
            .fileSizeKey,
            .fileAllocatedSizeKey,
            .creationDateKey,
            .contentModificationDateKey,
            .localizedTypeDescriptionKey,
            .tagNamesKey
        ]
        var counts: [URL: Int] = [:]
        var recents: [RecentFileEntry] = []
        let options: FileManager.DirectoryEnumerationOptions = includeHidden ? [] : [.skipsHiddenFiles]

        for tile in tiles {
            let folderURL = tile.url.standardizedFileURL
            guard let children = try? fm.contentsOfDirectory(
                at: folderURL,
                includingPropertiesForKeys: keys,
                options: options
            ) else {
                counts[folderURL] = 0
                continue
            }
            counts[folderURL] = children.count

            for childURL in children.prefix(40) {
                let values = try? childURL.resourceValues(forKeys: Set(keys))
                let isDir = values?.isDirectory ?? false
                if isDir { continue }
                let isHidden = (values?.isHidden ?? false) || childURL.lastPathComponent.hasPrefix(".")
                if !includeHidden && isHidden { continue }
                let size = Int64(values?.fileSize ?? 0)
                let allocated = Int64(values?.fileAllocatedSize ?? Int(min(size, Int64(Int.max))))
                let item = FileItem(
                    url: childURL.standardizedFileURL,
                    name: values?.name ?? childURL.lastPathComponent,
                    displayName: values?.localizedName ?? childURL.lastPathComponent,
                    kind: .file,
                    sizeBytes: max(0, size),
                    allocatedSizeBytes: max(0, allocated),
                    createdAt: values?.creationDate,
                    modifiedAt: values?.contentModificationDate,
                    typeDescription: values?.localizedTypeDescription ?? "File",
                    isHidden: isHidden,
                    isReadOnly: !(values?.isWritable ?? true),
                    isWritable: values?.isWritable ?? true,
                    tags: values?.tagNames ?? []
                )
                recents.append(RecentFileEntry(item: item, locationLabel: tile.title))
            }
        }

        recents.sort { lhs, rhs in
            (lhs.item.modifiedAt ?? .distantPast) > (rhs.item.modifiedAt ?? .distantPast)
        }
        return (counts, Array(recents.prefix(12)))
    }

    // MARK: - Search Results
    public func performSearch(_ rawQuery: String) {
        let trimmed = rawQuery.trimmingCharacters(in: .whitespacesAndNewlines)
        searchQuery = rawQuery
        guard !trimmed.isEmpty else {
            clearSearch()
            return
        }
        isSearchMode = true
        isSearching = true
        let rootURL = currentPane.isHome ? ExplorerFormatting.defaultHomeURL() : currentURL
        let includeHidden = showHiddenFiles
        let queryObj = SearchQuery(text: trimmed, includeHidden: includeHidden)

        searchTask?.cancel()
        searchTask = Task { [weak self] in
            guard let self else { return }
            do {
                let rawHits = try await self.backend.search(in: rootURL, query: queryObj, maxResults: 250)
                guard !Task.isCancelled else { return }
                let rootPath = rootURL.standardizedFileURL.path
                let mapped = rawHits.map { hit -> SearchResultEntry in
                    let parentPath = hit.item.url.deletingLastPathComponent().standardizedFileURL.path
                    let relativeParent: String
                    if parentPath == rootPath {
                        relativeParent = PaneState.displayTitle(for: rootURL)
                    } else if parentPath.hasPrefix(rootPath + "/") {
                        let sub = String(parentPath.dropFirst(rootPath.count + 1))
                        relativeParent = sub.replacingOccurrences(of: "/", with: " › ")
                    } else {
                        relativeParent = hit.item.url.deletingLastPathComponent().lastPathComponent
                    }
                    return SearchResultEntry(item: hit.item, locationBreadcrumb: relativeParent, score: hit.score)
                }
                self.searchResults = mapped
                self.isSearching = false
            } catch {
                guard !Task.isCancelled else { return }
                self.searchResults = []
                self.isSearching = false
            }
        }
    }

    public func applySavedSearchPreset(_ preset: SavedSearchPreset) {
        activeSavedSearchPresetID = preset.id
        searchQuery = preset.query.text
        performSearch(preset.query.text.isEmpty ? "*" : preset.query.text)
    }

    public func clearSearch() {
        searchTask?.cancel()
        searchQuery = ""
        searchResults = []
        isSearchMode = false
        isSearching = false
        searchTypeFilter = .all
        searchDateFilter = .anyTime
        searchSizeFilter = .any
        activeSavedSearchPresetID = nil
    }

    // MARK: - Tags, Share & Archive (Zip-Slip Guarded)
    public func filterByTag(_ tagName: String?) {
        if activeTagFilter == tagName {
            activeTagFilter = nil
        } else {
            activeTagFilter = tagName
            if currentPane.isHome {
                navigate(to: ExplorerFormatting.defaultHomeURL())
                activeTagFilter = tagName
            }
        }
    }

    public func toggleTag(_ tagName: String, on item: FileItem) {
        var tags = item.tags
        if let idx = tags.firstIndex(where: { $0.caseInsensitiveCompare(tagName) == .orderedSame }) {
            tags.remove(at: idx)
        } else {
            tags.append(tagName)
        }
        let targetURL = item.url
        let updatedTags = tags
        Task {
            do {
                try await Task.detached(priority: .userInitiated) {
                    var mutableURL = targetURL
                    var resourceValues = URLResourceValues()
                    resourceValues.tagNames = updatedTags
                    try mutableURL.setResourceValues(resourceValues)
                }.value
                refreshAllVisiblePanes()
                showToast("Updated tag \"\(tagName)\" on \(item.displayName)")
            } catch {
                showToast("Could not update tag: \(error.localizedDescription)")
            }
        }
    }

    public func shareSelected() {
        let urls = selectedItems.map(\.url)
        guard !urls.isEmpty else { return }
        #if os(macOS)
        if let window = NSApp.keyWindow, let contentView = window.contentView {
            let picker = NSSharingServicePicker(items: urls)
            let anchor = NSRect(x: contentView.bounds.midX, y: contentView.bounds.midY, width: 1, height: 1)
            picker.show(relativeTo: anchor, of: contentView, preferredEdge: .minY)
        } else {
            copyPathOfSelected()
        }
        #else
        showToast("Share sheet ready for \(urls.count) item\(urls.count == 1 ? "" : "s")")
        #endif
    }

    public func compressSelectedToZip() {
        let targets = selectedItems.map(\.url)
        guard let first = targets.first else { return }
        let parent = first.deletingLastPathComponent()
        let baseName = targets.count == 1
            ? first.deletingPathExtension().lastPathComponent
            : "Archive"
        let zipURL = Self.uniqueDestinationURL(in: parent, preferredName: "\(baseName).zip")
        Task {
            do {
                try await backend.compressToZip(sources: targets, destination: zipURL)
                refreshAllVisiblePanes()
                showToast("Created \"\(zipURL.lastPathComponent)\"")
            } catch {
                showToast("Compress failed: \(error.localizedDescription)")
            }
        }
    }

    public func extractSelectedArchive() {
        guard let first = selectedItems.first, first.fileExtension == "zip" else { return }
        let destName = first.url.deletingPathExtension().lastPathComponent
        let destDir = Self.uniqueDestinationURL(in: first.url.deletingLastPathComponent(), preferredName: destName)
        Task {
            do {
                try await backend.extractArchive(at: first.url, to: destDir)
                refreshAllVisiblePanes()
                showToast("Extracted to \"\(destDir.lastPathComponent)\"")
            } catch {
                showToast("Extract failed: \(error.localizedDescription)")
            }
        }
    }

    private static func discoverCloudServices() -> [(name: String, url: URL, symbol: String)] {
        #if os(macOS)
        let fm = FileManager.default
        let home = fm.homeDirectoryForCurrentUser
        var services: [(String, URL, String)] = []

        let iCloudURL = home.appendingPathComponent("Library/Mobile Documents/com~apple~CloudDocs")
        if fm.fileExists(atPath: iCloudURL.path) {
            services.append(("iCloud Drive", iCloudURL, "icloud"))
        }

        let cloudStorage = home.appendingPathComponent("Library/CloudStorage")
        if let providers = try? fm.contentsOfDirectory(at: cloudStorage, includingPropertiesForKeys: [.isDirectoryKey], options: [.skipsHiddenFiles]) {
            for provider in providers {
                let name = provider.lastPathComponent
                let display: String
                let symbol: String
                if name.lowercased().contains("onedrive") {
                    display = "OneDrive"
                    symbol = "cloud"
                } else if name.lowercased().contains("googledrive") || name.lowercased().contains("google") {
                    display = "Google Drive"
                    symbol = "externaldrive.badge.icloud"
                } else if name.lowercased().contains("dropbox") {
                    display = "Dropbox"
                    symbol = "shippingbox"
                } else {
                    display = name
                    symbol = "cloud"
                }
                services.append((display, provider, symbol))
            }
        }
        return services
        #else
        return []
        #endif
    }

    // MARK: - Persistence & Volume Discovery
    private static func loadBookmarks() -> [URL] {
        guard let paths = UserDefaults.standard.stringArray(forKey: DefaultsKey.bookmarks), !paths.isEmpty else {
            return ExplorerFormatting.defaultBookmarks()
        }
        return paths.map { URL(fileURLWithPath: $0).standardizedFileURL }
    }

    private func saveBookmarks() {
        UserDefaults.standard.set(bookmarks.map(\.path), forKey: DefaultsKey.bookmarks)
    }

    private static func loadRemoteServers() -> [RemoteServerEntry] {
        guard let data = UserDefaults.standard.data(forKey: DefaultsKey.remoteServers),
              let decoded = try? JSONDecoder().decode([RemoteServerEntry].self, from: data) else {
            return []
        }
        return decoded
    }

    private func saveRemoteServers() {
        if let data = try? JSONEncoder().encode(remoteServers) {
            UserDefaults.standard.set(data, forKey: DefaultsKey.remoteServers)
        }
    }

    private nonisolated static func uniqueDestinationURL(in directory: URL, preferredName: String) -> URL {
        let fm = FileManager.default
        var candidate = directory.appendingPathComponent(preferredName)
        if !fm.fileExists(atPath: candidate.path) {
            return candidate
        }
        let ns = preferredName as NSString
        let stem = ns.deletingPathExtension
        let ext = ns.pathExtension
        var index = 2
        while index < 10_000 {
            let numbered = ext.isEmpty ? "\(stem) \(index)" : "\(stem) \(index).\(ext)"
            candidate = directory.appendingPathComponent(numbered)
            if !fm.fileExists(atPath: candidate.path) {
                return candidate
            }
            index += 1
        }
        return directory.appendingPathComponent("\(UUID().uuidString)-\(preferredName)")
    }

    private static func discoverInitialVolumes() -> [VolumeInfo] {
        let fm = FileManager.default
        let keys: [URLResourceKey] = [
            .volumeNameKey,
            .volumeTotalCapacityKey,
            .volumeAvailableCapacityForImportantUsageKey,
            .volumeAvailableCapacityKey,
            .volumeIsEjectableKey,
            .volumeIsRemovableKey,
            .volumeIsInternalKey,
            .volumeIsReadOnlyKey,
            .volumeLocalizedFormatDescriptionKey
        ]
        #if os(macOS)
        let urls = fm.mountedVolumeURLs(includingResourceValuesForKeys: keys, options: [.skipHiddenVolumes]) ?? []
        return urls.map { url in
            let values = try? url.resourceValues(forKeys: Set(keys))
            let name = values?.volumeName ?? url.lastPathComponent
            let format = (values?.volumeLocalizedFormatDescription ?? "").lowercased()
            let fsType: FilesystemType
            if format.contains("apfs") {
                fsType = .apfs
            } else if format.contains("ntfs") {
                fsType = .ntfs
            } else if format.contains("exfat") {
                fsType = .exFAT
            } else if format.contains("fat") || format.contains("ms-dos") {
                fsType = .fat32
            } else if format.contains("hfs") {
                fsType = .hfsPlus
            } else {
                fsType = .unknown
            }
            let isReadOnly = values?.volumeIsReadOnly ?? false
            let access: VolumeMountAccess
            if !isReadOnly {
                access = .readWrite
            } else if fsType == .ntfs {
                access = .readOnlyNativeNTFS
            } else {
                access = .readOnlyPermissions
            }
            let isInternal = values?.volumeIsInternal ?? (url.path == "/")
            let isEjectable = (values?.volumeIsEjectable ?? false) || (values?.volumeIsRemovable ?? false)
            let mediaKind: VolumeMediaKind = isInternal ? .internalSSD : .externalSSD
            let total = Int64(values?.volumeTotalCapacity ?? 0)
            let free = Int64(values?.volumeAvailableCapacityForImportantUsage ?? Int64(values?.volumeAvailableCapacity ?? 0))
            return VolumeInfo(
                id: url.path,
                name: name.isEmpty ? "Macintosh HD" : name,
                mountURL: url,
                filesystemType: fsType,
                mountAccess: access,
                mediaKind: mediaKind,
                totalBytes: max(0, total),
                freeBytes: max(0, free),
                isEjectable: isEjectable
            )
        }
        #else
        let docs = ExplorerFormatting.defaultHomeURL()
        let attrs = try? fm.attributesOfFileSystem(forPath: docs.path)
        let total = (attrs?[.systemSize] as? NSNumber)?.int64Value ?? 0
        let free = (attrs?[.systemFreeSize] as? NSNumber)?.int64Value ?? 0
        return [
            VolumeInfo(
                id: "local-ios",
                name: "On My Device",
                mountURL: docs,
                filesystemType: .apfs,
                mountAccess: .readWrite,
                mediaKind: .internalSSD,
                totalBytes: max(0, total),
                freeBytes: max(0, free),
                isEjectable: false
            )
        ]
        #endif
    }
}
#endif
