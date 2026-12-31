// SPDX-License-Identifier: MIT
import Foundation

/// Built-in accent and chrome themes supported across McFiles.
public enum AppThemeID: String, Sendable, Codable, Equatable, Hashable, CaseIterable, Identifiable {
    case system
    case azure
    case midnightSlate
    case emerald
    case amber
    case graphite

    public var id: String { rawValue }
}

/// Appearance mode preference controlling light, dark, or system-matched surfaces.
public enum AppAppearanceMode: String, Sendable, Codable, Equatable, Hashable, CaseIterable, Identifiable {
    case system
    case light
    case dark

    public var id: String { rawValue }

    public var displayName: String {
        switch self {
        case .system:
            return "System"
        case .light:
            return "Light"
        case .dark:
            return "Dark"
        }
    }
}

/// Color token metadata describing a selectable McFiles theme.
public struct AppThemeDefinition: Identifiable, Sendable, Codable, Equatable, Hashable {
    public let id: AppThemeID
    public let displayName: String
    public let accentHex: String
    public let secondaryHex: String
    public let badgeTintHex: String
    public let description: String

    public init(
        id: AppThemeID,
        displayName: String,
        accentHex: String,
        secondaryHex: String,
        badgeTintHex: String,
        description: String
    ) {
        self.id = id
        self.displayName = displayName
        self.accentHex = accentHex
        self.secondaryHex = secondaryHex
        self.badgeTintHex = badgeTintHex
        self.description = description
    }

    /// All built-in themes in display order.
    public static let allThemes: [AppThemeDefinition] = [
        AppThemeDefinition(
            id: .system,
            displayName: "System",
            accentHex: "#007AFF",
            secondaryHex: "#5AC8FA",
            badgeTintHex: "#EAF3FF",
            description: "Follows your OS accent color and surface appearance."
        ),
        AppThemeDefinition(
            id: .azure,
            displayName: "Azure",
            accentHex: "#007AFF",
            secondaryHex: "#5AC8FA",
            badgeTintHex: "#EAF3FF",
            description: "Crisp blue accent inspired by modern Explorer workspaces."
        ),
        AppThemeDefinition(
            id: .midnightSlate,
            displayName: "Midnight Slate",
            accentHex: "#6366F1",
            secondaryHex: "#334155",
            badgeTintHex: "#E0E7FF",
            description: "Deep indigo and slate palette tuned for focus and low glare."
        ),
        AppThemeDefinition(
            id: .emerald,
            displayName: "Emerald",
            accentHex: "#059669",
            secondaryHex: "#10B981",
            badgeTintHex: "#D1FAE5",
            description: "Calm green highlights ideal for long drive triage sessions."
        ),
        AppThemeDefinition(
            id: .amber,
            displayName: "Amber",
            accentHex: "#D97706",
            secondaryHex: "#F59E0B",
            badgeTintHex: "#FEF3C7",
            description: "Warm amber accents with strong contrast against neutral panes."
        ),
        AppThemeDefinition(
            id: .graphite,
            displayName: "Graphite",
            accentHex: "#4B5563",
            secondaryHex: "#9CA3AF",
            badgeTintHex: "#E5E7EB",
            description: "Monochrome minimalist chrome that keeps file content front and center."
        )
    ]

    /// Returns the definition matching `id`, falling back to `.azure` if lookup ever misses.
    public static func theme(for id: AppThemeID) -> AppThemeDefinition {
        allThemes.first(where: { $0.id == id }) ?? allThemes[1]
    }
}

/// Official FileFlow light/dark semantic and surface color tokens from `docs/design_tokens.json`.
public struct FileFlowPalette: Sendable, Codable, Equatable, Hashable {
    public let accentHex: String
    public let accentSoftHex: String
    public let accentSecondaryHex: String
    public let purpleHex: String
    public let successHex: String
    public let warningHex: String
    public let dangerHex: String
    public let textPrimaryHex: String
    public let textSecondaryHex: String
    public let backgroundHex: String
    public let surfaceHex: String
    public let elevatedSurfaceHex: String
    public let dividerHex: String

    public init(
        accentHex: String,
        accentSoftHex: String,
        accentSecondaryHex: String,
        purpleHex: String,
        successHex: String,
        warningHex: String,
        dangerHex: String,
        textPrimaryHex: String,
        textSecondaryHex: String,
        backgroundHex: String,
        surfaceHex: String,
        elevatedSurfaceHex: String,
        dividerHex: String
    ) {
        self.accentHex = accentHex
        self.accentSoftHex = accentSoftHex
        self.accentSecondaryHex = accentSecondaryHex
        self.purpleHex = purpleHex
        self.successHex = successHex
        self.warningHex = warningHex
        self.dangerHex = dangerHex
        self.textPrimaryHex = textPrimaryHex
        self.textSecondaryHex = textSecondaryHex
        self.backgroundHex = backgroundHex
        self.surfaceHex = surfaceHex
        self.elevatedSurfaceHex = elevatedSurfaceHex
        self.dividerHex = dividerHex
    }

