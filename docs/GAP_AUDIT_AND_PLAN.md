# McFiles / McManager — Complete Gap Audit & Implementation Plan

> **Audit Date:** 2026-12-31 (IST) · **Audited Commit:** `cf3c135`  
> **Conducted By:** **Alex** (Technical Lead) & **Alexandria** (Product Manager & Devil's Advocate)  
> **Methodology:** Direct code inspection of `Sources/McFilesUI/` + `Apps/` against all 34 backend services, `docs/SPEC.md`, `DESIGN.md`, and `FileFlow_Coding_Agent_Kit`.

---

## 1. Executive Reality Check (No Bluffing!)

| Metric | Current State | Meaning |
| :--- | :---: | :--- |
| **Swift 6 Compilation Verified on macOS?** | **No (0 runs)** | 71 Swift files / 28,259 lines written on Linux VM; zero real `swift build` / `swift test` / `xcodebuild` runs yet. |
| **Backend Services Wired into UI / Apps** | **`4 / 34` (12%)** | Only `DuplicateFinderService`, `StorageUsageAnalyzer`, `FileSorter`, and `WindowsFilenameSanitizer` are called by `McFilesUI` / `Apps`. **30 built backend services are currently disconnected!** |
| **`ExplorerStore` Direct `FileManager.default` Calls** | **21** | UI still uses naive `FileManager` loops instead of `LocalFileSystemProvider`, `TransferEngine`, and `UndoJournal`! |
| **`NativeExplorerTableView` (100k-row `NSTableView`)** | **Unmounted** | Built in `Apps/McFilesMac/`, **not** referenced by `McFilesMacApp` or `FileBrowserPaneView`. |
| **`McFilesUI` Imports `McFilesFileSystem` / `McFilesMTP`?** | **No** | Neither module is even imported inside `Sources/McFilesUI/`. |
| **Localization Catalogs (`.xcstrings`)** | **0** | All UI strings hardcoded English. |
| **UI / Integration / Hardware Tests** | **0** | Unit tests exist for 6 backend packages; zero XCUITest / real-DMG / real-NTFS / real-MTP runs. |

---

## 2. Exact Gap Breakdown by Layer

### A. Implementation & Wiring Gaps (CRITICAL — `30 / 34` Services Unwired!)

| Subsystem | Built on Disk | Currently Missing in `McFilesUI` / `Apps` | User Impact If Unfixed |
| :--- | :--- | :--- | :--- |
| **Filesystem & Search** | `LocalFileSystemProvider`, `MetadataHygieneGuard`, `RecursiveSearchEngine`, `ArchiveService` | **0/4 wired.** `McFilesUI` doesn't import `McFilesFileSystem`. No live `FSEvents` directory watcher. `compressSelectedToZip()` uses ad-hoc `/usr/bin/ditto`; **ZIP extraction UI** not connected to `ArchiveService` (zip-slip guard unused!). | Large folders won't stream incrementally; external changes won't auto-refresh; Archive extract missing zip-slip protection! |
| **Transfers & Undo** | `TransferEngine`, `ChecksumService`, `UndoJournal` | **0/3 wired.** `ExplorerStore.pasteIntoCurrentFolder()` uses naive `FileManager.moveItem/copyItem` — **cross-volume move verification, conflict dialog (`Replace/Skip/Keep Both`), `.mcfiles-partial` cleanup, real pause/resume mid-file, and `⌘Z` Undo/Redo are NOT connected!** | Risk of silent partial failure / no mid-file pause / no Undo / no SHA-256 verification! |
| **Drive Doctor & NTFS** | `DiskUtilClient`, `ExFATCheckRunner`, `HardwareLinkProbe`, `CopyOffConvertPlanner`, `FormatAdvisor`, `DirectNTFSProvider`, `NTFSDriverStatusDetector`, `WindowsFastStartupGuide`, `DiagnosticReportExporter` | **0/9 wired.** `DriveDoctorSheet` and `CopyOffConvertWizardSheet` render static/model data instead of calling live `DiskUtilClient` + `fsck_exfat -n` + `system_profiler` USB checks + `NTFSDriverStatusDetector` + real backup/format execution + Markdown report export! | Unreadable SSDs won't actually diagnose on Mac; NTFS \$0 actions won't launch real backend! |
| **Android MTP & ADB** | `MTPProvider`, `MTPConflictDoctor`, `MTPDeviceQuirkDB`, `ADBProvider` | **0/4 wired.** Sidebar `"USB Devices (MTP)"` button only shows a toast (`"ready"`)! No live USB polling, no `MTPConflictDoctor` card in UI, no ADB toggle. | Android phones cannot actually be browsed yet! |
| **Companion PWA & Remote** | `CompanionServer`, `CompanionPairingPayload`, `AppleKeychainStore`, `RemoteConnectionConfig` | **0/4 wired.** `CompanionPairingSheet` displays a placeholder URL/token instead of starting the real `NWListener` `CompanionServer` (Bonjour `_mcfiles._tcp` + embedded PWA)! `RemoteConnectSheet` doesn't save passwords in `AppleKeychainStore` or mount SMB/SFTP/WebDAV! | Scanning QR on iPhone won't actually connect to the Mac! |
| **Core Utilities** | `BatchRenameEngine`, `CommandRegistry`, `PathAutocomplete`, `SearchFilter`, `AppPreferences`, `FileFlowPalette` | **0/6 wired.** `ExplorerStore` duplicates ad-hoc `UserDefaults` keys, custom palette list, and manual rename logic instead of sharing `McFilesCore` single sources of truth. | Divergent shortcuts, duplicated theme/pref logic, no real `~`/Tab path autocomplete in Omnibar! |
| **macOS 100k-row Table** | `NativeExplorerTableView` | **Not mounted.** Pure SwiftUI `LazyVStack` is currently rendered instead of the `NSTableView` bridge on macOS. | Scrolling slows down past ~15k–25k rows. |

---

### B. Missing Feature-Level Capabilities (from `SPEC.md` + `FileFlow FEATURE_SPEC.md`)

1. **Interactive Conflict Resolution Sheet** — side-by-side Source vs. Destination compare (size, modified date, thumbnail, *Replace / Skip / Keep Both / Replace If Newer / Apply to All*).
2. **Real ZIP Extraction UI** — *Extract Here* / *Extract To…* / **Browse inside `.zip` without extracting** (backed by `ArchiveService` zip-slip guard).
3. **Custom Keyboard Shortcut Editor** — currently only switches between 2 presets (`macNative` vs `windowsExplorer`); user asked to *"let the user alter those in app settings"* → need per-command key recorder persisted in `AppPreferences`.
4. **Remote Protocol Live Backends** — `RemoteShareModels` & `AppleKeychainStore` exist, **but actual SMB mount (`NetFS`), SFTP client, and WebDAV HTTP client implementations do NOT exist yet**!
5. **Trash View & Restore** — Sidebar has Trash link, **but no "Put Back / Restore" or "Empty Trash" flow**.
6. **File Grouping in Views** — Group by *Kind, Date Modified, Name, Size, None* (in `FileFlow FEATURE_SPEC.md`).
7. **Empty Folder Discovery** — listed in `FileFlow FEATURE_SPEC.md` §12 alongside Storage Analyzer & Duplicates.
8. **Gallery View & Adjustable Thumbnail Size Slider** — large preview + filmstrip in Grid/Gallery.
9. **Saved Searches / Smart Folders & Recent Searches** — history pills + sidebar-pinned dynamic searches.
10. **Live Quick Look (`Space`) on macOS** — `QuickLookBridge` exists for iOS; macOS needs `QLPreviewPanel` coordinator wired to `Space` & Preview Pane button!
11. **Real QR Code Image Generator (`CoreImage.CIQRCodeGenerator`)** — `CompanionPairingSheet` currently draws a decorative `Canvas` pattern; must encode the real `CompanionPairingPayload` URL so phone cameras actually scan & pair!
12. **Git Status Badges & Folder Sync/Compare** (Phase 3 / P2) — model slot `GitFileState` exists; no async `git status` reader or sync/diff UI yet.
13. **Actual `DirectNTFSProvider` Helper Discovery/Packaging** — provider protocol exists; needs real `ntfs-3g`/`ntfsprogs` CLI integration tested on an `.ntfs` disk image + clean unmount/remount prompt.
14. **Real `MTPHelperTransport` Binary Packaging** — `go-mtpx` CLI bridge protocol exists; needs documented/optional bundled build or Homebrew fetch + real Samsung/Pixel test matrix.
15. **Signed FSKit Driver (`McFilesNTFSFS`)** — intentionally blueprint-only under \$0 budget (`ADR-010`).

---

### C. Platform, Quality, Security & Release Gaps

1. **Zero real Swift 6 compile/test runs** (`workflow_dispatch` CI never triggered yet).
2. **No `xcodegen generate && xcodebuild` check in `.github/workflows/ci.yml`** (CI only builds SwiftPM library targets — doesn't verify `McFilesMac`, `McFilesiOS`, `FinderSync`, or `AppIcon.appiconset`!).
3. **No GitHub Release / Ad-Hoc `.zip` artifact workflow** (for downloading the \$0 Mac app directly from Releases).
4. **No Localization (`.xcstrings`)** — English strings hardcoded across all views.
5. **No Accessibility / VoiceOver / Focus-Ring Automated Tests** (`XCUITest` or SwiftUI snapshot tests).
6. **No `Data` Persistence for Undo/History Across Tabs/Restarts** (in-memory only until wired to `UndoJournal`).
7. **No Real-Hardware Testing Yet** (NTFS HDD, dirty exFAT SSD, USB-C 480 Mbps cable, Android MTP phone, iPhone Safari PWA).

---

## 3. Prioritized Implementation Plan (6 Crisp Sprints)

| Sprint | Goal | Key Deliverables | Exit Gate |
| :---: | :--- | :--- | :--- |
| **S1** *(Immediate)* | **First Real Compile & Green Baseline** | Run manual `workflow_dispatch` CI (`macos-15`); add `xcodegen` + `McFilesMac`/`McFilesiOS` compile job; fix every Swift 6 compiler/test/SwiftLint issue; log RCAs. | Green `swift build`, `swift test` (6 suites), `xcodebuild` Mac + iOS! |
| **S2** *(Core Wiring)* | **Connect `McFilesUI` to Real Backend Actors** | Import `McFilesFileSystem` & `McFilesMTP`; swap `ExplorerStore`'s 21 `FileManager.default` calls for **`LocalFileSystemProvider`**, **`FSEvents` watcher**, **`TransferEngine`**, **`ChecksumService`**, **`UndoJournal`**, **`MetadataHygieneGuard`**, **`RecursiveSearchEngine`**, **`BatchRenameEngine`**, **`CommandRegistry`**, **`PathAutocomplete`**, **`SearchFilter`**, **`AppPreferences`**, **`FileFlowPalette`**. Add **Conflict Resolution Sheet**, **ZIP Extract UI**, and **macOS `QLPreviewPanel` (`Space`)**. | `0` direct copy/move loops in `ExplorerStore`; Undo, Conflict sheet & live `FSEvents` work! |
| **S3** *(Hardware Mastery)* | **Wire Drive Doctor, \$0 NTFS & Android MTP** | Connect `DriveDoctorSheet` to **`DiskUtilClient`**, **`ExFATCheckRunner`**, **`HardwareLinkProbe`**, **`CopyOffConvertPlanner`**, **`FormatAdvisor`**, **`NTFSDriverStatusDetector`**, **`DirectNTFSProvider`**, and **`DiagnosticReportExporter`**. Connect sidebar Devices row to **`MTPProvider`**, **`MTPConflictDoctor`**, **`MTPDeviceQuirkDB`**, and **`ADBProvider`**. | Unreadable SSD diagnostic report exports cleanly; NTFS RO shows real free options; MTP Conflict Doctor lists live daemons! |
| **S4** *(Ecosystem & iPhone)* | **Wire Real Companion PWA, QR & Remote** | Start real **`CompanionServer`** (`NWListener` `_mcfiles._tcp`) from UI; swap placeholder QR for real **`CIQRCodeGenerator`** encoding `CompanionPairingPayload`; wire **`AppleKeychainStore`** + `NetFS` SMB mount + SFTP/WebDAV client backends. | iPhone Safari scans real QR, browses Mac folder, streams 206 video, uploads file! |
| **S5** *(UX Polish & Power)* | **Close Remaining Feature Gaps** | Mount **`NativeExplorerTableView`** for macOS Details view (100k+ rows); add **per-command Shortcut Recorder** in Settings; add **File Grouping**, **Trash Restore / Empty**, **Empty Folder Finder**, **Gallery view + thumbnail slider**, **Saved/Recent Searches**, and **`.xcstrings`** localization catalog. | Full parity with `SPEC.md` + `FileFlow FEATURE_SPEC.md`! |
| **S6** *(Release & Real Hardware)* | **First Downloadable \$0 Release + Hardware QA** | Wire manual GitHub Release workflow running `build-macos-adhoc.sh` (uploads Universal `.zip` + `.sha256`); run real hardware checklist (NTFS HDD, dirty exFAT SSD, Pixel/Samsung MTP, iPhone Safari PWA); record quirks in `MTPDeviceQuirkDB` & `RCA_LOG.md`. | **v0.5.0-beta** downloadable from GitHub Releases! |

---

## 4. Alexandria's Devil's-Advocate Rules for Executing S1–S6
1. **Do NOT start S2 before S1 compiles green on `macos-15`.** Fixing 30 files before knowing if the base 71 compile wastes cycles.
2. **Never delete `ExplorerStore`'s UI contract while rewiring.** Wrap the real actors behind clean `@MainActor` adapters so SwiftUI stays reactive and clean.
3. **Every Sprint updates `TASK_SHEET.md`, `DEVLOG.md`, `ERROR_CATALOG.md`, and `RCA_LOG.md`**, keeping CI on **`workflow_dispatch` only** (trigger once per sprint, never per commit!).
