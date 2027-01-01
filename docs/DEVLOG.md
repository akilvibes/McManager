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

## 2026-12-31 — Entry 009: Full-Fledged Approval, Public Repo & Wave Launch
- Owner approved all 4 items:
  1. **Staffing:** Green light to execute.
  2. **Visibility:** `akilvibes/McManager` flipped to **PUBLIC**.
  3. **License:** Accepted **`ADR-002`** (**MIT Core/App + isolated GPL helper boundary**).
  4. **Scope:** Build the **full-fledged application as a whole** (`ADR-011`) — Explorer UI + Safe Transfers + Drive Doctor + Direct NTFS + Android MTP/ADB + Local Web PWA + Native iOS/iPadOS App + Extensions + full test suites.
- **CI cadence:** Switched `.github/workflows/ci.yml` to **`workflow_dispatch` only** per owner instruction (*hold off on frequent GitHub Actions runs until code is developed*).
- Added `McFilesMTP` module & expanded test suites in `Package.swift` / `project.yml`.
- Launching parallel specialist wave with strictly disjoint directory ownership.

## 2026-12-31 — Entry 010: Full Specialist Wave Complete, Static Audit Clean & Living Docs Automated
- **All 6 parallel specialists completed cleanly** — **64 Swift files, 22,729 lines of Swift 6 code** across:
  - `McFilesCore` + `McFilesCoreTests` (Preferences, SearchQuery/Filter, BatchRenameEngine, ByteFormatter, CommandRegistry, PathAutocomplete)
  - `McFilesFileSystem` + `McFilesFileSystemTests` (streaming `LocalFileSystemProvider` w/ `FSEvents`/DispatchSource, `MetadataHygieneGuard`, `RecursiveSearchEngine` reusing `McFilesCore.SearchQuery`, `ArchiveService` w/ zip-slip guard)
  - `McFilesTransfers` + `McFilesTransfersTests` (`ChecksumService` CRC-32/MD5/SHA-1/SHA-256, `TransferEngine` actor w/ verified cross-volume move & pause/resume/cancel, `UndoJournal`)
  - `McFilesDiagnostics` + `McFilesDiagnosticsTests` (`DiskUtilClient` plist parser, `ExFATCheckRunner` read-only `-n`, `HardwareLinkProbe` cable downgrade detector, `CopyOffConvertPlanner` + `FormatAdvisor`, `DirectNTFSProvider` w/ dirty-flag write refusal, `DiagnosticReportExporter` PII/serial redaction)
  - `McFilesMTP` + `McFilesMTPTests` (`MTPProvider` isolated `go-mtpx`, `MTPConflictDoctor` for `ptpcamerad`/Photos/Image Capture, `MTPDeviceQuirkDB`, `ADBProvider`, `MTPURI`)
  - `McFilesRemote` + `McFilesRemoteTests` (`CompanionSecurity`, zero-CDN **Local Web Explorer PWA**, `CompanionHTTPProtocol` w/ 206 Partial Content streaming & `CompanionPathJail`, `CompanionServer` Bonjour `_mcfiles._tcp`, `RemoteShareModels` + `AppleKeychainStore`)
  - `McFilesUI`, `Apps/McFilesMac`, `Apps/McFilesiOS`, `Extensions/McFilesFinderSync`, `Extensions/McFilesNTFSFS`
- **Static & Safety Audit (`scripts/static-audit.py`):** **0 issues, 0 cross-module type collisions (185 public types), 0 legacy `ObservableObject`/`@Published`/`.foregroundColor`, 0 unsafe shell execs, 0 `try!`/`as!`/`fatalError`, 0 layer leaks.**
- **Living Docs & Automation:** Created `TASK_SHEET.md`, `TECH_STACK.md`, `ERROR_CATALOG.md`, `RCA_LOG.md` (`RCA-001`–`RCA-005`), `APP_DOCS.md`, generated squircle app icon (`docs/assets/mcfiles_app_icon.jpg`), built standalone interactive design preview artifact (`mcfiles_design_preview.html`), and scheduled daily **09:00 IST** documentation sync trigger.
- **Tooling Scripts Added:** `scripts/static-audit.py`, `scripts/build-macos-adhoc.sh` (\$0 ad-hoc universal build), `scripts/check-helpers-macos.sh`.
- **Owner Direction:** Visual UX polish is **on hold** until owner supplies UX references — focusing next on backend wiring (`ExplorerStore` ↔ backend actors), `LocalFileSystemProvider` / `TransferEngine` integration, and preparing for first manual macOS CI run.

