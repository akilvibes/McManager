// SPDX-License-Identifier: MIT
#if canImport(SwiftUI)
import Foundation
import McFilesCore
import SwiftUI

// MARK: - Grouping Models & Pure Grouper

/// Grouping strategy applied to directory listings in McFiles panes.
public enum FileGroupingMode: String, Sendable, Codable, Equatable, Hashable, CaseIterable, Identifiable {
    case none
    case kind
    case dateModified
    case size
    case name

    public var id: String { rawValue }

    public var displayName: String {
        switch self {
        case .none: return "None"
        case .kind: return "Kind"
        case .dateModified: return "Date Modified"
        case .size: return "Size"
        case .name: return "Name"
        }
    }

    public var symbolName: String {
        switch self {
        case .none: return "rectangle.grid.1x2"
        case .kind: return "square.grid.2x2"
        case .dateModified: return "calendar"
        case .size: return "internaldrive"
        case .name: return "textformat.abc"
        }
    }
}

/// Ordered section produced by `FileGrouper.group(_:by:)`.
public struct FileGroupSection: Identifiable, Sendable, Equatable {
    public let id: String
    public let title: String
    public let items: [FileItem]

    public init(id: String, title: String, items: [FileItem]) {
        self.id = id
        self.title = title
        self.items = items
    }
}

/// Pure, deterministic helper partitioning `[FileItem]` into display sections.
public enum FileGrouper {
    private static let kindOrder: [String] = [
        "Folders",
        "Documents",
        "Images",
        "Videos",
        "Audio",
        "Archives",
        "Code",
        "Packages & Links",
        "Other"
    ]

    private static let dateOrder: [String] = [
        "Today",
        "Yesterday",
        "Previous 7 Days",
        "Previous 30 Days",
        "Earlier This Year",
        "Older",
        "Unknown Date"
    ]

    private static let sizeOrder: [String] = [
        "Folders",
        "Huge (> 100 MB)",
        "Large (10–100 MB)",
        "Medium (100 KB–10 MB)",
        "Small (1 KB–100 KB)",
        "Tiny (< 1 KB)",
        "Empty (0 B)"
    ]

    /// Groups `items` according to `mode`, preserving relative item order within each section.
    public static func group(
        _ items: [FileItem],
        by mode: FileGroupingMode,
        referenceDate: Date = Date(),
        calendar: Calendar = .current
    ) -> [FileGroupSection] {
        guard !items.isEmpty else { return [] }

        switch mode {
        case .none:
            return [FileGroupSection(id: "all", title: "All Items", items: items)]
        case .kind:
            return bucket(items, order: kindOrder, key: kindBucket(for:))
        case .dateModified:
            return bucket(items, order: dateOrder) { item in
                dateBucket(for: item.modifiedAt, referenceDate: referenceDate, calendar: calendar)
            }
        case .size:
            return bucket(items, order: sizeOrder, key: sizeBucket(for:))
        case .name:
            return groupByName(items)
        }
    }

    private static func bucket(
        _ items: [FileItem],
        order: [String],
        key: (FileItem) -> String
    ) -> [FileGroupSection] {
        var grouped: [String: [FileItem]] = [:]
        for item in items {
            let label = key(item)
            grouped[label, default: []].append(item)
        }
        var sections: [FileGroupSection] = []
        for label in order {
            if let sectionItems = grouped.removeValue(forKey: label), !sectionItems.isEmpty {
                sections.append(FileGroupSection(id: label, title: label, items: sectionItems))
            }
        }
        for label in grouped.keys.sorted() {
            if let sectionItems = grouped[label], !sectionItems.isEmpty {
                sections.append(FileGroupSection(id: label, title: label, items: sectionItems))
            }
        }
        return sections
    }

    private static func groupByName(_ items: [FileItem]) -> [FileGroupSection] {
        var grouped: [String: [FileItem]] = [:]
        for item in items {
            let key = nameBucket(for: item.displayName)
            grouped[key, default: []].append(item)
        }
        let sortedKeys = grouped.keys.sorted { lhs, rhs in
            nameBucketRank(lhs) < nameBucketRank(rhs)
        }
        return sortedKeys.compactMap { key in
            guard let sectionItems = grouped[key], !sectionItems.isEmpty else { return nil }
            return FileGroupSection(id: "name:\(key)", title: key, items: sectionItems)
        }
    }

