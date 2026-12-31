// SPDX-License-Identifier: MIT
#if canImport(SwiftUI)
import Foundation
import McFilesCore
import SwiftUI
#if os(macOS)
import AppKit
#elseif os(iOS)
import UIKit
#endif

/// Exact design metrics and semantic colors sourced from `DESIGN.md` and `docs/design_tokens.json`.
public enum ExplorerTokens {
    // MARK: - Spacing (4pt base rhythm)
    public static let spaceBase: CGFloat = 4
    public static let spaceSM: CGFloat = 8
    public static let spaceMD: CGFloat = 12
    public static let spaceLG: CGFloat = 16
    public static let spaceXL: CGFloat = 24
    public static let spaceXXL: CGFloat = 32

    // MARK: - Layout Metrics
    public static let sidebarWidth: CGFloat = 232
    public static let sidebarMinWidth: CGFloat = 200
    public static let sidebarMaxWidth: CGFloat = 280
    public static let toolbarHeight: CGFloat = 48
    public static let compactRowHeight: CGFloat = 32
    public static let comfortableRowHeight: CGFloat = 40
    public static let previewPaneWidth: CGFloat = 272

    // MARK: - Corner Radii
    public static let controlRadius: CGFloat = 8
    public static let cardRadius: CGFloat = 12

    // MARK: - Semantic Palette (Light / Dark)
    public static let accentLightHex = "#007AFF"
    public static let accentDarkHex = "#0A84FF"
    public static let accentSoftLightHex = "#EAF3FF"
    public static let accentSecondaryHex = "#5AC8FA"
    public static let purpleHex = "#AF52DE"
    public static let successHex = "#34C759"
    public static let warningHex = "#FF9500"
    public static let dangerHex = "#FF3B30"

    public static let textPrimaryLightHex = "#1D1D1F"
    public static let textSecondaryLightHex = "#6E6E73"
    public static let backgroundLightHex = "#F8F9FC"
    public static let surfaceLightHex = "#FFFFFF"
    public static let dividerLightHex = "#E5E5EA"

    public static let backgroundDarkHex = "#17181C"
    public static let surfaceDarkHex = "#22242A"
    public static let elevatedSurfaceDarkHex = "#2B2E36"
    public static let textPrimaryDarkHex = "#F5F5F7"
    public static let textSecondaryDarkHex = "#A1A1AA"
    public static let dividerDarkHex = "#383B44"

    // MARK: - Dynamic Color Accessors
    public static let accent = Color(mcHex: accentLightHex)
    public static let accentSecondary = Color(mcHex: accentSecondaryHex)
    public static let purple = Color(mcHex: purpleHex)
    public static let success = Color(mcHex: successHex)
    public static let warning = Color(mcHex: warningHex)
    public static let danger = Color(mcHex: dangerHex)

    public static func accent(for colorScheme: ColorScheme) -> Color {
        colorScheme == .dark ? Color(mcHex: accentDarkHex) : Color(mcHex: accentLightHex)
    }

    public static func accentSoft(for accentColor: Color, colorScheme: ColorScheme) -> Color {
        colorScheme == .dark ? accentColor.opacity(0.20) : Color(mcHex: accentSoftLightHex)
    }

    public static func background(for colorScheme: ColorScheme) -> Color {
        colorScheme == .dark ? Color(mcHex: backgroundDarkHex) : Color(mcHex: backgroundLightHex)
    }

    public static func surface(for colorScheme: ColorScheme) -> Color {
        colorScheme == .dark ? Color(mcHex: surfaceDarkHex) : Color(mcHex: surfaceLightHex)
    }

    public static func elevatedSurface(for colorScheme: ColorScheme) -> Color {
        colorScheme == .dark ? Color(mcHex: elevatedSurfaceDarkHex) : Color(mcHex: surfaceLightHex)
    }

    public static func textPrimary(for colorScheme: ColorScheme) -> Color {
        colorScheme == .dark ? Color(mcHex: textPrimaryDarkHex) : Color(mcHex: textPrimaryLightHex)
    }

    public static func textSecondary(for colorScheme: ColorScheme) -> Color {
        colorScheme == .dark ? Color(mcHex: textSecondaryDarkHex) : Color(mcHex: textSecondaryLightHex)
    }

    public static func divider(for colorScheme: ColorScheme) -> Color {
        colorScheme == .dark ? Color(mcHex: dividerDarkHex) : Color(mcHex: dividerLightHex)
    }

