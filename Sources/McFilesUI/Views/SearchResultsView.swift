// SPDX-License-Identifier: MIT
#if canImport(SwiftUI)
import McFilesCore
import SwiftUI

/// Search results view matching `explorer-screen-concepts.png` (Top-Right):
/// filter pills (Type, Date, Size), highlighted Best Match card, grouped Other Results rows,
/// and result count footer.
public struct SearchResultsView: View {
    @Bindable var store: ExplorerStore
    @Environment(\.colorScheme) private var colorScheme

    public init(store: ExplorerStore) {
        self.store = store
    }

    private var filteredResults: [SearchResultEntry] {
        store.filteredSearchResults
    }

    private var bestMatches: [SearchResultEntry] {
        Array(filteredResults.prefix(3))
    }

    private var otherResults: [SearchResultEntry] {
        filteredResults.count > 3 ? Array(filteredResults.dropFirst(3)) : []
    }

    public var body: some View {
        VStack(spacing: 0) {
            searchHeader
            Divider()
                .overlay(ExplorerTokens.divider(for: colorScheme))
            SavedSearchBar(
                presets: store.savedSearchPresets,
                activePresetID: store.activeSavedSearchPresetID,
                onSelect: { preset in
                    store.applySavedSearchPreset(preset)
                },
                onSaveCurrent: store.searchQuery.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? nil : {
                    let q = SearchQuery(text: store.searchQuery, includeHidden: store.showHiddenFiles)
                    let saved = SavedSearchPreset(title: store.searchQuery, symbolName: "magnifyingglass", query: q)
                    store.savedSearchPresets.append(saved)
                    store.activeSavedSearchPresetID = saved.id
                },
                onDeletePreset: { preset in
                    store.savedSearchPresets.removeAll { $0.id == preset.id }
                    if store.activeSavedSearchPresetID == preset.id {
                        store.activeSavedSearchPresetID = nil
                    }
                }
            )
            .padding(.horizontal, ExplorerTokens.spaceLG)
            .padding(.vertical, 6)
            .background(ExplorerTokens.surface(for: colorScheme))
            Divider()
                .overlay(ExplorerTokens.divider(for: colorScheme))

            ScrollView {
                VStack(alignment: .leading, spacing: ExplorerTokens.spaceLG) {
                    if store.isSearching {
                        HStack(spacing: 10) {
                            ProgressView()
                                .controlSize(.small)
                            Text("Searching for \"\(store.searchQuery)\"…")
                                .font(.callout)
                                .foregroundStyle(ExplorerTokens.textSecondary(for: colorScheme))
                        }
                        .padding(.top, ExplorerTokens.spaceLG)
                    } else if filteredResults.isEmpty {
                        emptySearchState
                    } else {
                        bestMatchSection
                        if !otherResults.isEmpty {
                            otherResultsSection
                        }
                    }
                }
                .padding(ExplorerTokens.spaceXL)
                .frame(maxWidth: 960, alignment: .leading)
                .frame(maxWidth: .infinity, alignment: .leading)
            }
            .background(ExplorerTokens.background(for: colorScheme))

            Divider()
                .overlay(ExplorerTokens.divider(for: colorScheme))

            footerBar
        }
    }

