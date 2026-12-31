# McFiles Engineering & Session Log (DEVLOG)

> Running chronological record of research, architecture decisions, scaffolding, tests, and open follow-ups.

---

## 2026-12-31 — Entry 001: Research, Master Spec & Project Scaffold

### Objectives Completed
1. **Ecosystem & Open-Source Audit (late 2026 state):**
   - Verified latest status of **Double Commander** (`v1.2.12`, Dec 2026, GPL-2.0 — active but Gatekeeper-blocked/Homebrew disabled), **Nimble Commander** (`v1.9.0`, Nov 2026, GPL-3.0 — **no longer actively maintained**), **muCommander** (`v1.6.2`, May 2026, GPL-3.0 — Java/Swing), **Shuffle** (`v0.5.8`, MIT, Rust+GPUI — early), **Freeloader** (`v0.3.0`, MIT, SwiftUI — closest sibling, macOS-only), **Spacedrive** (2.0 Beta, Dec 2026, Apache-2.0 — library daemon model), **files-community/Files** (v4.x, MIT, WinUI — Windows-only Omnibar benchmark), **ComfortFiles** (`v1.25.1`, Dec 2026, closed \$49 — validates Windows-Explorer-on-Mac demand), **Marta** (closed beta, stalled Jul 2024), and **NTFSTool (OSS ed.)** (MIT, Swift+FSKit).
2. **NTFS & SSD Unreadable Research:**
   - Confirmed Apple's **FSKit** framework supports sandboxed, zero-kext user-space NTFS write on **macOS 26+** (requires `com.apple.developer.fskit.fsmodule` provisioning profile; macOS 15 keeps Apple's RO driver for physical disks).
   - Confirmed `FUSE-T` has ongoing data-corruption/0-byte file reports under heavy I/O → **excluded as default**. `macFUSE 5.3+` (with FSKit backend) selected as optional Tier 2 fallback for macOS 13–15.
   - Documented complete SSD unreadable root-cause taxonomy (exFAT dirty bit, NTFS Fast Startup/hibernation, `ext4`/`Btrfs`/`ReFS`, BitLocker/LUKS, damaged GPT/MBR, USB-C cable/power/NVMe bridge faults, TCC/ownership flags, failing NAND).
   - Confirmed **iOS/iPadOS** natively writes `APFS`, `HFS+`, `exFAT`, `FAT32`, and **cannot** load third-party NTFS drivers → designed zero-config **McFiles Mac Companion Bridge** (`_mcfiles._tcp`) as the honest, wireless solution.
   - Documented **GPL-2.0 vs Apache-2.0 / MIT** & Apple App Store licensing constraints → proposed MIT Core + strict process boundary for optional GPL helpers (`ADR-002`).
3. **Documentation Suite Created (`docs/`):**
   - `SPEC.md` (Master Product & Engineering Specification)
   - `COMPETITIVE_ANALYSIS.md` (Open-source pros/cons matrix & capture scorecard)
   - `FILESYSTEM_AND_DRIVE_DOCTOR.md` (3-tier NTFS engine, magic-byte table, SSD diagnostics, format advisor)
   - `ARCHITECTURE.md` (Swift 6 module graph, `@Observable`, `actor` engines, hybrid SwiftUI+AppKit/UIKit, entitlements)
   - `UX_DESIGN_SYSTEM.md` (Wireframes, adaptive iPhone/iPad UX, Windows vs macOS shortcut matrix)
   - `VIBE_CODING_PROMPTS.md` (Master context prompt + 7 milestone prompts)
   - `DECISIONS.md` (`ADR-001` through `ADR-009`)
   - `ROADMAP.md` (Phase 0 → Phase 3)
   - `DEVLOG.md` (this log)
4. **SwiftUI Multiplatform Project Scaffold Created:**
   - Root governance & build files: `README.md`, `LICENSE` (MIT), `CONTRIBUTING.md`, `CODE_OF_CONDUCT.md`, `SECURITY.md`, `CHANGELOG.md`, `.gitignore`, `.swiftlint.yml`, `Package.swift`, `project.yml`, `.github/workflows/ci.yml`, `.github/ISSUE_TEMPLATE/`
   - Shared Swift 6 package modules: `McFilesCore`, `McFilesFileSystem`, `McFilesDiagnostics`, `McFilesTransfers`, `McFilesRemote`, `McFilesUI`
   - Platform app shells: `Apps/McFilesMac`, `Apps/McFilesiOS`
   - System extension blueprints: `Extensions/McFilesNTFSFS`, `Extensions/McFilesFinderSync`
   - Unit test scaffolds: `Tests/McFilesCoreTests`, `Tests/McFilesDiagnosticsTests`, `Tests/McFilesTransfersTests`

### Environment Notes & Limitations
- Scaffold created on a remote Linux VM (`git 2.56.1` available; Swift compiler / Xcode **not** installed on Linux).
- **Next step for compilation & tests:** Push `/home/antigravity/McFiles` once GitHub repo access is granted, then run `xcodegen generate && swift test` on macOS (Xcode 16.3+ / Xcode 26+ for FSKit SDK).

## 2026-12-31 — Entry 002: Validation & GitHub Remote Check
- Validated all 6 `.plist` and `.entitlements` XML files with Python `plistlib` — all passed.
- Cleaned up `McFilesShellView.swift` (removed unused import, used platform-appropriate default directory URL on macOS/iOS).
- Added unit test suites: `McFilesCoreTests`, `McFilesDiagnosticsTests`, `McFilesTransfersTests`.
- Located target GitHub repository: `https://github.com/akilvibes/McManager` (private, owned by `akilvibes`).
- **Push status:** Both `gh api repos/akilvibes/McManager/contents` and `git ls-remote` returned HTTP **403** (`Resource not accessible by integration` / `Write access to repository not granted`).
- Initialized local Git repo on branch `main` with `origin` pointed at `https://github.com/akilvibes/McManager.git` and created initial commit so it is ready to push immediately once write permission is granted.

### Open Decisions Pending User Input
1. Grant the integration write access to `akilvibes/McManager` (or reconnect GitHub scoped to that repo) so the local `main` branch can be pushed.
2. Confirm final project name (**McFiles** vs **McManager**) and reverse-DNS bundle ID (`io.mcfiles.app` placeholder).
3. Finalize license (`MIT + isolated GPL helper` vs `GPL-3.0-or-later`).
4. Confirm Apple Developer ID plan for FSKit signing & macOS notarization.
5. Confirm Windows Explorer keyboard preset as default (`F2` rename, `Enter` open).