    // MARK: - Quick Access Tile Palette (`DESIGN.md` §5)
    public static let tileDocumentsHex = "#007AFF"
    public static let tilePicturesHex = "#AF52DE"
    public static let tileDownloadsHex = "#34C759"
    public static let tileMusicHex = "#FF9500"

    // MARK: - Motion
    public static let crispTransitionDuration: Double = 0.15
}

/// Appearance mode preference for McFiles.
public enum AppearanceMode: String, Sendable, Codable, CaseIterable, Identifiable {
    case system
    case light
    case dark

    public var id: String { rawValue }

    public var displayName: String {
        switch self {
        case .system: return "System"
        case .light: return "Light"
        case .dark: return "Dark"
        }
    }

    public var preferredColorScheme: ColorScheme? {
        switch self {
        case .system: return nil
        case .light: return .light
        case .dark: return .dark
        }
    }

    public var coreMode: AppAppearanceMode {
        switch self {
        case .system: return .system
        case .light: return .light
        case .dark: return .dark
        }
    }
}

/// Default screen displayed when McFiles launches.
public enum LandingScreenMode: String, Sendable, Codable, CaseIterable, Identifiable {
    case home
    case lastFolder

    public var id: String { rawValue }

    public var displayName: String {
        switch self {
        case .home: return "Home Dashboard"
        case .lastFolder: return "Last Folder"
        }
    }
}

/// Accent theme swatch matching `DESIGN.md` and `McFilesCore.AppThemeID`.
public struct AccentThemeSwatch: Identifiable, Hashable, Sendable {
    public let id: String
    public let name: String
    public let hex: String

    public init(name: String, hex: String) {
        self.id = hex.uppercased()
        self.name = name
        self.hex = hex.uppercased()
    }

    public var color: Color {
        Color(mcHex: hex)
    }

    public static let all: [AccentThemeSwatch] = [
        AccentThemeSwatch(name: "Azure", hex: "#007AFF"),
        AccentThemeSwatch(name: "Cyan", hex: "#5AC8FA"),
        AccentThemeSwatch(name: "Purple", hex: "#AF52DE"),
        AccentThemeSwatch(name: "Emerald", hex: "#34C759"),
        AccentThemeSwatch(name: "Amber", hex: "#FF9500"),
        AccentThemeSwatch(name: "Slate", hex: "#6E6E73")
    ]
}

/// Built-in sidebar tag definition matching the Explorer reference design & `McFilesCore.AppTagDefinition`.
public struct ExplorerTagOption: Identifiable, Hashable, Sendable {
    public let id: String
    public let name: String
    public let hex: String

    public init(id: String, name: String, hex: String) {
        self.id = id
        self.name = name
        self.hex = hex
    }

    public var color: Color {
        Color(mcHex: hex)
    }

    public static let defaults: [ExplorerTagOption] = [
        ExplorerTagOption(id: "Work", name: "Work", hex: "#007AFF"),
        ExplorerTagOption(id: "Personal", name: "Personal", hex: "#FF9500"),
        ExplorerTagOption(id: "Important", name: "Important", hex: "#FF3B30")
    ]

    public static func color(forTagName name: String) -> Color {
        if let match = defaults.first(where: { $0.name.caseInsensitiveCompare(name) == .orderedSame }) {
            return match.color
        }
        if let coreTag = AppTagDefinition.defaultTag(named: name) {
            return Color(mcHex: coreTag.colorHex)
        }
        let lower = name.lowercased()
        if lower.contains("red") || lower.contains("urgent") || lower.contains("important") { return Color(mcHex: "#FF3B30") }
        if lower.contains("orange") || lower.contains("yellow") || lower.contains("personal") { return Color(mcHex: "#FF9500") }
        if lower.contains("green") || lower.contains("archive") { return Color(mcHex: "#34C759") }
        if lower.contains("purple") || lower.contains("violet") || lower.contains("media") { return Color(mcHex: "#AF52DE") }
        if lower.contains("blue") || lower.contains("work") { return Color(mcHex: "#007AFF") }
        if lower.contains("cyan") { return Color(mcHex: "#5AC8FA") }
        return Color(mcHex: "#6E6E73")
    }
}

/// Filter chip values for the Search Results view.
public enum SearchTypeFilter: String, Sendable, CaseIterable, Identifiable {
    case all
    case folders
    case documents
    case images
    case videos
    case audio
    case archives
    case code

    public var id: String { rawValue }

    public var displayName: String {
        switch self {
        case .all: return "All Types"
        case .folders: return "Folders"
        case .documents: return "Documents"
        case .images: return "Images"
        case .videos: return "Videos"
        case .audio: return "Audio"
        case .archives: return "Archives"
        case .code: return "Code"
        }
    }

