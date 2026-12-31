// SPDX-License-Identifier: MIT
#if os(macOS)
import McFilesUI
import SwiftUI

@main
struct McFilesMacApp: App {
    var body: some Scene {
        WindowGroup("McFiles") {
            McFilesShellView()
                .frame(minWidth: 820, minHeight: 500)
        }
        .commands {
            CommandGroup(replacing: .newItem) {}
        }
    }
}
#endif
