# Architecture Decision Records (ADRs)

All major architectural, legal, and UX decisions for **McFiles** are logged here so contributors understand *why* things are built the way they are.

---

### ADR-001: Native Swift 6 + SwiftUI Hybrid (with Targeted AppKit/UIKit Bridges)
- **Status:** Accepted (2026-12-31)
- **Context:** We want one cohesive codebase for both macOS and iOS/iPadOS with Explorer simplicity, low memory footprint, instant launch, and smooth scrolling on huge directories.
- **Decision:** Use **Swift 6 + SwiftUI** with a shared multiplatform Swift Package (`Sources/`), plus targeted `NSViewRepresentable` (`NSTableView` on macOS for 100k+ row Details table, `QLPreviewPanel`) and `UIViewControllerRepresentable` (`UIDocumentPickerViewController`, `QLPreviewController` on iOS).
- **Alternatives Rejected:** Electron/Tauri (heavy web chrome, poor native Apple integration), Java/Swing (like muCommander — sluggish, un-Mac-like), Lazarus/FreePascal (like Double Commander — non-native UI, Gatekeeper headaches), Rust+GPUI (like Shuffle — weak accessibility/iOS maturity today).
- **Consequences:** Native Apple feel, `< 400 ms` launch, `< 80 MB` idle RAM, full VoiceOver & Dynamic Type; requires maintaining thin AppKit/UIKit wrappers and compiling on macOS/Xcode.

