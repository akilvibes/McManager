// SPDX-License-Identifier: MIT
#if canImport(SwiftUI)
import McFilesCore
import McFilesDiagnostics
import SwiftUI

/// Full adaptive root shell for McFiles:
/// - **macOS:** Windows File Explorer layout with native Mac shortcuts, tab strip, Omnibar,
///   single-row Command Toolbar, optional Dual-Pane & Preview Pane, and live Status Bar.
/// - **iPadOS (regular width):** `NavigationSplitView` + full Explorer toolbar & optional Dual-Pane.
/// - **iPhone (compact width):** `NavigationStack` + sticky thumb-friendly bottom action bar.
public struct McFilesShellView: View {
    private let externalStore: ExplorerStore?
    @State private var fallbackStore: ExplorerStore

    #if os(iOS)
    @Environment(\.horizontalSizeClass) private var horizontalSizeClass
    @State private var showMobileSidebar = false
    @State private var isMobileSelectMode = false
    #endif

    @State private var newFolderName = "New Folder"
    @State private var newFileName = "Untitled.txt"

    public init(store: ExplorerStore? = nil) {
        self.externalStore = store
        self._fallbackStore = State(initialValue: store ?? ExplorerStore())
    }

    private var store: ExplorerStore {
        externalStore ?? fallbackStore
    }

    public var body: some View {
        let boundStore = store
        Group {
            #if os(macOS)
            regularExplorerShell(store: boundStore)
            #else
            if horizontalSizeClass == .compact {
                compactiPhoneShell(store: boundStore)
            } else {
                regularExplorerShell(store: boundStore)
            }
            #endif
        }
        .sheet(isPresented: binding(for: \.showDriveDoctor)) {
            DriveDoctorSheet(store: boundStore)
        }
        .sheet(isPresented: binding(for: \.showConvertWizard)) {
            CopyOffConvertWizardSheet(store: boundStore)
        }
        .sheet(isPresented: binding(for: \.showCommandPalette)) {
            CommandPaletteSheet(store: boundStore)
        }
        .sheet(isPresented: binding(for: \.showBatchRename)) {
            BatchRenameSheet(store: boundStore)
        }
        .sheet(isPresented: binding(for: \.showProperties)) {
            PropertiesInspectorSheet(store: boundStore)
        }
        .sheet(isPresented: binding(for: \.showTransferQueue)) {
            TransferQueueSheet(store: boundStore)
        }
        .sheet(isPresented: binding(for: \.showCompanionPairing)) {
            CompanionPairingSheet(store: boundStore)
        }
        .sheet(isPresented: binding(for: \.showRemoteConnect)) {
            RemoteConnectSheet(store: boundStore)
        }
        .sheet(isPresented: binding(for: \.showSettings)) {
            SettingsSheet(store: boundStore)
        }
        .alert("New Folder", isPresented: binding(for: \.showNewFolderDialog)) {
            TextField("Folder name", text: $newFolderName)
            Button("Cancel", role: .cancel) {}
            Button("Create") {
                boundStore.createFolder(named: newFolderName)
                newFolderName = "New Folder"
            }
        } message: {
            Text("Enter a name for the new folder in \(boundStore.currentPane.title).")
        }
        .alert("New File", isPresented: binding(for: \.showNewFileDialog)) {
            TextField("File name", text: $newFileName)
            Button("Cancel", role: .cancel) {}
            Button("Create") {
                boundStore.createFile(named: newFileName)
            }
        } message: {
            Text("Enter a name for the new file (.\(boundStore.pendingNewFileExtension)).")
        }
        .onChange(of: boundStore.showNewFileDialog) { _, isPresented in
            if isPresented {
                newFileName = "Untitled.\(boundStore.pendingNewFileExtension)"
            }
        }
        .alert("Permanently Delete Selected Items?", isPresented: binding(for: \.showPermanentDeleteConfirmation)) {
            Button("Cancel", role: .cancel) {}
            Button("Delete Permanently", role: .destructive) {
                boundStore.permanentlyDeleteSelected()
            }
        } message: {
            Text("This skips Trash and cannot be undone.")
        }
    }

