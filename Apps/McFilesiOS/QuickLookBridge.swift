// SPDX-License-Identifier: MIT
#if os(iOS)
import QuickLook
import SwiftUI
import UIKit

/// SwiftUI wrapper around `QLPreviewController` for instant native file previews on iOS/iPadOS.
struct QuickLookBridge: UIViewControllerRepresentable {
    let urls: [URL]
    var initialIndex: Int = 0

    func makeCoordinator() -> Coordinator {
        Coordinator(urls: urls)
    }

    func makeUIViewController(context: Context) -> QLPreviewController {
        let controller = QLPreviewController()
        controller.dataSource = context.coordinator
        controller.currentPreviewItemIndex = min(max(0, initialIndex), max(0, urls.count - 1))
        return controller
    }

    func updateUIViewController(_ controller: QLPreviewController, context: Context) {
        context.coordinator.urls = urls
        controller.reloadData()
    }

    @MainActor
    final class Coordinator: NSObject, QLPreviewControllerDataSource {
        var urls: [URL]

        init(urls: [URL]) {
            self.urls = urls
        }

        func numberOfPreviewItems(in controller: QLPreviewController) -> Int {
            urls.count
        }

        func previewController(_ controller: QLPreviewController, previewItemAt index: Int) -> QLPreviewItem {
            urls[index] as NSURL
        }
    }
}
#endif