### ADR-002: Licensing Strategy — MIT Core + Strict Process Boundary for GPL Helpers
- **Status:** Accepted (2026-12-31)
- **Context:** Open-source NTFS tools like `ntfs-3g` are **GPL-2.0-or-later** (some files GPL-2.0-only). Statically linking GPL-2.0-only with Apache-2.0 creates license incompatibility, and GPLv3 creates well-known tension with Apple App Store distribution DRM terms.
- **Decision:** License `McFiles` app and shared Swift packages under **MIT**. Any optional GPL filesystem helper (e.g., `ntfs-3g` backend for macOS 13–15) must live behind a **strict separate-process/external-package boundary** with explicit SPDX tracking. For Tier 1 NTFS on macOS 26+, follow an MIT-compatible **FSKit user-space module** architecture (respecting `ntfstool/ntfstool`'s trademark notice — never clone its App Store identity).
- **Consequences:** Maximizes open-source adoption, allows App Store distribution, and keeps legal hygiene crystal clear.

### ADR-003: Prefer Apple FSKit User-Space Driver Over Kernel Extensions & FUSE-T
- **Status:** Accepted (2026-12-31)
- **Context:** Kernel extensions (`kext`) require weakening Apple Silicon boot security and are deprecated. `FUSE-T` (NFSv4 loopback proxy) has multiple 2024–2026 user reports of data corruption, 0-byte overwrites, and metadata breakage.
- **Decision:** Adopt **Apple FSKit** (`McFilesNTFSFS.appex`) as Tier 1 on macOS 26+ (sandboxed user space, zero kext, zero SIP changes). Offer optional **macFUSE 5.3+ FSKit backend** / external `ntfs-3g` as Tier 2 fallback for macOS 13–15 or self-built dev environments without Apple's restricted `com.apple.developer.fskit.fsmodule` provisioning profile. **Do NOT default to FUSE-T.** Provide **Copy-Off & Convert Wizard (exFAT/APFS)** as universal Tier 3.
- **Consequences:** Dramatically safer default with zero system-security compromises; requires paid Apple Developer account to sign official FSKit builds.

### ADR-004: Drive Doctor Is Strictly Read-Only by Default
- **Status:** Accepted (2026-12-31)
- **Context:** macOS Finder greets unreadable SSDs with an *"Initialize / Erase"* dialog that destroys user data when clicked carelessly. Running `chkdsk` / `fsck` blindly on failing SSDs/HDDs can worsen corruption.
- **Decision:** All Drive Doctor probes open devices strictly `O_RDONLY` (max 128 KB magic-byte read) and use dry-run flags (`fsck_exfat -n`). Destructive operations (repair, format/convert) require explicit user action, a backup reminder, and typed volume-name confirmation for erase.
- **Consequences:** Zero accidental data loss during diagnostics; slightly more UI steps before formatting (intentional safety friction).

### ADR-005: Windows File Explorer UX & Features, Native macOS Shortcuts Default
- **Status:** Accepted & Revised (2026-12-31)
- **Context:** User confirmed wanting **Windows File Explorer UX and feature parity** (Omnibar, Command Toolbar, Quick Access + folder tree, Details view, Preview Pane, Status Bar, folder-first sorting, real ghosted `⌘X`/`⌘V`), paired with **native macOS keyboard shortcuts** instead of forcing Windows `F2`/`Alt` muscle memory.
- **Decision:** Default to **Explorer layout/behavior + Native macOS Shortcut Preset** (`Return` rename, `⌘O`/`⌘↓` open, `⌘X`/`⌘C`/`⌘V` real cut/copy/paste, `⌘⌫` Trash, `⌥⌘⌫` permanent delete, `⌘R` refresh, `⌘I` Get Info, `⌘L`/`⌘⇧G` Omnibar, `Space` Quick Look). Keep the **Windows Explorer Shortcut Preset** (`F2`, `Return` open, `F5`, `Delete`) as a one-click option in Settings.
- **Consequences:** Best of both worlds—visual clarity & feature completeness of Windows Explorer with natural macOS keyboard ergonomics.

### ADR-006: Honest iOS External Storage via Zero-Config Mac Companion Bridge
- **Status:** Accepted (2026-12-31)
- **Context:** iOS/iPadOS sandboxing forbids third-party NTFS write drivers and raw block-device probing (`/dev/disk*`).
- **Decision:** Natively support `APFS`, `HFS+`, `exFAT`, and `FAT32` on iOS/iPadOS USB-C drives. For **NTFS HDDs and Linux `ext4` SSDs**, ship **McFiles Companion** (`_mcfiles._tcp` Bonjour + pinned TLS 1.3 + QR pairing) so iPhone/iPad browse and transfer files directly through the user's Mac over local Wi-Fi or USB tether.
- **Consequences:** Real working NTFS access from iPhone without jailbreak, cloud uploads, or broken promises.

### ADR-007: Use Observation (`@Observable`) & Swift 6 Strict Concurrency
- **Status:** Accepted (2026-12-31)
- **Context:** File managers juggle concurrent directory enumeration, watchers, transfers, and volume events. Data races cause hard-to-reproduce crashes.
- **Decision:** Adopt `@Observable` for UI models, `actor` isolation for `TransferEngine` / `DiagnosticsEngine` / `UndoJournal`, and Swift 6 `Sendable` enforcement across all packages. Minimum macOS 14 / iOS 17.
- **Consequences:** Eliminates entire classes of threading bugs and wasted SwiftUI re-renders.

### ADR-008: Signed & Notarized Direct DMG + Homebrew Cask (Dual Distribution)
- **Status:** Accepted (2026-12-31)
- **Context:** Double Commander's macOS build fails Gatekeeper and was disabled in Homebrew, creating massive trust/UX friction.
- **Decision:** Automate Apple Developer ID signing + notarization in GitHub Actions for universal `.dmg` releases and maintain an official Homebrew Cask, alongside a sandboxed Mac App Store / iOS App Store build profile.
- **Consequences:** First-launch trust and effortless updates without Gatekeeper workarounds.

### ADR-009: Zero Telemetry & Zero Mandatory Accounts
- **Status:** Accepted (2026-12-31)
- **Context:** Privacy-conscious open-source users distrust file managers with background telemetry, cloud accounts, or opaque indexing daemons.
- **Decision:** Ship zero analytics SDKs, zero accounts, and zero outbound network calls except user-initiated remote connections and opt-in GitHub release checks.
- **Consequences:** Maximum trust, clean App Store privacy nutrition label ("Data Not Collected").

### ADR-010: \$0 Forever Strategy (Zero Paid Apple Developer Account Required)
- **Status:** Accepted (2026-12-31)
- **Context:** Project owner confirmed zero budget (*"I can't spend a penny"*). Paid Apple Developer Program (\$99/yr) is required for self-signing `com.apple.developer.fskit.fsmodule`, notarizing `.dmg` builds, and App Store/TestFlight distribution.
- **Decision:** Prioritize **100% free (\$0)** paths as first-class defaults (full matrix in [`docs/ZERO_COST_GUIDE.md`](ZERO_COST_GUIDE.md)):
  1. **NTFS RW on macOS:** Coexist seamlessly with free pre-signed FSKit drivers (e.g., NTFSTool free Mac App Store edition), build an optional standalone **`DirectNTFSProvider`** (separate-process user-space `ntfs-3g`/`libntfs-3g` helper inside McFiles — no FSKit cert, no kext, no SIP downgrade!), and keep the **Copy-Off & Convert to exFAT Wizard**. Avoid `macFUSE` FSKit backend as default due to open macOS 26.6+/27 regressions (`macfuse#1192`).
  2. **macOS Builds & Distribution:** Use ad-hoc signing (`codesign --sign -`), free GitHub Actions `macos-15` runners (public repo), and clear transparent first-launch instructions (`Privacy & Security → Open Anyway` / `xattr -cr`).
  3. **iPhone/iPad Access:** Add a built-in **zero-expiry Local Web Explorer PWA** (`http://<mac>.local:8765`, QR code pairing) to the McFiles Mac Companion so iPhones browse NTFS/ext4 drives in Safari (*Add to Home Screen*) with **zero sideloading**, alongside optional free personal-Apple-ID / **SideStore** native iOS installs.
- **Consequences:** Ships a fully working, open-source, community-usable product at **\$0/year forever**; paid Apple Developer signing remains a purely optional future upgrade if community sponsors want notarized DMGs or App Store listings.

### ADR-011: Full-Fledged Application Scope & Public Repo CI
- **Status:** Accepted (2026-12-31)
- **Context:** Owner approved the full-fledged application scope (all subsystems together rather than MVP-cutting native iOS/MTP/NTFS), **public** visibility for `akilvibes/McManager`, and **MIT + isolated GPL helper boundary** (`ADR-002`).
- **Decision:** Build all 7 Swift modules (`McFilesCore`, `McFilesFileSystem`, `McFilesDiagnostics`, `McFilesTransfers`, `McFilesMTP`, `McFilesRemote`, `McFilesUI`), both platform apps (`McFilesMac`, `McFilesiOS`), both extension targets (`McFilesFinderSync`, `McFilesNTFSFS`), and all 6 unit test suites cleanly in parallel. Use free GitHub Actions `macos-15` CI on the public repo as the canonical Swift 6 compiler & test gate.
- **Consequences:** Full end-to-end architecture lands cohesively; every subsystem is verified on real macOS runners in CI.
