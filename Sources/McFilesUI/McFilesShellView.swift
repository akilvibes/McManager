// SPDX-License-Identifier: MIT
#if canImport(SwiftUI)
import McFilesCore
import McFilesDiagnostics
import SwiftUI

/// Full adaptive root shell for McFiles (FileFlow design system):
/// - **macOS & iPadOS (regular width):** Chrome/Win11 tab bar, single-row `48pt` Command Toolbar,
///   Breadcrumb Address Bar, `232pt` Sidebar, Home Dashboard / Search Results / Details-first Explorer,
///   toggleable Preview Pane, floating Transfer Speed HUD, and live Status Bar.
/// - **iPhone (compact width):** `NavigationStack` + sticky thumb-friendly bottom action bar.
public struct McFilesShellView: View {
    private let externalStore: ExplorerStore?
    @State private var fallbackStore: ExplorerStore

    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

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
        .preferredColorScheme(boundStore.appearanceMode.preferredColorScheme)
        .tint(boundStore.accentColor)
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
        .sheet(isPresented: binding(for: \.showDuplicateFinder)) {
            DuplicateFinderSheet(store: boundStore)
        }
        .sheet(isPresented: binding(for: \.showStorageUsage)) {
            StorageUsageSheet(store: boundStore)
        }
        .sheet(isPresented: binding(for: \.showSettings)) {
            SettingsSheet(store: boundStore)
        }
        .sheet(isPresented: binding(for: \.showMTPDevices)) {
            MTPDevicesSheet(coordinator: boundStore.hardwareDiagnostics) { deviceURL in
                boundStore.showMTPDevices = false
                boundStore.showToast("MTP device path ready: \(deviceURL.path)")
            }
        }
        .sheet(isPresented: binding(for: \.showShortcutEditor)) {
            ShortcutEditorView(shortcutStore: boundStore.shortcutStore) { newPreset in
                boundStore.keybindingPreset = newPreset
            }
        }
        .sheet(
            item: Binding(
                get: { boundStore.activeConflictPrompt },
                set: { newValue in
                    if newValue == nil, boundStore.activeConflictPrompt != nil {
                        boundStore.resolveConflict(ConflictResolutionDecision(action: .cancel, applyToAll: false))
                    }
                }
            )
        ) { prompt in
            ConflictResolutionSheet(prompt: prompt) { decision in
                boundStore.resolveConflict(decision)
            }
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
                .navigationSplitViewColumnWidth(
                    min: ExplorerTokens.sidebarMinWidth,
                    ideal: ExplorerTokens.sidebarWidth,
                    max: ExplorerTokens.sidebarMaxWidth
                )
        } detail: {
            VStack(spacing: 0) {
                tabBarStrip(store: store)
                Divider()
                    .overlay(ExplorerTokens.divider(for: colorScheme))
                CommandToolbarView(store: store)
                Divider()
                    .overlay(ExplorerTokens.divider(for: colorScheme))
                if !store.isDualPaneEnabled {
                    OmnibarView(store: store, slot: .primary, showsFilterField: true)
                    Divider()
                        .overlay(ExplorerTokens.divider(for: colorScheme))
                }
                if let warningVolume = store.attentionVolume {
                    driveAttentionBanner(for: warningVolume, store: store)
                    Divider()
                        .overlay(ExplorerTokens.divider(for: colorScheme))
                }

                ZStack(alignment: .bottomTrailing) {
                    HStack(spacing: 0) {
                        ExplorerSplitContainerView(store: store)
                            .frame(maxWidth: .infinity, maxHeight: .infinity)
                        if store.showPreviewPane && !store.currentPane.isHome && !store.isSearchMode {
                            Divider()
                                .overlay(ExplorerTokens.divider(for: colorScheme))
                            PreviewPaneView(store: store)
                                .frame(width: ExplorerTokens.previewPaneWidth)
                        }
                    }

                    // Floating Transfer Speed HUD matching `ux_ref_2_details_transfer_preview.png`
                    if let activeJob = store.activeTransferJobs.first, !store.isTransferHUDDismissed {
                        TransferSpeedHUD(store: store, job: activeJob)
                            .padding(ExplorerTokens.spaceLG)
                            .transition(reduceMotion ? .opacity : .move(edge: .bottom).combined(with: .opacity))
                    }
                }
                .animation(reduceMotion ? nil : .easeOut(duration: ExplorerTokens.crispTransitionDuration), value: store.isTransferHUDDismissed)

                Divider()
                    .overlay(ExplorerTokens.divider(for: colorScheme))
                StatusBarView(store: store)
            }
            .background(ExplorerTokens.background(for: colorScheme))
        }
    }

    // MARK: - Chrome / Win11 Tab Bar Strip
    private func tabBarStrip(store: ExplorerStore) -> some View {
        HStack(spacing: 4) {
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 4) {
                    ForEach(Array(store.tabs.enumerated()), id: \.element.id) { index, tab in
                        let isActive = index == store.safeActiveTabIndex
                        let iconName = tab.isHome ? "house.fill" : "folder.fill"
                        let iconTint = isActive ? store.accentColor : ExplorerTokens.textSecondary(for: colorScheme)

                        HStack(spacing: 6) {
                            Image(systemName: iconName)
                                .font(.system(size: 11))
                                .foregroundStyle(iconTint)
                            Text(store.isSearchMode && isActive ? "Search Results" : tab.title)
                                .font(.system(size: 12, weight: isActive ? .semibold : .regular))
                                .foregroundStyle(isActive ? ExplorerTokens.textPrimary(for: colorScheme) : ExplorerTokens.textSecondary(for: colorScheme))
                                .lineLimit(1)
                            if store.tabs.count > 1 {
                                Button {
                                    store.closeTab(at: index)
                                } label: {
                                    Image(systemName: "xmark")
                                        .font(.system(size: 9, weight: .semibold))
                                        .foregroundStyle(ExplorerTokens.textSecondary(for: colorScheme))
                                }
                                .buttonStyle(.plain)
                                .accessibilityLabel("Close tab \(tab.title)")
                            }
                        }
                        .padding(.horizontal, 12)
                        .padding(.vertical, 6)
                        .background(
                            RoundedRectangle(cornerRadius: ExplorerTokens.controlRadius, style: .continuous)
                                .fill(isActive ? ExplorerTokens.surface(for: colorScheme) : Color.primary.opacity(0.03))
                        )
                        .overlay(
                            RoundedRectangle(cornerRadius: ExplorerTokens.controlRadius, style: .continuous)
                                .strokeBorder(isActive ? ExplorerTokens.divider(for: colorScheme) : Color.clear, lineWidth: 1)
                        )
                        .contentShape(Rectangle())
                        .onTapGesture {
                            store.selectTab(at: index)
                        }
                        .dropDestination(for: URL.self) { droppedURLs, _ in
                            guard !tab.isHome else { return false }
                            return store.handleDrop(urls: droppedURLs, to: tab.currentURL)
                        }
                        .contextMenu {
                            Button("Duplicate Tab") {
                                store.duplicateTab(at: index)
                            }
                            if index > 0 {
                                Button("Move Tab Left") {
                                    store.moveTab(from: index, to: index - 1)
                                }
                            }
                            if index < store.tabs.count - 1 {
                                Button("Move Tab Right") {
                                    store.moveTab(from: index, to: index + 1)
                                }
                            }
                            Divider()
                            if store.tabs.count > 1 {
                                Button("Close Other Tabs") {
                                    store.closeOtherTabs(keepingIndex: index)
                                }
                                Button("Close Tab", role: .destructive) {
                                    store.closeTab(at: index)
                                }
                            }
                        }
                        .accessibilityAddTraits(isActive ? .isSelected : [])
                    }
                }
            }

            Button {
                store.newTab()
            } label: {
                Image(systemName: "plus")
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundStyle(ExplorerTokens.textSecondary(for: colorScheme))
                    .frame(width: 26, height: 24)
            }
            .buttonStyle(.plain)
            .help("New Tab (⌘T)")
            .accessibilityLabel("New tab")

            Spacer(minLength: 4)

            Button {
                store.showCommandPalette = true
            } label: {
                HStack(spacing: 3) {
                    Image(systemName: "command")
                    Text("K")
                }
                .font(.system(size: 11, weight: .medium, design: .monospaced))
                .foregroundStyle(ExplorerTokens.textSecondary(for: colorScheme))
                .padding(.horizontal, 7)
                .padding(.vertical, 4)
                .background(
                    RoundedRectangle(cornerRadius: 6, style: .continuous)
                        .fill(ExplorerTokens.surface(for: colorScheme))
                )
                .overlay(
                    RoundedRectangle(cornerRadius: 6, style: .continuous)
                        .strokeBorder(ExplorerTokens.divider(for: colorScheme), lineWidth: 1)
                )
            }
            .buttonStyle(.plain)
            .help("Command Palette (⌘⇧P / ⌘K)")
            .accessibilityLabel("Open command palette")
        }
        .padding(.horizontal, ExplorerTokens.spaceMD)
        .padding(.vertical, 6)
        .background(ExplorerTokens.background(for: colorScheme))
    }

    // MARK: - Inline Drive Doctor Attention Banner
    private func driveAttentionBanner(for volume: VolumeInfo, store: ExplorerStore) -> some View {
        let report = DiagnosticRuleEvaluator.evaluate(volume: volume)
        let toneColor = report.doNotInitializeWarning ? ExplorerTokens.danger : ExplorerTokens.warning
        return HStack(spacing: 10) {
            Image(systemName: report.doNotInitializeWarning ? "hand.raised.fill" : "exclamationmark.triangle.fill")
                .foregroundStyle(toneColor)
            VStack(alignment: .leading, spacing: 1) {
                Text("\(volume.name) — \(report.headline)")
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(ExplorerTokens.textPrimary(for: colorScheme))
                Text(report.doNotInitializeWarning ? "Do NOT click Initialize or Erase. Inspect safely first." : "McManager kept this drive safe.")
                    .font(.caption2)
                    .foregroundStyle(ExplorerTokens.textSecondary(for: colorScheme))
            }
            Spacer()
            Button("Inspect Safely") {
                store.openDriveDoctor(for: volume)
            }
            .buttonStyle(.borderedProminent)
            .tint(toneColor)
            .controlSize(.small)

            Button("Dismiss") {
                store.dismissBanner(for: volume.id)
            }
            .buttonStyle(.bordered)
            .controlSize(.small)
        }
        .padding(.horizontal, ExplorerTokens.spaceMD)
        .padding(.vertical, 7)
        .background(toneColor.opacity(0.09))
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

                if store.isSearchMode {
                    SearchResultsView(store: store)
                } else if store.currentPane.isHome {
                    HomeDashboardView(store: store)
                } else {
                    OmnibarView(store: store, slot: .primary, showsFilterField: false)
                    Divider()
                    FileBrowserPaneView(store: store, slot: .primary)
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                }

                Divider()
                mobileBottomBar(store: store)
            }
            .navigationTitle(store.isSearchMode ? "Search" : store.currentPane.title)
            .navigationBarTitleDisplayMode(.inline)
            .searchable(
                text: Binding(
                    get: { store.isSearchMode ? store.searchQuery : store.currentPane.filterText },
                    set: { value in
                        if value.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                            store.clearSearch()
                            store.setFilterText("")
                        } else {
                            store.performSearch(value)
                        }
                    }
                ),
                prompt: "Search files…"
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
                Button { store.navigateHome() } label: {
                    Label("Home", systemImage: "house")
                }
                Button { store.showDuplicateFinder = true } label: {
                    Label("Find Duplicates…", systemImage: "square.on.square.dashed")
                }
                Button { store.showStorageUsage = true } label: {
                    Label("Storage Usage…", systemImage: "chart.pie")
                }
                Divider()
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