## 2026-12-31 — Entry 011: FileFlow Brand System, `DESIGN.md`, Duplicates, Storage & Full UI Complete
- Received owner's UX references, **`fileflow-brand-design-0nwf0s.zip`**, and **`FileFlow_Coding_Agent_Kit-v81tow.zip`**.
- Archived assets in `docs/assets/` (`ux_ref_1_home_search_grid.png`, `ux_ref_2_details_transfer_preview.png`, `brand/*.png`) and `docs/design_tokens.json`.
- Established **`DESIGN.md`** at repository root as permanent single source of truth (Light `#007AFF`/`#F8F9FC`/`#FFFFFF`/`#E5E5EA`/`#1D1D1F`; Dark `#0A84FF`/`#17181C`/`#22242A`/`#2B2E36`/`#383B44`/`#F5F5F7`; `4pt` grid, `232pt` sidebar, `48pt` toolbar, `32pt` compact row, `8pt`/`12pt` radii).
- **Backend Feature Engineer complete:**
  - `ThemeModels.swift` (`FileFlowPalette`, `FileFlowDesignTokens` — 0 missing HEX tokens vs `design_tokens.json`)
  - `PreferencesModels.swift` (Home landing, Details default, backward-compatible `Codable`)
  - `DuplicateFinderService.swift` (3-stage size → 64KB head+tail → full SHA-256)
  - `StorageUsageAnalyzer.swift` (category summaries, top folders, largest files, symlink-loop safe)
  - Expanded Swift `Testing` suites across `McFilesCoreTests`, `McFilesTransfersTests`, `McFilesDiagnosticsTests`.
- **SwiftUI UX Engineer complete (`Sources/McFilesUI/`):**
  - Created `HomeDashboardView.swift`, `SearchResultsView.swift`, `TransferSpeedHUD.swift` (live green `Canvas` speed graph!)
  - Upgraded `ExplorerTheme.swift`, `ExplorerStore.swift`, `OmnibarView.swift`, `CommandToolbarView.swift`, `SidebarView.swift`, `StatusBarView.swift`, `FileContentViews.swift` (Details/Tags, Grid thumbnails w/ checkmark, Preview Pane, right-click icon strip), `ExplorerSheets.swift` (`DuplicateFinderSheet`, `StorageUsageSheet`, Theme/Appearance Settings), and `McFilesShellView.swift`.
- **Static Audit (`scripts/static-audit.py`):** **PASSED — `71 Swift files, 27,982 lines, 223 public types, 0 collisions, 0 issues`**, 0 unguarded macOS APIs in `McFilesUI`.
- **Status cadence preference recorded:** Owner prefers concise **Status · Progress · ETA** updates during active builds (temporary 15-min heartbeat canceled now that wave completed; permanent daily **09:00 IST** doc sync remains active).
- **Open question for owner:** Confirm factory default keyboard preset — **Native macOS** (`Return` rename, `⌘O` open, `⌘Delete` trash) vs **Windows Explorer** (`F2` rename, `Return` open, `Delete` trash) — both presets are already built!

## 2026-12-31 — Entry 012: Closed All 4 Reference Parity Gaps + Official App Icon
- **Official App Icon (Owner Supplied):** Archived `docs/assets/mcfiles_official_app_icon.png` (three layered azure-to-cyan folders inside crisp frosted white squircle) and generated complete Xcode asset catalogs:
  - `Apps/McFilesMac/Assets.xcassets/AppIcon.appiconset` (10 PNGs `16..1024`)
  - `Apps/McFilesiOS/Assets.xcassets/AppIcon.appiconset` (`1024x1024` opaque RGB PNG)
  - Wired `ASSETCATALOG_COMPILER_APPICON_NAME: AppIcon` in `project.yml` and updated `DESIGN.md`.
- **Drag-and-Drop Wired End-to-End:**
  - Added safe `ExplorerStore.handleDrop(urls:to:)` (prevents self/descendant drops, never silently overwrites, respects Windows metadata hygiene).
  - Wired SwiftUI `.draggable(item.url)` & `.dropDestination(for: URL.self)` on Details rows, Grid tiles, List rows, Compact tiles, Miller Columns, pane canvas, and Sidebar pinned/location rows.
  - Wired AppKit `NSTableView` drag-and-drop (`registerForDraggedTypes([.fileURL])`, `pasteboardWriterForRow`, `validateDrop`, `acceptDrop`) for Finder ↔ McFiles interop.
