// SPDX-License-Identifier: MIT
#if canImport(SwiftUI)
import McFilesCore
import SwiftUI

/// Gallery View featuring a large central async preview card, previous/next navigation,
/// a bottom scrollable horizontal filmstrip, and a persisted thumbnail size slider.
public struct GalleryView: View {
    @Bindable var store: ExplorerStore
    public let slot: PaneSlot
    public var onQuickLook: (([URL], Int) -> Void)?

    @AppStorage("io.mcfiles.galleryThumbnailSize") private var thumbnailSize: Double = 76
    @Environment(\.colorScheme) private var colorScheme
    @State private var loadedDimensions: String?

    public init(
        store: ExplorerStore,
        slot: PaneSlot = .primary,
        onQuickLook: (([URL], Int) -> Void)? = nil
    ) {
        self.store = store
        self.slot = slot
        self.onQuickLook = onQuickLook
    }

    private var pane: PaneState {
        store.pane(for: slot)
    }

    private var items: [FileItem] {
        store.filteredItems(for: pane)
    }

    private var activeIndex: Int {
        guard !items.isEmpty else { return 0 }
        if let matchIndex = items.firstIndex(where: { pane.selectedIDs.contains($0.id) }) {
            return matchIndex
        }
        return 0
    }

    private var activeItem: FileItem? {
        items.indices.contains(activeIndex) ? items[activeIndex] : nil
    }

    private var clampedThumbnailSize: CGFloat {
        CGFloat(min(max(thumbnailSize, 48), 140))
    }

    public var body: some View {
        Group {
            if let item = activeItem {
                VStack(spacing: 0) {
                    heroPreviewStage(for: item)
                        .frame(maxWidth: .infinity, maxHeight: .infinity)

                    Divider()
                        .overlay(ExplorerTokens.divider(for: colorScheme))

                    metadataActionStrip(for: item)

                    Divider()
                        .overlay(ExplorerTokens.divider(for: colorScheme))

                    filmstripContainer
                }
                .onChange(of: item.id) { _, _ in
                    loadedDimensions = nil
                }
            } else {
                emptyGalleryState
            }
        }
        .background(ExplorerTokens.background(for: colorScheme))
        .dropDestination(for: URL.self) { droppedURLs, _ in
            store.handleDrop(urls: droppedURLs, to: pane.currentURL)
        }
    }

