// SPDX-License-Identifier: MIT
#if os(iOS)
import McFilesUI
import SwiftUI

@main
struct McFilesiOSApp: App {
    var body: some Scene {
        WindowGroup {
            McFilesShellView()
        }
    }
}
#endif
