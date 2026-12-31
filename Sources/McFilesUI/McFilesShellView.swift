// SPDX-License-Identifier: MIT
#if canImport(SwiftUI)
import McFilesCore
import SwiftUI

/// Adaptive root shell previewing McFiles' Windows-Explorer-simple layout
/// shared across macOS and iOS/iPadOS.
public struct McFilesShellView: View {
    @State private var currentURL: URL = {
        #if os(macOS)
        return FileManager.default.homeDirectoryForCurrentUser
        #else
        return FileManager.default.urls(for: .documentDirectory, in: .userDomainMask).first
            ?? URL(fileURLWithPath: NSHomeDirectory())
        #endif
    }()
    @State private var filterText = ""
    @State private var viewMode: FileViewMode = .details
    @State private var isDualPaneEnabled = false
    @State private var keybindingPreset: KeybindingPreset = .macNative

    public init() {}

    public var body: some View {
        NavigationSplitView {
            List {
                Section("Quick Access") {
                    Label("Desktop", systemImage: "menubar.dock.rectangle")
                    Label("Downloads", systemImage: "arrow.down.circle")
                    Label("Documents", systemImage: "doc.on.doc")
                }
                Section("Drives") {
                    HStack {
                        Label("Macintosh HD", systemImage: "internaldrive")
                        Spacer()
                        FilesystemBadge(label: "APFS", isWarning: false)
                    }
                    HStack {
                        Label("External NTFS", systemImage: "externaldrive")
                        Spacer()
                        FilesystemBadge(label: "NTFS RO", isWarning: true)
                    }
                }
                Section("Network & Companion") {
                    Label("McFiles Mac Bridge", systemImage: "desktopcomputer")
                    Label("Connect Server…", systemImage: "server.rack")
                }
            }
            .navigationTitle("McFiles")
        } detail: {
            VStack(spacing: 0) {
                omnibarHeader
                Divider()
                explorerPlaceholderBody
                Divider()
                statusBarFooter
            }
        }
    }

    private var omnibarHeader: some View {
        HStack(spacing: 8) {
            Image(systemName: "folder.fill")
                .foregroundStyle(.secondary)
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 4) {
                    ForEach(PathTokenizer.breadcrumbs(for: currentURL)) { crumb in
                        Button(crumb.title) {
                            currentURL = crumb.url
                        }
                        .buttonStyle(.plain)
                        Image(systemName: "chevron.right")
                            .font(.caption2)
                            .foregroundStyle(.tertiary)
                    }
                }
            }
            Spacer()
            TextField("Filter folder…", text: $filterText)
                .textFieldStyle(.roundedBorder)
                .frame(maxWidth: 200)
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 8)
    }

    private var explorerPlaceholderBody: some View {
        VStack(spacing: 12) {
            Image(systemName: "externaldrive.badge.checkmark")
                .font(.system(size: 40))
                .foregroundStyle(.secondary)
            Text("McFiles Scaffold Ready")
                .font(.title3.weight(.semibold))
            Text("UX: Windows File Explorer · Shortcuts: \(keybindingPreset == .macNative ? "Native macOS (Return rename, ⌘O open, ⌘X/V cut)" : "Windows Explorer (F2 rename, Return open)")")
                .font(.callout)
                .foregroundStyle(.secondary)
            Text("Next: wire LocalFileSystemProvider, NSTableView Details grid, Drive Doctor, and TransferEngine on macOS/Xcode.")
                .font(.footnote)
                .foregroundStyle(.tertiary)
                .multilineTextAlignment(.center)
                .frame(maxWidth: 420)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .padding()
    }

    private var statusBarFooter: some View {
        HStack {
            Text("0 items")
            Spacer()
            Text(viewMode.rawValue.capitalized)
            if isDualPaneEnabled {
                Text("· Dual Pane")
            }
            FilesystemBadge(label: "APFS", isWarning: false)
        }
        .font(.caption)
        .foregroundStyle(.secondary)
        .padding(.horizontal, 12)
        .padding(.vertical, 6)
    }
}

/// Compact pill displaying the volume's filesystem and health state.
public struct FilesystemBadge: View {
    public let label: String
    public let isWarning: Bool

    public init(label: String, isWarning: Bool) {
        self.label = label
        self.isWarning = isWarning
    }

    public var body: some View {
        Text(label)
            .font(.caption2.weight(.medium))
            .padding(.horizontal, 6)
            .padding(.vertical, 2)
            .background(isWarning ? Color.orange.opacity(0.2) : Color.secondary.opacity(0.15))
            .foregroundStyle(isWarning ? Color.orange : Color.secondary)
            .clipShape(Capsule())
    }
}
#endif