    private static func nameBucket(for name: String) -> String {
        guard let first = name.trimmingCharacters(in: .whitespacesAndNewlines).first else {
            return "#"
        }
        if first.isNumber {
            return "0–9"
        }
        if first.isLetter {
            return String(first).uppercased()
        }
        return "#"
    }

    private static func nameBucketRank(_ label: String) -> String {
        if label == "0–9" { return "0" }
        if label == "#" { return "2" }
        return "1\(label)"
    }

    private static func kindBucket(for item: FileItem) -> String {
        switch item.kind {
        case .directory:
            return "Folders"
        case .symlink, .alias, .package:
            return "Packages & Links"
        case .file:
            if SearchTypeFilter.documents.matches(item: item) { return "Documents" }
            if SearchTypeFilter.images.matches(item: item) { return "Images" }
            if SearchTypeFilter.videos.matches(item: item) { return "Videos" }
            if SearchTypeFilter.audio.matches(item: item) { return "Audio" }
            if SearchTypeFilter.archives.matches(item: item) { return "Archives" }
            if SearchTypeFilter.code.matches(item: item) { return "Code" }
            return "Other"
        }
    }

    private static func dateBucket(
        for date: Date?,
        referenceDate: Date,
        calendar: Calendar
    ) -> String {
        guard let date else { return "Unknown Date" }
        if calendar.isDate(date, inSameDayAs: referenceDate) {
            return "Today"
        }
        if let yesterday = calendar.date(byAdding: .day, value: -1, to: referenceDate),
           calendar.isDate(date, inSameDayAs: yesterday) {
            return "Yesterday"
        }
        if let sevenDaysAgo = calendar.date(byAdding: .day, value: -7, to: referenceDate),
           date >= sevenDaysAgo {
            return "Previous 7 Days"
        }
        if let thirtyDaysAgo = calendar.date(byAdding: .day, value: -30, to: referenceDate),
           date >= thirtyDaysAgo {
            return "Previous 30 Days"
        }
        if calendar.component(.year, from: date) == calendar.component(.year, from: referenceDate) {
            return "Earlier This Year"
        }
        return "Older"
    }

    private static func sizeBucket(for item: FileItem) -> String {
        if item.isDirectoryLike { return "Folders" }
        let bytes = item.sizeBytes
        if bytes <= 0 { return "Empty (0 B)" }
        if bytes < 1_000 { return "Tiny (< 1 KB)" }
        if bytes < 100_000 { return "Small (1 KB–100 KB)" }
        if bytes < 10_000_000 { return "Medium (100 KB–10 MB)" }
        if bytes < 100_000_000 { return "Large (10–100 MB)" }
        return "Huge (> 100 MB)"
    }
}

// MARK: - Trash Action Bar

/// FileFlow-styled banner shown when viewing the Trash folder, providing Restore & Empty Trash actions.
public struct TrashActionBar: View {
    public let itemCount: Int
    public let selectedCount: Int
    public let totalBytes: Int64
    public let onRestoreSelected: () -> Void
    public let onEmptyTrash: () -> Void

    @Environment(\.colorScheme) private var colorScheme
    @State private var showEmptyTrashConfirmation = false

    public init(
        itemCount: Int,
        selectedCount: Int,
        totalBytes: Int64 = 0,
        onRestoreSelected: @escaping () -> Void,
        onEmptyTrash: @escaping () -> Void
    ) {
        self.itemCount = max(0, itemCount)
        self.selectedCount = max(0, selectedCount)
        self.totalBytes = max(0, totalBytes)
        self.onRestoreSelected = onRestoreSelected
        self.onEmptyTrash = onEmptyTrash
    }

    private var summaryText: String {
        if itemCount == 0 {
            return "Trash is empty."
        }
        let itemLabel = itemCount == 1 ? "1 item in Trash" : "\(itemCount) items in Trash"
        if totalBytes > 0 {
            return "\(itemLabel) · \(ExplorerFormatting.byteCount(totalBytes))"
        }
        return itemLabel
    }

