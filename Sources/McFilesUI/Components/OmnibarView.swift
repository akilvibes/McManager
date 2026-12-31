// SPDX-License-Identifier: MIT
#if canImport(SwiftUI)
import McFilesCore
import SwiftUI

/// FileFlow-styled Breadcrumb Address Bar matching `ux_ref_2_details_transfer_preview.png`:
/// `← → ↑  [This Mac › … › Folder  ▾ ↻]  [Search <Folder> 🔍]`
public struct OmnibarView: View {
    @Bindable var store: ExplorerStore
    public let slot: PaneSlot
    public var showsFilterField: Bool

    @Environment(\.colorScheme) private var colorScheme
    @State private var isEditingPath = false
    @State private var pathDraft = ""
    @FocusState private var isPathFieldFocused: Bool
    @FocusState private var isSearchFieldFocused: Bool

    public init(store: ExplorerStore, slot: PaneSlot = .primary, showsFilterField: Bool = true) {
        self.store = store
        self.slot = slot
        self.showsFilterField = showsFilterField
    }

    private var pane: PaneState {
        store.pane(for: slot)
    }

    private var isFocusedSlot: Bool {
        !store.isDualPaneEnabled || store.focusedPaneSlot == slot
    }

    private var searchPlaceholder: String {
        if pane.isHome {
            return "Search files"
        }
        return "Search \(pane.title)"
    }

    private var pathSuggestions: [URL] {
        let candidates = store.bookmarks + pane.items.filter(\.isDirectoryLike).map(\.url) + store.volumes.compactMap(\.mountURL)
        return store.backend.autocomplete(
            input: pathDraft,
            candidates: candidates,
            homeDirectory: ExplorerFormatting.defaultHomeURL(),
            limit: 6
        )
    }

    public var body: some View {
        HStack(spacing: ExplorerTokens.spaceSM) {
            navigationButtons
            addressBarPill
            if showsFilterField {
                searchBox
            }
        }
        .padding(.horizontal, ExplorerTokens.spaceMD)
        .padding(.vertical, 7)
        .background(ExplorerTokens.background(for: colorScheme))
        .onChange(of: store.omnibarEditRequestToken) { _, _ in
            guard isFocusedSlot else { return }
            beginEditingPath()
        }
        .onChange(of: store.searchFocusRequestToken) { _, _ in
            guard isFocusedSlot, showsFilterField else { return }
            isSearchFieldFocused = true
        }
        .onChange(of: isPathFieldFocused) { _, focused in
            if !focused && isEditingPath {
                isEditingPath = false
            }
        }
    }

    private var navigationButtons: some View {
        HStack(spacing: 2) {
            Button {
                store.goBack(in: slot)
            } label: {
                Image(systemName: "arrow.left")
                    .font(.system(size: 12, weight: .medium))
                    .frame(width: 26, height: 26)
            }
            .buttonStyle(.borderless)
            .disabled(!pane.canGoBack && !store.isSearchMode)
            .help(store.keybindingPreset == .macNative ? "Back (⌘[)" : "Back (Alt+←)")
            .accessibilityLabel("Back")

            Button {
                store.goForward(in: slot)
            } label: {
                Image(systemName: "arrow.right")
                    .font(.system(size: 12, weight: .medium))
                    .frame(width: 26, height: 26)
            }
            .buttonStyle(.borderless)
            .disabled(!pane.canGoForward)
            .help(store.keybindingPreset == .macNative ? "Forward (⌘])" : "Forward (Alt+→)")
            .accessibilityLabel("Forward")

            Button {
                store.goUp(in: slot)
            } label: {
                Image(systemName: "arrow.up")
                    .font(.system(size: 12, weight: .medium))
                    .frame(width: 26, height: 26)
            }
            .buttonStyle(.borderless)
            .disabled(!pane.canGoUp || pane.isHome)
            .help(store.keybindingPreset == .macNative ? "Enclosing Folder (⌘↑)" : "Up (Alt+↑)")
            .accessibilityLabel("Up one folder")
        }
    }