    public func matches(item: FileItem) -> Bool {
        switch self {
        case .all:
            return true
        case .folders:
            return item.isDirectoryLike
        case .documents:
            return ["pdf", "doc", "docx", "xls", "xlsx", "ppt", "pptx", "txt", "md", "rtf", "csv", "pages", "numbers", "key"].contains(item.fileExtension)
        case .images:
            return ["png", "jpg", "jpeg", "heic", "gif", "webp", "svg", "tiff", "raw", "bmp"].contains(item.fileExtension)
        case .videos:
            return ["mp4", "mov", "mkv", "avi", "webm", "m4v"].contains(item.fileExtension)
        case .audio:
            return ["mp3", "m4a", "wav", "flac", "aac", "ogg"].contains(item.fileExtension)
        case .archives:
            return ["zip", "tar", "gz", "7z", "rar", "dmg", "iso", "pkg"].contains(item.fileExtension)
        case .code:
            return ["swift", "rs", "go", "py", "js", "ts", "tsx", "jsx", "c", "cpp", "h", "json", "yaml", "yml", "toml", "xml", "html", "css", "sh"].contains(item.fileExtension)
        }
    }
}

public enum SearchDateFilter: String, Sendable, CaseIterable, Identifiable {
    case anyTime
    case today
    case last7Days
    case last30Days
    case lastYear

    public var id: String { rawValue }

    public var displayName: String {
        switch self {
        case .anyTime: return "Any Time"
        case .today: return "Today"
        case .last7Days: return "Last 7 Days"
        case .last30Days: return "Last 30 Days"
        case .lastYear: return "Last Year"
        }
    }

    public func matches(date: Date?) -> Bool {
        guard self != .anyTime else { return true }
        guard let date else { return false }
        let now = Date()
        let calendar = Calendar.current
        switch self {
        case .anyTime:
            return true
        case .today:
            return calendar.isDateInToday(date)
        case .last7Days:
            return date >= now.addingTimeInterval(-7 * 86_400)
        case .last30Days:
            return date >= now.addingTimeInterval(-30 * 86_400)
        case .lastYear:
            return date >= now.addingTimeInterval(-365 * 86_400)
        }
    }
}

public enum SearchSizeFilter: String, Sendable, CaseIterable, Identifiable {
    case any
    case tiny
    case medium
    case large
    case huge

    public var id: String { rawValue }

    public var displayName: String {
        switch self {
        case .any: return "Any Size"
        case .tiny: return "< 100 KB"
        case .medium: return "100 KB – 10 MB"
        case .large: return "10 MB – 100 MB"
        case .huge: return "> 100 MB"
        }
    }

    public func matches(item: FileItem) -> Bool {
        if self == .any { return true }
        if item.isDirectoryLike { return false }
        let size = item.sizeBytes
        switch self {
        case .any: return true
        case .tiny: return size < 100_000
        case .medium: return size >= 100_000 && size < 10_000_000
        case .large: return size >= 10_000_000 && size < 100_000_000
        case .huge: return size >= 100_000_000
        }
    }
}

/// Self-contained UI model for a recent file row on Home Dashboard.
public struct RecentFileEntry: Identifiable, Hashable, Sendable {
    public let id: URL
    public let item: FileItem
    public let locationLabel: String

    public init(item: FileItem, locationLabel: String) {
        self.id = item.url
        self.item = item
        self.locationLabel = locationLabel
    }
}

/// Self-contained UI model for a grouped search hit in `SearchResultsView`.
public struct SearchResultEntry: Identifiable, Hashable, Sendable {
    public let id: URL
    public let item: FileItem
    public let locationBreadcrumb: String
    public let score: Int

    public init(item: FileItem, locationBreadcrumb: String, score: Int) {
        self.id = item.url
        self.item = item
        self.locationBreadcrumb = locationBreadcrumb
        self.score = score
    }
}

/// Live metadata tracked per transfer job to drive `TransferSpeedHUD` and its Canvas speed graph.
public struct TransferHUDInfo: Sendable, Equatable {
    public var sourceLabel: String
    public var destinationLabel: String
    public var speedSamples: [Double]
    public var estimatedSecondsRemaining: Double?

    public init(
        sourceLabel: String,
        destinationLabel: String,
        speedSamples: [Double] = [],
        estimatedSecondsRemaining: Double? = nil
    ) {
        self.sourceLabel = sourceLabel
        self.destinationLabel = destinationLabel
        self.speedSamples = speedSamples
        self.estimatedSecondsRemaining = estimatedSecondsRemaining
    }
}