    public var body: some View {
        HStack(spacing: ExplorerTokens.spaceMD) {
            ZStack {
                RoundedRectangle(cornerRadius: ExplorerTokens.controlRadius, style: .continuous)
                    .fill(ExplorerTokens.danger.opacity(0.12))
                Image(systemName: itemCount == 0 ? "trash" : "trash.fill")
                    .font(.system(size: 14, weight: .semibold))
                    .foregroundStyle(itemCount == 0 ? ExplorerTokens.textSecondary(for: colorScheme) : ExplorerTokens.danger)
            }
            .frame(width: 28, height: 28)

            VStack(alignment: .leading, spacing: 1) {
                Text("Trash")
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundStyle(ExplorerTokens.textPrimary(for: colorScheme))
                Text(summaryText)
                    .font(.caption)
                    .foregroundStyle(ExplorerTokens.textSecondary(for: colorScheme))
                    .lineLimit(1)
            }

            Spacer(minLength: 8)

            Button {
                onRestoreSelected()
            } label: {
                Label(
                    selectedCount > 0 ? "Put Back (\(selectedCount))" : "Put Back",
                    systemImage: "arrow.uturn.backward"
                )
                .font(.caption.weight(.medium))
            }
            .buttonStyle(.bordered)
            .disabled(selectedCount == 0)
            .help("Restore selected items to their original location")

            Button(role: .destructive) {
                showEmptyTrashConfirmation = true
            } label: {
                Label("Empty Trash…", systemImage: "trash.slash")
                    .font(.caption.weight(.medium))
            }
            .buttonStyle(.borderedProminent)
            .tint(ExplorerTokens.danger)
            .disabled(itemCount == 0)
            .help("Permanently remove all items in Trash")
        }
        .padding(.horizontal, ExplorerTokens.spaceLG)
        .padding(.vertical, ExplorerTokens.spaceSM + 2)
        .background(ExplorerTokens.surface(for: colorScheme))
        .overlay(alignment: .bottom) {
            Rectangle()
                .fill(ExplorerTokens.divider(for: colorScheme))
                .frame(height: 1)
        }
        .confirmationDialog(
            "Are you sure you want to permanently erase the items in Trash?",
            isPresented: $showEmptyTrashConfirmation,
            titleVisibility: .visible
        ) {
            Button("Empty Trash", role: .destructive) {
                onEmptyTrash()
            }
            Button("Cancel", role: .cancel) {}
        } message: {
            Text("This action permanently deletes \(itemCount == 1 ? "1 item" : "\(itemCount) items") and cannot be undone.")
        }
    }
}

// MARK: - Saved Search Bar

/// Reusable saved search filter pill descriptor backed by `McFilesCore.SearchQuery`.
public struct SavedSearchPreset: Identifiable, Hashable, Sendable, Codable {
    public let id: String
    public var title: String
    public var symbolName: String
    public var query: SearchQuery

    public init(
        id: String,
        title: String,
        symbolName: String = "magnifyingglass",
        query: SearchQuery
    ) {
        self.id = id
        self.title = title
        self.symbolName = symbolName
        self.query = query
    }

    public static func == (lhs: SavedSearchPreset, rhs: SavedSearchPreset) -> Bool {
        lhs.id == rhs.id
            && lhs.title == rhs.title
            && lhs.symbolName == rhs.symbolName
            && lhs.query == rhs.query
    }

    public func hash(into hasher: inout Hasher) {
        hasher.combine(id)
        hasher.combine(title)
        hasher.combine(symbolName)
        hasher.combine(query.text)
        hasher.combine(query.useRegex)
        hasher.combine(query.extensions.sorted())
        hasher.combine(query.kind.rawValue)
        hasher.combine(query.minBytes)
        hasher.combine(query.maxBytes)
        hasher.combine(query.includeHidden)
        hasher.combine(query.matchContent)
        hasher.combine(query.modifiedAfter)
        hasher.combine(query.modifiedBefore)
        hasher.combine(query.maxDepth)
    }

