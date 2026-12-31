# McFiles / McManager — Technology Stack Registry

> **Last Updated:** 2026-12-31 (IST)  
> **Budget Constraint:** **\$0/year forever** (`ADR-010`)  
> **Update Cadence:** Daily audit at **09:00 IST** + whenever dependencies or OS targets change.

---

## 1. Core Application Stack

| Layer | Technology | Version / Baseline | License | Why Chosen |
| :--- | :--- | :--- | :--- | :--- |
| **Language** | Swift | **Swift 6.0** (`complete` strict concurrency) | Apache-2.0 | Memory safety, zero data races (`Sendable`/`actor`), native Apple performance |
| **Shared UI** | SwiftUI + Observation | `@Observable` (macOS 14+, iOS 17+) | Apple SDK | Adaptive cross-platform shell with minimal boilerplate |
| **macOS High-Perf Table** | AppKit (`NSTableView` via `NSViewRepresentable`) | macOS 14+ | Apple SDK | 60–120 fps virtualized scrolling on 100k+ file directories |
| **iOS File & Preview** | UIKit (`UIDocumentPickerViewController`, `QLPreviewController`) | iOS/iPadOS 17+ | Apple SDK | Official sandboxed folder access + security-scoped bookmarks |
| **Quick Look** | `QuickLook` (`QLPreviewPanel` / `QLPreviewController`) | macOS 14+ / iOS 17+ | Apple SDK | Native zero-code previews for PDF, video, Office, RAW, code |
| **Networking & Discovery** | `Network.framework` (`NWListener`, `NWBrowser`) | macOS 14+ / iOS 17+ | Apple SDK | Bonjour `_mcfiles._tcp`, LAN Web PWA server, zero third-party deps |
| **Cryptography & Hashing** | `CryptoKit` + pure-Swift CRC-32 | macOS 14+ / iOS 17+ | Apple SDK / MIT | Hardware-accelerated SHA-256/SHA-1/MD5 + IEEE CRC-32 |
| **Secrets Storage** | Apple Keychain (`Security.framework`) | macOS 14+ / iOS 17+ | Apple SDK | Encrypted credentials for SMB/SFTP/WebDAV/Companion tokens |
| **Volume & Hardware Introspection** | `DiskArbitration`, `IOKit`, `diskutil -plist`, `fsck_exfat -n`, `system_profiler` | macOS 14+ | Apple SDK | Live mount watching, cable/USB speed downgrade checks, safe dry-run checks |
| **Extensions** | `FinderSync` (`FIFinderSync`) + `FSKit` blueprint | macOS 14+ / macOS 26+ (FSKit RW) | Apple SDK | "Open in McFiles" + future signed zero-kext NTFS driver option |
| **Local Web Explorer PWA** | Embedded vanilla HTML5 / CSS3 / ES2022 JS | Zero CDN, zero build step | MIT | Zero-expiry iPhone/Android wireless access to Mac's NTFS/ext4 drives |
| **Testing** | Swift `Testing` (`@Suite`, `@Test`, `#expect`) | Swift 6 / Xcode 16.3+ | Apache-2.0 | Fast parallel unit tests across all 6 test targets |
| **Project Generation** | SwiftPM (`Package.swift`) + **XcodeGen** (`project.yml`) | XcodeGen 2.42+ | MIT | Clean reviewable text specs — no messy `.pbxproj` merge conflicts |
| **Linting & CI** | SwiftLint + GitHub Actions (`macos-15`, **manual `workflow_dispatch`**) | Free for public repo | MIT / GitHub Free | \$0 macOS compilation & test verification when triggered |

---

## 2. Optional Isolated External Helper Binaries (`ADR-002` Process Boundary)

> Core **McFiles** has **zero** external runtime dependencies and **zero** statically linked GPL code. External helpers run strictly out-of-process with allowlisted argument arrays (never `/bin/sh -c`).

| Capability | External Helper / Tool | License | Cost | Role & Status |
| :--- | :--- | :--- | :-: | :--- |
| **NTFS RW (Free FSKit option)** | **NTFSTool** (Free Mac App Store edition, macOS 15.6+) | Proprietary Freeware (OSS ed. MIT on GitHub) | **\$0** | Optional user-installed pre-signed FSKit driver; McFiles auto-detects `NTFS RW` |
| **NTFS RW (Standalone OSS)** | `ntfs-3g` / `ntfsprogs` | **GPL-2.0-or-later** | **\$0** | Optional isolated user-space backend (`DirectNTFSProvider`); never statically linked |
| **Android MTP** | `go-mtpx` / Kalam CLI + `libusb` | MIT / LGPL-2.1 (`libusb`) | **\$0** | Optional isolated helper (`MTPProvider`); replaces Electron OpenMTP & dead AFT |
| **Android ADB (Optional)** | Android Platform Tools (`adb`) | Apache-2.0 | **\$0** | Optional wired/wireless power backend (`ADBProvider`) |
| **Archives (ZIP)** | `/usr/bin/zip`, `/usr/bin/unzip` | Built into macOS | **\$0** | Native ZIP create/inspect/extract with zip-slip guard |
| **Sideloading iOS (Optional)** | **SideStore** / **AltStore** + free personal Apple ID | AGPL-3.0 (external tool) | **\$0** | Optional native iOS app install (alternative to zero-expiry Web PWA!) |

### Explicitly Excluded Tech (and Why)
- **Electron / Chromium / Java (Swing) / Lazarus:** Rejected for bloat, RAM footprint, sluggish startup, and un-Mac-like UX.
- **`FUSE-T` (as default):** Excluded due to documented NFSv4 proxy corruption/0-byte overwrite reports (2024–2026).
- **`macFUSE 5.3.x` FSKit backend (as default):** Kept strictly opt-in due to open macOS 26.6+/27 regression (`macfuse#1192`).
- **Statically linked GPL-2.0-only libraries:** Rejected for license compliance (`ADR-002`).
- **Paid Apple Developer Program (\$99/yr) / Paid NTFS/MTP apps:** Not required (`ADR-010`).

---

## 3. Minimum Platform & Toolchain Targets

| Target | Minimum OS | Recommended Build Toolchain |
| :--- | :--- | :--- |
| **macOS App** | macOS 14.0 Sonoma *(FSKit RW: macOS 26+)* | Xcode 16.3+ (Xcode 26+ for FSKit SDK), Swift 6.0 |
| **iOS / iPadOS App** | iOS / iPadOS 17.0 | Xcode 16.3+ |
| **Web Explorer PWA** | Any modern Safari / Chrome (iOS, Android, desktop) | Zero build step (embedded in `McFilesRemote`) |
| **Dev Container (this VM)** | Ubuntu 24.04 (`git 2.56.1`, Python 3.12, `gh`) | No Swift compiler on Linux; macOS CI runs compiles/tests |