/// Color-coded file badge descriptor used across Home, Search, and Details views.
public struct FileBadgeStyle: Sendable {
    public let label: String
    public let systemImage: String
    public let tint: Color
    public let background: Color

    public static func style(for item: FileItem) -> FileBadgeStyle {
        if item.kind == .directory {
            return FileBadgeStyle(
                label: "DIR",
                systemImage: "folder.fill",
                tint: Color(mcHex: ExplorerTokens.accentLightHex),
                background: Color(mcHex: ExplorerTokens.accentLightHex).opacity(0.14)
            )
        }
        switch item.fileExtension {
        case "pdf":
            return FileBadgeStyle(label: "PDF", systemImage: "doc.richtext.fill", tint: Color(mcHex: "#FF3B30"), background: Color(mcHex: "#FF3B30").opacity(0.12))
        case "doc", "docx", "rtf", "pages":
            return FileBadgeStyle(label: "W", systemImage: "doc.text.fill", tint: Color(mcHex: "#007AFF"), background: Color(mcHex: "#007AFF").opacity(0.12))
        case "xls", "xlsx", "csv", "tsv", "numbers":
            return FileBadgeStyle(label: "X", systemImage: "tablecells.fill", tint: Color(mcHex: "#34C759"), background: Color(mcHex: "#34C759").opacity(0.12))
        case "ppt", "pptx", "key":
            return FileBadgeStyle(label: "P", systemImage: "play.rectangle.fill", tint: Color(mcHex: "#FF9500"), background: Color(mcHex: "#FF9500").opacity(0.14))
        case "png", "jpg", "jpeg", "heic", "gif", "webp", "svg", "tiff", "raw", "bmp":
            return FileBadgeStyle(label: "IMG", systemImage: "photo.fill", tint: Color(mcHex: "#AF52DE"), background: Color(mcHex: "#AF52DE").opacity(0.12))
        case "mp4", "mov", "mkv", "avi", "webm", "m4v":
            return FileBadgeStyle(label: "VID", systemImage: "film.fill", tint: Color(mcHex: "#EC4899"), background: Color(mcHex: "#EC4899").opacity(0.12))
        case "mp3", "m4a", "wav", "flac", "aac", "ogg":
            return FileBadgeStyle(label: "AUD", systemImage: "music.note", tint: Color(mcHex: "#FF9500"), background: Color(mcHex: "#FF9500").opacity(0.14))
        case "zip", "tar", "gz", "7z", "rar", "dmg", "iso", "pkg":
            return FileBadgeStyle(label: "ZIP", systemImage: "archivebox.fill", tint: Color(mcHex: "#D97706"), background: Color(mcHex: "#FF9500").opacity(0.14))
        case "ai", "fig", "sketch", "psd":
            return FileBadgeStyle(label: "DES", systemImage: "paintbrush.pointed.fill", tint: Color(mcHex: "#AF52DE"), background: Color(mcHex: "#AF52DE").opacity(0.12))
        case "swift", "rs", "go", "py", "js", "ts", "tsx", "jsx", "c", "cpp", "h", "json", "yaml", "yml", "toml", "xml", "html", "css", "sh":
            return FileBadgeStyle(label: "</>", systemImage: "chevron.left.forwardslash.chevron.right", tint: Color(mcHex: "#0891B2"), background: Color(mcHex: "#5AC8FA").opacity(0.16))
        default:
            let extLabel = item.fileExtension.isEmpty ? "FILE" : String(item.fileExtension.prefix(3)).uppercased()
            return FileBadgeStyle(label: extLabel, systemImage: "doc.fill", tint: Color(mcHex: "#6E6E73"), background: Color(mcHex: "#6E6E73").opacity(0.12))
        }
    }
}

/// Compact rounded file-type badge icon matching the crisp colorful icons in Ref 1 & Ref 2.
public struct FileTypeBadgeIcon: View {
    public let item: FileItem
    public var size: CGFloat

    public init(item: FileItem, size: CGFloat = 20) {
        self.item = item
        self.size = size
    }

    public var body: some View {
        let style = FileBadgeStyle.style(for: item)
        if item.kind == .directory {
            Image(systemName: ExplorerFormatting.symbolName(for: item))
                .font(.system(size: size * 0.92, weight: .semibold))
                .foregroundStyle(style.tint)
                .frame(width: size + 2, height: size + 2)
        } else {
            ZStack {
                RoundedRectangle(cornerRadius: max(4, size * 0.24), style: .continuous)
                    .fill(style.background)
                Image(systemName: style.systemImage)
                    .font(.system(size: size * 0.56, weight: .semibold))
                    .foregroundStyle(style.tint)
            }
            .frame(width: size + 2, height: size + 2)
        }
    }
}