- **Misleading Label Fixed:** `SearchResultsView.swift` now displays `"Any Date"` (instead of misleading `"Last 30 Days"`) when `searchDateFilter == .anyTime`.
- **Miller Columns View Added:** Added `FileViewMode.columns`, toolbar `Columns` option (`rectangle.split.3x1`), and `columnsView` (parent → current → selected folder preview).
- **Keyboard Shortcuts Confirmed:** Owner confirmed keeping common/native macOS defaults (`macNative`) with preset switching inside App Settings (`windowsExplorer` optional).
- **Next Recommended Milestone:** Run 1 manual `workflow_dispatch` GitHub Actions build on `macos-15` to compile all 7 Swift 6 modules, verify all 6 `Testing` suites, and confirm real macOS screenshots.

## 2026-12-31 — Entry 013: Deep Wiring & Feature Gap Audit (`GAP_AUDIT_AND_PLAN.md`)
- Audited `Sources/McFilesUI/` + `Apps/` against all 34 backend services.
- **Key finding:** Only **4/34** backend services are wired into the UI (`DuplicateFinderService`, `StorageUsageAnalyzer`, `FileSorter`, `WindowsFilenameSanitizer`). **30/34** built backend services sit disconnected; `ExplorerStore` still uses 21 direct `FileManager.default` calls, and `NativeExplorerTableView` is unmounted.
- Also cataloged **15 missing/partial feature-level items** (Conflict Resolution sheet, ZIP Extract UI w/ zip-slip guard, per-command Shortcut Recorder, real SMB/SFTP/WebDAV network clients, Trash Restore, Grouping, Empty Folder Finder, Gallery/thumbnail slider, Saved Searches, macOS `QLPreviewPanel`, real `CIQRCodeGenerator` QR code, Git badges, localization `.xcstrings`, helper packaging, real-hardware QA).
- Published prioritized 6-sprint plan in [`docs/GAP_AUDIT_AND_PLAN.md`](GAP_AUDIT_AND_PLAN.md): **S1** (Green macOS CI compile) → **S2** (Core actor wiring) → **S3** (Drive Doctor / NTFS / MTP wiring) → **S4** (Companion PWA / QR / Remote wiring) → **S5** (Power UX gaps + `NSTableView` + Shortcut editor) → **S6** (\$0 Release `.zip` + real-hardware QA).

---

