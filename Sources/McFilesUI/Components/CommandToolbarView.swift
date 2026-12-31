// SPDX-License-Identifier: MIT
#if canImport(SwiftUI)
import McFilesCore
import SwiftUI

/// Single-row Windows-Explorer-inspired Command Toolbar with native macOS defaults.
public struct CommandToolbarView: View {
    @Bindable var store: ExplorerStore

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
            HStack(spacing: 6) {
                newMenu
                Divider().frame(height: 18).padding(.horizontal, 2)
                fileActionButtons
                Divider().frame(height: 18).padding(.horizontal, 2)
                sortMenu
                viewModeMenu
                Divider().frame(height: 18).padding(.horizontal, 2)
                layoutToggles
                Spacer(minLength: 8)
                driveStatusPill
                moreMenu
            }
            .padding(.horizontal, 10)
            .padding(.vertical, 6)
        }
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
            Label("New", systemImage: "plus.circle.fill")
                .font(.callout.weight(.medium))
        }
        .explorerBorderlessMenu()
        .fixedSize()
        .accessibilityLabel("Create new item")
    }

    private var fileActionButtons: some View {
        HStack(spacing: 2) {
            toolbarIconButton(
                title: "Cut",
                systemImage: "scissors",
                help: "Cut (⌘X) — ghosts items until Paste",
                disabled: !hasSelection
            ) {
                store.cutSelected()
            }

            toolbarIconButton(
                title: "Copy",
                systemImage: "doc.on.doc",
                help: "Copy (⌘C)",
                disabled: !hasSelection
            ) {
                store.copySelected()
            }

            toolbarIconButton(
                title: "Paste",
                systemImage: "doc.on.clipboard",
                help: store.clipboardIsCut ? "Move \(store.clipboardURLs.count) item(s) here (⌘V)" : "Paste (⌘V)",
                disabled: !canPaste,
                accent: canPaste && store.clipboardIsCut
            ) {
                store.pasteIntoCurrentFolder()
            }

            toolbarIconButton(
                title: "Rename",
                systemImage: "pencil",
                help: store.keybindingPreset == .macNative ? "Rename (Return)" : "Rename (F2)",
                disabled: store.selectedItems.count != 1
            ) {
                store.requestRenameSelected()
            }

            toolbarIconButton(
                title: "Trash",
                systemImage: "trash",
                help: store.keybindingPreset == .macNative ? "Move to Trash (⌘⌫)" : "Delete (Delete)",
                disabled: !hasSelection
            ) {
                store.moveSelectedToTrash()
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
            Toggle("Folders First", isOn: $store.foldersFirst)
        } label: {
            Label("Sort", systemImage: "arrow.up.arrow.down")
                .font(.callout)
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
            Toggle("Show Hidden Files", isOn: $store.showHiddenFiles)
        } label: {
            Label(label(for: store.viewMode), systemImage: icon(for: store.viewMode))
                .font(.callout)
        }
        .explorerBorderlessMenu()
        .fixedSize()
        .accessibilityLabel("View layout")
    }

    private var layoutToggles: some View {
        HStack(spacing: 4) {
            Button {
                store.toggleDualPane()
            } label: {
                Image(systemName: "rectangle.split.2x1")
                    .padding(.horizontal, 6)
                    .padding(.vertical, 4)
                    .background(
                        RoundedRectangle(cornerRadius: 6, style: .continuous)
                            .fill(store.isDualPaneEnabled ? Color.accentColor.opacity(0.18) : Color.clear)
                    )
                    .foregroundStyle(store.isDualPaneEnabled ? Color.accentColor : .secondary)
            }
            .buttonStyle(.plain)
            .help("Toggle Dual Pane (⌘⇧D)")
            .accessibilityLabel("Toggle dual pane")

            Button {
                store.showPreviewPane.toggle()
            } label: {
                Image(systemName: "sidebar.right")
                    .padding(.horizontal, 6)
                    .padding(.vertical, 4)
                    .background(
                        RoundedRectangle(cornerRadius: 6, style: .continuous)
                            .fill(store.showPreviewPane ? Color.accentColor.opacity(0.18) : Color.clear)
                    )
                    .foregroundStyle(store.showPreviewPane ? Color.accentColor : .secondary)
            }
            .buttonStyle(.plain)
            .help("Toggle Preview Pane (⌥⌘P)")
            .accessibilityLabel("Toggle preview pane")
        }
    }

    @ViewBuilder
    private var driveStatusPill: some View {
        if let volume = store.activeVolume {
            Button {
                store.openDriveDoctor(for: volume)
            } label: {
                HStack(spacing: 4) {
                    Image(systemName: volume.needsAttention ? "exclamationmark.triangle.fill" : "externaldrive.badge.checkmark")
                        .font(.caption2)
                    Text(ExplorerFormatting.volumeBadgeLabel(for: volume))
                        .font(.caption2.weight(.semibold))
                }
                .padding(.horizontal, 8)
                .padding(.vertical, 3)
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
                store.showProperties = true
            } label: {
                Label("Properties / Get Info", systemImage: "info.circle")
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
                store.showSettings = true
            } label: {
                Label("Settings…", systemImage: "gearshape")
            }
        } label: {
            Image(systemName: "ellipsis.circle")
                .font(.callout)
                .padding(.horizontal, 4)
        }
        .explorerBorderlessMenu()
        .fixedSize()
        .accessibilityLabel("More actions")
    }

    private func toolbarIconButton(
        title: String,
        systemImage: String,
        help: String,
        disabled: Bool,
        accent: Bool = false,
        action: @escaping () -> Void
    ) -> some View {
        Button(action: action) {
            Image(systemName: systemImage)
                .font(.callout)
                .frame(width: 26, height: 24)
                .background(
                    RoundedRectangle(cornerRadius: 6, style: .continuous)
                        .fill(accent ? Color.accentColor.opacity(0.16) : Color.clear)
                )
                .foregroundStyle(disabled ? AnyShapeStyle(.quaternary) : (accent ? AnyShapeStyle(Color.accentColor) : AnyShapeStyle(.primary)))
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
        }
    }

    private func icon(for mode: FileViewMode) -> String {
        switch mode {
        case .details: return "list.bullet.rectangle"
        case .grid: return "square.grid.2x2"
        case .list: return "list.bullet"
        case .compact: return "list.dash"
        }
    }

    private func badgeBackground(for tone: FilesystemBadgeTone) -> Color {
        switch tone {
        case .neutral: return Color.secondary.opacity(0.14)
        case .positive: return Color.green.opacity(0.18)
        case .warning: return Color.orange.opacity(0.20)
        case .critical: return Color.red.opacity(0.18)
        }
    }

    private func badgeForeground(for tone: FilesystemBadgeTone) -> Color {
        switch tone {
        case .neutral: return .secondary
        case .positive: return .green
        case .warning: return .orange
        case .critical: return .red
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
