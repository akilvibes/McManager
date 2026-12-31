// SPDX-License-Identifier: MIT
#if canImport(SwiftUI)
import McFilesCore
import McFilesRemote
import SwiftUI

/// Adaptive FileFlow Explorer sidebar (`232pt` default) matching `ux_ref_2_details_transfer_preview.png`:
/// Quick Access (w/ pushpins), This Mac / Drives (capacity bars & FS badges), Android/MTP Devices,
/// Cloud Services (real detected folders), Colored Tags, and Trash.
public struct SidebarView: View {
    @Bindable var store: ExplorerStore
    @Environment(\.colorScheme) private var colorScheme

    public init(store: ExplorerStore) {
        self.store = store
    }

    public var body: some View {
        List {
            if store.attentionVolumeCount > 0 {
                Section {
                    Button {
                        if let firstIssue = store.volumes.first(where: \.needsAttention) {
                            store.openDriveDoctor(for: firstIssue)
                        }
                    } label: {
                        HStack(spacing: 8) {
                            Image(systemName: "stethoscope")
                                .foregroundStyle(ExplorerTokens.warning)
                            VStack(alignment: .leading, spacing: 1) {
                                Text("Drive Doctor")
                                    .font(.callout.weight(.semibold))
                                    .foregroundStyle(ExplorerTokens.textPrimary(for: colorScheme))
                                Text("\(store.attentionVolumeCount) drive\(store.attentionVolumeCount == 1 ? "" : "s") need attention")
                                    .font(.caption2)
                                    .foregroundStyle(ExplorerTokens.warning)
                            }
                            Spacer()
                            Image(systemName: "chevron.right")
                                .font(.caption2)
                                .foregroundStyle(ExplorerTokens.textSecondary(for: colorScheme))
                        }
                        .padding(.vertical, 2)
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel("Drive Doctor, \(store.attentionVolumeCount) drives need attention")
                }
            }

            // Quick Access w/ pushpin icons
            Section {
                homeRow
                ForEach(store.bookmarks, id: \.self) { url in
                    pinnedQuickAccessRow(url: url)
                }
                .onMove { indices, destination in
                    store.moveBookmark(from: indices, to: destination)
                }
            } header: {
                Label("Quick Access", systemImage: "star.fill")
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(ExplorerTokens.textSecondary(for: colorScheme))
            }

            // This Mac / Drives
            #if os(macOS)
            Section {
                ForEach(store.volumes) { volume in
                    driveRow(for: volume)
                }
                sidebarLocationRow(
                    title: "Applications",
                    systemImage: "square.grid.2x2",
                    url: URL(fileURLWithPath: "/Applications")
                )
            } header: {
                Label("This Mac", systemImage: "desktopcomputer")
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(ExplorerTokens.textSecondary(for: colorScheme))
            }
            #else
            Section("On My Device") {
                ForEach(store.volumes) { volume in
                    driveRow(for: volume)
                }
                let docs = ExplorerFormatting.defaultHomeURL()
                sidebarLocationRow(title: "Documents", systemImage: "folder", url: docs)
                let tmp = FileManager.default.temporaryDirectory
                sidebarLocationRow(title: "Temporary", systemImage: "clock", url: tmp)
            }
            #endif

            // Android / MTP Devices
            Section {
                Button {
                    store.openMTPDevices()
                } label: {
                    HStack {
                        Label("USB Devices (MTP)", systemImage: "cable.connector")
                        Spacer()
                        if store.hardwareDiagnostics.hasActiveMTPConflicts {
                            FilesystemBadge(label: "Conflict", tone: .warning)
                        } else if !store.hardwareDiagnostics.allConnectedDevices.isEmpty {
                            FilesystemBadge(label: "\(store.hardwareDiagnostics.allConnectedDevices.count)", tone: .positive)
                        } else {
                            FilesystemBadge(label: "Ready", tone: .neutral)
                        }
                    }
                }
                .buttonStyle(.plain)
                .accessibilityLabel("USB MTP Devices")
            } header: {
                Text("Devices")
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(ExplorerTokens.textSecondary(for: colorScheme))
            }

            // Cloud Services (only real detected local cloud roots)
            if !store.cloudServices.isEmpty {
                Section {
                    ForEach(store.cloudServices, id: \.url) { service in
                        sidebarLocationRow(
                            title: service.name,
                            systemImage: service.symbol,
                            url: service.url
                        )
                    }
                } header: {
                    Text("Cloud Services")
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(ExplorerTokens.textSecondary(for: colorScheme))
                }
            }

            // Network & Companion
            Section {
                Button {
                    store.showCompanionPairing = true
                } label: {
                    HStack {
                        Label("McManager Mac Bridge", systemImage: "iphone.radiowaves.left.and.right")
                        Spacer()
                        if store.companion.isRunning {
                            FilesystemBadge(label: "Live", tone: .positive)
                        } else if !store.companionHosts.isEmpty {
                            FilesystemBadge(label: "\(store.companionHosts.count)", tone: .positive)
                        }
                    }
                }
                .buttonStyle(.plain)

                ForEach(store.remoteServers) { server in
                    Button {
                        store.showToast("Opening \(server.connectionURLString)…")
                        store.showRemoteConnect = true
                    } label: {
                        HStack {
                            Label(server.displayName, systemImage: "externaldrive.connected.to.line.below")
                            Spacer()
                            FilesystemBadge(label: server.protocolScheme.uppercased(), tone: .neutral)
                        }
                    }
                    .buttonStyle(.plain)
                    .contextMenu {
                        Button("Remove Server", role: .destructive) {
                            store.removeRemoteServer(id: server.id)
                        }
                    }
                }

                Button {
                    store.showRemoteConnect = true
                } label: {
                    Label("Connect Server…", systemImage: "server.rack")
                }
                .buttonStyle(.plain)
            } header: {
                Text("Network")
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(ExplorerTokens.textSecondary(for: colorScheme))
            }

            // Colored Tags
            Section {
                ForEach(ExplorerTagOption.defaults) { tag in
                    tagRow(tag)
                }
            } header: {
                Label("Tags", systemImage: "tag.fill")
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(ExplorerTokens.textSecondary(for: colorScheme))
            }

            #if os(macOS)
            Section {
                let trashURL = ExplorerFormatting.defaultHomeURL().appendingPathComponent(".Trash")
                sidebarLocationRow(title: "Trash", systemImage: "trash", url: trashURL)
            }
            #endif
        }
        .listStyle(.sidebar)
        .navigationTitle("McManager")
    }

    private var homeRow: some View {
        let isActive = store.currentPane.isHome && !store.isSearchMode
        return Button {
            store.navigateHome()
        } label: {
            HStack(spacing: 8) {
                Image(systemName: isActive ? "house.fill" : "house")
                    .foregroundStyle(isActive ? store.accentColor : ExplorerTokens.textSecondary(for: colorScheme))
                    .frame(width: 18)
                Text("Home")
                    .fontWeight(isActive ? .semibold : .regular)
                    .foregroundStyle(ExplorerTokens.textPrimary(for: colorScheme))
                Spacer()
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .listRowBackground(
            RoundedRectangle(cornerRadius: ExplorerTokens.controlRadius, style: .continuous)
                .fill(isActive ? ExplorerTokens.accentSoft(for: store.accentColor, colorScheme: colorScheme) : Color.clear)
        )
        .accessibilityAddTraits(isActive ? .isSelected : [])
    }

    private func pinnedQuickAccessRow(url: URL) -> some View {
        let isActive = !store.currentPane.isHome && !store.isSearchMode && store.currentURL.standardizedFileURL == url.standardizedFileURL
        return HStack(spacing: 8) {
            Button {
                store.navigate(to: url)
            } label: {
                HStack(spacing: 8) {
                    Image(systemName: bookmarkIcon(for: url))
                        .foregroundStyle(isActive ? store.accentColor : bookmarkColor(for: url))
                        .frame(width: 18)
                    Text(PaneState.displayTitle(for: url))
                        .fontWeight(isActive ? .semibold : .regular)
                        .foregroundStyle(ExplorerTokens.textPrimary(for: colorScheme))
                        .lineLimit(1)
                    Spacer(minLength: 2)
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)

            Button {
                store.removeBookmark(url)
                store.showToast("Unpinned \(PaneState.displayTitle(for: url))")
            } label: {
                Image(systemName: "pin.fill")
                    .font(.system(size: 9))
                    .foregroundStyle(ExplorerTokens.textSecondary(for: colorScheme).opacity(0.65))
                    .rotationEffect(.degrees(45))
            }
            .buttonStyle(.plain)
            .help("Unpin from Quick Access")
            .accessibilityLabel("Unpin \(PaneState.displayTitle(for: url))")
        }
        .listRowBackground(
            RoundedRectangle(cornerRadius: ExplorerTokens.controlRadius, style: .continuous)
                .fill(isActive ? ExplorerTokens.accentSoft(for: store.accentColor, colorScheme: colorScheme) : Color.clear)
        )
        .contextMenu {
            Button("Open in New Tab") {
                store.newTab(at: url)
            }
            Button("Unpin from Quick Access", role: .destructive) {
                store.removeBookmark(url)
            }
        }
        .dropDestination(for: URL.self) { droppedURLs, _ in
            store.handleDrop(urls: droppedURLs, to: url)
        }
    }

    private func sidebarLocationRow(title: String, systemImage: String, url: URL) -> some View {
        let isActive = !store.currentPane.isHome && !store.isSearchMode && store.currentURL.standardizedFileURL == url.standardizedFileURL
        return Button {
            store.navigate(to: url)
        } label: {
            Label(title, systemImage: systemImage)
                .fontWeight(isActive ? .semibold : .regular)
                .foregroundStyle(ExplorerTokens.textPrimary(for: colorScheme))
                .frame(maxWidth: .infinity, alignment: .leading)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .listRowBackground(
            RoundedRectangle(cornerRadius: ExplorerTokens.controlRadius, style: .continuous)
                .fill(isActive ? ExplorerTokens.accentSoft(for: store.accentColor, colorScheme: colorScheme) : Color.clear)
        )
        .dropDestination(for: URL.self) { droppedURLs, _ in
            store.handleDrop(urls: droppedURLs, to: url)
        }
        .accessibilityAddTraits(isActive ? .isSelected : [])
    }

    private func tagRow(_ tag: ExplorerTagOption) -> some View {
        let isActive = store.activeTagFilter == tag.name
        return Button {
            store.filterByTag(tag.name)
        } label: {
            HStack(spacing: 8) {
                Circle()
                    .fill(tag.color)
                    .frame(width: 9, height: 9)
                    .frame(width: 18)
                Text(tag.name)
                    .fontWeight(isActive ? .semibold : .regular)
                    .foregroundStyle(ExplorerTokens.textPrimary(for: colorScheme))
                Spacer()
                if isActive {
                    Image(systemName: "checkmark")
                        .font(.caption2.weight(.semibold))
                        .foregroundStyle(tag.color)
                }
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .listRowBackground(
            RoundedRectangle(cornerRadius: ExplorerTokens.controlRadius, style: .continuous)
                .fill(isActive ? tag.color.opacity(0.14) : Color.clear)
        )
        .accessibilityLabel("Filter by \(tag.name) tag")
        .accessibilityAddTraits(isActive ? .isSelected : [])
    }

    private func driveRow(for volume: VolumeInfo) -> some View {
        let isActive = !store.currentPane.isHome && !store.isSearchMode && volume.mountURL?.standardizedFileURL == store.currentURL.standardizedFileURL
        let usedFraction: Double = volume.totalBytes > 0
            ? min(1.0, max(0.0, Double(volume.usedBytes) / Double(volume.totalBytes)))
            : 0

        return Button {
            if let mountURL = volume.mountURL {
                store.navigate(to: mountURL)
            } else {
                store.openDriveDoctor(for: volume)
            }
        } label: {
            VStack(alignment: .leading, spacing: 4) {
                HStack(spacing: 6) {
                    Image(systemName: icon(for: volume.mediaKind))
                        .foregroundStyle(volume.needsAttention ? ExplorerTokens.warning : ExplorerTokens.textSecondary(for: colorScheme))
                    Text(volume.name)
                        .lineLimit(1)
                        .fontWeight(isActive ? .semibold : .regular)
                        .foregroundStyle(ExplorerTokens.textPrimary(for: colorScheme))
                    Spacer(minLength: 4)
                    FilesystemBadge(
                        label: ExplorerFormatting.volumeBadgeLabel(for: volume),
                        tone: ExplorerFormatting.badgeTone(for: volume)
                    )
                }

                if volume.totalBytes > 0 {
                    HStack(spacing: 6) {
                        GeometryReader { proxy in
                            ZStack(alignment: .leading) {
                                Capsule()
                                    .fill(Color.primary.opacity(0.10))
                                Capsule()
                                    .fill(usedFraction > 0.9 ? ExplorerTokens.warning : store.accentColor.opacity(0.80))
                                    .frame(width: max(2, proxy.size.width * usedFraction))
                            }
                        }
                        .frame(height: 3.5)

                        Text("\(ExplorerFormatting.byteCount(volume.freeBytes)) free")
                            .font(.system(size: 10, design: .monospaced).monospacedDigit())
                            .foregroundStyle(ExplorerTokens.textSecondary(for: colorScheme))
                    }
                    .padding(.leading, 22)
                }
            }
            .padding(.vertical, 2)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .listRowBackground(
            RoundedRectangle(cornerRadius: ExplorerTokens.controlRadius, style: .continuous)
                .fill(isActive ? ExplorerTokens.accentSoft(for: store.accentColor, colorScheme: colorScheme) : Color.clear)
        )
        .contextMenu {
            if let mountURL = volume.mountURL {
                Button("Open") { store.navigate(to: mountURL) }
                Button("Open in New Tab") { store.newTab(at: mountURL) }
            }
            Button("Inspect in Drive Doctor…") {
                store.openDriveDoctor(for: volume)
            }
            if volume.isEjectable, let onEject = store.onEjectVolume {
                Divider()
                Button("Eject \(volume.name)") {
                    onEject(volume)
                }
            }
        }
    }

    private func bookmarkIcon(for url: URL) -> String {
        switch url.lastPathComponent.lowercased() {
        case "desktop": return "menubar.dock.rectangle"
        case "downloads": return "arrow.down.circle.fill"
        case "documents": return "doc.text.fill"
        case "pictures", "photos": return "photo.fill"
        case "music": return "music.note"
        case "movies", "videos": return "film.fill"
        default: return "folder.fill"
        }
    }

    private func bookmarkColor(for url: URL) -> Color {
        switch url.lastPathComponent.lowercased() {
        case "documents": return Color(mcHex: ExplorerTokens.tileDocumentsHex)
        case "pictures", "photos": return Color(mcHex: ExplorerTokens.tilePicturesHex)
        case "downloads": return Color(mcHex: ExplorerTokens.tileDownloadsHex)
        case "music": return Color(mcHex: ExplorerTokens.tileMusicHex)
        default: return ExplorerTokens.textSecondary(for: colorScheme)
        }
    }

    private func icon(for kind: VolumeMediaKind) -> String {
        switch kind {
        case .internalSSD: return "internaldrive"
        case .externalSSD, .externalHDD: return "externaldrive"
        case .flashDrive: return "externaldrive.fill"
        case .sdCard: return "sdcard"
        case .diskImage: return "opticaldiscdrive"
        case .networkShare: return "server.rack"
        case .companionBridge: return "desktopcomputer"
        }
    }
}
#endif