### Entry 014 — Windows Explorer Parity Audit, Phase A Specialists & Phase B Full Wiring (`84 Swift files, 35,270 lines`)
- **Date:** 2026-12-31
- **Coordinators:** Alex (Tech Lead) & Alexandria (PM / Devil's Advocate)
- **What Changed:**
  - **Windows File Explorer End-to-End Research:** Synthesized Reddit (`r/mac`, `r/MacOS`, `r/macbookair`, `r/macapps`, `r/Windows11`), Hacker News, Microsoft Support, and YouTube walkthrough summaries into [`docs/WINDOWS_EXPLORER_PARITY_CHECKLIST.md`](WINDOWS_EXPLORER_PARITY_CHECKLIST.md).
  - **Phase A (4 Parallel Specialists):**
    - Agent A: `ExplorerBackendCoordinator.swift`, `ConflictResolutionSheet.swift`, `TrashAndGroupViews.swift`
    - Agent B: `HardwareDiagnosticsCoordinator.swift`, `MTPDevicesSheet.swift`
    - Agent C: `WebDAVClient.swift`, `SMBAndSFTPAdapters.swift`, `RealQRCodeView.swift`, `CompanionCoordinator.swift`, `Tests/McFilesRemoteTests/WebDAVAndRemoteTests.swift`
    - Agent D: `QuickLookCoordinator.swift`, `ShortcutEditorView.swift`, `GalleryView.swift`
  - **Phase B (Single Integrator Pass):**
    - Wired `ExplorerStore` to `ExplorerBackendCoordinator`, `HardwareDiagnosticsCoordinator`, `CompanionCoordinator`, `CustomShortcutStore`, `TransferEngine`, `UndoJournal`, `ArchiveService` (ZIP compress + zip-slip-guarded extract), `RecursiveSearchEngine`, `BatchRenameEngine`, `ChecksumService`, `CommandRegistry`, `PathAutocomplete`, and `FileFlowPalette`.
    - Mounted `NativeExplorerTableView` (`NSTableView` + drag/drop) and `QuickLookCoordinator.shared` in `McFilesMacApp.swift`.
    - Added `FileViewMode.gallery`, `Show File Name Extensions` toggle, `FileGrouper` grouping, `TrashActionBar`, `SavedSearchBar`, unified flat context menu (`Quick Look`, `Extract ZIP Here…`, `Open With Default App…`), and real `CoreImage` QR pairing.
- **Verification:** `python3 scripts/static-audit.py` → **`84 Swift files, 35,270 lines, 247 public types, 0 collisions, 0 issues`**. *(Real `swift build` / `swift test` awaits manual `workflow_dispatch` on macOS runner.)*

---

### Entry 015 — Self-Contained NTFS RW, Unmounted SSD Auto-Discovery, `McManager` Rename & First Manual macOS CI Run (`#52968926203`)
- **Date:** 2026-12-31
- **Coordinators:** Alex (Tech Lead) & Alexandria (PM / Devil's Advocate)
- **What Changed:**
  - **Self-Contained NTFS RW (`5a42111`):** Updated `NTFSDriverStatusDetector` and `HardwareDiagnosticsCoordinator` to prefer bundled `ntfsprogs` inside `.app/Contents/Resources/ntfsprogs/`, added streaming `copyLocalFile` (`ntfscp`) to `DirectNTFSProvider`, and routed `ExplorerStore` create/rename/paste/delete operations on clean NTFS volumes through `DirectNTFSProvider`.
  - **Unmounted 500 GB SSD Discovery (`2d690ed`):** Added `ExplorerStore.refreshDiskInventoryFromDiagnostics()` using `DiskUtilClient` so unmounted/unreadable external drives appear in Drive Doctor automatically instead of being skipped by `FileManager.mountedVolumeURLs`.
  - **App Rename to `McManager` (`d77a119`):** Set `PRODUCT_NAME: McManager` in `project.yml`, updated `Info.plist`s, WindowGroups, Sidebar, PWA manifest, WebDAV User-Agent, and `scripts/build-macos-adhoc.sh` (`McManager.app`).
  - **Manual macOS CI Triggered:** Started GitHub Actions `workflow_dispatch` Run `#52968926203` (`macos-15`: `swift build -Xswiftc -warnings-as-errors`, `swift test`, `swiftlint --strict`).
- **Verification:** `python3 scripts/static-audit.py` → **`84 Swift files, 35,464 lines, 247 public types, 0 collisions, 0 issues`**. macOS CI run `#52968926203` currently in progress.

---

### Entry 016 — S5 Windows Explorer Parity + `ntfsprogs` Packaging & Manual Release Workflow
- **Date:** 2026-12-31
- **Coordinators:** Alex (Tech Lead) & Alexandria (PM / Devil's Advocate)
- **What Changed:**
  - **Per-Folder View Memory (`FolderViewPreference`):** `ExplorerStore` now saves and recalls `viewMode`, `sortField`, `sortDirection`, `isCompactRowDensity`, and `groupingMode` per folder path when `rememberViewPerFolder` is enabled.
  - **Item Checkboxes & Invert Selection:** Added `showItemCheckboxes` toggle (renders selection checkboxes in Details view) and `invertSelection()` command in Edit menu.
  - **Tab Drag-Drop & Reorder + Quick Access Reorder:** Added `.dropDestination(for: URL.self)` on tabs, tab context menu (`Duplicate Tab`, `Move Tab Left/Right`, `Close Other Tabs`, `Close Tab`), and `.onMove` reorderable Quick Access bookmarks in `SidebarView`.
  - **Self-Contained Packaging:** Updated `scripts/build-macos-adhoc.sh` to bundle `ntfsprogs` + dylibs (`dylibbundler`) into `McManager.app/Contents/Resources/ntfsprogs/` and added manual `workflow_dispatch` `.github/workflows/release-adhoc.yml`.
- **Note on CI Run `#52968926203`:** Both `macos-15` jobs were cancelled by GitHub's free runner queue timeout before execution; repo is ready for manual compile whenever convenient.

---

### Entry 017 — Daily Maintenance Sync (2027-01-01 09:00 IST)
- **Date:** 2027-01-01 (IST)
- **Coordinators:** Alex (Tech Lead) & Alexandria (PM / Devil's Advocate)
- **Repo Health:** Clean working tree at `efcf940`; `scripts/static-audit.py` passes (**85 Swift files · 35,804 lines · 248 public types · 0 collisions · 0 issues**); 0 open issues or PRs on `akilvibes/McManager`.
- **Docs Updated:** `TASK_SHEET.md` (`T-018`, `T-105` → `[!]`), `RCA_LOG.md` (`RCA-006` for `#52968926203` `macos-15` queue timeout), `ERROR_CATALOG.md` (`ERR-CI-003`), `DEVLOG.md` (Entry 017).
- **Blockers:** No local Swift/Xcode on Ubuntu VM; owner freeing Mac disk space for Xcode; GitHub `macos-15` free runner queue timed out `#52968926203`.
- **Next Action:** Run `./scripts/build-macos-adhoc.sh 0.5.0-beta` on Mac or trigger `Build McManager macOS App (Ad-Hoc $0)` off-peak via `workflow_dispatch`.
