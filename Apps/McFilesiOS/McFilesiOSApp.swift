// SPDX-License-Identifier: MIT
#if os(iOS)
import McFilesUI
import SwiftUI

private struct QuickLookSheetItem: Identifiable {
    let url: URL
    var id: URL { url }
}

@main
struct McFilesiOSApp: App {
    @State private var store = ExplorerStore()

    var body: some Scene {
        WindowGroup("McManager") {
            McFilesShellView(store: store)
                .sheet(item: quickLookBinding) { item in
                    NavigationStack {
                        QuickLookBridge(urls: [item.url])
                            .ignoresSafeArea()
                            .toolbar {
                                ToolbarItem(placement: .confirmationAction) {
                                    Button("Done") {
                                        store.quickLookURL = nil
                                    }
                                }
                            }
                    }
                }
        }
    }

    private var quickLookBinding: Binding<QuickLookSheetItem?> {
        Binding(
            get: { store.quickLookURL.map(QuickLookSheetItem.init(url:)) },
            set: { store.quickLookURL = $0?.url }
        )
    }
}
#endif
