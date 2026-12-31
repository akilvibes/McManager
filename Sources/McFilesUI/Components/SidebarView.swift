// SPDX-License-Identifier: MIT
#if canImport(SwiftUI)
import McFilesCore
import McFilesRemote
import SwiftUI

/// Adaptive Explorer sidebar displaying Quick Access, This Mac / On My iPhone,
/// Drives with mini capacity bars & FS badges, Android/MTP devices, Network & Companion, and Trash.
public struct SidebarView: View {
    @Bindable var store: ExplorerStore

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
                                .foregroundStyle(.orange)
                            VStack(alignment: .leading, spacing: 1) {
                                Text("Drive Doctor")
                                    .font(.callout.weight(.semibold))
                                    .foregroundStyle(.primary)
                                Text("\(store.attentionVolumeCount) drive\(store.attentionVolumeCount == 1 ? "" : "s") need attention")
                                    .font(.caption2)
                                    .foregroundStyle(.orange)
                            }
                            Spacer()
                            Image(systemName: "chevron.right")
                                .font(.caption2)
                                .foregroundStyle(.tertiary)
                        }
                        .padding(.vertical, 2)
                    }
                    .buttonStyle(.plain)
                }
            }

            Section("Quick Access") {
                ForEach(store.bookmarks, id: \.self) { url in
                    sidebarLocationRow(
                        title: PaneState.displayTitle(for: url),
                        systemImage: bookmarkIcon(for: url),
                        url: url
                    )
                    .contextMenu {
                        Button("Open in New Tab") {
                            store.newTab(at: url)
                        }
                        Button("Remove from Quick Access", role: .destructive) {
                            store.removeBookmark(url)
                        }
                    }
                }
            }

            #if os(macOS)
            Section("This Mac") {
                let home = ExplorerFormatting.defaultHomeURL()
                sidebarLocationRow(title: "Home", systemImage: "house", url: home)
                sidebarLocationRow(
                    title: "Applications",
                    systemImage: "square.grid.2x2",
                    url: URL(fileURLWithPath: "/Applications")
                )
                sidebarLocationRow(
                    title: "Root (/)",
                    systemImage: "macbook",
                    url: URL(fileURLWithPath: "/")
                )
            }
            #else
            Section("On My iPhone") {
                let docs = ExplorerFormatting.defaultHomeURL()
                sidebarLocationRow(title: "Documents", systemImage: "folder", url: docs)
                let tmp = FileManager.default.temporaryDirectory
                sidebarLocationRow(title: "Temporary", systemImage: "clock", url: tmp)
            }
            #endif

            Section("Drives") {
                ForEach(store.volumes) { volume in
                    driveRow(for: volume)
                }
            }

            Section("Android / Devices") {
                Button {
                    store.showToast("Plug in an Android phone or camera via USB (MTP/ADB discovery)")
                } label: {
                    HStack {
                        Label("USB Devices (MTP)", systemImage: "cable.connector")
                        Spacer()
                        FilesystemBadge(label: "Ready", isWarning: false)
                    }
                }
                .buttonStyle(.plain)
            }

            Section("Network & Companion") {
                Button {
                    store.showCompanionPairing = true
                } label: {
                    HStack {
                        Label("McFiles Mac Bridge", systemImage: "desktopcomputer")
                        Spacer()
                        if !store.companionHosts.isEmpty {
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
                            FilesystemBadge(label: server.protocolScheme.uppercased(), isWarning: false)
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
            }

            #if os(macOS)
            Section("Locations") {
                let trashURL = ExplorerFormatting.defaultHomeURL().appendingPathComponent(".Trash")
                sidebarLocationRow(title: "Trash", systemImage: "trash", url: trashURL)
            }
            #endif
        }
        .listStyle(.sidebar)
        .navigationTitle("McFiles")
    }

    private func sidebarLocationRow(title: String, systemImage: String, url: URL) -> some View {
        let isActive = store.currentURL.standardizedFileURL == url.standardizedFileURL
        return Button {
            store.navigate(to: url)
        } label: {
            Label(title, systemImage: systemImage)
                .fontWeight(isActive ? .semibold : .regular)
                .frame(maxWidth: .infinity, alignment: .leading)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .listRowBackground(
            isActive ? Color.accentColor.opacity(0.14) : Color.clear
        )
    }

    private func driveRow(for volume: VolumeInfo) -> some View {
        let isActive = volume.mountURL?.standardizedFileURL == store.currentURL.standardizedFileURL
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
                        .foregroundStyle(volume.needsAttention ? .orange : .secondary)
                    Text(volume.name)
                        .lineLimit(1)
                        .fontWeight(isActive ? .semibold : .regular)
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
                                    .fill(Color.primary.opacity(0.1))
                                Capsule()
                                    .fill(usedFraction > 0.9 ? Color.orange : Color.accentColor.opacity(0.75))
                                    .frame(width: max(2, proxy.size.width * usedFraction))
                            }
                        }
                        .frame(height: 3.5)

                        Text("\(ExplorerFormatting.byteCount(volume.freeBytes)) free")
                            .font(.caption2)
                            .foregroundStyle(.secondary)
                            .monospacedDigit()
                    }
                    .padding(.leading, 22)
                }
            }
            .padding(.vertical, 2)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .listRowBackground(isActive ? Color.accentColor.opacity(0.14) : Color.clear)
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
        case "downloads": return "arrow.down.circle"
        case "documents": return "doc.on.doc"
        case "pictures", "photos": return "photo"
        case "music": return "music.note"
        case "movies", "videos": return "film"
        default: return "star"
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
