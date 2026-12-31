// SPDX-License-Identifier: MIT
#if canImport(SwiftUI)
import McFilesCore
import SwiftUI

/// Dual-pane container hosting the primary active tab and optional secondary pane.
public struct ExplorerSplitContainerView: View {
    @Bindable var store: ExplorerStore

    public init(store: ExplorerStore) {
        self.store = store
    }

    public var body: some View {
        if store.isDualPaneEnabled {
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
        VStack(spacing: 0) {
            if store.isDualPaneEnabled {
                dualPaneHeader(slot: slot, isFocused: isFocused)
                OmnibarView(store: store, slot: slot, showsFilterField: true)
                    .background(Color.primary.opacity(0.02))
                Divider()
            }

            FileBrowserPaneView(store: store, slot: slot)
        }
        .overlay(alignment: .top) {
            if store.isDualPaneEnabled && isFocused {
                Rectangle()
                    .fill(Color.accentColor)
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
                .foregroundStyle(isFocused ? Color.accentColor : .secondary)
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
        .background(isFocused ? Color.accentColor.opacity(0.08) : Color.primary.opacity(0.03))
    }
}

/// Renders one directory pane in Details, Grid, List, or Compact view mode.
public struct FileBrowserPaneView: View {
    @Bindable var store: ExplorerStore
    public let slot: PaneSlot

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

    public var body: some View {
        Group {
            if let errorMessage = pane.errorMessage {
                errorStateView(message: errorMessage)
            } else if pane.isLoading && pane.items.isEmpty {
                VStack(spacing: 10) {
                    ProgressView()
                    Text("Loading \(pane.title)…")
                        .font(.callout)
                        .foregroundStyle(.secondary)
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
                }
            }
        }
        .onChange(of: store.renameRequestToken) { _, _ in
            guard isFocusedSlot,
                  store.selectedItems.count == 1,
                  let target = store.selectedItems.first else { return }
            beginRename(target)
        }
    }

    // MARK: - Details View (Sortable Columns, Folder-First, Ghosted Cut)
    private var detailsView: some View {
        VStack(spacing: 0) {
            detailsHeaderRow
            Divider()
            ScrollView {
                LazyVStack(spacing: 0) {
                    ForEach(items) { item in
                        detailsRow(for: item)
                        Divider()
                            .opacity(0.35)
                            .padding(.leading, 36)
                    }
                }
            }
        }
    }

    private var detailsHeaderRow: some View {
        HStack(spacing: 8) {
            sortHeaderButton(title: "Name", field: .name)
                .frame(maxWidth: .infinity, alignment: .leading)
            sortHeaderButton(title: "Date Modified", field: .modifiedAt)
                .frame(width: 145, alignment: .leading)
            sortHeaderButton(title: "Type", field: .typeDescription)
                .frame(width: 115, alignment: .leading)
            sortHeaderButton(title: "Size", field: .sizeBytes)
                .frame(width: 85, alignment: .trailing)
        }
        .font(.caption.weight(.semibold))
        .foregroundStyle(.secondary)
        .padding(.horizontal, 12)
        .padding(.vertical, 6)
        .background(Color.primary.opacity(0.03))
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
    }

    private func detailsRow(for item: FileItem) -> some View {
        let isSelected = pane.selectedIDs.contains(item.id)
        return HStack(spacing: 8) {
            HStack(spacing: 8) {
                fileIcon(for: item, size: 16)
                itemNameOrEditor(for: item)
                if item.isReadOnly {
                    Image(systemName: "lock.fill")
                        .font(.caption2)
                        .foregroundStyle(.tertiary)
                }
                if item.isCutGhost {
                    Text("Cut")
                        .font(.system(size: 9, weight: .semibold))
                        .padding(.horizontal, 4)
                        .padding(.vertical, 1)
                        .background(Color.orange.opacity(0.18))
                        .foregroundStyle(.orange)
                        .clipShape(Capsule())
                }
                Spacer(minLength: 0)
            }
            .frame(maxWidth: .infinity, alignment: .leading)

            Text(ExplorerFormatting.shortDate(item.modifiedAt))
                .font(.caption)
                .foregroundStyle(.secondary)
                .lineLimit(1)
                .frame(width: 145, alignment: .leading)

            Text(item.typeDescription.isEmpty ? (item.isDirectoryLike ? "Folder" : "File") : item.typeDescription)
                .font(.caption)
                .foregroundStyle(.secondary)
                .lineLimit(1)
                .frame(width: 115, alignment: .leading)

            Text(item.isDirectoryLike ? "—" : ExplorerFormatting.byteCount(item.sizeBytes))
                .font(.caption.monospacedDigit())
                .foregroundStyle(.secondary)
                .lineLimit(1)
                .frame(width: 85, alignment: .trailing)
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 6)
        .background(isSelected ? Color.accentColor.opacity(0.18) : Color.clear)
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
    }

    // MARK: - Grid View
    private var gridView: some View {
        let columns = [GridItem(.adaptive(minimum: 116, maximum: 148), spacing: 12)]
        return ScrollView {
            LazyVGrid(columns: columns, spacing: 14) {
                ForEach(items) { item in
                    let isSelected = pane.selectedIDs.contains(item.id)
                    VStack(spacing: 6) {
                        fileIcon(for: item, size: 40)
                            .frame(height: 46)
                        itemNameOrEditor(for: item, multiline: true)
                            .font(.callout)
                            .multilineTextAlignment(.center)
                            .lineLimit(2)
                        if !item.isDirectoryLike {
                            Text(ExplorerFormatting.byteCount(item.sizeBytes))
                                .font(.caption2.monospacedDigit())
                                .foregroundStyle(.tertiary)
                        }
                    }
                    .padding(10)
                    .frame(maxWidth: .infinity, minHeight: 108, alignment: .top)
                    .background(
                        RoundedRectangle(cornerRadius: 10, style: .continuous)
                            .fill(isSelected ? Color.accentColor.opacity(0.18) : Color.primary.opacity(0.025))
                    )
                    .overlay(
                        RoundedRectangle(cornerRadius: 10, style: .continuous)
                            .strokeBorder(isSelected ? Color.accentColor.opacity(0.6) : Color.clear, lineWidth: 1.5)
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
                }
            }
            .padding(14)
        }
    }

    // MARK: - List View
    private var listView: some View {
        ScrollView {
            LazyVStack(spacing: 2) {
                ForEach(items) { item in
                    let isSelected = pane.selectedIDs.contains(item.id)
                    HStack(spacing: 10) {
                        fileIcon(for: item, size: 22)
                        VStack(alignment: .leading, spacing: 2) {
                            itemNameOrEditor(for: item)
                                .font(.body)
                            HStack(spacing: 6) {
                                Text(item.isDirectoryLike ? "Folder" : ExplorerFormatting.byteCount(item.sizeBytes))
                                if let modified = item.modifiedAt {
                                    Text("·")
                                    Text(ExplorerFormatting.shortDate(modified))
                                }
                            }
                            .font(.caption)
                            .foregroundStyle(.secondary)
                        }
                        Spacer()
                        if item.isDirectoryLike {
                            Image(systemName: "chevron.right")
                                .font(.caption2)
                                .foregroundStyle(.tertiary)
                        }
                    }
                    .padding(.horizontal, 12)
                    .padding(.vertical, 7)
                    .background(
                        RoundedRectangle(cornerRadius: 8, style: .continuous)
                            .fill(isSelected ? Color.accentColor.opacity(0.16) : Color.clear)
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
                }
            }
            .padding(8)
        }
    }

    // MARK: - Compact View
    private var compactView: some View {
        let columns = [GridItem(.adaptive(minimum: 185, maximum: 260), spacing: 6)]
        return ScrollView {
            LazyVGrid(columns: columns, spacing: 2) {
                ForEach(items) { item in
                    let isSelected = pane.selectedIDs.contains(item.id)
                    HStack(spacing: 6) {
                        fileIcon(for: item, size: 14)
                        itemNameOrEditor(for: item)
                            .font(.callout)
                            .lineLimit(1)
                        Spacer(minLength: 0)
                    }
                    .padding(.horizontal, 8)
                    .padding(.vertical, 4)
                    .background(
                        RoundedRectangle(cornerRadius: 5, style: .continuous)
                            .fill(isSelected ? Color.accentColor.opacity(0.18) : Color.clear)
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
                }
            }
            .padding(8)
        }
    }

    // MARK: - Empty / Error States
    private var emptyStateView: some View {
        VStack(spacing: 10) {
            Image(systemName: pane.filterText.isEmpty ? "folder" : "magnifyingglass")
                .font(.system(size: 36))
                .foregroundStyle(.tertiary)
            Text(pane.filterText.isEmpty ? "This folder is empty" : "No matches for \"\(pane.filterText)\"")
                .font(.headline)
                .foregroundStyle(.secondary)
            if pane.filterText.isEmpty {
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

    private func errorStateView(message: String) -> some View {
        VStack(spacing: 12) {
            Image(systemName: "exclamationmark.triangle.fill")
                .font(.system(size: 36))
                .foregroundStyle(.orange)
            Text("Unable to Open Folder")
                .font(.headline)
            Text(message)
                .font(.callout)
                .foregroundStyle(.secondary)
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
            Text(item.displayName)
                .lineLimit(multiline ? 2 : 1)
                .truncationMode(.middle)
        }
    }

    private func fileIcon(for item: FileItem, size: CGFloat) -> some View {
        Image(systemName: ExplorerFormatting.symbolName(for: item))
            .font(.system(size: size))
            .foregroundStyle(iconColor(for: item))
            .frame(width: size + 4)
    }

    private func iconColor(for item: FileItem) -> Color {
        if item.kind == .directory {
            return Color.accentColor
        }
        switch item.fileExtension {
        case "png", "jpg", "jpeg", "heic", "gif", "webp": return .purple
        case "mp4", "mov", "mkv", "avi": return .pink
        case "mp3", "m4a", "wav", "flac": return .orange
        case "pdf": return .red
        case "zip", "tar", "gz", "dmg", "iso": return .brown
        case "swift", "rs", "go", "py", "js", "ts": return .teal
        default: return .secondary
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

    @ViewBuilder
    private func itemContextMenu(for item: FileItem) -> some View {
        Button {
            store.openItem(item, in: slot)
        } label: {
            Label("Open", systemImage: "arrow.up.forward.app")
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
                    systemImage: "star"
                )
            }
        }
        Divider()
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
            store.duplicateSelected()
        } label: {
            Label("Duplicate", systemImage: "plus.square.on.square")
        }
        Button {
            store.setSelection([item.id], in: slot)
            beginRename(item)
        } label: {
            Label("Rename", systemImage: "pencil")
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
            Label("Properties / Get Info", systemImage: "info.circle")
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
        Divider()
        Button(role: .destructive) {
            store.setSelection([item.id], in: slot)
            store.moveSelectedToTrash()
        } label: {
            Label("Move to Trash", systemImage: "trash")
        }
    }
}

/// Right-hand Inspector / Preview pane showing icon, metadata, permissions, and Windows filename hygiene check.
public struct PreviewPaneView: View {
    @Bindable var store: ExplorerStore

    public init(store: ExplorerStore) {
        self.store = store
    }

    public var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack {
                Text("Preview")
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(.secondary)
                Spacer()
                Button {
                    store.showPreviewPane = false
                } label: {
                    Image(systemName: "xmark")
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                }
                .buttonStyle(.plain)
                .accessibilityLabel("Close preview pane")
            }
            .padding(.horizontal, 12)
            .padding(.vertical, 8)

            Divider()

            if let item = store.selectedItems.first {
                ScrollView {
                    VStack(alignment: .leading, spacing: 14) {
                        HStack {
                            Spacer()
                            VStack(spacing: 8) {
                                Image(systemName: ExplorerFormatting.symbolName(for: item))
                                    .font(.system(size: 56))
                                    .foregroundStyle(item.isDirectoryLike ? Color.accentColor : .secondary)
                                Text(item.displayName)
                                    .font(.headline)
                                    .multilineTextAlignment(.center)
                                Text(item.typeDescription.isEmpty ? (item.isDirectoryLike ? "Folder" : "File") : item.typeDescription)
                                    .font(.caption)
                                    .foregroundStyle(.secondary)
                            }
                            Spacer()
                        }
                        .padding(.top, 12)

                        Divider()

                        VStack(alignment: .leading, spacing: 8) {
                            metadataRow("Size", item.isDirectoryLike ? "Folder" : ExplorerFormatting.byteCount(item.sizeBytes))
                            metadataRow("Modified", ExplorerFormatting.shortDate(item.modifiedAt))
                            metadataRow("Created", ExplorerFormatting.shortDate(item.createdAt))
                            metadataRow("POSIX Mode", ExplorerFormatting.posixString(item.posixPermissions))
                            metadataRow("Access", item.isReadOnly ? "Read-Only" : "Read & Write")
                        }

                        let issues = WindowsFilenameSanitizer.issues(for: item.name)
                        if !issues.isEmpty {
                            VStack(alignment: .leading, spacing: 4) {
                                Label("Windows/exFAT Compatibility", systemImage: "exclamationmark.triangle.fill")
                                    .font(.caption.weight(.semibold))
                                    .foregroundStyle(.orange)
                                ForEach(issues, id: \.self) { issue in
                                    Text("• \(issue)")
                                        .font(.caption2)
                                        .foregroundStyle(.secondary)
                                }
                            }
                            .padding(8)
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .background(Color.orange.opacity(0.12))
                            .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
                        }

                        Divider()

                        HStack(spacing: 8) {
                            Button("Open") {
                                store.openItem(item)
                            }
                            .buttonStyle(.borderedProminent)
                            .controlSize(.small)

                            Button("Info") {
                                store.showProperties = true
                            }
                            .buttonStyle(.bordered)
                            .controlSize(.small)
                        }
                    }
                    .padding(12)
                }
            } else {
                VStack(spacing: 8) {
                    Image(systemName: "doc.viewfinder")
                        .font(.system(size: 30))
                        .foregroundStyle(.tertiary)
                    Text("Select an item to preview")
                        .font(.callout)
                        .foregroundStyle(.secondary)
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            }
        }
        .background(Color.primary.opacity(0.02))
    }

    private func metadataRow(_ label: String, _ value: String) -> some View {
        HStack(alignment: .top) {
            Text(label)
                .font(.caption)
                .foregroundStyle(.secondary)
                .frame(width: 78, alignment: .leading)
            Text(value)
                .font(.caption)
                .textSelection(.enabled)
            Spacer(minLength: 0)
        }
    }
}
#endif
