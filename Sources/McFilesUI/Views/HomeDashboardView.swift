// SPDX-License-Identifier: MIT
#if canImport(SwiftUI)
import McFilesCore
import SwiftUI

/// FileFlow-styled landing dashboard matching `explorer-screen-concepts.png` (Top-Left):
/// colorful Quick Access folder tiles, live Recent Files table, and a subtle Connected Drives strip.
public struct HomeDashboardView: View {
    @Bindable var store: ExplorerStore
    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var hoveredTileURL: URL?

    public init(store: ExplorerStore) {
        self.store = store
    }

    private var tiles: [(title: String, url: URL, hex: String, symbol: String)] {
        ExplorerFormatting.homeDashboardFolders()
    }

    public var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: ExplorerTokens.spaceXL) {
                headerRow
                quickAccessSection
                recentFilesSection
                if !store.volumes.isEmpty {
                    connectedDrivesStrip
                }
            }
            .padding(ExplorerTokens.spaceXL)
            .frame(maxWidth: 1_040, alignment: .leading)
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .background(ExplorerTokens.background(for: colorScheme))
        .onAppear {
            if store.recentFiles.isEmpty && !store.isLoadingHome {
                store.loadHomeDashboard()
            }
        }
    }

    // MARK: - Header
    private var headerRow: some View {
        HStack(alignment: .firstTextBaseline) {
            VStack(alignment: .leading, spacing: 2) {
                Text("Home")
                    .font(.system(size: 26, weight: .semibold, design: .default))
                    .foregroundStyle(ExplorerTokens.textPrimary(for: colorScheme))
                Text("Explore. Organise. Get more done.")
                    .font(.callout)
                    .foregroundStyle(ExplorerTokens.textSecondary(for: colorScheme))
            }
            Spacer()
            Button {
                store.loadHomeDashboard()
            } label: {
                if store.isLoadingHome {
                    ProgressView()
                        .controlSize(.small)
                } else {
                    Label("Refresh", systemImage: "arrow.clockwise")
                        .font(.callout)
                }
            }
            .buttonStyle(.bordered)
            .controlSize(.small)
            .accessibilityLabel("Refresh Home dashboard")
        }
    }

    // MARK: - Quick Access Tiles
    private var quickAccessSection: some View {
        VStack(alignment: .leading, spacing: ExplorerTokens.spaceMD) {
            HStack {
                Text("Quick Access")
                    .font(.system(size: 16, weight: .semibold))
                    .foregroundStyle(ExplorerTokens.textPrimary(for: colorScheme))
                Spacer()
                Button {
                    store.navigate(to: ExplorerFormatting.defaultHomeURL())
                } label: {
                    HStack(spacing: 4) {
                        Text("See all")
                        Image(systemName: "arrow.right")
                            .font(.caption.weight(.semibold))
                    }
                    .font(.callout.weight(.medium))
                    .foregroundStyle(store.accentColor)
                }
                .buttonStyle(.plain)
                .accessibilityLabel("See all folders")
            }

            let columns = [GridItem(.adaptive(minimum: 158, maximum: 230), spacing: ExplorerTokens.spaceLG)]
            LazyVGrid(columns: columns, spacing: ExplorerTokens.spaceLG) {
                ForEach(tiles, id: \.url) { tile in
                    quickAccessTile(tile)
                }
            }
        }
    }

    private func quickAccessTile(_ tile: (title: String, url: URL, hex: String, symbol: String)) -> some View {
        let tint = Color(mcHex: tile.hex)
        let count = store.homeTileCounts[tile.url.standardizedFileURL]
        let isHovered = hoveredTileURL == tile.url

        return Button {
            store.navigate(to: tile.url)
        } label: {
            VStack(alignment: .leading, spacing: ExplorerTokens.spaceMD) {
                ZStack(alignment: .bottomLeading) {
                    // Folder tab silhouette
                    RoundedRectangle(cornerRadius: 4, style: .continuous)
                        .fill(tint.opacity(0.85))
                        .frame(width: 28, height: 10)
                        .offset(y: -34)
                    RoundedRectangle(cornerRadius: 8, style: .continuous)
                        .fill(
                            LinearGradient(
                                colors: [tint.opacity(0.88), tint],
                                startPoint: .topLeading,
                                endPoint: .bottomTrailing
                            )
                        )
                        .frame(width: 64, height: 42)
                    Image(systemName: tile.symbol)
                        .font(.system(size: 16, weight: .semibold))
                        .foregroundStyle(.white.opacity(0.95))
                        .frame(width: 64, height: 42)
                }
                .padding(.top, 4)

                VStack(alignment: .leading, spacing: 2) {
                    Text(tile.title)
                        .font(.system(size: 14, weight: .semibold, design: .rounded))
                        .foregroundStyle(ExplorerTokens.textPrimary(for: colorScheme))
                        .lineLimit(1)
                    if let count {
                        Text("\(count) item\(count == 1 ? "" : "s")")
                            .font(.caption.monospacedDigit())
                            .foregroundStyle(ExplorerTokens.textSecondary(for: colorScheme))
                    } else {
                        Text("Open folder")
                            .font(.caption)
                            .foregroundStyle(ExplorerTokens.textSecondary(for: colorScheme))
                    }
                }
            }
            .padding(ExplorerTokens.spaceLG)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(
                RoundedRectangle(cornerRadius: ExplorerTokens.cardRadius, style: .continuous)
                    .fill(colorScheme == .dark ? ExplorerTokens.surface(for: colorScheme) : tint.opacity(isHovered ? 0.11 : 0.065))
            )
            .overlay(
                RoundedRectangle(cornerRadius: ExplorerTokens.cardRadius, style: .continuous)
                    .strokeBorder(isHovered ? tint.opacity(0.55) : ExplorerTokens.divider(for: colorScheme), lineWidth: 1)
            )
            .scaleEffect(isHovered && !reduceMotion ? 1.012 : 1.0)
            .animation(reduceMotion ? nil : .easeOut(duration: ExplorerTokens.crispTransitionDuration), value: isHovered)
        }
        .buttonStyle(.plain)
        .onHover { hovering in
            hoveredTileURL = hovering ? tile.url : nil
        }
        .contextMenu {
            Button("Open") { store.navigate(to: tile.url) }
            Button("Open in New Tab") { store.newTab(at: tile.url) }
            Button(store.bookmarks.contains(tile.url.standardizedFileURL) ? "Unpin from Quick Access" : "Pin to Quick Access") {
                store.toggleBookmark(for: tile.url)
            }
        }
        .accessibilityLabel("\(tile.title), \(count.map { "\($0) items" } ?? "folder")")
    }

    // MARK: - Recent Files Table
    private var recentFilesSection: some View {
        VStack(alignment: .leading, spacing: ExplorerTokens.spaceMD) {
            HStack {
                Text("Recent Files")
                    .font(.system(size: 16, weight: .semibold))
                    .foregroundStyle(ExplorerTokens.textPrimary(for: colorScheme))
                Spacer()
                Button {
                    let docs = ExplorerFormatting.homeDashboardFolders().first?.url ?? ExplorerFormatting.defaultHomeURL()
                    store.navigate(to: docs)
                } label: {
                    HStack(spacing: 4) {
                        Text("See all")
                        Image(systemName: "arrow.right")
                            .font(.caption.weight(.semibold))
                    }
                    .font(.callout.weight(.medium))
                    .foregroundStyle(store.accentColor)
                }
                .buttonStyle(.plain)
            }

            VStack(spacing: 0) {
                if store.recentFiles.isEmpty {
                    HStack(spacing: 10) {
                        Image(systemName: store.isLoadingHome ? "clock" : "doc.text.magnifyingglass")
                            .foregroundStyle(ExplorerTokens.textSecondary(for: colorScheme))
                        Text(store.isLoadingHome ? "Scanning recent files…" : "No recent files found in your standard folders yet.")
                            .font(.callout)
                            .foregroundStyle(ExplorerTokens.textSecondary(for: colorScheme))
                        Spacer()
                    }
                    .padding(ExplorerTokens.spaceLG)
                } else {
                    ForEach(Array(store.recentFiles.enumerated()), id: \.element.id) { index, entry in
                        recentFileRow(entry)
                        if index < store.recentFiles.count - 1 {
                            Divider()
                                .overlay(ExplorerTokens.divider(for: colorScheme))
                                .padding(.leading, 48)
                        }
                    }
                }
            }
            .background(
                RoundedRectangle(cornerRadius: ExplorerTokens.cardRadius, style: .continuous)
                    .fill(ExplorerTokens.surface(for: colorScheme))
            )
            .overlay(
                RoundedRectangle(cornerRadius: ExplorerTokens.cardRadius, style: .continuous)
                    .strokeBorder(ExplorerTokens.divider(for: colorScheme), lineWidth: 1)
            )
        }
    }

    private func recentFileRow(_ entry: RecentFileEntry) -> some View {
        Button {
            store.openItem(entry.item)
        } label: {
            HStack(spacing: ExplorerTokens.spaceMD) {
                FileTypeBadgeIcon(item: entry.item, size: 20)

                Text(entry.item.displayName)
                    .font(.system(size: 14, weight: .medium))
                    .foregroundStyle(ExplorerTokens.textPrimary(for: colorScheme))
                    .lineLimit(1)
                    .truncationMode(.middle)
                    .frame(maxWidth: .infinity, alignment: .leading)

                Text(entry.locationLabel)
                    .font(.system(size: 11, weight: .medium, design: .rounded))
                    .foregroundStyle(ExplorerTokens.textSecondary(for: colorScheme))
                    .padding(.horizontal, 8)
                    .padding(.vertical, 2)
                    .background(Capsule().fill(Color.primary.opacity(0.05)))

                Text(ExplorerFormatting.relativeDate(entry.item.modifiedAt))
                    .font(.system(size: 12))
                    .foregroundStyle(ExplorerTokens.textSecondary(for: colorScheme))
                    .frame(width: 92, alignment: .trailing)

                Text(ExplorerFormatting.byteCount(entry.item.sizeBytes))
                    .font(.system(size: 12, design: .monospaced).monospacedDigit())
                    .foregroundStyle(ExplorerTokens.textSecondary(for: colorScheme))
                    .frame(width: 82, alignment: .trailing)
            }
            .padding(.horizontal, ExplorerTokens.spaceLG)
            .frame(minHeight: ExplorerTokens.comfortableRowHeight)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .contextMenu {
            Button("Open") { store.openItem(entry.item) }
            Button("Reveal Containing Folder") {
                store.navigate(to: entry.item.url.deletingLastPathComponent())
            }
            Divider()
            Button("Quick Look") { store.quickLookURL = entry.item.url }
            Button("Properties") {
                store.navigate(to: entry.item.url.deletingLastPathComponent())
                store.setSelection([entry.item.url])
                store.showProperties = true
            }
        }
    }

    // MARK: - Connected Drives Mini-Summary Strip
    private var connectedDrivesStrip: some View {
        VStack(alignment: .leading, spacing: ExplorerTokens.spaceMD) {
            HStack {
                Text("Connected Drives")
                    .font(.system(size: 16, weight: .semibold))
                    .foregroundStyle(ExplorerTokens.textPrimary(for: colorScheme))
                Spacer()
                Button {
                    store.showStorageUsage = true
                } label: {
                    Label("Storage Usage", systemImage: "chart.pie")
                        .font(.callout.weight(.medium))
                        .foregroundStyle(store.accentColor)
                }
                .buttonStyle(.plain)
            }

            let columns = [GridItem(.adaptive(minimum: 220, maximum: 320), spacing: ExplorerTokens.spaceMD)]
            LazyVGrid(columns: columns, spacing: ExplorerTokens.spaceMD) {
                ForEach(store.volumes.prefix(4)) { volume in
                    driveSummaryCard(volume)
                }
            }
        }
    }

    private func driveSummaryCard(_ volume: VolumeInfo) -> some View {
        let fraction: Double = volume.totalBytes > 0
            ? min(1.0, max(0.0, Double(volume.usedBytes) / Double(volume.totalBytes)))
            : 0
        let barColor: Color = volume.needsAttention
            ? ExplorerTokens.warning
            : (fraction > 0.9 ? ExplorerTokens.danger : store.accentColor)

        return Button {
            if let mountURL = volume.mountURL {
                store.navigate(to: mountURL)
            } else {
                store.openDriveDoctor(for: volume)
            }
        } label: {
            VStack(alignment: .leading, spacing: ExplorerTokens.spaceSM) {
                HStack(spacing: ExplorerTokens.spaceSM) {
                    Image(systemName: volume.mediaKind == .internalSSD ? "internaldrive" : "externaldrive")
                        .foregroundStyle(volume.needsAttention ? ExplorerTokens.warning : store.accentColor)
                    Text(volume.name)
                        .font(.system(size: 13, weight: .semibold))
                        .foregroundStyle(ExplorerTokens.textPrimary(for: colorScheme))
                        .lineLimit(1)
                    Spacer()
                    FilesystemBadge(
                        label: ExplorerFormatting.volumeBadgeLabel(for: volume),
                        tone: ExplorerFormatting.badgeTone(for: volume)
                    )
                }

                GeometryReader { proxy in
                    ZStack(alignment: .leading) {
                        Capsule()
                            .fill(Color.primary.opacity(0.08))
                        Capsule()
                            .fill(barColor)
                            .frame(width: max(4, proxy.size.width * fraction))
                    }
                }
                .frame(height: 5)

                HStack {
                    Text("\(ExplorerFormatting.byteCount(volume.freeBytes)) free")
                        .font(.system(size: 11, design: .monospaced).monospacedDigit())
                        .foregroundStyle(ExplorerTokens.textSecondary(for: colorScheme))
                    Spacer()
                    if volume.totalBytes > 0 {
                        Text("\(Int((fraction * 100).rounded()))% used")
                            .font(.system(size: 11, design: .monospaced).monospacedDigit())
                            .foregroundStyle(ExplorerTokens.textSecondary(for: colorScheme))
                    }
                }
            }
            .padding(ExplorerTokens.spaceMD)
            .background(
                RoundedRectangle(cornerRadius: ExplorerTokens.cardRadius, style: .continuous)
                    .fill(ExplorerTokens.surface(for: colorScheme))
            )
            .overlay(
                RoundedRectangle(cornerRadius: ExplorerTokens.cardRadius, style: .continuous)
                    .strokeBorder(ExplorerTokens.divider(for: colorScheme), lineWidth: 1)
            )
        }
        .buttonStyle(.plain)
        .accessibilityLabel("\(volume.name), \(ExplorerFormatting.volumeBadgeLabel(for: volume)), \(ExplorerFormatting.byteCount(volume.freeBytes)) free")
    }
}
#endif
