// SPDX-License-Identifier: MIT
#if canImport(SwiftUI)
import McFilesCore
import SwiftUI

/// Unified Windows-Explorer-style Omnibar combining Back/Forward/Up/Refresh,
/// clickable breadcrumb chips, editable POSIX path field (`⌘L` / `~` expansion),
/// and inline live folder filter.
public struct OmnibarView: View {
    @Bindable var store: ExplorerStore
    public let slot: PaneSlot
    public var showsFilterField: Bool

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

    public var body: some View {
        HStack(spacing: 8) {
            navigationButtons
            addressBarPill
            if showsFilterField {
                filterField
            }
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 7)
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
                Image(systemName: "chevron.backward")
                    .frame(width: 24, height: 24)
            }
            .buttonStyle(.borderless)
            .disabled(!pane.canGoBack)
            .help(store.keybindingPreset == .macNative ? "Back (⌘[)" : "Back (Alt+←)")
            .accessibilityLabel("Back")

            Button {
                store.goForward(in: slot)
            } label: {
                Image(systemName: "chevron.forward")
                    .frame(width: 24, height: 24)
            }
            .buttonStyle(.borderless)
            .disabled(!pane.canGoForward)
            .help(store.keybindingPreset == .macNative ? "Forward (⌘])" : "Forward (Alt+→)")
            .accessibilityLabel("Forward")

            Button {
                store.goUp(in: slot)
            } label: {
                Image(systemName: "arrow.up")
                    .frame(width: 24, height: 24)
            }
            .buttonStyle(.borderless)
            .disabled(!pane.canGoUp)
            .help(store.keybindingPreset == .macNative ? "Enclosing Folder (⌘↑)" : "Up (Alt+↑)")
            .accessibilityLabel("Up one folder")

            Button {
                store.refresh(in: slot)
            } label: {
                if pane.isLoading {
                    ProgressView()
                        .controlSize(.small)
                        .frame(width: 24, height: 24)
                } else {
                    Image(systemName: "arrow.clockwise")
                        .frame(width: 24, height: 24)
                }
            }
            .buttonStyle(.borderless)
            .help(store.keybindingPreset == .macNative ? "Refresh (⌘R)" : "Refresh (F5)")
            .accessibilityLabel("Refresh folder")
        }
    }

    private var addressBarPill: some View {
        HStack(spacing: 6) {
            Button {
                store.toggleBookmark(for: pane.currentURL)
            } label: {
                Image(systemName: store.bookmarks.contains(pane.currentURL.standardizedFileURL) ? "star.fill" : "folder.fill")
                    .foregroundStyle(store.bookmarks.contains(pane.currentURL.standardizedFileURL) ? Color.accentColor : .secondary)
                    .font(.subheadline)
            }
            .buttonStyle(.plain)
            .help("Pin or unpin current folder in Quick Access")
            .accessibilityLabel("Toggle bookmark")

            if isEditingPath {
                TextField("Enter path (supports ~/)", text: $pathDraft)
                    .textFieldStyle(.plain)
                    .font(.callout.monospaced())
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

                Button {
                    let target = pathDraft
                    isEditingPath = false
                    store.navigateFromOmnibar(target, in: slot)
                } label: {
                    Image(systemName: "arrow.right.circle.fill")
                        .foregroundStyle(Color.accentColor)
                }
                .buttonStyle(.plain)
                .accessibilityLabel("Go to path")
            } else {
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 3) {
                        let crumbs = PathTokenizer.breadcrumbs(for: pane.currentURL)
                        ForEach(Array(crumbs.enumerated()), id: \.element.id) { index, crumb in
                            if index > 0 {
                                Image(systemName: "chevron.right")
                                    .font(.system(size: 9, weight: .semibold))
                                    .foregroundStyle(.tertiary)
                            }
                            Button(crumb.title) {
                                store.navigate(to: crumb.url, in: slot)
                            }
                            .buttonStyle(.plain)
                            .font(.callout.weight(index == crumbs.count - 1 ? .medium : .regular))
                            .foregroundStyle(index == crumbs.count - 1 ? .primary : .secondary)
                            .padding(.horizontal, 5)
                            .padding(.vertical, 2)
                            .background(
                                RoundedRectangle(cornerRadius: 5, style: .continuous)
                                    .fill(Color.primary.opacity(index == crumbs.count - 1 ? 0.06 : 0.0))
                            )
                        }
                    }
                    .padding(.vertical, 2)
                }
                .contentShape(Rectangle())
                .onTapGesture {
                    beginEditingPath()
                }
                Spacer(minLength: 0)
                Button {
                    beginEditingPath()
                } label: {
                    Image(systemName: "pencil")
                        .font(.caption2)
                        .foregroundStyle(.tertiary)
                }
                .buttonStyle(.plain)
                .help("Edit path (⌘L)")
                .accessibilityLabel("Edit address bar path")
            }
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 5)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(
            RoundedRectangle(cornerRadius: 8, style: .continuous)
                .fill(.quaternary.opacity(0.45))
        )
        .overlay(
            RoundedRectangle(cornerRadius: 8, style: .continuous)
                .strokeBorder(isEditingPath ? Color.accentColor.opacity(0.7) : Color.primary.opacity(0.08), lineWidth: 1)
        )
    }

    private var filterField: some View {
        HStack(spacing: 5) {
            Image(systemName: "magnifyingglass")
                .font(.caption)
                .foregroundStyle(.secondary)
            TextField(
                "Filter…",
                text: Binding(
                    get: { store.pane(for: slot).filterText },
                    set: { store.setFilterText($0, in: slot) }
                )
            )
            .textFieldStyle(.plain)
            .font(.callout)
            .focused($isSearchFieldFocused)

            if !pane.filterText.isEmpty {
                Button {
                    store.setFilterText("", in: slot)
                } label: {
                    Image(systemName: "xmark.circle.fill")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
                .buttonStyle(.plain)
                .accessibilityLabel("Clear filter")
            }
        }
        .padding(.horizontal, 8)
        .padding(.vertical, 5)
        .frame(minWidth: 130, maxWidth: 200)
        .background(
            RoundedRectangle(cornerRadius: 8, style: .continuous)
                .fill(.quaternary.opacity(0.45))
        )
        .overlay(
            RoundedRectangle(cornerRadius: 8, style: .continuous)
                .strokeBorder(isSearchFieldFocused ? Color.accentColor.opacity(0.7) : Color.primary.opacity(0.08), lineWidth: 1)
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
#endif