    /// Built-in FileFlow saved search presets.
    public static let defaults: [SavedSearchPreset] = [
        SavedSearchPreset(
            id: "large-files",
            title: "Large Files",
            symbolName: "externaldrive.badge.timemachine",
            query: SearchQuery(kind: .file, minBytes: 100_000_000)
        ),
        SavedSearchPreset(
            id: "documents",
            title: "Documents",
            symbolName: "doc.text",
            query: SearchQuery(extensions: ["pdf", "doc", "docx", "txt", "md", "csv", "xlsx"], kind: .file)
        ),
        SavedSearchPreset(
            id: "images",
            title: "Images",
            symbolName: "photo",
            query: SearchQuery(extensions: ["png", "jpg", "jpeg", "heic", "gif", "webp", "svg"], kind: .file)
        ),
        SavedSearchPreset(
            id: "videos",
            title: "Videos",
            symbolName: "film",
            query: SearchQuery(extensions: ["mp4", "mov", "mkv", "avi", "webm"], kind: .file)
        ),
        SavedSearchPreset(
            id: "archives",
            title: "Archives",
            symbolName: "archivebox",
            query: SearchQuery(extensions: ["zip", "tar", "gz", "7z", "rar", "dmg"], kind: .file)
        ),
        SavedSearchPreset(
            id: "code",
            title: "Code",
            symbolName: "chevron.left.forwardslash.chevron.right",
            query: SearchQuery(extensions: ["swift", "py", "js", "ts", "json", "yaml", "rs", "go"], kind: .file)
        )
    ]
}

/// Horizontal FileFlow pill strip displaying clickable saved search presets.
public struct SavedSearchBar: View {
    public let presets: [SavedSearchPreset]
    public let activePresetID: String?
    public let onSelect: (SavedSearchPreset) -> Void
    public let onSaveCurrent: (() -> Void)?
    public let onDeletePreset: ((SavedSearchPreset) -> Void)?

    @Environment(\.colorScheme) private var colorScheme

    public init(
        presets: [SavedSearchPreset] = SavedSearchPreset.defaults,
        activePresetID: String? = nil,
        onSelect: @escaping (SavedSearchPreset) -> Void,
        onSaveCurrent: (() -> Void)? = nil,
        onDeletePreset: ((SavedSearchPreset) -> Void)? = nil
    ) {
        self.presets = presets
        self.activePresetID = activePresetID
        self.onSelect = onSelect
        self.onSaveCurrent = onSaveCurrent
        self.onDeletePreset = onDeletePreset
    }

    private var accentColor: Color {
        ExplorerTokens.accent(for: colorScheme)
    }

    public var body: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: ExplorerTokens.spaceSM) {
                ForEach(presets) { preset in
                    pillButton(for: preset)
                }

                if let onSaveCurrent {
                    Button {
                        onSaveCurrent()
                    } label: {
                        HStack(spacing: 4) {
                            Image(systemName: "plus")
                                .font(.caption2.weight(.bold))
                            Text("Save Search")
                                .font(.caption.weight(.medium))
                        }
                        .foregroundStyle(accentColor)
                        .padding(.horizontal, 10)
                        .padding(.vertical, 5)
                        .background(
                            Capsule()
                                .strokeBorder(accentColor.opacity(0.45), style: StrokeStyle(lineWidth: 1, dash: [3, 2]))
                        )
                    }
                    .buttonStyle(.plain)
                    .help("Save current search filters as a quick pill")
                }
            }
            .padding(.horizontal, ExplorerTokens.spaceLG)
            .padding(.vertical, ExplorerTokens.spaceSM)
        }
        .background(ExplorerTokens.background(for: colorScheme))
    }

    private func pillButton(for preset: SavedSearchPreset) -> some View {
        let isActive = preset.id == activePresetID
        return Button {
            onSelect(preset)
        } label: {
            HStack(spacing: 5) {
                Image(systemName: preset.symbolName)
                    .font(.caption2.weight(.semibold))
                Text(preset.title)
                    .font(.caption.weight(isActive ? .semibold : .medium))
            }
            .foregroundStyle(isActive ? Color.white : ExplorerTokens.textPrimary(for: colorScheme))
            .padding(.horizontal, 10)
            .padding(.vertical, 5)
            .background(
                Capsule()
                    .fill(isActive ? accentColor : ExplorerTokens.surface(for: colorScheme))
            )
            .overlay(
                Capsule()
                    .strokeBorder(
                        isActive ? accentColor : ExplorerTokens.divider(for: colorScheme),
                        lineWidth: 1
                    )
            )
        }
        .buttonStyle(.plain)
        .contextMenu {
            if let onDeletePreset {
                Button(role: .destructive) {
                    onDeletePreset(preset)
                } label: {
                    Label("Remove \"\(preset.title)\"", systemImage: "trash")
                }
            }
        }
    }
}
#endif
