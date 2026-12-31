// SPDX-License-Identifier: MIT
#if os(macOS)
import AppKit
import McFilesCore
import McFilesUI
import SwiftUI

@main
struct McFilesMacApp: App {
    @State private var store = ExplorerStore()
    @State private var diskMonitor = DiskMonitor()

    var body: some Scene {
        WindowGroup("McManager") {
            McFilesShellView(store: store)
                .frame(minWidth: 880, minHeight: 540)
                .onAppear {
                    wirePlatformIntegrations()
                }
                .onOpenURL { url in
                    handleIncomingURL(url)
                }
        }
        .commands {
            CommandGroup(replacing: .newItem) {
                Button("New Tab") { store.newTab() }
                    .keyboardShortcut("t", modifiers: .command)
                Button("New Folder") { store.showNewFolderDialog = true }
                    .keyboardShortcut("n", modifiers: [.command, .shift])
                Button("New Text File") {
                    store.pendingNewFileExtension = "txt"
                    store.showNewFileDialog = true
                }
                .keyboardShortcut("n", modifiers: [.command, .option])
                Divider()
                Button("Open") { store.openSelected() }
                    .keyboardShortcut("o", modifiers: .command)
                Button("Close Tab") { store.closeActiveTab() }
                    .keyboardShortcut("w", modifiers: .command)
                Button("Reopen Closed Tab") { store.reopenClosedTab() }
                    .keyboardShortcut("t", modifiers: [.command, .shift])
            }

            CommandGroup(replacing: .undoRedo) {
                Button("Undo") { store.undoLastOperation() }
                    .keyboardShortcut("z", modifiers: .command)
                    .disabled(!store.backend.canUndo)
                Button("Redo") { store.redoLastOperation() }
                    .keyboardShortcut("z", modifiers: [.command, .shift])
                    .disabled(!store.backend.canRedo)
            }

            CommandGroup(replacing: .pasteboard) {
                Button("Cut") { store.cutSelected() }
                    .keyboardShortcut("x", modifiers: .command)
                Button("Copy") { store.copySelected() }
                    .keyboardShortcut("c", modifiers: .command)
                Button("Paste") { store.pasteIntoCurrentFolder() }
                    .keyboardShortcut("v", modifiers: .command)
                Button("Copy Path") { store.copyPathOfSelected() }
                    .keyboardShortcut("c", modifiers: [.command, .option])
                Divider()
                Button("Move to Trash") { store.moveSelectedToTrash() }
                    .keyboardShortcut(.delete, modifiers: .command)
                Button("Delete Permanently…") {
                    if !store.selectedItems.isEmpty {
                        store.showPermanentDeleteConfirmation = true
                    }
                }
                .keyboardShortcut(.delete, modifiers: [.command, .option])
                Divider()
                Button("Select All") { store.selectAll() }
                    .keyboardShortcut("a", modifiers: .command)
                Button("Invert Selection") { store.invertSelection() }
                Button("Find / Filter") { store.requestSearchFocus() }
                    .keyboardShortcut("f", modifiers: .command)
            }

            CommandGroup(replacing: .appSettings) {
                Button("Settings…") { store.showSettings = true }
                    .keyboardShortcut(",", modifiers: .command)
                Button("Customize Shortcuts…") { store.showShortcutEditor = true }
            }

            CommandMenu("Go") {
                Button("Back") { store.goBack() }
                    .keyboardShortcut("[", modifiers: .command)
                Button("Forward") { store.goForward() }
                    .keyboardShortcut("]", modifiers: .command)
                Button("Enclosing Folder") { store.goUp() }
                    .keyboardShortcut(.upArrow, modifiers: .command)
                Divider()
                Button("Focus Address Bar") { store.requestOmnibarEdit() }
                    .keyboardShortcut("l", modifiers: .command)
                Button("Go to Folder…") { store.requestOmnibarEdit() }
                    .keyboardShortcut("g", modifiers: [.command, .shift])
                Divider()
                Button("Refresh") { store.refresh() }
                    .keyboardShortcut("r", modifiers: .command)
                Button("Open in Terminal") {
                    TerminalLauncher.open(directoryURL: store.currentURL)
                }
                .keyboardShortcut("'", modifiers: [.command, .shift])
            }

            CommandMenu("View") {
                Button("Command Palette…") { store.showCommandPalette = true }
                    .keyboardShortcut("k", modifiers: .command)
                Button("Command Palette (Alt)…") { store.showCommandPalette = true }
                    .keyboardShortcut("p", modifiers: [.command, .shift])
                Divider()
                Button("Quick Look") { store.toggleQuickLook() }
                    .keyboardShortcut(.space, modifiers: [])
                Button("Toggle Dual Pane") { store.toggleDualPane() }
                    .keyboardShortcut("d", modifiers: [.command, .shift])
                Button("Toggle Preview Pane") { store.showPreviewPane.toggle() }
                    .keyboardShortcut("p", modifiers: [.command, .option])
                Button(store.showHiddenFiles ? "Hide Hidden Files" : "Show Hidden Files") {
                    store.showHiddenFiles.toggle()
                }
                .keyboardShortcut(".", modifiers: [.command, .shift])
                Divider()
                Button("Properties / Get Info") { store.showProperties = true }
                    .keyboardShortcut("i", modifiers: .command)
                Button("Batch Rename…") { store.showBatchRename = true }
                    .disabled(store.selectedItems.isEmpty)
            }

            CommandMenu("Drives") {
                Button("Drive Doctor…") { store.openDriveDoctor() }
                Button("USB / MTP Devices…") { store.openMTPDevices() }
                    .keyboardShortcut("m", modifiers: [.command, .shift])
                Button("Transfer Queue…") { store.showTransferQueue = true }
                Divider()
                Button("Share to iPhone (Companion)…") { store.showCompanionPairing = true }
                Button("Connect Server…") { store.showRemoteConnect = true }
            }
        }
    }

