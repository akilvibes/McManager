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

## 2026-12-31 — Entry 003: Repo Reconnect Check & Decision Update
- User confirmed `akilvibes/McManager` is fine as the repository name.
- Rechecked GitHub access:
  - `gh auth status` reports logged in as `akilvibes` via `GH_TOKEN`.
  - `gh api repos/akilvibes/McManager` returns metadata (`private: true`, owner role visible).
  - `gh api repos/akilvibes/McManager/contents` still returns **HTTP 403** (`Resource not accessible by integration`).
  - `git ls-remote origin` still returns **HTTP 403** (`Write access to repository not granted`).
- Credential helpers checked in `/etc/gitconfig` and `~/.gitconfig`; both are configured properly. Issue is GitHub App / token repository **Contents** permission scoping on `akilvibes/McManager`.

## 2026-12-31 — Entry 004: Zero-Cost (\$0 Forever) Workaround Strategy
- User confirmed zero budget for paid Apple Developer Program (\$99/yr) or paid drivers.
- Verified late-2026 options:
  - **Free pre-signed FSKit driver:** NTFSTool free Mac App Store edition (macOS 15.6+, zero kext, no subscription) — McFiles auto-detects and cooperates seamlessly.
  - **`macFUSE 5.3.x` FSKit backend caveat:** Confirmed open regression (`macfuse#1192`: `fskitd` fails to report `macfuse-local` on macOS 26.6.2 / 27 beta 6) — kept strictly opt-in fallback, NOT default.
  - **Standalone zero-cert engine:** Designed `DirectNTFSProvider` (out-of-process user-space `ntfs-3g`/`libntfs-3g` helper inside McFiles — zero FSKit cert, zero kext, zero SIP changes).
  - **Zero-expiry iOS access:** Added Local Web Explorer **PWA** served by McFiles Mac Companion over LAN + native SMB guidance (no 7-day sideload expiry!), plus optional free personal Apple ID / **SideStore** native iOS app install.
  - **Free macOS CI & releases:** GitHub Actions `macos-15` (free for public OSS repos) + ad-hoc signing + transparent Gatekeeper open instructions.
- Added [`docs/ZERO_COST_GUIDE.md`](ZERO_COST_GUIDE.md) and **`ADR-010`** in [`docs/DECISIONS.md`](DECISIONS.md).

## 2026-12-31 — Entry 005: Explorer UX + Native macOS Shortcuts Locked In
- User confirmed: **replicate Windows File Explorer UX & feature level**, while keeping **keyboard shortcuts native to macOS**.
- Updated `PathAndPresets.swift` (`KeybindingPreset.macNative` default, `.windowsExplorer` optional), `McFilesShellView.swift`, `ADR-005`, `docs/UX_DESIGN_SYSTEM.md`, and `docs/SPEC.md` (`NAV-09` + §12).

## 2026-12-31 — Entry 006: OpenMTP & Android File Transfer Added to Competitive & Feature Map
- Per user feedback, researched late-2026 status of **OpenMTP** (`ganeshrvel/openmtp`, MIT, 7.4k★, Electron + `go-mtpx`), **Google Android File Transfer** (discontinued/pulled May 2024), **SwiftMTP** / **MacMTP** (native Swift + `go-mtpx` benchmarks), and **MacDroid** (\$19.99/yr closed).
- Added deep-dive pros/cons & Scorecard rows in [`docs/COMPETITIVE_ANALYSIS.md`](COMPETITIVE_ANALYSIS.md).
- Added **`MTP-01`–`MTP-05`** to [`docs/SPEC.md`](SPEC.md) (isolated lightweight `go-mtpx` helper inside McFiles — zero Electron — plus **MTP Conflict Doctor** for `ptpcamerad`/Photos/Image Capture/cable issues, optional \$0 ADB mode, and crowdsourced VID:PID quirk registry).
- Updated [`docs/ROADMAP.md`](ROADMAP.md) Phase 2/3.

## 2026-12-31 — Entry 007: Operating Charter (Alex & Alexandria) + Staffing Proposal
- Owner established dual-coordinator model:
  - **Alex** — Technical Lead (implementation, execution, testing, status updates)
  - **Alexandria** — Product Manager & Devil's Advocate (scenarios, edge cases, spec critique, scope discipline)
- Created [`docs/TEAM_CHARTER.md`](TEAM_CHARTER.md) proposing **15 agents total** (2 coordinators + 13 specialists deployed in 2 waves: **8 in Wave 1 MVP**, **5+ in Wave 2 Differentiators**).
- Awaiting owner approval on staffing plan, repo write permission (`akilvibes/McManager`), repo visibility (public vs private for free macOS CI), and license confirmation.

## 2026-12-31 — Entry 008: Repo Connected & Pushed to `akilvibes/McManager`
- Root cause of earlier HTTP 403 resolved: moved conversation into a new Antigravity project (`McManager`) and attached `akilvibes/McManager` as a project resource so the scoped GitHub token includes it.
- Integrated GitHub's initial commit (`38d31cd`, default `README.md`) cleanly with `--allow-unrelated-histories -s ours`.
- Pushed complete spec suite, **\$0 Forever Strategy**, Explorer UX + native macOS shortcuts, OpenMTP/AFT feature mapping, Swift 6 multiplatform scaffold, unit tests, CI, and Alex/Alexandria charter to `https://github.com/akilvibes/McManager` (`main`).

### Open Decisions Pending User Input
1. **Approve staffing proposal** (Wave 1: 8 specialists first, then Wave 2).
2. **Repo visibility:** Public (unlocks **\$0 unlimited GitHub Actions `macos-15` CI**) vs Private.
3. **License:** Confirm `MIT + isolated GPL helper boundary` (`ADR-002`) vs `GPL-3.0-or-later`.
4. **Wave 1 MVP cut check:** Confirm Alexandria's devil's-advocate cut (**PWA before native iOS app**; ship Explorer + Drive Doctor + exFAT Wizard + safe Copy/Move FIRST).