    // MARK: - Regular Shell (macOS + iPadOS)
    private func regularExplorerShell(store: ExplorerStore) -> some View {
        NavigationSplitView {
            SidebarView(store: store)
                .navigationSplitViewColumnWidth(min: 200, ideal: 230, max: 300)
        } detail: {
            VStack(spacing: 0) {
                tabBarStrip(store: store)
                Divider()
                if !store.isDualPaneEnabled {
                    OmnibarView(store: store, slot: .primary, showsFilterField: true)
                    Divider()
                }
                CommandToolbarView(store: store)
                Divider()
                if let warningVolume = store.attentionVolume {
                    driveAttentionBanner(for: warningVolume, store: store)
                    Divider()
                }

                HStack(spacing: 0) {
                    ExplorerSplitContainerView(store: store)
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                    if store.showPreviewPane {
                        Divider()
                        PreviewPaneView(store: store)
                            .frame(width: 260)
                    }
                }

                Divider()
                StatusBarView(store: store)
            }
        }
    }

    // MARK: - Tab Bar Strip
    private func tabBarStrip(store: ExplorerStore) -> some View {
        HStack(spacing: 4) {
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 4) {
                    ForEach(Array(store.tabs.enumerated()), id: \.element.id) { index, tab in
                        let isActive = index == store.safeActiveTabIndex
                        HStack(spacing: 6) {
                            Image(systemName: "folder.fill")
                                .font(.caption2)
                                .foregroundStyle(isActive ? Color.accentColor : .secondary)
                            Text(tab.title)
                                .font(.caption.weight(isActive ? .semibold : .regular))
                                .lineLimit(1)
                            if store.tabs.count > 1 {
                                Button {
                                    store.closeTab(at: index)
                                } label: {
                                    Image(systemName: "xmark")
                                        .font(.system(size: 9, weight: .semibold))
                                        .foregroundStyle(.secondary)
                                }
                                .buttonStyle(.plain)
                                .accessibilityLabel("Close tab \(tab.title)")
                            }
                        }
                        .padding(.horizontal, 10)
                        .padding(.vertical, 5)
                        .background(
                            RoundedRectangle(cornerRadius: 6, style: .continuous)
                                .fill(isActive ? Color.accentColor.opacity(0.14) : Color.primary.opacity(0.03))
                        )
                        .overlay(
                            RoundedRectangle(cornerRadius: 6, style: .continuous)
                                .strokeBorder(isActive ? Color.accentColor.opacity(0.35) : Color.clear, lineWidth: 1)
                        )
                        .contentShape(Rectangle())
                        .onTapGesture {
                            store.selectTab(at: index)
                        }
                    }
                }
            }

            Button {
                store.newTab()
            } label: {
                Image(systemName: "plus")
                    .font(.caption.weight(.semibold))
                    .frame(width: 24, height: 22)
            }
            .buttonStyle(.plain)
            .help("New Tab (⌘T)")
            .accessibilityLabel("New tab")

            Spacer(minLength: 4)

