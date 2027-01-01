# McFiles / McManager — Master Task Sheet

> **Last Updated:** 2027-01-01 (IST)  
> **Maintained By:** Alex (Tech Lead) & Alexandria (PM / Devil's Advocate)  
> **Update Cadence:** Daily automated audit at **09:00 IST** + after every milestone commit.  
> **Repository:** `https://github.com/akilvibes/McManager` (PUBLIC · MIT License + isolated GPL helpers)

---

## 1. Status Legend
`[ ]` Planned · `[~]` In Progress · `[!]` Blocked / Needs Review · `[x]` Done · `[?]` Needs Owner Decision

---

## 2. Active Wave — Full-Fledged Application Build (`ADR-011`)

| ID | Task | Owner Squad | Module / Path | Status | Acceptance Criteria | Notes |
| :--- | :--- | :--- | :--- | :---: | :--- | :--- |
| T-001 | Spec suite, competitive audit (incl. OpenMTP/AFT), \$0 strategy | Coordinators | `docs/` | `[x]` | All core docs complete & logged | Pushed to `main` |
| T-002 | Make `akilvibes/McManager` public & lock `ADR-002`/`ADR-011` | Alex | GitHub / `docs/DECISIONS.md` | `[x]` | Visibility `PUBLIC`, MIT accepted | Done 2026-12-31 |
| T-003 | Switch CI to manual `workflow_dispatch` only | Alex | `.github/workflows/ci.yml` | `[x]` | Zero auto CI runs on push/PR | Per owner instruction |
| T-004 | Preferences, SearchQuery, BatchRenameEngine, ByteFormatter, CommandRegistry, PathAutocomplete | Core & Search | `Sources/McFilesCore/`, `Tests/McFilesCoreTests/` | `[x]` | Pure Swift 6, zero deps, unit tests | Done 2026-12-31 |
| T-005 | `LocalFileSystemProvider`, `MetadataHygieneGuard`, `RecursiveSearchEngine`, `ArchiveService` | FileSystem & Transfers | `Sources/McFilesFileSystem/`, `Tests/McFilesFileSystemTests/` | `[x]` | Streaming 250-item batches, symlink-loop guard, zip-slip guard | Done 2026-12-31 (reuses `McFilesCore.SearchQuery`) |
| T-006 | `ChecksumService`, `TransferEngine` actor, `UndoJournal` | FileSystem & Transfers | `Sources/McFilesTransfers/`, `Tests/McFilesTransfersTests/` | `[x]` | Verified cross-volume move, pause/resume/cancel, `.mcfiles-partial` cleanup | Done 2026-12-31 |
| T-007 | `DiskUtilClient`, `ExFATCheckRunner`, `HardwareLinkProbe`, `CopyOffConvertPlanner`, `DirectNTFSProvider`, `DiagnosticReportExporter` | Drive Doctor & NTFS | `Sources/McFilesDiagnostics/`, `Tests/McFilesDiagnosticsTests/` | `[x]` | Read-only default, dirty-flag write refusal, PII/serial redaction | Done 2026-12-31 |
| T-008 | `MTPModels`, `MTPConflictDoctor`, `MTPDeviceQuirkDB`, `MTPProvider`, `ADBProvider` | Android MTP & ADB | `Sources/McFilesMTP/`, `Tests/McFilesMTPTests/` | `[x]` | Zero Electron, `ptpcamerad`/Photos detector, mockable transport | Done 2026-12-31 |
| T-009 | `CompanionSecurity`, `LocalWebPWAAssets`, `CompanionHTTPProtocol`, `CompanionServer`, `RemoteShareModels` | Companion PWA & Remote | `Sources/McFilesRemote/`, `Tests/McFilesRemoteTests/` | `[x]` | Path-jail blocks `../`, 206 Range streaming, zero-CDN PWA (`node --check` pass) | Done 2026-12-31 |
| T-010 | Full FileFlow-styled SwiftUI Explorer UX + macOS `NSTableView` bridge + `DiskMonitor` + `TerminalLauncher` + iOS bridges + `FinderSync` + `FSKit` stub | Explorer UX & Platform | `Sources/McFilesUI/`, `Apps/`, `Extensions/` | `[x]` | Matches `DESIGN.md`, `docs/design_tokens.json`, & both UX refs (Home, Search, Details/Tags, Preview, TransferSpeedHUD, DuplicateFinder, StorageUsage, Themes) | Done 2026-12-31 |
| T-011 | `scripts/static-audit.py`, `scripts/build-macos-adhoc.sh`, `scripts/check-helpers-macos.sh` | Alex / Tooling | `scripts/` | `[x]` | **0 audit issues across 85 Swift files / 35,804 lines / 248 public types** | Done 2026-12-31 |
| T-012 | `ThemeModels` (`FileFlowPalette`, `FileFlowDesignTokens`, themes, tags, tile colors) | Backend Feature | `Sources/McFilesCore/`, `Tests/McFilesCoreTests/` | `[x]` | 100% HEX parity w/ `docs/design_tokens.json`, backward-compatible `Codable`, unit tests | Done 2026-12-31 |
| T-013 | `DuplicateFinderService` (3-stage size → 64KB head+tail → full SHA-256) | Backend Feature | `Sources/McFilesTransfers/`, `Tests/McFilesTransfersTests/` | `[x]` | Symlink-loop safe, `wastedBytes` sorted, wired to `DuplicateFinderSheet`, unit tests | Done 2026-12-31 |
| T-014 | `StorageUsageAnalyzer` (categories, top folders, largest files, percentages) | Backend Feature | `Sources/McFilesDiagnostics/`, `Tests/McFilesDiagnosticsTests/` | `[x]` | Symlink-loop safe, `maxDepth`, wired to `StorageUsageSheet`, unit tests | Done 2026-12-31 |
| T-015 | Establish root `DESIGN.md` & archive FileFlow Brand Kit (`docs/assets/brand/`, `docs/design_tokens.json`) | Alex / Design | `DESIGN.md`, `docs/` | `[x]` | Permanent visual source of truth for colors, type, spacing, motion, a11y | Done 2026-12-31 |
| T-016 | Windows File Explorer End-to-End Parity Audit & Checklist | Alexandria | `docs/WINDOWS_EXPLORER_PARITY_CHECKLIST.md` | `[x]` | Reddit/HN/Microsoft Support/YouTube summary synthesis + anti-patterns | Done 2026-12-31 |
| T-017 | Self-contained NTFS RW routing, unmounted SSD discovery & `McManager` rename | Alex | `DirectNTFSProvider`, `ExplorerStore`, `project.yml`, `Info.plist` | `[x]` | Bundled `ntfsprogs` lookup, `copyLocalFile`, `diskutil` unmounted merge, `PRODUCT_NAME: McManager` | Done 2026-12-31 |
| T-018 | S5 Explorer parity (per-folder views, checkboxes, tab/Quick Access reorder), `release-adhoc.yml`, `HANDOFF.md`, `DriveScenarioTests.swift` | Alex + Alexandria | `Sources/McFilesUI/`, `.github/workflows/`, `docs/`, `Tests/` | `[x]` | All S5 items wired; scenario tests added for Seagate 2TB & 500GB SSD | Done 2026-12-31 |

---

## 3. Integration, QA & Release Backlog

| ID | Task | Owner Squad | Module / Path | Status | Dependencies | Notes |
| :--- | :--- | :--- | :--- | :---: | :--- | :--- |
| T-101 | Cross-module wiring (connect `ExplorerStore` & sheets to all 34+ backend services, `NativeExplorerTableView`, `QuickLookCoordinator`, `MTPDevicesSheet`, `ShortcutEditorView`, `GalleryView`, `RealQRCodeView`, `WebDAVClient`, `SMBShareMounter`, `SFTPClient`) | Alex + Phase A/B | `Sources/McFilesUI/`, `Sources/McFilesRemote/`, `Apps/` | `[x]` | T-004..T-010 | Done 2026-12-31 |
| T-102 | Cross-module static audit (imports, `#if os(...)` guards, Swift 6 `Sendable`, zero `ObservableObject`, zero `/bin/sh -c`) | Alex + Alexandria | All `Sources/`, `Apps/`, `Tests/` | `[x]` | T-101 | **85 files, 35,804 lines, 0 issues** |
| T-103 | Alexandria red-team data-safety review (cross-volume move, dirty NTFS, exFAT dry-run, path-jail, zip-slip, Keychain secrets) | Alexandria | Whole repo | `[x]` | T-101, T-102 | Passed 2026-12-31 |
| T-104 | Commit & push full-fledged code batch to `akilvibes/McManager` | Alex | `main` | `[x]` | T-102, T-103 | CI stays manual |
| T-105 | Manual macOS CI run (`workflow_dispatch`) — compile Swift 6 `-warnings-as-errors` + `swift test` + XcodeGen check | Alex | `.github/workflows/ci.yml` | `[!]` | T-104 | Run `#52968926203` cancelled by `macos-15` queue timeout (`RCA-006`); awaiting retry or local Mac compile |
| T-106 | Fix any compiler/test/SwiftLint findings from CI | Alex | As needed | `[ ]` | T-105 | Log failures in `RCA_LOG.md` |
| T-107 | Bundle/document optional external helpers (`ntfs-3g`, `go-mtpx`, `adb`) & \$0 release guide | Storage + Release | `docs/ZERO_COST_GUIDE.md`, scripts | `[ ]` | T-106 | Respect `ADR-002` GPL boundary |
| T-108 | Hardware validation matrix (real NTFS HDD, exFAT SSD, Android Samsung/Pixel, iPhone Safari PWA) | Owner + Alex | Real devices | `[ ]` | T-106 | Log quirks into `MTPDeviceQuirkDB` |

---

## 4. Living Docs Maintenance Tasks (Daily 09:00 IST)
| Doc | Purpose | Status |
| :--- | :--- | :---: |
| `docs/TASK_SHEET.md` | Active task board, statuses, blockers | `[x]` Active |
| `docs/DEVLOG.md` | Chronological engineering log | `[x]` Active |
| `docs/TECH_STACK.md` | Exact tech stack, tools, dependencies, licenses, OS matrix | `[x]` Active |
| `docs/ERROR_CATALOG.md` | Error codes, causes, plain-English messages, recovery | `[x]` Active |
| `docs/RCA_LOG.md` | Root cause analyses for every notable failure/regression | `[x]` Active |
| `docs/APP_DOCS.md` | User & contributor app manual | `[x]` Active |
| `docs/DECISIONS.md` | ADRs (`ADR-001`–`ADR-011`) | `[x]` Active |
