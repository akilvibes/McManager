// SPDX-License-Identifier: MIT
#if canImport(SwiftUI)
import McFilesCore
import SwiftUI

/// Dual-pane container hosting Home Dashboard, Search Results, or active primary/secondary panes.
public struct ExplorerSplitContainerView: View {
    @Bindable var store: ExplorerStore

    public init(store: ExplorerStore) {
        self.store = store
    }

    public var body: some View {
        if store.isSearchMode {
            SearchResultsView(store: store)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
        } else if store.isDualPaneEnabled {
            #if os(macOS)
            HSplitView {
                paneContainer(slot: .primary)
                    .frame(minWidth: 280, maxWidth: .infinity, maxHeight: .infinity)
                paneContainer(slot: .secondary)
                    .frame(minWidth: 280, maxWidth: .infinity, maxHeight: .infinity)
            }
            #else
            HStack(spacing: 0) {
                paneContainer(slot: .primary)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                Divider()
                paneContainer(slot: .secondary)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            }
            #endif
        } else {
            paneContainer(slot: .primary)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
    }

    @ViewBuilder
    private func paneContainer(slot: PaneSlot) -> some View {
        let isFocused = !store.isDualPaneEnabled || store.focusedPaneSlot == slot
        let pane = store.pane(for: slot)
        VStack(spacing: 0) {
            if store.isDualPaneEnabled {
                dualPaneHeader(slot: slot, isFocused: isFocused)
                OmnibarView(store: store, slot: slot, showsFilterField: true)
                Divider()
            }

            if pane.isHome {
                HomeDashboardView(store: store)
            } else {
                FileBrowserPaneView(store: store, slot: slot)
            }
        }
        .overlay(alignment: .top) {
            if store.isDualPaneEnabled && isFocused {
                Rectangle()
                    .fill(store.accentColor)
                    .frame(height: 2)
            }
        }
        .contentShape(Rectangle())
        .simultaneousGesture(
            TapGesture().onEnded {
                if store.focusedPaneSlot != slot {
                    store.focusedPaneSlot = slot
                }
            }
        )
    }

    private func dualPaneHeader(slot: PaneSlot, isFocused: Bool) -> some View {
        let pane = store.pane(for: slot)
        return HStack(spacing: 6) {
            Image(systemName: slot == .primary ? "1.circle.fill" : "2.circle.fill")
                .font(.caption)
                .foregroundStyle(isFocused ? store.accentColor : .secondary)
            Text(pane.title)
                .font(.caption.weight(.semibold))
                .foregroundStyle(isFocused ? .primary : .secondary)
                .lineLimit(1)
            Spacer()
            if slot == .secondary {
                Button {
                    store.toggleDualPane()
                } label: {
                    Image(systemName: "xmark")
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                }
                .buttonStyle(.plain)
                .accessibilityLabel("Close secondary pane")
            }
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 5)
        .background(isFocused ? store.accentColor.opacity(0.08) : Color.primary.opacity(0.03))
    }
}

/// Renders one directory pane in Details (default), Grid, List, or Compact view mode.
public struct FileBrowserPaneView: View {
    @Bindable var store: ExplorerStore
    public let slot: PaneSlot

    @Environment(\.colorScheme) private var colorScheme
    @State private var renamingItemID: URL?
    @State private var renameDraft = ""
    @FocusState private var renameFieldFocused: Bool

    public init(store: ExplorerStore, slot: PaneSlot = .primary) {
        self.store = store
        self.slot = slot
    }

    private var pane: PaneState {
        store.pane(for: slot)
    }

    private var items: [FileItem] {
        store.filteredItems(for: pane)
    }

    private var isFocusedSlot: Bool {
        !store.isDualPaneEnabled || store.focusedPaneSlot == slot
    }

    private var rowHeight: CGFloat {
        store.isCompactRowDensity ? ExplorerTokens.compactRowHeight : ExplorerTokens.comfortableRowHeight
    }

    public var body: some View {
        VStack(spacing: 0) {
            if store.isTrashFolder(pane.currentURL) {
                TrashActionBar(
                    itemCount: items.count,
                    selectedCount: pane.selectedIDs.count,
                    totalBytes: items.reduce(0) { $0 + $1.sizeBytes },
                    onRestoreSelected: {
                        store.showToast("Use Undo (⌘Z) or drag items out of Trash to restore")
                    },
                    onEmptyTrash: {
                        store.selectAll(in: slot)
                        store.showPermanentDeleteConfirmation = true
                    }
                )
                Divider()
                    .overlay(ExplorerTokens.divider(for: colorScheme))
            }

            Group {
                if let errorMessage = pane.errorMessage {
                    errorStateView(message: errorMessage)
                } else if pane.isLoading && pane.items.isEmpty {
                    VStack(spacing: 10) {
                        ProgressView()
                        Text("Loading \(pane.title)…")
                            .font(.callout)
                            .foregroundStyle(ExplorerTokens.textSecondary(for: colorScheme))
                    }
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                } else if items.isEmpty {
                    emptyStateView
                } else {
                    switch store.viewMode {
                    case .details:
                        detailsView
                    case .grid:
                        gridView
                    case .list:
                        listView
                    case .compact:
                        compactView
                    case .columns:
                        columnsView
                    case .gallery:
                        GalleryView(store: store, slot: slot) {
                            store.toggleQuickLook()
                        }
                    }
                }
            }
        }
        .background(ExplorerTokens.surface(for: colorScheme))
        .dropDestination(for: URL.self) { droppedURLs, _ in
            store.handleDrop(urls: droppedURLs, to: pane.currentURL)
        }
        .onChange(of: store.renameRequestToken) { _, _ in
            guard isFocusedSlot,
                  store.selectedItems.count == 1,
                  let target = store.selectedItems.first else { return }
            beginRename(target)
        }
    }

