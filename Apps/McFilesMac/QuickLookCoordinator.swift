// SPDX-License-Identifier: MIT
#if os(macOS)
import AppKit
import Foundation
import QuickLookUI

/// Native AppKit Quick Look coordinator wrapping `QLPreviewPanel` for instant Space-bar
/// previews, live selection tracking, and Preview Pane Quick Look actions on macOS.
@MainActor
final class QuickLookCoordinator: NSObject {
    static let shared = QuickLookCoordinator()

    /// Ordered file URLs currently exposed to the Quick Look panel.
    private(set) var previewURLs: [URL] = []

    /// Optional hook providing the screen-space source frame for crisp zoom transitions.
    var sourceFrameProvider: ((URL) -> NSRect)?

    /// Optional callback fired whenever the Quick Look panel opens or closes.
    var onVisibilityChange: ((Bool) -> Void)?

    private var closeObserver: NSObjectProtocol?
    private weak var observedPanel: QLPreviewPanel?

    var isVisible: Bool {
        guard QLPreviewPanel.sharedPreviewPanelExists(),
              let panel = QLPreviewPanel.shared() else {
            return false
        }
        return panel.isVisible
    }

    private override init() {
        super.init()
    }

    /// Opens or brings forward the shared `QLPreviewPanel` for `urls` starting at `initialIndex`.
    func preview(urls: [URL], initialIndex: Int = 0) {
        let validURLs = urls.map(\.standardizedFileURL)
        guard !validURLs.isEmpty else {
            close()
            return
        }
        guard let panel = QLPreviewPanel.shared() else { return }

        previewURLs = validURLs
        attach(to: panel)
        panel.reloadData()

        let clampedIndex = min(max(0, initialIndex), validURLs.count - 1)
        if panel.currentPreviewItemIndex != clampedIndex {
            panel.currentPreviewItemIndex = clampedIndex
        }

        if !panel.isVisible {
            panel.makeKeyAndOrderFront(nil)
            onVisibilityChange?(true)
        } else {
            panel.orderFront(nil)
        }
    }

    /// Toggles Quick Look for `urls`: closes when already previewing the same selection,
    /// otherwise opens or switches the panel to the provided URLs.
    func toggle(urls: [URL], initialIndex: Int = 0) {
        let normalized = urls.map(\.standardizedFileURL)
        if isVisible {
            if normalized.isEmpty || normalized == previewURLs {
                close()
            } else {
                preview(urls: normalized, initialIndex: initialIndex)
            }
            return
        }

        guard !normalized.isEmpty else { return }
        preview(urls: normalized, initialIndex: initialIndex)
    }

    /// Updates the active preview list only when the Quick Look panel is already visible.
    func update(urls: [URL], initialIndex: Int = 0) {
        guard isVisible, let panel = QLPreviewPanel.shared() else { return }
        let normalized = urls.map(\.standardizedFileURL)
        guard !normalized.isEmpty else {
            close()
            return
        }

        previewURLs = normalized
        attach(to: panel)
        panel.reloadData()

        let clampedIndex = min(max(0, initialIndex), normalized.count - 1)
        if panel.currentPreviewItemIndex != clampedIndex {
            panel.currentPreviewItemIndex = clampedIndex
        }
    }

    /// Closes the Quick Look panel if it has been instantiated and is currently shown.
    func close() {
        guard QLPreviewPanel.sharedPreviewPanelExists(),
              let panel = QLPreviewPanel.shared(),
              panel.isVisible else {
            return
        }
        panel.orderOut(nil)
        onVisibilityChange?(false)
    }

    /// Binds data source, delegate, and close notification observer to `panel`.
    func attach(to panel: QLPreviewPanel) {
        panel.dataSource = self
        panel.delegate = self

        guard observedPanel !== panel else { return }
        if let closeObserver {
            NotificationCenter.default.removeObserver(closeObserver)
            self.closeObserver = nil
        }

        observedPanel = panel
        closeObserver = NotificationCenter.default.addObserver(
            forName: NSWindow.willCloseNotification,
            object: panel,
            queue: .main
        ) { [weak self] _ in
            Task { @MainActor [weak self] in
                self?.onVisibilityChange?(false)
            }
        }
    }

    /// Detaches this coordinator when a responder releases control of `panel`.
    func detach(from panel: QLPreviewPanel) {
        if panel.dataSource === self {
            panel.dataSource = nil
        }
        if panel.delegate === self {
            panel.delegate = nil
        }
        if observedPanel === panel {
            if let closeObserver {
                NotificationCenter.default.removeObserver(closeObserver)
                self.closeObserver = nil
            }
            observedPanel = nil
        }
    }
}

extension QuickLookCoordinator: @preconcurrency QLPreviewPanelDataSource {
    func numberOfPreviewItems(in panel: QLPreviewPanel) -> Int {
        previewURLs.count
    }

    func previewPanel(_ panel: QLPreviewPanel, previewItemAt index: Int) -> any QLPreviewItem {
        if previewURLs.indices.contains(index) {
            return previewURLs[index] as NSURL
        }
        let fallback = previewURLs.first ?? URL(fileURLWithPath: "/")
        return fallback as NSURL
    }
}

extension QuickLookCoordinator: @preconcurrency QLPreviewPanelDelegate {
    func previewPanel(_ panel: QLPreviewPanel, handle event: NSEvent) -> Bool {
        // Space (keyCode 49) always toggles Quick Look shut immediately.
        if event.type == .keyDown, event.keyCode == 49 {
            close()
            return true
        }
        return false
    }

    func previewPanel(_ panel: QLPreviewPanel, sourceFrameOnScreenFor item: any QLPreviewItem) -> NSRect {
        guard let url = item as? URL else { return .zero }
        return sourceFrameProvider?(url) ?? .zero
    }
}
#endif