    // MARK: - Large Central Async Preview Card
    private func heroPreviewStage(for item: FileItem) -> some View {
        ZStack {
            RoundedRectangle(cornerRadius: ExplorerTokens.cardRadius, style: .continuous)
                .fill(ExplorerTokens.surface(for: colorScheme))
                .overlay(
                    RoundedRectangle(cornerRadius: ExplorerTokens.cardRadius, style: .continuous)
                        .strokeBorder(ExplorerTokens.divider(for: colorScheme), lineWidth: 1)
                )

            Group {
                if ExplorerImageLoader.isImage(item: item) {
                    GalleryAsyncPreviewImage(
                        url: item.url,
                        maxPixelDimension: 1400,
                        contentMode: .fit,
                        onDimensionsLoaded: { dims in
                            loadedDimensions = dims
                        }
                    )
                    .padding(ExplorerTokens.spaceMD)
                } else {
                    nonImageHeroCard(for: item)
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .clipShape(RoundedRectangle(cornerRadius: ExplorerTokens.cardRadius, style: .continuous))
            .opacity(itemOpacity(for: item))
            .contentShape(Rectangle())
            .onTapGesture(count: 2) {
                store.focusedPaneSlot = slot
                store.openItem(item, in: slot)
            }

            if items.count > 1 {
                navigationOverlay
            }

            stageBadgesOverlay(for: item)
        }
        .padding(ExplorerTokens.spaceLG)
    }

    private func nonImageHeroCard(for item: FileItem) -> some View {
        let style = FileBadgeStyle.style(for: item)
        return VStack(spacing: ExplorerTokens.spaceMD) {
            FileTypeBadgeIcon(item: item, size: 84)

            VStack(spacing: 4) {
                Text(item.displayName)
                    .font(.title3.weight(.semibold))
                    .foregroundStyle(ExplorerTokens.textPrimary(for: colorScheme))
                    .multilineTextAlignment(.center)
                    .lineLimit(2)
                    .textSelection(.enabled)

                HStack(spacing: 6) {
                    Text(style.label)
                        .font(.system(size: 11, weight: .semibold, design: .monospaced))
                        .padding(.horizontal, 7)
                        .padding(.vertical, 2)
                        .background(style.background)
                        .foregroundStyle(style.tint)
                        .clipShape(Capsule())

                    Text(
                        item.typeDescription.isEmpty
                            ? (item.isDirectoryLike ? "Folder" : "File")
                            : item.typeDescription
                    )
                        .font(.callout)
                        .foregroundStyle(ExplorerTokens.textSecondary(for: colorScheme))
                }
            }
        }
        .padding(ExplorerTokens.spaceXL)
    }

    private var navigationOverlay: some View {
        HStack {
            stepButton(systemName: "chevron.left", label: "Previous item", enabled: activeIndex > 0) {
                selectIndex(activeIndex - 1)
            }
            Spacer()
            stepButton(systemName: "chevron.right", label: "Next item", enabled: activeIndex < items.count - 1) {
                selectIndex(activeIndex + 1)
            }
        }
        .padding(.horizontal, ExplorerTokens.spaceMD)
    }

    private func stepButton(
        systemName: String,
        label: String,
        enabled: Bool,
        action: @escaping () -> Void
    ) -> some View {
        Button(action: action) {
            Image(systemName: systemName)
                .font(.system(size: 14, weight: .semibold))
                .foregroundStyle(ExplorerTokens.textPrimary(for: colorScheme))
                .frame(width: 34, height: 34)
                .background(
                    Circle()
                        .fill(ExplorerTokens.surface(for: colorScheme).opacity(0.88))
                )
                .overlay(
                    Circle()
                        .strokeBorder(ExplorerTokens.divider(for: colorScheme), lineWidth: 1)
                )
        }
        .buttonStyle(.plain)
        .disabled(!enabled)
        .opacity(enabled ? 1.0 : 0.35)
        .accessibilityLabel(label)
    }

    private func stageBadgesOverlay(for item: FileItem) -> some View {
        VStack {
            HStack {
                if let dims = loadedDimensions, ExplorerImageLoader.isImage(item: item) {
                    badgePill(dims)
                }
                Spacer()
                badgePill("\(activeIndex + 1) of \(items.count)")
            }
            .padding(ExplorerTokens.spaceMD)
            Spacer()
        }
        .allowsHitTesting(false)
    }

    private func badgePill(_ text: String) -> some View {
        Text(text)
            .font(.system(size: 11, weight: .medium, design: .monospaced).monospacedDigit())
            .foregroundStyle(ExplorerTokens.textPrimary(for: colorScheme))
            .padding(.horizontal, 8)
            .padding(.vertical, 3)
            .background(
                Capsule()
                    .fill(ExplorerTokens.surface(for: colorScheme).opacity(0.86))
            )
            .overlay(
                Capsule()
                    .strokeBorder(ExplorerTokens.divider(for: colorScheme), lineWidth: 1)
            )
    }

    // MARK: - Active Item Metadata & Action Strip
    private func metadataActionStrip(for item: FileItem) -> some View {
        HStack(spacing: ExplorerTokens.spaceMD) {
            FileTypeBadgeIcon(item: item, size: 22)

            VStack(alignment: .leading, spacing: 2) {
                Text(item.displayName)
                    .font(.system(size: 14, weight: .semibold))
                    .foregroundStyle(ExplorerTokens.textPrimary(for: colorScheme))
                    .lineLimit(1)
                    .truncationMode(.middle)
                    .textSelection(.enabled)

                HStack(spacing: 6) {
                    Text(item.isDirectoryLike ? "Folder" : ExplorerFormatting.byteCount(item.sizeBytes))
                    Text("·")
                    Text(ExplorerFormatting.shortDate(item.modifiedAt))
                    if let firstTag = item.tags.first {
                        let color = ExplorerTagOption.color(forTagName: firstTag)
                        HStack(spacing: 4) {
                            Circle()
                                .fill(color)
                                .frame(width: 6, height: 6)
                            Text(firstTag)
                                .font(.system(size: 10, weight: .medium, design: .rounded))
                        }
                        .padding(.horizontal, 6)
                        .padding(.vertical, 1)
                        .background(Capsule().fill(color.opacity(0.14)))
                    }
                }
                .font(.caption)
                .foregroundStyle(ExplorerTokens.textSecondary(for: colorScheme))
            }

            if !WindowsFilenameSanitizer.issues(for: item.name).isEmpty {
                Label("Windows Name Warning", systemImage: "exclamationmark.triangle.fill")
                    .font(.caption2.weight(.semibold))
                    .foregroundStyle(ExplorerTokens.warning)
                    .padding(.horizontal, 8)
                    .padding(.vertical, 3)
                    .background(Capsule().fill(ExplorerTokens.warning.opacity(0.14)))
            }

            Spacer(minLength: 8)

            HStack(spacing: ExplorerTokens.spaceSM) {
                Button {
                    triggerQuickLook(for: item)
                } label: {
                    Label("Quick Look", systemImage: "eye")
                }
                .buttonStyle(.bordered)
                .controlSize(.small)

                Button {
                    store.setSelection([item.id], in: slot)
                    store.showProperties = true
                } label: {
                    Label("Info", systemImage: "info.circle")
                }
                .buttonStyle(.bordered)
                .controlSize(.small)

                Button {
                    store.focusedPaneSlot = slot
                    store.openItem(item, in: slot)
                } label: {
                    Label("Open", systemImage: "arrow.up.forward.square")
                }
                .buttonStyle(.borderedProminent)
                .tint(store.accentColor)
                .controlSize(.small)
            }
        }
        .padding(.horizontal, ExplorerTokens.spaceLG)
        .padding(.vertical, 10)
        .background(ExplorerTokens.surface(for: colorScheme))
    }

    // MARK: - Bottom Scrollable Horizontal Filmstrip & Thumbnail Slider
    private var filmstripContainer: some View {
        VStack(spacing: 0) {
            ScrollViewReader { proxy in
                ScrollView(.horizontal, showsIndicators: true) {
                    LazyHStack(spacing: 10) {
                        ForEach(items) { item in
                            GalleryFilmstripTile(
                                item: item,
                                isSelected: activeItem?.id == item.id || pane.selectedIDs.contains(item.id),
                                size: clampedThumbnailSize,
                                accentColor: store.accentColor,
                                opacity: itemOpacity(for: item),
                                onSelect: { handleFilmstripTap(item: item) },
                                onOpen: {
                                    store.focusedPaneSlot = slot
                                    store.openItem(item, in: slot)
                                },
                                onDropURLs: { dropped in
                                    guard item.isDirectoryLike else { return false }
                                    return store.handleDrop(urls: dropped, to: item.url)
                                },
                                contextMenu: { filmstripContextMenu(for: item) }
                            )
                            .id(item.id)
                        }
                    }
                    .padding(.horizontal, ExplorerTokens.spaceLG)
                    .padding(.vertical, ExplorerTokens.spaceMD)
                }
                .onChange(of: activeItem?.id) { _, newID in
                    guard let newID else { return }
                    withAnimation(.easeInOut(duration: ExplorerTokens.crispTransitionDuration)) {
                        proxy.scrollTo(newID, anchor: .center)
                    }
                }
            }

            Divider()
                .overlay(ExplorerTokens.divider(for: colorScheme).opacity(0.65))

            filmstripFooter
        }
        .background(ExplorerTokens.surface(for: colorScheme))
    }

    private var filmstripFooter: some View {
        HStack(spacing: ExplorerTokens.spaceMD) {
            Text("\(items.count) \(items.count == 1 ? "item" : "items")")
                .font(.caption)
                .foregroundStyle(ExplorerTokens.textSecondary(for: colorScheme))
                .monospacedDigit()

            Spacer()

            HStack(spacing: 8) {
                Image(systemName: "photo")
                    .font(.caption2)
                    .foregroundStyle(ExplorerTokens.textSecondary(for: colorScheme))
                Slider(value: $thumbnailSize, in: 48...140, step: 4)
                    .frame(width: 150)
                    .controlSize(.small)
                    .accessibilityLabel("Filmstrip thumbnail size")
                Image(systemName: "photo.fill")
                    .font(.caption)
                    .foregroundStyle(ExplorerTokens.textSecondary(for: colorScheme))
                Text("\(Int(clampedThumbnailSize)) pt")
                    .font(.system(size: 10, design: .monospaced).monospacedDigit())
                    .foregroundStyle(ExplorerTokens.textSecondary(for: colorScheme))
                    .frame(width: 40, alignment: .trailing)
            }
        }
        .padding(.horizontal, ExplorerTokens.spaceLG)
        .padding(.vertical, 6)
    }

    // MARK: - Empty State
    private var emptyGalleryState: some View {
        VStack(spacing: 10) {
            Image(systemName: "photo.on.rectangle.angled")
                .font(.system(size: 38))
                .foregroundStyle(ExplorerTokens.textSecondary(for: colorScheme).opacity(0.55))
            Text(pane.filterText.isEmpty ? "No items to display in Gallery" : "No matches for \"\(pane.filterText)\"")
                .font(.headline)
                .foregroundStyle(ExplorerTokens.textSecondary(for: colorScheme))
            if !pane.filterText.isEmpty {
                Button("Clear Filter") {
                    store.setFilterText("", in: slot)
                }
                .buttonStyle(.bordered)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .padding()
    }

    // MARK: - Helpers
    private func selectIndex(_ index: Int) {
        guard items.indices.contains(index) else { return }
        store.focusedPaneSlot = slot
        store.setSelection([items[index].id], in: slot)
    }

    private func triggerQuickLook(for item: FileItem) {
        if let onQuickLook {
            onQuickLook(items.map(\.url), activeIndex)
        } else {
            store.quickLookURL = item.url
        }
    }

    private func handleFilmstripTap(item: FileItem) {
        store.focusedPaneSlot = slot
        #if os(macOS)
        if NSEvent.modifierFlags.contains(.command) {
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

    private func itemOpacity(for item: FileItem) -> Double {
        if item.isCutGhost { return 0.42 }
        if item.isHidden { return 0.65 }
        return 1.0
    }

    @ViewBuilder
    private func filmstripContextMenu(for item: FileItem) -> some View {
        Button {
            store.openItem(item, in: slot)
        } label: {
            Label("Open", systemImage: "arrow.up.forward.app")
        }
        Button {
            store.setSelection([item.id], in: slot)
            triggerQuickLook(for: item)
        } label: {
            Label("Quick Look", systemImage: "eye")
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
            store.copyPathOfSelected()
        } label: {
            Label("Copy Path", systemImage: "link")
        }
        Divider()
        Button {
            store.setSelection([item.id], in: slot)
            store.showProperties = true
        } label: {
            Label("Properties", systemImage: "info.circle")
        }
        Button(role: .destructive) {
            store.setSelection([item.id], in: slot)
            store.moveSelectedToTrash()
        } label: {
            Label("Move to Trash", systemImage: "trash")
        }
    }
}

private struct GalleryFilmstripTile<MenuContent: View>: View {
    let item: FileItem
    let isSelected: Bool
    let size: CGFloat
    let accentColor: Color
    let opacity: Double
    let onSelect: () -> Void
    let onOpen: () -> Void
    let onDropURLs: ([URL]) -> Bool
    @ViewBuilder let contextMenu: () -> MenuContent

    @Environment(\.colorScheme) private var colorScheme

    var body: some View {
        VStack(spacing: 4) {
            ZStack(alignment: .topTrailing) {
                RoundedRectangle(cornerRadius: ExplorerTokens.controlRadius, style: .continuous)
                    .fill(ExplorerTokens.background(for: colorScheme))
                    .frame(width: size, height: size)
                    .overlay {
                        if ExplorerImageLoader.isImage(item: item) {
                            GalleryAsyncPreviewImage(
                                url: item.url,
                                maxPixelDimension: max(220, size * 2.5),
                                contentMode: .fill
                            )
                            .frame(width: size, height: size)
                            .clipped()
                            .clipShape(
                                RoundedRectangle(cornerRadius: ExplorerTokens.controlRadius, style: .continuous)
                            )
                        } else {
                            FileTypeBadgeIcon(item: item, size: max(22, size * 0.44))
                        }
                    }
                    .overlay(
                        RoundedRectangle(cornerRadius: ExplorerTokens.controlRadius, style: .continuous)
                            .strokeBorder(
                                isSelected ? accentColor : ExplorerTokens.divider(for: colorScheme),
                                lineWidth: isSelected ? 2.5 : 1
                            )
                    )

                if isSelected {
                    Image(systemName: "checkmark.circle.fill")
                        .font(.system(size: 13))
                        .foregroundStyle(.white, accentColor)
                        .padding(4)
                }
            }

            if size >= 64 {
                Text(item.displayName)
                    .font(.system(size: 10, weight: isSelected ? .semibold : .regular))
                    .foregroundStyle(isSelected ? accentColor : ExplorerTokens.textSecondary(for: colorScheme))
                    .lineLimit(1)
                    .truncationMode(.middle)
                    .frame(width: size)
            }
        }
        .opacity(opacity)
        .contentShape(Rectangle())
        .onTapGesture(count: 2, perform: onOpen)
        .onTapGesture(count: 1, perform: onSelect)
        .contextMenu { contextMenu() }
        .draggable(item.url)
        .dropDestination(for: URL.self) { droppedURLs, _ in
            onDropURLs(droppedURLs)
        }
        .accessibilityAddTraits(isSelected ? .isSelected : [])
        .accessibilityLabel(item.displayName)
    }
}

/// Async off-main-actor image decoder with cancellation protection for fast filmstrip scrubbing.
private struct GalleryAsyncPreviewImage: View {
    let url: URL
    let maxPixelDimension: CGFloat
    let contentMode: ContentMode
    var onDimensionsLoaded: ((String) -> Void)?

    @State private var loadedImage: Image?
    @State private var isLoading = true

    var body: some View {
        Group {
            if let loadedImage {
                if contentMode == .fit {
                    loadedImage
                        .resizable()
                        .scaledToFit()
                } else {
                    loadedImage
                        .resizable()
                        .scaledToFill()
                }
            } else if isLoading {
                ZStack {
                    Color.primary.opacity(0.03)
                    ProgressView()
                        .controlSize(.small)
                }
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
            isLoading = true
            loadedImage = nil

            let result = await Task.detached(priority: .utility) { () -> (Data, String?)? in
                guard !Task.isCancelled,
                      let data = ExplorerImageLoader.readImageData(at: url) else {
                    return nil
                }
                let dims = ExplorerImageLoader.imageDimensionsString(from: data)
                return (data, dims)
            }.value

            guard !Task.isCancelled else { return }
            isLoading = false

            if let result {
                loadedImage = ExplorerImageLoader.makeImage(from: result.0, maxPixelDimension: maxPixelDimension)
                if let dims = result.1 {
                    onDimensionsLoaded?(dims)
                }
            }
        }
    }
}
#endif