    // MARK: - Details View (Native AppKit NSTableView on macOS when ungrouped, FileGrouper SwiftUI fallback)
    @ViewBuilder
    private var detailsView: some View {
        if store.groupingMode == .none, let renderer = store.nativeDetailsRenderer {
            renderer(slot, store)
        } else {
            VStack(spacing: 0) {
                detailsHeaderRow
                Divider()
                    .overlay(ExplorerTokens.divider(for: colorScheme))
                ScrollView {
                    LazyVStack(spacing: 0) {
                        if store.groupingMode == .none {
                            ForEach(items) { item in
                                detailsRow(for: item)
                                Divider()
                                    .overlay(ExplorerTokens.divider(for: colorScheme).opacity(0.55))
                                    .padding(.leading, 40)
                            }
                        } else {
                            let sections = FileGrouper.group(items, by: store.groupingMode)
                            ForEach(sections) { section in
                                HStack {
                                    Text(section.title)
                                        .font(.caption.weight(.semibold))
                                        .foregroundStyle(ExplorerTokens.textSecondary(for: colorScheme))
                                    Spacer()
                                    Text("\(section.items.count)")
                                        .font(.caption2.monospacedDigit())
                                        .foregroundStyle(ExplorerTokens.textSecondary(for: colorScheme))
                                }
                                .padding(.horizontal, ExplorerTokens.spaceMD)
                                .padding(.vertical, 5)
                                .background(ExplorerTokens.background(for: colorScheme).opacity(0.7))

                                ForEach(section.items) { item in
                                    detailsRow(for: item)
                                    Divider()
                                        .overlay(ExplorerTokens.divider(for: colorScheme).opacity(0.55))
                                        .padding(.leading, 40)
                                }
                            }
                        }
                    }
                }
            }
        }
    }

    private var detailsHeaderRow: some View {
        HStack(spacing: ExplorerTokens.spaceSM) {
            sortHeaderButton(title: "Name", field: .name)
                .frame(maxWidth: .infinity, alignment: .leading)
            sortHeaderButton(title: "Date modified", field: .modifiedAt)
                .frame(width: 142, alignment: .leading)
            sortHeaderButton(title: "Type", field: .typeDescription)
                .frame(width: 112, alignment: .leading)
            sortHeaderButton(title: "Size", field: .sizeBytes)
                .frame(width: 82, alignment: .trailing)
            Text("Tags")
                .frame(width: 96, alignment: .leading)
        }
        .font(.system(size: 11, weight: .semibold))
        .foregroundStyle(ExplorerTokens.textSecondary(for: colorScheme))
        .padding(.horizontal, ExplorerTokens.spaceMD)
        .frame(height: 28)
        .background(ExplorerTokens.background(for: colorScheme))
    }