    private func wirePlatformIntegrations() {
        store.onOpenInTerminal = { url in
            TerminalLauncher.open(directoryURL: url)
        }
        store.onRevealInFinder = { url in
            NSWorkspace.shared.activateFileViewerSelecting([url])
        }
        store.onOpenWithApp = { url in
            NSWorkspace.shared.open(url)
        }
        store.onQuickLookToggle = { urls in
            QuickLookCoordinator.shared.toggle(urls: urls)
        }
        store.nativeDetailsRenderer = { slot, explorerStore in
            let pane = explorerStore.pane(for: slot)
            let items = explorerStore.filteredItems(for: pane)
            return AnyView(
                NativeExplorerTableView(
                    items: items,
                    selectedIDs: pane.selectedIDs,
                    sortDescriptor: pane.sortDescriptor,
                    onSelectionChange: { ids in
                        explorerStore.focusedPaneSlot = slot
                        explorerStore.setSelection(ids, in: slot)
                    },
                    onOpen: { item in
                        explorerStore.focusedPaneSlot = slot
                        explorerStore.openItem(item, in: slot)
                    },
                    onSortChange: { field, direction in
                        explorerStore.setSort(field: field, direction: direction, in: slot)
                    },
                    onCut: { item in
                        explorerStore.setSelection([item.id], in: slot)
                        explorerStore.cutSelected()
                    },
                    onCopy: { item in
                        explorerStore.setSelection([item.id], in: slot)
                        explorerStore.copySelected()
                    },
                    onDuplicate: { item in
                        explorerStore.setSelection([item.id], in: slot)
                        explorerStore.duplicateSelected()
                    },
                    onCopyPath: { item in
                        explorerStore.setSelection([item.id], in: slot)
                        explorerStore.copyPathOfSelected()
                    },
                    onProperties: { item in
                        explorerStore.setSelection([item.id], in: slot)
                        explorerStore.showProperties = true
                    },
                    onTrash: { item in
                        explorerStore.setSelection([item.id], in: slot)
                        explorerStore.moveSelectedToTrash()
                    },
                    onDropURLs: { urls, targetDir in
                        explorerStore.handleDrop(urls: urls, to: targetDir ?? pane.currentURL)
                    }
                )
            )
        }
        store.onEjectVolume = { volume in
            diskMonitor.eject(volume: volume) { result in
                Task { @MainActor in
                    switch result {
                    case .success:
                        store.showToast("Ejected \(volume.name) safely")
                    case .failure(let error):
                        store.showToast("Could not eject \(volume.name): \(error.localizedDescription)")
                    }
                }
            }
        }

        diskMonitor.onVolumesChanged = { updated in
            store.updateVolumes(updated)
        }
        diskMonitor.start()
    }

    private func handleIncomingURL(_ url: URL) {
        if url.isFileURL {
            store.navigate(to: url)
            return
        }
        guard url.scheme == "mcfiles",
              let components = URLComponents(url: url, resolvingAgainstBaseURL: false),
              let rawPath = components.queryItems?.first(where: { $0.name == "path" })?.value else {
            return
        }
        store.navigate(to: URL(fileURLWithPath: rawPath))
    }
}
#endif
