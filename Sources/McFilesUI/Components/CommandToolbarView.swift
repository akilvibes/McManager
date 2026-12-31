// SPDX-License-Identifier: MIT
#if canImport(SwiftUI)
import McFilesCore
import SwiftUI

/// Single-row `48pt` Command Toolbar matching `DESIGN.md` §4 and `ux_ref_2_details_transfer_preview.png`:
/// `+ New ▾ | Cut | Copy | Paste | Rename | Share | Delete | Sort ▾ | View ▾ | Properties | More ▾`
public struct CommandToolbarView: View {
    @Bindable var store: ExplorerStore
    @Environment(\.colorScheme) private var colorScheme

    public init(store: ExplorerStore) {
        self.store = store
    }

    private var hasSelection: Bool {
        !store.selectedItems.isEmpty
    }

    private var canPaste: Bool {
        !store.clipboardURLs.isEmpty
    }

    public var body: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: ExplorerTokens.spaceBase + 2) {
                newMenu
                toolbarDivider
                fileActionButtons
                toolbarDivider
                sortMenu
                viewModeMenu
                toolbarDivider
                propertiesButton
                moreMenu
                Spacer(minLength: ExplorerTokens.spaceSM)
                layoutToggles
                driveStatusPill
            }
            .padding(.horizontal, ExplorerTokens.spaceMD)
            .frame(minHeight: ExplorerTokens.toolbarHeight)
        }
        .frame(height: ExplorerTokens.toolbarHeight)
        .background(ExplorerTokens.background(for: colorScheme))
    }

    private var toolbarDivider: some View {
        Divider()
            .frame(height: 18)
            .overlay(ExplorerTokens.divider(for: colorScheme))
            .padding(.horizontal, 2)
    }

    private var newMenu: some View {
        Menu {
            Button {
                store.showNewFolderDialog = true
            } label: {
                Label("Folder", systemImage: "folder.badge.plus")
            }
            Button {
                store.pendingNewFileExtension = "txt"
                store.showNewFileDialog = true
            } label: {
                Label("Text File (.txt)", systemImage: "doc.badge.plus")
            }
            Button {
                store.pendingNewFileExtension = "md"
                store.showNewFileDialog = true
            } label: {
                Label("Markdown (.md)", systemImage: "text.document")
            }
        } label: {
            HStack(spacing: 5) {
                Image(systemName: "plus.circle")
                    .font(.system(size: 13, weight: .semibold))
                Text("New")
                    .font(.system(size: 13, weight: .medium))
            }
            .foregroundStyle(ExplorerTokens.textPrimary(for: colorScheme))
        }
        .explorerBorderlessMenu()
        .fixedSize()
        .accessibilityLabel("Create new item")
    }

    private var fileActionButtons: some View {
        HStack(spacing: 2) {
            commandButton(
                title: "Cut",
                systemImage: "scissors",
                help: "Cut (⌘X) — ghosts items until Paste",
                disabled: !hasSelection
            ) {
                store.cutSelected()
            }

            commandButton(
                title: "Copy",
                systemImage: "doc.on.doc",
                help: "Copy (⌘C)",
                disabled: !hasSelection
            ) {
                store.copySelected()
            }

            commandButton(
                title: "Paste",
                systemImage: "doc.on.clipboard",
                help: store.clipboardIsCut ? "Move \(store.clipboardURLs.count) item(s) here (⌘V)" : "Paste (⌘V)",
                disabled: !canPaste,
                accent: canPaste && store.clipboardIsCut
            ) {
                store.pasteIntoCurrentFolder()
            }

            commandButton(
                title: "Rename",
                systemImage: "pencil",
                help: store.keybindingPreset == .macNative ? "Rename (Return)" : "Rename (F2)",
                disabled: store.selectedItems.count != 1
            ) {
                store.requestRenameSelected()
            }

            commandButton(
                title: "Share",
                systemImage: "square.and.arrow.up",
                help: "Share selected items",
                disabled: !hasSelection
            ) {
                store.shareSelected()
            }

            commandButton(
                title: "Delete",
                systemImage: "trash",
                help: store.keybindingPreset == .macNative ? "Move to Trash (⌘⌫)" : "Delete (Delete)",
                disabled: !hasSelection
            ) {
                store.moveSelectedToTrash()
            }

            commandButton(
                title: "Undo",
                systemImage: "arrow.uturn.backward",
                help: store.backend.nextUndoDescription.map { "Undo \($0) (⌘Z)" } ?? "Undo (⌘Z)",
                disabled: !store.backend.canUndo
            ) {
                store.undoLastOperation()
            }
        }
    }

    private var sortMenu: some View {
        let currentSort = store.currentPane.sortDescriptor
        return Menu {
            ForEach(SortField.allCases, id: \.self) { field in
                Button {
                    store.toggleSort(field: field)
                } label: {
                    HStack {
                        Text(label(for: field))
                        if currentSort.field == field {
                            Image(systemName: currentSort.direction == .ascending ? "chevron.up" : "chevron.down")
                        }
                    }
                }
            }
            Divider()
            Button {
                store.setSort(field: currentSort.field, direction: .ascending)
            } label: {
                Label("Ascending", systemImage: currentSort.direction == .ascending ? "checkmark" : "arrow.up")
            }
            Button {
                store.setSort(field: currentSort.field, direction: .descending)
            } label: {
                Label("Descending", systemImage: currentSort.direction == .descending ? "checkmark" : "arrow.down")
            }
            Divider()
            Menu {
                ForEach(FileGroupingMode.allCases) { mode in
                    Button {
                        store.groupingMode = mode
                    } label: {
                        HStack {
                            Label(mode.displayName, systemImage: mode.symbolName)
                            if store.groupingMode == mode {
                                Image(systemName: "checkmark")
                            }
                        }
                    }
                }
            } label: {
                Label("Group by", systemImage: "rectangle.3.group")
            }
            Divider()
            Toggle("Folders First", isOn: $store.foldersFirst)
        } label: {
            Label("Sort", systemImage: "arrow.up.arrow.down")
                .font(.system(size: 13))
        }
        .explorerBorderlessMenu()
        .fixedSize()
        .accessibilityLabel("Sort options")
    }

    private var viewModeMenu: some View {
        Menu {
            ForEach(FileViewMode.allCases, id: \.self) { mode in
                Button {
                    store.viewMode = mode
                } label: {
                    HStack {
                        Label(label(for: mode), systemImage: icon(for: mode))
                        if store.viewMode == mode {
                            Image(systemName: "checkmark")
                        }
                    }
                }
            }
            Divider()
            Toggle("Compact Row Density", isOn: $store.isCompactRowDensity)
            Toggle("Item Checkboxes", isOn: $store.showItemCheckboxes)
            Toggle("Show File Name Extensions", isOn: $store.showFileExtensions)
            Toggle("Show Hidden Files", isOn: $store.showHiddenFiles)
            Toggle("Remember View Per Folder", isOn: $store.rememberViewPerFolder)
            Divider()
            Toggle("Preview Pane", isOn: $store.showPreviewPane)
            Toggle("Dual Pane", isOn: Binding(
                get: { store.isDualPaneEnabled },
                set: { _ in store.toggleDualPane() }
            ))
        } label: {
            Label("View", systemImage: icon(for: store.viewMode))
                .font(.system(size: 13))
        }
        .explorerBorderlessMenu()
        .fixedSize()
        .accessibilityLabel("View layout: \(label(for: store.viewMode))")
    }

    private var propertiesButton: some View {
        commandButton(
            title: "Properties",
            systemImage: "info.circle",
            help: "Properties / Get Info (⌘I)",
            disabled: false
        ) {
            store.showProperties = true
        }
    }

    private var layoutToggles: some View {
        HStack(spacing: 4) {
            Button {
                store.toggleDualPane()
            } label: {
                Image(systemName: "rectangle.split.2x1")
                    .font(.system(size: 12))
                    .frame(width: 28, height: 28)
                    .background(
                        RoundedRectangle(cornerRadius: ExplorerTokens.controlRadius, style: .continuous)
                            .fill(store.isDualPaneEnabled ? store.accentColor.opacity(0.16) : Color.clear)
                    )
                    .foregroundStyle(store.isDualPaneEnabled ? store.accentColor : ExplorerTokens.textSecondary(for: colorScheme))
            }
            .buttonStyle(.plain)
            .help("Toggle Dual Pane (⌘⇧D)")
            .accessibilityLabel("Toggle dual pane")

            Button {
                store.showPreviewPane.toggle()
            } label: {
                Image(systemName: "sidebar.right")
                    .font(.system(size: 12))
                    .frame(width: 28, height: 28)
                    .background(
                        RoundedRectangle(cornerRadius: ExplorerTokens.controlRadius, style: .continuous)
                            .fill(store.showPreviewPane ? store.accentColor.opacity(0.16) : Color.clear)
                    )
                    .foregroundStyle(store.showPreviewPane ? store.accentColor : ExplorerTokens.textSecondary(for: colorScheme))
            }
            .buttonStyle(.plain)
            .help("Toggle Preview Pane (⌥⌘P)")
            .accessibilityLabel("Toggle preview pane")
        }
    }

    @ViewBuilder
    private var driveStatusPill: some View {
        if let volume = store.activeVolume, !store.currentPane.isHome {
            Button {
                store.openDriveDoctor(for: volume)
            } label: {
                HStack(spacing: 4) {
                    Image(systemName: volume.needsAttention ? "exclamationmark.triangle.fill" : "externaldrive.badge.checkmark")
                        .font(.caption2)
                    Text(ExplorerFormatting.volumeBadgeLabel(for: volume))
                        .font(.system(size: 11, weight: .semibold, design: .rounded))
                }
                .padding(.horizontal, 8)
                .padding(.vertical, 4)
                .background(badgeBackground(for: ExplorerFormatting.badgeTone(for: volume)))
                .foregroundStyle(badgeForeground(for: ExplorerFormatting.badgeTone(for: volume)))
                .clipShape(Capsule())
            }
            .buttonStyle(.plain)
            .help("Inspect \(volume.name) in Drive Doctor")
            .accessibilityLabel("Drive status \(ExplorerFormatting.volumeBadgeLabel(for: volume))")
        }
    }

    private var moreMenu: some View {
        Menu {
            Button {
                store.showCommandPalette = true
            } label: {
                Label("Command Palette…", systemImage: "command")
            }
            Button {
                store.showBatchRename = true
            } label: {
                Label("Batch Rename…", systemImage: "text.badge.plus")
            }
            .disabled(store.selectedItems.isEmpty)
            Button {
                store.compressSelectedToZip()
            } label: {
                Label("Compress to ZIP", systemImage: "archivebox")
            }
            .disabled(store.selectedItems.isEmpty)
            if store.selectedItems.first?.fileExtension == "zip" {
                Button {
                    store.extractSelectedArchive()
                } label: {
                    Label("Extract ZIP Here…", systemImage: "archivebox.fill")
                }
            }
            Divider()
            Button {
                store.showDuplicateFinder = true
            } label: {
                Label("Find Duplicates…", systemImage: "square.on.square.dashed")
            }
            Button {
                store.showStorageUsage = true
            } label: {
                Label("Storage Usage…", systemImage: "chart.pie")
            }
            Button {
                store.openMTPDevices()
            } label: {
                Label("USB / MTP Devices…", systemImage: "cable.connector")
            }
            Divider()
            Button {
                store.showCompanionPairing = true
            } label: {
                Label("Companion Share (iPhone)…", systemImage: "iphone.radiowaves.left.and.right")
            }
            Button {
                store.showRemoteConnect = true
            } label: {
                Label("Connect Server…", systemImage: "server.rack")
            }
            Button {
                store.showTransferQueue = true
            } label: {
                Label("Transfer Queue", systemImage: "arrow.left.arrow.right.circle")
            }
            if let onOpenInTerminal = store.onOpenInTerminal {
                Button {
                    onOpenInTerminal(store.currentURL)
                } label: {
                    Label("Open in Terminal", systemImage: "terminal")
                }
            }
            Divider()
            Button {
                store.showShortcutEditor = true
            } label: {
                Label("Customize Shortcuts…", systemImage: "keyboard")
            }
            Button {
                store.showSettings = true
            } label: {
                Label("Settings…", systemImage: "gearshape")
            }
        } label: {
            HStack(spacing: 4) {
                Image(systemName: "ellipsis")
                    .font(.system(size: 12, weight: .semibold))
                Text("More")
                    .font(.system(size: 13))
            }
            .padding(.horizontal, 4)
        }
        .explorerBorderlessMenu()
        .fixedSize()
        .accessibilityLabel("More actions")
    }

    private func commandButton(
        title: String,
        systemImage: String,
        help: String,
        disabled: Bool,
        accent: Bool = false,
        action: @escaping () -> Void
    ) -> some View {
        Button(action: action) {
            HStack(spacing: 5) {
                Image(systemName: systemImage)
                    .font(.system(size: 12, weight: .medium))
                Text(title)
                    .font(.system(size: 13))
            }
            .padding(.horizontal, 8)
            .frame(height: 30)
            .background(
                RoundedRectangle(cornerRadius: ExplorerTokens.controlRadius, style: .continuous)
                    .fill(accent ? store.accentColor.opacity(0.14) : Color.clear)
            )
            .foregroundStyle(
                disabled
                    ? AnyShapeStyle(ExplorerTokens.textSecondary(for: colorScheme).opacity(0.45))
                    : (accent ? AnyShapeStyle(store.accentColor) : AnyShapeStyle(ExplorerTokens.textPrimary(for: colorScheme)))
            )
        }
        .buttonStyle(.plain)
        .disabled(disabled)
        .help(help)
        .accessibilityLabel(title)
    }

    private func label(for field: SortField) -> String {
        switch field {
        case .name: return "Name"
        case .modifiedAt: return "Date Modified"
        case .createdAt: return "Date Created"
        case .typeDescription: return "Type"
        case .sizeBytes: return "Size"
        case .fileExtension: return "Extension"
        }
    }

    private func label(for mode: FileViewMode) -> String {
        switch mode {
        case .details: return "Details"
        case .grid: return "Grid"
        case .list: return "List"
        case .compact: return "Compact"
        case .columns: return "Columns"
        case .gallery: return "Gallery"
        }
    }

    private func icon(for mode: FileViewMode) -> String {
        switch mode {
        case .details: return "list.bullet.rectangle"
        case .grid: return "square.grid.2x2"
        case .list: return "list.bullet"
        case .compact: return "list.dash"
        case .columns: return "rectangle.split.3x1"
        case .gallery: return "photo.on.rectangle.angled"
        }
    }

    private func badgeBackground(for tone: FilesystemBadgeTone) -> Color {
        switch tone {
        case .neutral: return Color.secondary.opacity(0.14)
        case .positive: return ExplorerTokens.success.opacity(0.18)
        case .warning: return ExplorerTokens.warning.opacity(0.20)
        case .critical: return ExplorerTokens.danger.opacity(0.18)
        }
    }

    private func badgeForeground(for tone: FilesystemBadgeTone) -> Color {
        switch tone {
        case .neutral: return ExplorerTokens.textSecondary(for: colorScheme)
        case .positive: return ExplorerTokens.success
        case .warning: return ExplorerTokens.warning
        case .critical: return ExplorerTokens.danger
        }
    }
}

private extension View {
    @ViewBuilder
    func explorerBorderlessMenu() -> some View {
        #if os(macOS)
        self.menuStyle(.borderlessButton)
        #else
        self
        #endif
    }
}
#endif