    private func sortHeaderButton(title: String, field: SortField) -> some View {
        let sort = pane.sortDescriptor
        return Button {
            store.toggleSort(field: field, in: slot)
        } label: {
            HStack(spacing: 3) {
                Text(title)
                if sort.field == field {
                    Image(systemName: sort.direction == .ascending ? "chevron.up" : "chevron.down")
                        .font(.system(size: 8, weight: .bold))
                }
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel("Sort by \(title)")
    }

    private func detailsRow(for item: FileItem) -> some View {
        let isSelected = pane.selectedIDs.contains(item.id)
        return HStack(spacing: ExplorerTokens.spaceSM) {
            HStack(spacing: ExplorerTokens.spaceSM) {
                if store.showItemCheckboxes {
                    Button {
                        var current = pane.selectedIDs
                        if isSelected {
                            current.remove(item.id)
                        } else {
                            current.insert(item.id)
                        }
                        store.setSelection(current, in: slot)
                    } label: {
                        Image(systemName: isSelected ? "checkmark.square.fill" : "square")
                            .font(.system(size: 13))
                            .foregroundStyle(isSelected ? store.accentColor : ExplorerTokens.textSecondary(for: colorScheme))
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel(isSelected ? "Deselect \(item.displayName)" : "Select \(item.displayName)")
                }
                FileTypeBadgeIcon(item: item, size: store.isCompactRowDensity ? 17 : 20)
                itemNameOrEditor(for: item)
                    .font(.system(size: store.isCompactRowDensity ? 13 : 14))
                    .foregroundStyle(ExplorerTokens.textPrimary(for: colorScheme))
                if item.isReadOnly {
                    Image(systemName: "lock.fill")
                        .font(.system(size: 10))
                        .foregroundStyle(ExplorerTokens.textSecondary(for: colorScheme))
                        .accessibilityLabel("Read-only")
                }
                if item.isCutGhost {
                    Text("Cut")
                        .font(.system(size: 9, weight: .semibold, design: .rounded))
                        .padding(.horizontal, 5)
                        .padding(.vertical, 1)
                        .background(ExplorerTokens.warning.opacity(0.18))
                        .foregroundStyle(ExplorerTokens.warning)
                        .clipShape(Capsule())
                }
                Spacer(minLength: 0)
            }
            .frame(maxWidth: .infinity, alignment: .leading)

            Text(ExplorerFormatting.shortDate(item.modifiedAt))
                .font(.system(size: 12))
                .foregroundStyle(ExplorerTokens.textSecondary(for: colorScheme))
                .lineLimit(1)
                .frame(width: 142, alignment: .leading)

            Text(item.typeDescription.isEmpty ? (item.isDirectoryLike ? "Folder" : "File") : item.typeDescription)
                .font(.system(size: 12))
                .foregroundStyle(ExplorerTokens.textSecondary(for: colorScheme))
                .lineLimit(1)
                .frame(width: 112, alignment: .leading)

            Text(item.isDirectoryLike ? "—" : ExplorerFormatting.byteCount(item.sizeBytes))
                .font(.system(size: 12, design: .monospaced).monospacedDigit())
                .foregroundStyle(ExplorerTokens.textSecondary(for: colorScheme))
                .lineLimit(1)
                .frame(width: 82, alignment: .trailing)

            tagPillCell(for: item)
                .frame(width: 96, alignment: .leading)
        }
        .padding(.horizontal, ExplorerTokens.spaceMD)
        .frame(height: rowHeight)
        .background(
            isSelected
                ? ExplorerTokens.accentSoft(for: store.accentColor, colorScheme: colorScheme)
                : Color.clear
        )
        .opacity(itemOpacity(for: item))
        .contentShape(Rectangle())
        .onTapGesture(count: 2) {
            store.focusedPaneSlot = slot
            store.openItem(item, in: slot)
        }
        .onTapGesture(count: 1) {
            handleSingleTap(item: item)
        }
        .contextMenu {
            itemContextMenu(for: item)
        }
        .draggable(item.url)
        .dropDestination(for: URL.self) { droppedURLs, _ in
            guard item.isDirectoryLike else { return false }
            return store.handleDrop(urls: droppedURLs, to: item.url)
        }
        .accessibilityAddTraits(isSelected ? .isSelected : [])
    }

    @ViewBuilder
    private func tagPillCell(for item: FileItem) -> some View {
        if let firstTag = item.tags.first {
            let color = ExplorerTagOption.color(forTagName: firstTag)
            HStack(spacing: 4) {
                Circle()
                    .fill(color)
                    .frame(width: 6, height: 6)
                Text(firstTag)
                    .font(.system(size: 10, weight: .medium, design: .rounded))
                    .foregroundStyle(ExplorerTokens.textPrimary(for: colorScheme))
                    .lineLimit(1)
                if item.tags.count > 1 {
                    Text("+\(item.tags.count - 1)")
                        .font(.system(size: 9, design: .monospaced))
                        .foregroundStyle(ExplorerTokens.textSecondary(for: colorScheme))
                }
            }
            .padding(.horizontal, 6)
            .padding(.vertical, 2)
            .background(Capsule().fill(color.opacity(0.14)))
        } else {
            EmptyView()
        }
    }

    // MARK: - Grid View (Rounded thumbnails + selection ring & checkmark)
    private var gridView: some View {
        let columns = [GridItem(.adaptive(minimum: 128, maximum: 164), spacing: 14)]
        return ScrollView {
            LazyVGrid(columns: columns, spacing: 16) {
                ForEach(items) { item in
                    gridTile(for: item)
                }
            }
            .padding(ExplorerTokens.spaceLG)
        }
        .background(ExplorerTokens.background(for: colorScheme))
    }

    private func gridTile(for item: FileItem) -> some View {
        let isSelected = pane.selectedIDs.contains(item.id)
        return VStack(spacing: ExplorerTokens.spaceSM) {
            ZStack(alignment: .topTrailing) {
                RoundedRectangle(cornerRadius: ExplorerTokens.controlRadius, style: .continuous)
                    .fill(ExplorerTokens.surface(for: colorScheme))
                    .frame(height: 86)
                    .overlay {
                        if ExplorerImageLoader.isImage(item: item) {
                            AsyncThumbnailView(url: item.url, maxPixelDimension: 260)
                                .frame(maxWidth: .infinity, maxHeight: .infinity)
                                .clipped()
                                .clipShape(RoundedRectangle(cornerRadius: ExplorerTokens.controlRadius, style: .continuous))
                        } else {
                            FileTypeBadgeIcon(item: item, size: 38)
                        }
                    }

                if isSelected {
                    Image(systemName: "checkmark.circle.fill")
                        .font(.system(size: 16))
                        .foregroundStyle(.white, store.accentColor)
                        .padding(5)
                }
            }

            itemNameOrEditor(for: item, multiline: true)
                .font(.system(size: 12, weight: isSelected ? .semibold : .regular))
                .foregroundStyle(isSelected ? .white : ExplorerTokens.textPrimary(for: colorScheme))
                .multilineTextAlignment(.center)
                .lineLimit(2)
                .padding(.horizontal, 6)
                .padding(.vertical, 2)
                .background(
                    RoundedRectangle(cornerRadius: 5, style: .continuous)
                        .fill(isSelected ? store.accentColor : Color.clear)
                )
        }
        .padding(8)
        .frame(maxWidth: .infinity, minHeight: 132, alignment: .top)
        .background(
            RoundedRectangle(cornerRadius: ExplorerTokens.cardRadius, style: .continuous)
                .fill(isSelected ? ExplorerTokens.accentSoft(for: store.accentColor, colorScheme: colorScheme) : Color.clear)
        )
        .overlay(
            RoundedRectangle(cornerRadius: ExplorerTokens.cardRadius, style: .continuous)
                .strokeBorder(isSelected ? store.accentColor : ExplorerTokens.divider(for: colorScheme).opacity(0.6), lineWidth: isSelected ? 2 : 1)
        )
        .opacity(itemOpacity(for: item))
        .contentShape(Rectangle())
        .onTapGesture(count: 2) {
            store.focusedPaneSlot = slot
            store.openItem(item, in: slot)
        }
        .onTapGesture(count: 1) {
            handleSingleTap(item: item)
        }
        .contextMenu {
            itemContextMenu(for: item)
        }
        .accessibilityAddTraits(isSelected ? .isSelected : [])
    }

    // MARK: - List View
    private var listView: some View {
        ScrollView {
            LazyVStack(spacing: 2) {
                ForEach(items) { item in
                    let isSelected = pane.selectedIDs.contains(item.id)
                    HStack(spacing: 10) {
                        FileTypeBadgeIcon(item: item, size: 22)
                        VStack(alignment: .leading, spacing: 2) {
                            itemNameOrEditor(for: item)
                                .font(.system(size: 14, weight: .medium))
                                .foregroundStyle(ExplorerTokens.textPrimary(for: colorScheme))
                            HStack(spacing: 6) {
                                Text(item.isDirectoryLike ? "Folder" : ExplorerFormatting.byteCount(item.sizeBytes))
                                if let modified = item.modifiedAt {
                                    Text("·")
                                    Text(ExplorerFormatting.shortDate(modified))
                                }
                            }
                            .font(.system(size: 12))
                            .foregroundStyle(ExplorerTokens.textSecondary(for: colorScheme))
                        }
                        Spacer()
                        tagPillCell(for: item)
                        if item.isDirectoryLike {
                            Image(systemName: "chevron.right")
                                .font(.caption2)
                                .foregroundStyle(ExplorerTokens.textSecondary(for: colorScheme))
                        }
                    }
                    .padding(.horizontal, ExplorerTokens.spaceMD)
                    .padding(.vertical, 7)
                    .background(
                        RoundedRectangle(cornerRadius: ExplorerTokens.controlRadius, style: .continuous)
                            .fill(isSelected ? ExplorerTokens.accentSoft(for: store.accentColor, colorScheme: colorScheme) : Color.clear)
                    )
                    .opacity(itemOpacity(for: item))
                    .contentShape(Rectangle())
                    .onTapGesture(count: 2) {
                        store.focusedPaneSlot = slot
                        store.openItem(item, in: slot)
                    }
                    .onTapGesture(count: 1) {
                        handleSingleTap(item: item)
                    }
                    .contextMenu {
                        itemContextMenu(for: item)
                    }
                    .draggable(item.url)
                    .dropDestination(for: URL.self) { droppedURLs, _ in
                        guard item.isDirectoryLike else { return false }
                        return store.handleDrop(urls: droppedURLs, to: item.url)
                    }
                }
            }
            .padding(ExplorerTokens.spaceSM)
        }
    }

    // MARK: - Compact View
    private var compactView: some View {
        let columns = [GridItem(.adaptive(minimum: 190, maximum: 260), spacing: 6)]
        return ScrollView {
            LazyVGrid(columns: columns, spacing: 2) {
                ForEach(items) { item in
                    let isSelected = pane.selectedIDs.contains(item.id)
                    HStack(spacing: 6) {
                        FileTypeBadgeIcon(item: item, size: 14)
                        itemNameOrEditor(for: item)
                            .font(.system(size: 13))
                            .foregroundStyle(ExplorerTokens.textPrimary(for: colorScheme))
                            .lineLimit(1)
                        Spacer(minLength: 0)
                    }
                    .padding(.horizontal, 8)
                    .frame(height: ExplorerTokens.compactRowHeight - 4)
                    .background(
                        RoundedRectangle(cornerRadius: 6, style: .continuous)
                            .fill(isSelected ? ExplorerTokens.accentSoft(for: store.accentColor, colorScheme: colorScheme) : Color.clear)
                    )
                    .opacity(itemOpacity(for: item))
                    .contentShape(Rectangle())
                    .onTapGesture(count: 2) {
                        store.focusedPaneSlot = slot
                        store.openItem(item, in: slot)
                    }
                    .onTapGesture(count: 1) {
                        handleSingleTap(item: item)
                    }
                    .contextMenu {
                        itemContextMenu(for: item)
                    }
                    .draggable(item.url)
                    .dropDestination(for: URL.self) { droppedURLs, _ in
                        guard item.isDirectoryLike else { return false }
                        return store.handleDrop(urls: droppedURLs, to: item.url)
                    }
                }
            }
            .padding(ExplorerTokens.spaceSM)
        }
    }

    // MARK: - Columns View (Miller Columns: Parent -> Current -> Selected Folder Preview)
    private var columnsView: some View {
        let parentURL = pane.currentURL.deletingLastPathComponent()
        let selectedFolder = items.first { pane.selectedIDs.contains($0.id) && $0.isDirectoryLike }
        return ScrollView(.horizontal, showsIndicators: true) {
            HStack(spacing: 0) {
                if parentURL.standardizedFileURL != pane.currentURL.standardizedFileURL {
                    millerBreadcrumbColumn(title: PaneState.displayTitle(for: parentURL), url: parentURL, isCurrent: false)
                    Divider().overlay(ExplorerTokens.divider(for: colorScheme))
                }

                VStack(alignment: .leading, spacing: 0) {
                    Text(pane.title)
                        .font(.system(size: 11, weight: .semibold))
                        .foregroundStyle(ExplorerTokens.textSecondary(for: colorScheme))
                        .padding(.horizontal, 12)
                        .padding(.vertical, 6)
                    Divider().overlay(ExplorerTokens.divider(for: colorScheme))
                    ScrollView {
                        LazyVStack(spacing: 1) {
                            ForEach(items) { item in
                                let isSelected = pane.selectedIDs.contains(item.id)
                                HStack(spacing: 8) {
                                    FileTypeBadgeIcon(item: item, size: 16)
                                    Text(item.displayName)
                                        .font(.system(size: 13))
                                        .foregroundStyle(isSelected ? .white : ExplorerTokens.textPrimary(for: colorScheme))
                                        .lineLimit(1)
                                    Spacer(minLength: 4)
                                    if item.isDirectoryLike {
                                        Image(systemName: "chevron.right")
                                            .font(.caption2)
                                            .foregroundStyle(isSelected ? .white.opacity(0.85) : ExplorerTokens.textSecondary(for: colorScheme))
                                    }
                                }
                                .padding(.horizontal, 10)
                                .padding(.vertical, 5)
                                .background(
                                    RoundedRectangle(cornerRadius: 6, style: .continuous)
                                        .fill(isSelected ? store.accentColor : Color.clear)
                                )
                                .opacity(itemOpacity(for: item))
                                .contentShape(Rectangle())
                                .onTapGesture(count: 2) {
                                    store.focusedPaneSlot = slot
                                    store.openItem(item, in: slot)
                                }
                                .onTapGesture(count: 1) {
                                    handleSingleTap(item: item)
                                }
                                .contextMenu {
                                    itemContextMenu(for: item)
                                }
                                .draggable(item.url)
                                .dropDestination(for: URL.self) { droppedURLs, _ in
                                    guard item.isDirectoryLike else { return false }
                                    return store.handleDrop(urls: droppedURLs, to: item.url)
                                }
                            }
                        }
                        .padding(6)
                    }
                }
                .frame(width: 240)
                .background(ExplorerTokens.surface(for: colorScheme))

                if let selectedFolder {
                    Divider().overlay(ExplorerTokens.divider(for: colorScheme))
                    millerBreadcrumbColumn(title: selectedFolder.displayName, url: selectedFolder.url, isCurrent: false)
                }
            }
            .frame(maxHeight: .infinity, alignment: .leading)
        }
        .background(ExplorerTokens.background(for: colorScheme))
    }

    private func millerBreadcrumbColumn(title: String, url: URL, isCurrent: Bool) -> some View {
        let previewEntries = ((try? FileManager.default.contentsOfDirectory(
            at: url,
            includingPropertiesForKeys: [.isDirectoryKey],
            options: store.showHiddenFiles ? [] : [.skipsHiddenFiles]
        )) ?? []).sorted { $0.lastPathComponent.localizedStandardCompare($1.lastPathComponent) == .orderedAscending }.prefix(80)

        return VStack(alignment: .leading, spacing: 0) {
            HStack {
                Text(title)
                    .font(.system(size: 11, weight: .semibold))
                    .foregroundStyle(ExplorerTokens.textSecondary(for: colorScheme))
                    .lineLimit(1)
                Spacer()
                if !isCurrent {
                    Button("Open") {
                        store.navigate(to: url, in: slot)
                    }
                    .font(.caption2.weight(.medium))
                    .buttonStyle(.plain)
                    .foregroundStyle(store.accentColor)
                }
            }
            .padding(.horizontal, 12)
            .padding(.vertical, 6)
            Divider().overlay(ExplorerTokens.divider(for: colorScheme))
            ScrollView {
                LazyVStack(spacing: 1) {
                    ForEach(Array(previewEntries), id: \.self) { entryURL in
                        let isDir = (try? entryURL.resourceValues(forKeys: [.isDirectoryKey]).isDirectory) ?? false
                        Button {
                            if isDir {
                                store.navigate(to: entryURL, in: slot)
                            }
                        } label: {
                            HStack(spacing: 8) {
                                Image(systemName: isDir ? "folder.fill" : "doc")
                                    .font(.system(size: 13))
                                    .foregroundStyle(isDir ? store.accentColor : ExplorerTokens.textSecondary(for: colorScheme))
                                Text(entryURL.lastPathComponent)
                                    .font(.system(size: 13))
                                    .foregroundStyle(ExplorerTokens.textPrimary(for: colorScheme))
                                    .lineLimit(1)
                                Spacer(minLength: 4)
                                if isDir {
                                    Image(systemName: "chevron.right")
                                        .font(.caption2)
                                        .foregroundStyle(ExplorerTokens.textSecondary(for: colorScheme))
                                }
                            }
                            .padding(.horizontal, 10)
                            .padding(.vertical, 5)
                            .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                        .dropDestination(for: URL.self) { droppedURLs, _ in
                            guard isDir else { return false }
                            return store.handleDrop(urls: droppedURLs, to: entryURL)
                        }
                    }
                }
                .padding(6)
            }
        }
        .frame(width: 220)
        .background(ExplorerTokens.background(for: colorScheme))
    }

    // MARK: - Empty / Error States
    private var emptyStateView: some View {
        VStack(spacing: 10) {
            Image(systemName: pane.filterText.isEmpty && store.activeTagFilter == nil ? "folder" : "magnifyingglass")
                .font(.system(size: 36))
                .foregroundStyle(ExplorerTokens.textSecondary(for: colorScheme).opacity(0.55))
            Text(emptyTitle)
                .font(.headline)
                .foregroundStyle(ExplorerTokens.textSecondary(for: colorScheme))
            if let tag = store.activeTagFilter {
                Button("Clear Tag Filter (\(tag))") {
                    store.filterByTag(nil)
                }
                .buttonStyle(.bordered)
            } else if pane.filterText.isEmpty {
                Button("New Folder") {
                    store.showNewFolderDialog = true
                }
                .buttonStyle(.bordered)
            } else {
                Button("Clear Filter") {
                    store.setFilterText("", in: slot)
                }
                .buttonStyle(.bordered)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .padding()
    }

    private var emptyTitle: String {
        if let tag = store.activeTagFilter {
            return "No items tagged \"\(tag)\" here"
        }
        if !pane.filterText.isEmpty {
            return "No matches for \"\(pane.filterText)\""
        }
        return "This folder is empty"
    }

    private func errorStateView(message: String) -> some View {
        VStack(spacing: 12) {
            Image(systemName: "exclamationmark.triangle.fill")
                .font(.system(size: 36))
                .foregroundStyle(ExplorerTokens.warning)
            Text("Unable to Open Folder")
                .font(.headline)
            Text(message)
                .font(.callout)
                .foregroundStyle(ExplorerTokens.textSecondary(for: colorScheme))
                .multilineTextAlignment(.center)
                .frame(maxWidth: 380)
            HStack(spacing: 10) {
                Button("Retry") {
                    store.refresh(in: slot)
                }
                .buttonStyle(.borderedProminent)
                if let volume = store.volume(containing: pane.currentURL) {
                    Button("Open Drive Doctor") {
                        store.openDriveDoctor(for: volume)
                    }
                    .buttonStyle(.bordered)
                }
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .padding()
    }

    // MARK: - Shared Helpers
    @ViewBuilder
    private func itemNameOrEditor(for item: FileItem, multiline: Bool = false) -> some View {
        if renamingItemID == item.id {
            TextField("Name", text: $renameDraft)
                .textFieldStyle(.roundedBorder)
                .focused($renameFieldFocused)
                .onSubmit {
                    commitRename(for: item)
                }
                #if os(macOS)
                .onExitCommand {
                    renamingItemID = nil
                }
                #endif
        } else {
            Text(store.itemDisplayName(for: item))
                .lineLimit(multiline ? 2 : 1)
                .truncationMode(.middle)
        }
    }

    private func itemOpacity(for item: FileItem) -> Double {
        if item.isCutGhost { return 0.42 }
        if item.isHidden { return 0.65 }
        return 1.0
    }

    private func handleSingleTap(item: FileItem) {
        store.focusedPaneSlot = slot
        #if os(macOS)
        let flags = NSEvent.modifierFlags
        if flags.contains(.command) {
            var current = pane.selectedIDs
            if current.contains(item.id) {
                current.remove(item.id)
            } else {
                current.insert(item.id)
            }
            store.setSelection(current, in: slot)
            return
        }
        #endif
        store.setSelection([item.id], in: slot)
    }

    private func beginRename(_ item: FileItem) {
        renameDraft = item.name
        renamingItemID = item.id
        renameFieldFocused = true
    }

    private func commitRename(for item: FileItem) {
        let draft = renameDraft
        renamingItemID = nil
        store.rename(item: item, to: draft)
    }

    // Windows-11-style compact icon action section + clean labeled actions below
    @ViewBuilder
    private func itemContextMenu(for item: FileItem) -> some View {
        ControlGroup {
            Button {
                store.setSelection([item.id], in: slot)
                store.cutSelected()
            } label: {
                Label("Cut", systemImage: "scissors")
            }
            Button {
                store.setSelection([item.id], in: slot)
                store.copySelected()
            } label: {
                Label("Copy", systemImage: "doc.on.doc")
            }
            Button {
                store.setSelection([item.id], in: slot)
                beginRename(item)
            } label: {
                Label("Rename", systemImage: "pencil")
            }
            Button {
                store.setSelection([item.id], in: slot)
                store.shareSelected()
            } label: {
                Label("Share", systemImage: "square.and.arrow.up")
            }
            Button(role: .destructive) {
                store.setSelection([item.id], in: slot)
                store.moveSelectedToTrash()
            } label: {
                Label("Delete", systemImage: "trash")
            }
        }

        Divider()

        Button {
            store.openItem(item, in: slot)
        } label: {
            Label("Open", systemImage: "arrow.up.forward.app")
        }
        if let onOpenWith = store.onOpenWithApp, !item.isDirectoryLike {
            Button {
                onOpenWith(item.url)
            } label: {
                Label("Open With Default App…", systemImage: "app.badge")
            }
        }
        Button {
            store.setSelection([item.id], in: slot)
            store.toggleQuickLook()
        } label: {
            Label("Quick Look", systemImage: "eye")
        }
        if item.isDirectoryLike {
            Button {
                store.newTab(at: item.url)
            } label: {
                Label("Open in New Tab", systemImage: "plus.square.on.square")
            }
            Button {
                store.toggleBookmark(for: item.url)
            } label: {
                Label(
                    store.bookmarks.contains(item.url.standardizedFileURL) ? "Unpin from Quick Access" : "Pin to Quick Access",
                    systemImage: "pin"
                )
            }
        }
        Button {
            store.setSelection([item.id], in: slot)
            store.duplicateSelected()
        } label: {
            Label("Duplicate", systemImage: "plus.square.on.square")
        }
        Button {
            store.setSelection([item.id], in: slot)
            store.compressSelectedToZip()
        } label: {
            Label("Compress to ZIP", systemImage: "archivebox")
        }
        if item.fileExtension == "zip" {
            Button {
                store.setSelection([item.id], in: slot)
                store.extractSelectedArchive()
            } label: {
                Label("Extract ZIP Here…", systemImage: "archivebox.fill")
            }
        }

        Menu {
            ForEach(ExplorerTagOption.defaults) { tag in
                let hasTag = item.tags.contains { $0.caseInsensitiveCompare(tag.name) == .orderedSame }
                Button {
                    store.toggleTag(tag.name, on: item)
                } label: {
                    Label(tag.name, systemImage: hasTag ? "checkmark.circle.fill" : "circle.fill")
                }
            }
        } label: {
            Label("Add Tag", systemImage: "tag")
        }

        Divider()

        Button {
            store.setSelection([item.id], in: slot)
            store.copyPathOfSelected()
        } label: {
            Label("Copy Path", systemImage: "link")
        }
        Button {
            store.setSelection([item.id], in: slot)
            store.showProperties = true
        } label: {
            Label("Properties", systemImage: "info.circle")
        }
        if let onOpenInTerminal = store.onOpenInTerminal {
            Button {
                let targetDir = item.isDirectoryLike ? item.url : item.url.deletingLastPathComponent()
                onOpenInTerminal(targetDir)
            } label: {
                Label("Open in Terminal", systemImage: "terminal")
            }
        }
        if let onReveal = store.onRevealInFinder {
            Button {
                onReveal(item.url)
            } label: {
                Label("Reveal in Finder", systemImage: "magnifyingglass")
            }
        }
    }
}

/// Async thumbnail loader reading bytes off the main actor via `ExplorerImageLoader`.
private struct AsyncThumbnailView: View {
    let url: URL
    let maxPixelDimension: CGFloat
    var onDimensionsLoaded: ((String) -> Void)?

    @State private var image: Image?

    var body: some View {
        Group {
            if let image {
                image
                    .resizable()
                    .scaledToFill()
            } else {
                ZStack {
                    Color.primary.opacity(0.04)
                    Image(systemName: "photo")
                        .font(.title2)
                        .foregroundStyle(.secondary)
                }
            }
        }
        .task(id: url) {
            let result = await Task.detached(priority: .utility) { () -> (Data, String?)? in
                guard let data = ExplorerImageLoader.readImageData(at: url) else { return nil }
                let dims = ExplorerImageLoader.imageDimensionsString(from: data)
                return (data, dims)
            }.value
            if let result {
                image = ExplorerImageLoader.makeImage(from: result.0, maxPixelDimension: maxPixelDimension)
                if let dims = result.1 {
                    onDimensionsLoaded?(dims)
                }
            }
        }
    }
}

/// Right-hand Preview & Properties panel matching `ux_ref_2_details_transfer_preview.png`.
public struct PreviewPaneView: View {
    @Bindable var store: ExplorerStore
    @Environment(\.colorScheme) private var colorScheme
    @State private var loadedDimensions: String?

    public init(store: ExplorerStore) {
        self.store = store
    }

    public var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack {
                Text("Preview")
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundStyle(ExplorerTokens.textSecondary(for: colorScheme))
                Spacer()
                Button {
                    store.showPreviewPane = false
                } label: {
                    Image(systemName: "xmark")
                        .font(.caption2)
                        .foregroundStyle(ExplorerTokens.textSecondary(for: colorScheme))
                }
                .buttonStyle(.plain)
                .accessibilityLabel("Close preview pane")
            }
            .padding(.horizontal, ExplorerTokens.spaceMD)
            .padding(.vertical, 8)

            Divider()
                .overlay(ExplorerTokens.divider(for: colorScheme))

            if let item = store.selectedItems.first {
                ScrollView {
                    VStack(alignment: .leading, spacing: ExplorerTokens.spaceLG) {
                        // Thumbnail / Icon hero
                        VStack(spacing: ExplorerTokens.spaceMD) {
                            if ExplorerImageLoader.isImage(item: item) {
                                AsyncThumbnailView(
                                    url: item.url,
                                    maxPixelDimension: 480,
                                    onDimensionsLoaded: { loadedDimensions = $0 }
                                )
                                .frame(height: 168)
                                .frame(maxWidth: .infinity)
                                .clipShape(RoundedRectangle(cornerRadius: ExplorerTokens.cardRadius, style: .continuous))
                                .overlay(
                                    RoundedRectangle(cornerRadius: ExplorerTokens.cardRadius, style: .continuous)
                                        .strokeBorder(ExplorerTokens.divider(for: colorScheme), lineWidth: 1)
                                )
                            } else {
                                ZStack {
                                    RoundedRectangle(cornerRadius: ExplorerTokens.cardRadius, style: .continuous)
                                        .fill(ExplorerTokens.background(for: colorScheme))
                                    FileTypeBadgeIcon(item: item, size: 58)
                                }
                                .frame(height: 148)
                                .frame(maxWidth: .infinity)
                                .overlay(
                                    RoundedRectangle(cornerRadius: ExplorerTokens.cardRadius, style: .continuous)
                                        .strokeBorder(ExplorerTokens.divider(for: colorScheme), lineWidth: 1)
                                )
                            }

                            VStack(alignment: .leading, spacing: 2) {
                                Text(item.displayName)
                                    .font(.system(size: 14, weight: .semibold))
                                    .foregroundStyle(ExplorerTokens.textPrimary(for: colorScheme))
                                    .lineLimit(2)
                                    .textSelection(.enabled)
                                Text(item.typeDescription.isEmpty ? (item.isDirectoryLike ? "Folder" : "File") : item.typeDescription)
                                    .font(.system(size: 12))
                                    .foregroundStyle(ExplorerTokens.textSecondary(for: colorScheme))
                            }
                            .frame(maxWidth: .infinity, alignment: .leading)
                        }

                        // Metadata table
                        VStack(alignment: .leading, spacing: 8) {
                            metadataRow("Type:", item.typeDescription.isEmpty ? (item.isDirectoryLike ? "Folder" : "File") : item.typeDescription)
                            metadataRow("Size:", item.isDirectoryLike ? "Folder" : ExplorerFormatting.byteCount(item.sizeBytes))
                            if let dims = loadedDimensions, ExplorerImageLoader.isImage(item: item) {
                                metadataRow("Dimensions:", dims)
                            }
                            metadataRow("Created:", ExplorerFormatting.shortDate(item.createdAt))
                            metadataRow("Modified:", ExplorerFormatting.shortDate(item.modifiedAt))
                            metadataRow("POSIX:", ExplorerFormatting.posixString(item.posixPermissions))
                            metadataRow("Access:", item.isReadOnly ? "Read-Only" : "Read & Write")
                        }

                        let issues = WindowsFilenameSanitizer.issues(for: item.name)
                        if !issues.isEmpty {
                            VStack(alignment: .leading, spacing: 4) {
                                Label("Windows / exFAT Check", systemImage: "exclamationmark.triangle.fill")
                                    .font(.caption.weight(.semibold))
                                    .foregroundStyle(ExplorerTokens.warning)
                                ForEach(issues, id: \.self) { issue in
                                    Text("• \(issue)")
                                        .font(.caption2)
                                        .foregroundStyle(ExplorerTokens.textSecondary(for: colorScheme))
                                }
                            }
                            .padding(10)
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .background(ExplorerTokens.warning.opacity(0.12))
                            .clipShape(RoundedRectangle(cornerRadius: ExplorerTokens.controlRadius, style: .continuous))
                        }

                        Divider()
                            .overlay(ExplorerTokens.divider(for: colorScheme))

                        // Stacked crisp action buttons matching Ref 2
                        VStack(spacing: ExplorerTokens.spaceSM) {
                            Button {
                                store.openItem(item)
                            } label: {
                                Text("Open")
                                    .frame(maxWidth: .infinity)
                            }
                            .buttonStyle(.borderedProminent)
                            .tint(store.accentColor)
                            .controlSize(.regular)

                            Button {
                                store.quickLookURL = item.url
                            } label: {
                                Text("Quick Look (Space)")
                                    .frame(maxWidth: .infinity)
                            }
                            .buttonStyle(.bordered)
                            .controlSize(.regular)

                            Button {
                                store.showProperties = true
                            } label: {
                                Text("Properties")
                                    .frame(maxWidth: .infinity)
                            }
                            .buttonStyle(.bordered)
                            .controlSize(.regular)
                        }
                    }
                    .padding(ExplorerTokens.spaceLG)
                }
                .onChange(of: item.id) { _, _ in
                    loadedDimensions = nil
                }
            } else {
                VStack(spacing: 8) {
                    Image(systemName: "doc.viewfinder")
                        .font(.system(size: 32))
                        .foregroundStyle(ExplorerTokens.textSecondary(for: colorScheme).opacity(0.55))
                    Text("Select an item to preview")
                        .font(.callout)
                        .foregroundStyle(ExplorerTokens.textSecondary(for: colorScheme))
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            }
        }
        .background(ExplorerTokens.surface(for: colorScheme))
    }

    private func metadataRow(_ label: String, _ value: String) -> some View {
        HStack(alignment: .top, spacing: 6) {
            Text(label)
                .font(.system(size: 12))
                .foregroundStyle(ExplorerTokens.textSecondary(for: colorScheme))
                .frame(width: 78, alignment: .leading)
            Text(value)
                .font(.system(size: 12, design: label == "POSIX:" ? .monospaced : .default))
                .foregroundStyle(ExplorerTokens.textPrimary(for: colorScheme))
                .textSelection(.enabled)
            Spacer(minLength: 0)
        }
    }
}
#endif
