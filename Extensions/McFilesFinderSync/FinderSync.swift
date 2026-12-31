// SPDX-License-Identifier: MIT
#if os(macOS)
import AppKit
import FinderSync
import Foundation

/// Finder Sync extension adding an "Open in McFiles" context menu and toolbar item
/// so users can jump straight from Finder/Desktop into McFiles at the exact directory.
final class FinderSync: FIFinderSync {
    private static let hostAppBundleIdentifier = "io.mcfiles.app"

    override init() {
        super.init()
        let homeURL = FileManager.default.homeDirectoryForCurrentUser
        let volumesURL = URL(fileURLWithPath: "/Volumes", isDirectory: true)
        FIFinderSyncController.default().directoryURLs = [homeURL, volumesURL]
    }

    override var toolbarItemName: String {
        "Open in McFiles"
    }

    override var toolbarItemToolTip: String {
        "Open the current folder in McFiles Explorer"
    }

    override var toolbarItemImage: NSImage {
        NSImage(systemSymbolName: "folder.badge.gearshape", accessibilityDescription: "Open in McFiles")
            ?? NSImage()
    }

    override func menu(for menuKind: FIMenuKind) -> NSMenu {
        let menu = NSMenu(title: "McFiles")
        let item = NSMenuItem(
            title: "Open in McFiles",
            action: #selector(openInMcFiles(_:)),
            keyEquivalent: ""
        )
        item.image = NSImage(systemSymbolName: "folder.fill", accessibilityDescription: nil)
        item.target = self
        menu.addItem(item)
        return menu
    }

    @objc private func openInMcFiles(_ sender: AnyObject?) {
        let controller = FIFinderSyncController.default()
        let targetURL = controller.selectedItemURLs()?.first
            ?? controller.targetedURL()
            ?? FileManager.default.homeDirectoryForCurrentUser

        var isDir: ObjCBool = false
        let directoryURL: URL
        if FileManager.default.fileExists(atPath: targetURL.path, isDirectory: &isDir), !isDir.boolValue {
            directoryURL = targetURL.deletingLastPathComponent()
        } else {
            directoryURL = targetURL
        }

        // Prefer custom URL scheme to reuse an already-running McFiles window.
        var components = URLComponents()
        components.scheme = "mcfiles"
        components.host = "open"
        components.queryItems = [URLQueryItem(name: "path", value: directoryURL.path)]

        if let deepLink = components.url, NSWorkspace.shared.open(deepLink) {
            return
        }

        if let appURL = NSWorkspace.shared.urlForApplication(withBundleIdentifier: Self.hostAppBundleIdentifier) {
            let config = NSWorkspace.OpenConfiguration()
            config.activates = true
            NSWorkspace.shared.open([directoryURL], withApplicationAt: appURL, configuration: config) { _, _ in }
        }
    }
}
#endif