    private var addressBarPill: some View {
        HStack(spacing: 6) {
            if pane.isHome {
                Image(systemName: "house.fill")
                    .font(.caption)
                    .foregroundStyle(store.accentColor)
            } else {
                Button {
                    store.toggleBookmark(for: pane.currentURL)
                } label: {
                    let isPinned = store.bookmarks.contains(pane.currentURL.standardizedFileURL)
                    Image(systemName: isPinned ? "pin.fill" : "internaldrive")
                        .foregroundStyle(isPinned ? store.accentColor : ExplorerTokens.textSecondary(for: colorScheme))
                        .font(.caption)
                }
                .buttonStyle(.plain)
                .help("Pin or unpin current folder in Quick Access")
                .accessibilityLabel("Toggle Quick Access pin")
            }

            if isEditingPath {
                TextField("Enter path (supports ~/)", text: $pathDraft)
                    .textFieldStyle(.plain)
                    .font(.system(size: 13, design: .monospaced))
                    .focused($isPathFieldFocused)
                    .onSubmit {
                        let target = pathDraft
                        isEditingPath = false
                        store.navigateFromOmnibar(target, in: slot)
                    }
                    #if os(macOS)
                    .onExitCommand {
                        isEditingPath = false
                    }
                    #endif
                    .popover(
                        isPresented: Binding(
                            get: { isEditingPath && !pathSuggestions.isEmpty },
                            set: { _ in }
                        ),
                        arrowEdge: .bottom
                    ) {
                        VStack(alignment: .leading, spacing: 2) {
                            ForEach(pathSuggestions, id: \.self) { url in
                                Button {
                                    pathDraft = url.path
                                    isEditingPath = false
                                    store.navigate(to: url, in: slot)
                                } label: {
                                    HStack(spacing: 6) {
                                        Image(systemName: "folder")
                                            .font(.caption)
                                            .foregroundStyle(store.accentColor)
                                        Text(url.path)
                                            .font(.caption.monospaced())
                                            .lineLimit(1)
                                    }
                                    .frame(maxWidth: .infinity, alignment: .leading)
                                    .padding(.horizontal, 8)
                                    .padding(.vertical, 4)
                                }
                                .buttonStyle(.plain)
                            }
                        }
                        .padding(6)
                        .frame(minWidth: 280)
                    }

                Button {
                    let target = pathDraft
                    isEditingPath = false
                    store.navigateFromOmnibar(target, in: slot)
                } label: {
                    Image(systemName: "arrow.right.circle.fill")
                        .foregroundStyle(store.accentColor)
                }
                .buttonStyle(.plain)
                .accessibilityLabel("Go to path")
            } else {
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 3) {
                        if pane.isHome {
                            Text("Home")
                                .font(.system(size: 13, weight: .medium))
                                .foregroundStyle(ExplorerTokens.textPrimary(for: colorScheme))
                                .padding(.horizontal, 4)
                        } else {
                            let crumbs = PathTokenizer.breadcrumbs(for: pane.currentURL)
                            ForEach(Array(crumbs.enumerated()), id: \.element.id) { index, crumb in
                                if index > 0 {
                                    Image(systemName: "chevron.right")
                                        .font(.system(size: 9, weight: .semibold))
                                        .foregroundStyle(ExplorerTokens.textSecondary(for: colorScheme).opacity(0.65))
                                }
                                Button(crumb.title) {
                                    store.navigate(to: crumb.url, in: slot)
                                }
                                .buttonStyle(.plain)
                                .font(.system(size: 13, weight: index == crumbs.count - 1 ? .semibold : .regular))
                                .foregroundStyle(
                                    index == crumbs.count - 1
                                        ? ExplorerTokens.textPrimary(for: colorScheme)
                                        : ExplorerTokens.textSecondary(for: colorScheme)
                                )
                                .padding(.horizontal, 5)
                                .padding(.vertical, 2)
                                .background(
                                    RoundedRectangle(cornerRadius: 5, style: .continuous)
                                        .fill(index == crumbs.count - 1 ? Color.primary.opacity(0.05) : Color.clear)
                                )
                            }
                        }
                    }
                    .padding(.vertical, 2)
                }
                .contentShape(Rectangle())
                .onTapGesture {
                    beginEditingPath()
                }

                Spacer(minLength: 4)

                // Quick locations dropdown chevron
                Menu {
                    Button {
                        store.navigateHome(in: slot)
                    } label: {
                        Label("Home", systemImage: "house")
                    }
                    Divider()
                    ForEach(store.bookmarks, id: \.self) { url in
                        Button {
                            store.navigate(to: url, in: slot)
                        } label: {
                            Label(PaneState.displayTitle(for: url), systemImage: "folder")
                        }
                    }
                    Divider()
                    Button {
                        beginEditingPath()
                    } label: {
                        Label("Edit Path…", systemImage: "pencil")
                    }
                } label: {
                    Image(systemName: "chevron.down")
                        .font(.system(size: 10, weight: .semibold))
                        .foregroundStyle(ExplorerTokens.textSecondary(for: colorScheme))
                        .frame(width: 20, height: 20)
                }
                .omnibarBorderlessMenu()
                .fixedSize()
                .accessibilityLabel("Quick path locations")

                Button {
                    store.refresh(in: slot)
                } label: {
                    if pane.isLoading {
                        ProgressView()
                            .controlSize(.mini)
                            .frame(width: 20, height: 20)
                    } else {
                        Image(systemName: "arrow.clockwise")
                            .font(.system(size: 11, weight: .medium))
                            .foregroundStyle(ExplorerTokens.textSecondary(for: colorScheme))
                            .frame(width: 20, height: 20)
                    }
                }
                .buttonStyle(.plain)
                .help(store.keybindingPreset == .macNative ? "Refresh (⌘R)" : "Refresh (F5)")
                .accessibilityLabel("Refresh folder")
            }
        }
        .padding(.horizontal, 10)
        .frame(minHeight: 32)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(
            RoundedRectangle(cornerRadius: ExplorerTokens.controlRadius, style: .continuous)
                .fill(ExplorerTokens.surface(for: colorScheme))
        )
        .overlay(
            RoundedRectangle(cornerRadius: ExplorerTokens.controlRadius, style: .continuous)
                .strokeBorder(
                    isEditingPath ? store.accentColor.opacity(0.75) : ExplorerTokens.divider(for: colorScheme),
                    lineWidth: 1
                )
        )
    }

    private var searchBox: some View {
        HStack(spacing: 6) {
            TextField(
                searchPlaceholder,
                text: Binding(
                    get: {
                        store.isSearchMode ? store.searchQuery : store.pane(for: slot).filterText
                    },
                    set: { newValue in
                        if store.isSearchMode {
                            store.performSearch(newValue)
                        } else {
                            store.setFilterText(newValue, in: slot)
                        }
                    }
                )
            )
            .textFieldStyle(.plain)
            .font(.system(size: 13))
            .focused($isSearchFieldFocused)
            .onSubmit {
                let query = store.isSearchMode ? store.searchQuery : store.pane(for: slot).filterText
                if !query.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                    store.performSearch(query)
                }
            }

            if (store.isSearchMode && !store.searchQuery.isEmpty) || !pane.filterText.isEmpty {
                Button {
                    if store.isSearchMode {
                        store.clearSearch()
                    } else {
                        store.setFilterText("", in: slot)
                    }
                } label: {
                    Image(systemName: "xmark.circle.fill")
                        .font(.caption)
                        .foregroundStyle(ExplorerTokens.textSecondary(for: colorScheme))
                }
                .buttonStyle(.plain)
                .accessibilityLabel("Clear search")
            } else {
                Image(systemName: "magnifyingglass")
                    .font(.system(size: 12, weight: .medium))
                    .foregroundStyle(ExplorerTokens.textSecondary(for: colorScheme))
            }
        }
        .padding(.horizontal, 10)
        .frame(minWidth: 170, maxWidth: 230, minHeight: 32)
        .background(
            RoundedRectangle(cornerRadius: ExplorerTokens.controlRadius, style: .continuous)
                .fill(ExplorerTokens.surface(for: colorScheme))
        )
        .overlay(
            RoundedRectangle(cornerRadius: ExplorerTokens.controlRadius, style: .continuous)
                .strokeBorder(
                    isSearchFieldFocused ? store.accentColor.opacity(0.75) : ExplorerTokens.divider(for: colorScheme),
                    lineWidth: 1
                )
        )
    }

    private func beginEditingPath() {
        let home = ExplorerFormatting.defaultHomeURL().path
        let current = pane.currentURL.path
        if current == home {
            pathDraft = "~"
        } else if current.hasPrefix(home + "/") {
            pathDraft = "~" + String(current.dropFirst(home.count))
        } else {
            pathDraft = current
        }
        isEditingPath = true
        isPathFieldFocused = true
    }
}

private extension View {
    @ViewBuilder
    func omnibarBorderlessMenu() -> some View {
        #if os(macOS)
        self.menuStyle(.borderlessButton)
        #else
        self
        #endif
    }
}
#endif