            Button {
                store.showCommandPalette = true
            } label: {
                HStack(spacing: 4) {
                    Image(systemName: "command")
                    Text("K")
                }
                .font(.caption2.monospaced().weight(.medium))
                .foregroundStyle(.secondary)
                .padding(.horizontal, 6)
                .padding(.vertical, 3)
                .background(Color.primary.opacity(0.05))
                .clipShape(RoundedRectangle(cornerRadius: 5, style: .continuous))
            }
            .buttonStyle(.plain)
            .help("Command Palette (⌘⇧P / ⌘K)")
            .accessibilityLabel("Open command palette")
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 5)
        .background(Color.primary.opacity(0.02))
    }

    // MARK: - Inline Drive Doctor Attention Banner
    private func driveAttentionBanner(for volume: VolumeInfo, store: ExplorerStore) -> some View {
        let report = DiagnosticRuleEvaluator.evaluate(volume: volume)
        return HStack(spacing: 10) {
            Image(systemName: report.doNotInitializeWarning ? "hand.raised.fill" : "exclamationmark.triangle.fill")
                .foregroundStyle(report.doNotInitializeWarning ? .red : .orange)
            VStack(alignment: .leading, spacing: 1) {
                Text("\(volume.name) — \(report.headline)")
                    .font(.caption.weight(.semibold))
                Text(report.doNotInitializeWarning ? "Do NOT click Initialize or Erase. Inspect safely first." : "McFiles kept this drive safe.")
                    .font(.caption2)
                    .foregroundStyle(.secondary)
            }
            Spacer()
            Button("Inspect Safely") {
                store.openDriveDoctor(for: volume)
            }
            .buttonStyle(.borderedProminent)
            .tint(report.doNotInitializeWarning ? .red : .orange)
            .controlSize(.small)

            Button("Dismiss") {
                store.dismissBanner(for: volume.id)
            }
            .buttonStyle(.bordered)
            .controlSize(.small)
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 7)
        .background((report.doNotInitializeWarning ? Color.red : Color.orange).opacity(0.08))
    }

    // MARK: - Compact iPhone Shell (NavigationStack + Sticky Thumb Bottom Bar)
    #if os(iOS)
    private func compactiPhoneShell(store: ExplorerStore) -> some View {
        NavigationStack {
            VStack(spacing: 0) {
                if let warningVolume = store.attentionVolume {
                    driveAttentionBanner(for: warningVolume, store: store)
                    Divider()
                }

                OmnibarView(store: store, slot: .primary, showsFilterField: false)
                Divider()

                FileBrowserPaneView(store: store, slot: .primary)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)

                Divider()
                mobileBottomBar(store: store)
            }
            .navigationTitle(store.currentPane.title)
            .navigationBarTitleDisplayMode(.inline)
            .searchable(
                text: Binding(
                    get: { store.currentPane.filterText },
                    set: { store.setFilterText($0) }
                ),
                prompt: "Search or filter folder…"
            )
            .toolbar {
                ToolbarItem(placement: .topBarLeading) {
                    Button {
                        showMobileSidebar = true
                    } label: {
                        Image(systemName: "sidebar.left")
                    }
                    .accessibilityLabel("Locations and drives")
                }
                ToolbarItem(placement: .topBarTrailing) {
                    if let volume = store.activeVolume {
                        Button {
                            store.openDriveDoctor(for: volume)
                        } label: {
                            FilesystemBadge(
                                label: ExplorerFormatting.volumeBadgeLabel(for: volume),
                                tone: ExplorerFormatting.badgeTone(for: volume)
                            )
                        }
                    }
                }
            }
            .sheet(isPresented: $showMobileSidebar) {
                NavigationStack {
                    SidebarView(store: store)
                        .toolbar {
                            ToolbarItem(placement: .confirmationAction) {
                                Button("Done") { showMobileSidebar = false }
                            }
                        }
                }
            }
        }
    }

    private func mobileBottomBar(store: ExplorerStore) -> some View {
        HStack {
            Menu {
                Button {
                    store.showNewFolderDialog = true
                } label: {
                    Label("New Folder", systemImage: "folder.badge.plus")
                }
                Button {
                    store.pendingNewFileExtension = "txt"
                    store.showNewFileDialog = true
                } label: {
                    Label("New Text File", systemImage: "doc.badge.plus")
                }
            } label: {
                Label("New", systemImage: "plus.circle.fill")
                    .font(.callout.weight(.semibold))
            }

            Spacer()

            Button {
                isMobileSelectMode.toggle()
                if !isMobileSelectMode {
                    store.clearSelection()
                }
            } label: {
                Label(isMobileSelectMode ? "Done" : "Select", systemImage: "checkmark.circle")
                    .font(.callout)
            }

            Spacer()

            Button {
                store.showTransferQueue = true
            } label: {
                Label("Transfers", systemImage: "arrow.left.arrow.right.circle")
                    .font(.callout)
            }

            Spacer()

            Menu {
                Button { store.showCompanionPairing = true } label: {
                    Label("Companion Share", systemImage: "desktopcomputer")
                }
                Button { store.showRemoteConnect = true } label: {
                    Label("Connect Server…", systemImage: "server.rack")
                }
                Button { store.showProperties = true } label: {
                    Label("Properties", systemImage: "info.circle")
                }
                Button { store.showSettings = true } label: {
                    Label("Settings…", systemImage: "gearshape")
                }
            } label: {
                Image(systemName: "ellipsis.circle")
                    .font(.title3)
            }
            .accessibilityLabel("More actions")
        }
        .padding(.horizontal, 18)
        .padding(.vertical, 10)
        .background(.bar)
    }
    #endif

    // MARK: - KeyPath Binding Helper
    private func binding(for keyPath: ReferenceWritableKeyPath<ExplorerStore, Bool>) -> Binding<Bool> {
        Binding(
            get: { store[keyPath: keyPath] },
            set: { store[keyPath: keyPath] = $0 }
        )
    }
}
#endif