    // MARK: - Search Header & Filter Pills
    private var searchHeader: some View {
        VStack(alignment: .leading, spacing: ExplorerTokens.spaceMD) {
            HStack(spacing: ExplorerTokens.spaceSM) {
                Image(systemName: "magnifyingglass")
                    .foregroundStyle(store.accentColor)
                TextField(
                    "Search files and folders…",
                    text: Binding(
                        get: { store.searchQuery },
                        set: { store.performSearch($0) }
                    )
                )
                .textFieldStyle(.plain)
                .font(.system(size: 15))
                if !store.searchQuery.isEmpty {
                    Button {
                        store.clearSearch()
                    } label: {
                        Image(systemName: "xmark.circle.fill")
                            .foregroundStyle(ExplorerTokens.textSecondary(for: colorScheme))
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel("Clear search")
                }
            }
            .padding(.horizontal, ExplorerTokens.spaceMD)
            .padding(.vertical, 8)
            .background(
                RoundedRectangle(cornerRadius: ExplorerTokens.controlRadius, style: .continuous)
                    .fill(ExplorerTokens.surface(for: colorScheme))
            )
            .overlay(
                RoundedRectangle(cornerRadius: ExplorerTokens.controlRadius, style: .continuous)
                    .strokeBorder(store.accentColor.opacity(0.45), lineWidth: 1)
            )

            HStack(spacing: ExplorerTokens.spaceSM) {
                typeFilterMenu
                dateFilterMenu
                sizeFilterMenu

                if store.searchTypeFilter != .all || store.searchDateFilter != .anyTime || store.searchSizeFilter != .any {
                    Button("Reset") {
                        store.searchTypeFilter = .all
                        store.searchDateFilter = .anyTime
                        store.searchSizeFilter = .any
                    }
                    .font(.caption.weight(.medium))
                    .buttonStyle(.plain)
                    .foregroundStyle(store.accentColor)
                }

                Spacer()

                Button("Close Search") {
                    store.clearSearch()
                }
                .font(.caption.weight(.medium))
                .buttonStyle(.bordered)
                .controlSize(.small)
            }
        }
        .padding(.horizontal, ExplorerTokens.spaceXL)
        .padding(.vertical, ExplorerTokens.spaceMD)
        .background(ExplorerTokens.background(for: colorScheme))
    }

    private var typeFilterMenu: some View {
        Menu {
            ForEach(SearchTypeFilter.allCases) { filter in
                Button {
                    store.searchTypeFilter = filter
                } label: {
                    HStack {
                        Text(filter.displayName)
                        if store.searchTypeFilter == filter {
                            Image(systemName: "checkmark")
                        }
                    }
                }
            }
        } label: {
            filterPillLabel(
                store.searchTypeFilter.displayName,
                isActive: store.searchTypeFilter != .all
            )
        }
        .searchBorderlessMenu()
        .accessibilityLabel("Filter by file type: \(store.searchTypeFilter.displayName)")
    }

    private var dateFilterMenu: some View {
        Menu {
            ForEach(SearchDateFilter.allCases) { filter in
                Button {
                    store.searchDateFilter = filter
                } label: {
                    HStack {
                        Text(filter.displayName)
                        if store.searchDateFilter == filter {
                            Image(systemName: "checkmark")
                        }
                    }
                }
            }
        } label: {
            filterPillLabel(
                store.searchDateFilter == .anyTime ? "Any Date" : store.searchDateFilter.displayName,
                isActive: store.searchDateFilter != .anyTime,
                mutedPlaceholder: store.searchDateFilter == .anyTime
            )
        }
        .searchBorderlessMenu()
        .accessibilityLabel("Filter by modified date: \(store.searchDateFilter.displayName)")
    }

    private var sizeFilterMenu: some View {
        Menu {
            ForEach(SearchSizeFilter.allCases) { filter in
                Button {
                    store.searchSizeFilter = filter
                } label: {
                    HStack {
                        Text(filter.displayName)
                        if store.searchSizeFilter == filter {
                            Image(systemName: "checkmark")
                        }
                    }
                }
            }
        } label: {
            filterPillLabel(
                store.searchSizeFilter.displayName,
                isActive: store.searchSizeFilter != .any
            )
        }
        .searchBorderlessMenu()
        .accessibilityLabel("Filter by file size: \(store.searchSizeFilter.displayName)")
    }

    private func filterPillLabel(_ title: String, isActive: Bool, mutedPlaceholder: Bool = false) -> some View {
        HStack(spacing: 4) {
            Text(mutedPlaceholder ? "Any Time" : title)
                .font(.system(size: 12, weight: .medium, design: .rounded))
            Image(systemName: "chevron.down")
                .font(.system(size: 9, weight: .semibold))
        }
        .foregroundStyle(isActive ? store.accentColor : ExplorerTokens.textPrimary(for: colorScheme))
        .padding(.horizontal, 10)
        .padding(.vertical, 5)
        .background(
            Capsule().fill(
                isActive
                    ? ExplorerTokens.accentSoft(for: store.accentColor, colorScheme: colorScheme)
                    : ExplorerTokens.surface(for: colorScheme)
            )
        )
        .overlay(
            Capsule().strokeBorder(
                isActive ? store.accentColor.opacity(0.45) : ExplorerTokens.divider(for: colorScheme),
                lineWidth: 1
            )
        )
    }

    // MARK: - Best Match
    private var bestMatchSection: some View {
        VStack(alignment: .leading, spacing: ExplorerTokens.spaceSM) {
            Text("Best Match")
                .font(.system(size: 15, weight: .semibold))
                .foregroundStyle(ExplorerTokens.textPrimary(for: colorScheme))

            VStack(spacing: 0) {
                ForEach(Array(bestMatches.enumerated()), id: \.element.id) { index, entry in
                    let isTop = index == 0
                    resultRow(entry, isHighlighted: isTop)
                    if index < bestMatches.count - 1 {
                        Divider()
                            .overlay(ExplorerTokens.divider(for: colorScheme))
                            .padding(.leading, 52)
                    }
                }
            }
            .background(
                RoundedRectangle(cornerRadius: ExplorerTokens.cardRadius, style: .continuous)
                    .fill(ExplorerTokens.surface(for: colorScheme))
            )
            .overlay(
                RoundedRectangle(cornerRadius: ExplorerTokens.cardRadius, style: .continuous)
                    .strokeBorder(store.accentColor.opacity(0.32), lineWidth: 1)
            )
            .clipShape(RoundedRectangle(cornerRadius: ExplorerTokens.cardRadius, style: .continuous))
        }
    }

    // MARK: - Other Results
    private var otherResultsSection: some View {
        VStack(alignment: .leading, spacing: ExplorerTokens.spaceSM) {
            Text("Other Results")
                .font(.system(size: 15, weight: .semibold))
                .foregroundStyle(ExplorerTokens.textPrimary(for: colorScheme))

            VStack(spacing: 0) {
                ForEach(Array(otherResults.enumerated()), id: \.element.id) { index, entry in
                    resultRow(entry, isHighlighted: false)
                    if index < otherResults.count - 1 {
                        Divider()
                            .overlay(ExplorerTokens.divider(for: colorScheme))
                            .padding(.leading, 52)
                    }
                }
            }
            .background(
                RoundedRectangle(cornerRadius: ExplorerTokens.cardRadius, style: .continuous)
                    .fill(ExplorerTokens.surface(for: colorScheme))
            )
            .overlay(
                RoundedRectangle(cornerRadius: ExplorerTokens.cardRadius, style: .continuous)
                    .strokeBorder(ExplorerTokens.divider(for: colorScheme), lineWidth: 1)
            )
            .clipShape(RoundedRectangle(cornerRadius: ExplorerTokens.cardRadius, style: .continuous))
        }
    }

    private func resultRow(_ entry: SearchResultEntry, isHighlighted: Bool) -> some View {
        Button {
            store.openItem(entry.item)
        } label: {
            HStack(spacing: ExplorerTokens.spaceMD) {
                FileTypeBadgeIcon(item: entry.item, size: 22)

                VStack(alignment: .leading, spacing: 2) {
                    Text(entry.item.displayName)
                        .font(.system(size: 14, weight: isHighlighted ? .semibold : .medium))
                        .foregroundStyle(ExplorerTokens.textPrimary(for: colorScheme))
                        .lineLimit(1)
                        .truncationMode(.middle)
                    HStack(spacing: 4) {
                        Text(entry.locationBreadcrumb)
                            .lineLimit(1)
                            .truncationMode(.head)
                        if let mod = entry.item.modifiedAt {
                            Text("·")
                            Text("Modified \(ExplorerFormatting.relativeDate(mod))")
                        }
                    }
                    .font(.system(size: 12))
                    .foregroundStyle(ExplorerTokens.textSecondary(for: colorScheme))
                }
                .frame(maxWidth: .infinity, alignment: .leading)

                if entry.item.isDirectoryLike {
                    Image(systemName: "chevron.right")
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(store.accentColor)
                } else {
                    Text(ExplorerFormatting.byteCount(entry.item.sizeBytes))
                        .font(.system(size: 12, design: .monospaced).monospacedDigit())
                        .foregroundStyle(ExplorerTokens.textSecondary(for: colorScheme))
                }
            }
            .padding(.horizontal, ExplorerTokens.spaceLG)
            .padding(.vertical, 10)
            .background(
                isHighlighted
                    ? ExplorerTokens.accentSoft(for: store.accentColor, colorScheme: colorScheme)
                    : Color.clear
            )
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .contextMenu {
            Button("Open") { store.openItem(entry.item) }
            Button("Reveal Containing Folder") {
                store.navigate(to: entry.item.url.deletingLastPathComponent())
            }
            Divider()
            Button("Quick Look") { store.quickLookURL = entry.item.url }
            Button("Copy Path") {
                store.setSelection([entry.item.url])
                store.copyPathOfSelected()
            }
        }
    }

    // MARK: - Empty & Footer
    private var emptySearchState: some View {
        VStack(spacing: ExplorerTokens.spaceMD) {
            Image(systemName: "magnifyingglass")
                .font(.system(size: 34))
                .foregroundStyle(ExplorerTokens.textSecondary(for: colorScheme).opacity(0.6))
            Text("No results for \"\(store.searchQuery)\"")
                .font(.headline)
                .foregroundStyle(ExplorerTokens.textPrimary(for: colorScheme))
            Text("Try clearing filters or searching from your Home folder.")
                .font(.callout)
                .foregroundStyle(ExplorerTokens.textSecondary(for: colorScheme))
            Button("Clear Search") {
                store.clearSearch()
            }
            .buttonStyle(.bordered)
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 48)
    }

    private var footerBar: some View {
        HStack {
            Text("\(filteredResults.count) item\(filteredResults.count == 1 ? "" : "s") found")
                .font(.system(size: 12).monospacedDigit())
                .foregroundStyle(ExplorerTokens.textSecondary(for: colorScheme))
            Spacer()
            if !store.searchResults.isEmpty && filteredResults.count != store.searchResults.count {
                Text("\(store.searchResults.count - filteredResults.count) filtered out")
                    .font(.caption)
                    .foregroundStyle(ExplorerTokens.textSecondary(for: colorScheme))
            }
        }
        .padding(.horizontal, ExplorerTokens.spaceXL)
        .padding(.vertical, ExplorerTokens.spaceSM)
        .background(ExplorerTokens.surface(for: colorScheme))
    }
}

private extension View {
    @ViewBuilder
    func searchBorderlessMenu() -> some View {
        #if os(macOS)
        self.menuStyle(.borderlessButton)
        #else
        self
        #endif
    }
}
#endif