    /// Official FileFlow Light Mode palette.
    public static let light = FileFlowPalette(
        accentHex: "#007AFF",
        accentSoftHex: "#EAF3FF",
        accentSecondaryHex: "#5AC8FA",
        purpleHex: "#AF52DE",
        successHex: "#34C759",
        warningHex: "#FF9500",
        dangerHex: "#FF3B30",
        textPrimaryHex: "#1D1D1F",
        textSecondaryHex: "#6E6E73",
        backgroundHex: "#F8F9FC",
        surfaceHex: "#FFFFFF",
        elevatedSurfaceHex: "#FFFFFF",
        dividerHex: "#E5E5EA"
    )

    /// Official FileFlow Dark Mode palette.
    public static let dark = FileFlowPalette(
        accentHex: "#0A84FF",
        accentSoftHex: "#1A2E47",
        accentSecondaryHex: "#5AC8FA",
        purpleHex: "#AF52DE",
        successHex: "#34C759",
        warningHex: "#FF9500",
        dangerHex: "#FF3B30",
        textPrimaryHex: "#F5F5F7",
        textSecondaryHex: "#A1A1AA",
        backgroundHex: "#17181C",
        surfaceHex: "#22242A",
        elevatedSurfaceHex: "#2B2E36",
        dividerHex: "#383B44"
    )

    /// Resolves the palette for the user's selected appearance mode and environment polarity.
    public static func resolved(
        for mode: AppAppearanceMode,
        isDarkEnvironment: Bool = false
    ) -> FileFlowPalette {
        switch mode {
        case .light:
            return .light
        case .dark:
            return .dark
        case .system:
            return isDarkEnvironment ? .dark : .light
        }
    }
}

/// Canonical FileFlow typography, spacing, layout, and radius constants from `docs/design_tokens.json`.
public enum FileFlowDesignTokens {
    public static let brandName = "FileFlow"
    public static let brandTagline = "Explore. Organise. Get more done."

    public static let displayFontName = "SF Pro Display"
    public static let bodyFontName = "SF Pro Text"
    public static let monospaceFontName = "SF Mono"
    public static let fileNameSizePt: Double = 14
    public static let metadataSizePt: Double = 12
    public static let sectionHeadingSizePt: Double = 16

    public static let spacingBasePt: Double = 4
    public static let spacingScalePt: [Double] = [8, 12, 16, 24, 32]

    public static let sidebarWidthPt: Double = 232
    public static let toolbarHeightPt: Double = 48
    public static let compactRowHeightPt: Double = 32

    public static let controlRadiusPt: Double = 8
    public static let cardRadiusPt: Double = 12

    public static let light = FileFlowPalette.light
    public static let dark = FileFlowPalette.dark
}

/// Built-in or user-defined file tag definition with hex color metadata.
public struct AppTagDefinition: Identifiable, Sendable, Codable, Equatable, Hashable {
    public let id: String
    public let name: String
    public let colorHex: String
    public let symbolName: String

    public init(
        id: String? = nil,
        name: String,
        colorHex: String,
        symbolName: String = "tag.fill"
    ) {
        self.id = id ?? name.lowercased()
        self.name = name
        self.colorHex = colorHex
        self.symbolName = symbolName
    }

    /// Default color tags shown in the sidebar, inspector, and Home view.
    public static let defaults: [AppTagDefinition] = [
        AppTagDefinition(id: "work", name: "Work", colorHex: "#007AFF"),
        AppTagDefinition(id: "personal", name: "Personal", colorHex: "#FF9500"),
        AppTagDefinition(id: "important", name: "Important", colorHex: "#FF3B30"),
        AppTagDefinition(id: "media", name: "Media", colorHex: "#AF52DE"),
        AppTagDefinition(id: "archive", name: "Archive", colorHex: "#34C759")
    ]

    /// Finds a default tag by case-insensitive name.
    public static func defaultTag(named name: String) -> AppTagDefinition? {
        let normalized = name.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        return defaults.first(where: { $0.name.lowercased() == normalized })
    }
}

/// Palette definitions for the colorful Home Quick Access folder tiles.
public enum QuickAccessTileColor: String, Sendable, Codable, Equatable, Hashable, CaseIterable, Identifiable {
    case documents
    case pictures
    case downloads
    case music

    public var id: String { rawValue }

    public var displayName: String {
        switch self {
        case .documents:
            return "Documents"
        case .pictures:
            return "Pictures"
        case .downloads:
            return "Downloads"
        case .music:
            return "Music"
        }
    }

    public var primaryHex: String {
        switch self {
        case .documents:
            return "#007AFF"
        case .pictures:
            return "#AF52DE"
        case .downloads:
            return "#34C759"
        case .music:
            return "#FF9500"
        }
    }

    public var tintHex: String {
        switch self {
        case .documents:
            return "#EAF3FF"
        case .pictures:
            return "#F5EBFC"
        case .downloads:
            return "#E6F9EC"
        case .music:
            return "#FFF4E5"
        }
    }

    public var symbolName: String {
        switch self {
        case .documents:
            return "doc.text.fill"
        case .pictures:
            return "photo.on.rectangle.angled"
        case .downloads:
            return "arrow.down.circle.fill"
        case .music:
            return "music.note"
        }
    }

    /// Resolves a Quick Access tile color from a standard folder name (case-insensitive).
    public static func tileColor(forFolderNamed name: String) -> QuickAccessTileColor? {
        let normalized = name.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        return QuickAccessTileColor(rawValue: normalized)
    }
}