/// Surface & border tokens that adapt cleanly between macOS/iOS Light & Dark modes.
public enum ExplorerSurface {
    public static var chromeBackground: Color {
        #if os(macOS)
        Color(nsColor: .windowBackgroundColor)
        #else
        Color(uiColor: .systemBackground)
        #endif
    }

    public static var subtleToolbar: Color {
        Color.primary.opacity(0.025)
    }

    public static var elevatedCard: Color {
        #if os(macOS)
        Color(nsColor: .controlBackgroundColor)
        #else
        Color(uiColor: .secondarySystemGroupedBackground)
        #endif
    }

    public static var subtleBorder: Color {
        Color.primary.opacity(0.08)
    }
}

public extension Color {
    /// Parses a `#RRGGBB` or `RRGGBB` hex string safely with an Azure fallback.
    init(mcHex: String) {
        let cleaned = mcHex.trimmingCharacters(in: CharacterSet.alphanumerics.inverted)
        var rgbValue: UInt64 = 0
        guard Scanner(string: cleaned).scanHexInt64(&rgbValue), cleaned.count == 6 else {
            self.init(red: 0 / 255, green: 122 / 255, blue: 255 / 255)
            return
        }
        let r = Double((rgbValue & 0xFF0000) >> 16) / 255.0
        let g = Double((rgbValue & 0x00FF00) >> 8) / 255.0
        let b = Double(rgbValue & 0x0000FF) / 255.0
        self.init(red: r, green: g, blue: b)
    }
}

/// Lightweight cross-platform image loader for Pictures grid thumbnails and Preview Pane.
public enum ExplorerImageLoader {
    private static let imageExtensions: Set<String> = ["png", "jpg", "jpeg", "heic", "gif", "webp", "tiff", "bmp"]

    public static func isImage(item: FileItem) -> Bool {
        !item.isDirectoryLike && imageExtensions.contains(item.fileExtension)
    }

    /// Reads a local image URL's raw bytes off the main actor (`Data` is `Sendable`).
    public nonisolated static func readImageData(at url: URL, maxBytes: Int = 18_000_000) -> Data? {
        guard let values = try? url.resourceValues(forKeys: [.fileSizeKey]),
              (values.fileSize ?? 0) <= maxBytes else {
            return nil
        }
        return try? Data(contentsOf: url, options: [.mappedIfSafe])
    }

    /// Decodes `Data` into a SwiftUI `Image` on the caller's actor (call on `@MainActor`).
    public static func makeImage(from data: Data, maxPixelDimension: CGFloat) -> Image? {
        #if os(macOS)
        guard let nsImage = NSImage(data: data) else { return nil }
        let original = nsImage.size
        guard original.width > 0, original.height > 0 else { return Image(nsImage: nsImage) }
        let scale = min(1.0, min(maxPixelDimension / original.width, maxPixelDimension / original.height))
        if scale >= 1.0 {
            return Image(nsImage: nsImage)
        }
        let outSize = NSSize(width: max(1, original.width * scale), height: max(1, original.height * scale))
        let resized = NSImage(size: outSize)
        resized.lockFocus()
        nsImage.draw(
            in: NSRect(origin: .zero, size: outSize),
            from: NSRect(origin: .zero, size: original),
            operation: .copy,
            fraction: 1.0
        )
        resized.unlockFocus()
        return Image(nsImage: resized)
        #elseif os(iOS)
        guard let uiImage = UIImage(data: data) else { return nil }
        return Image(uiImage: uiImage)
        #else
        return nil
        #endif
    }

    /// Extracts pixel dimensions (e.g. "1920 × 1080") for the Preview Pane metadata table.
    public nonisolated static func imageDimensionsString(from data: Data) -> String? {
        #if os(macOS)
        guard let rep = NSBitmapImageRep(data: data), rep.pixelsWide > 0, rep.pixelsHigh > 0 else {
            return nil
        }
        return "\(rep.pixelsWide) × \(rep.pixelsHigh)"
        #elseif os(iOS)
        guard let uiImage = UIImage(data: data),
              let cg = uiImage.cgImage,
              cg.width > 0, cg.height > 0 else {
            return nil
        }
        return "\(cg.width) × \(cg.height)"
        #else
        return nil
        #endif
    }
}
#endif
