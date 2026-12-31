// SPDX-License-Identifier: MIT
#if os(iOS)
import Foundation
import SwiftUI
import UIKit
import UniformTypeIdentifiers

/// Persists security-scoped folder bookmarks so external USB-C drives and
/// Files app directories remain accessible across iOS/iPadOS launches.
enum SecurityScopedBookmarkHelper {
    private static let defaultsKey = "io.mcfiles.ios.folderBookmarks"

    static func saveBookmark(for url: URL) throws {
        let accessed = url.startAccessingSecurityScopedResource()
        defer {
            if accessed {
                url.stopAccessingSecurityScopedResource()
            }
        }
        let bookmark = try url.bookmarkData(
            options: .minimalBookmark,
            includingResourceValuesForKeys: nil,
            relativeTo: nil
        )
        var existing = UserDefaults.standard.array(forKey: defaultsKey) as? [Data] ?? []
        existing.append(bookmark)
        UserDefaults.standard.set(existing, forKey: defaultsKey)
    }

    static func resolveBookmarks() -> [URL] {
        let raw = UserDefaults.standard.array(forKey: defaultsKey) as? [Data] ?? []
        var resolved: [URL] = []
        var updatedData: [Data] = []

        for data in raw {
            var isStale = false
            guard let url = try? URL(
                resolvingBookmarkData: data,
                options: [],
                relativeTo: nil,
                bookmarkDataIsStale: &isStale
            ) else {
                continue
            }
            resolved.append(url)
            if isStale, let refreshed = try? url.bookmarkData(options: .minimalBookmark, includingResourceValuesForKeys: nil, relativeTo: nil) {
                updatedData.append(refreshed)
            } else {
                updatedData.append(data)
            }
        }

        UserDefaults.standard.set(updatedData, forKey: defaultsKey)
        return resolved
    }
}

/// SwiftUI wrapper around `UIDocumentPickerViewController` for selecting folders or USB-C drives.
struct DocumentPickerBridge: UIViewControllerRepresentable {
    let onPickFolder: (URL) -> Void
    let onCancel: () -> Void

    func makeCoordinator() -> Coordinator {
        Coordinator(onPickFolder: onPickFolder, onCancel: onCancel)
    }

    func makeUIViewController(context: Context) -> UIDocumentPickerViewController {
        let picker = UIDocumentPickerViewController(forOpeningContentTypes: [.folder], asCopy: false)
        picker.allowsMultipleSelection = false
        picker.delegate = context.coordinator
        return picker
    }

    func updateUIViewController(_ uiViewController: UIDocumentPickerViewController, context: Context) {}

    @MainActor
    final class Coordinator: NSObject, UIDocumentPickerDelegate {
        let onPickFolder: (URL) -> Void
        let onCancel: () -> Void

        init(onPickFolder: @escaping (URL) -> Void, onCancel: @escaping () -> Void) {
            self.onPickFolder = onPickFolder
            self.onCancel = onCancel
        }

        func documentPicker(_ controller: UIDocumentPickerViewController, didPickDocumentsAt urls: [URL]) {
            guard let url = urls.first else {
                onCancel()
                return
            }
            try? SecurityScopedBookmarkHelper.saveBookmark(for: url)
            onPickFolder(url)
        }

        func documentPickerWasCancelled(_ controller: UIDocumentPickerViewController) {
            onCancel()
        }
    }
}
#endif
