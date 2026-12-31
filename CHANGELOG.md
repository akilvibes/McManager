# Changelog

All notable changes to **McManager** (formerly McFiles) are documented here. Format follows [Keep a Changelog](https://keepachangelog.com/en/1.1.0/).

## [Unreleased]
### Added
- **App Rename to `McManager`:** Updated `PRODUCT_NAME`, `Info.plist` display names, macOS/iOS WindowGroups, Sidebar, PWA manifest, and ad-hoc build packaging (`McManager.app`).
- **Phase A + Phase B Full Cross-Module Wiring (`84 Swift files · 35,464 lines · 247 public types`):** Connected `ExplorerStore` and all sheets to `ExplorerBackendCoordinator`, `HardwareDiagnosticsCoordinator`, `CompanionCoordinator`, `CustomShortcutStore`, `NativeExplorerTableView` (with drag/drop), `QuickLookCoordinator`, `GalleryView`, `MTPDevicesSheet`, `ConflictResolutionSheet`, `RealQRCodeView`, `WebDAVClient`, `SMBShareMounter`, and `SFTPClient`.
- **Self-Contained NTFS RW & Unmounted SSD Discovery:** Added bundled `ntfsprogs` lookup in `NTFSDriverStatusDetector`, streaming `copyLocalFile` in `DirectNTFSProvider`, NTFS write routing in `ExplorerStore`, and `diskutil` unmounted external SSD discovery.
- **Windows File Explorer Parity:** Saved [`docs/WINDOWS_EXPLORER_PARITY_CHECKLIST.md`](docs/WINDOWS_EXPLORER_PARITY_CHECKLIST.md) and added Show File Extensions toggle, Gallery view, Group by, Undo/Redo, Trash Action Bar, Saved Search Bar, and zip-slip-guarded Extract ZIP.
- Root [`DESIGN.md`](DESIGN.md) design system grounded in FileFlow brand boards & `docs/design_tokens.json` (Light/Dark tokens, `SF Pro`/`SF Mono` scale, `232pt` sidebar, `48pt` toolbar, `32pt` compact rows, accessibility baseline).
- **Backend & Diagnostics:** `McFilesCore` (`ThemeModels`, `BatchRenameEngine`, `CommandRegistry`), `McFilesFileSystem`, `McFilesTransfers` (`TransferEngine`, `UndoJournal`, `DuplicateFinderService`), `McFilesDiagnostics` (`DriveSignatureProbe`, `DiskUtilClient`, `ExFATCheckRunner`, `HardwareLinkProbe`, `CopyOffConvertPlanner`, `DirectNTFSProvider`, `StorageUsageAnalyzer`, `DiagnosticReportExporter`), `McFilesMTP` (`MTPProvider`, `MTPConflictDoctor`, `MTPDeviceQuirkDB`, `ADBProvider`), `McFilesRemote` (`CompanionServer`, zero-CDN **Local Web Explorer PWA**, `CompanionPathJail`, `AppleKeychainStore`).
- **Tooling & Governance:** `scripts/static-audit.py`, `scripts/build-macos-adhoc.sh`, `scripts/check-helpers-macos.sh`, living docs (`TASK_SHEET.md`, `TECH_STACK.md`, `ERROR_CATALOG.md`, `RCA_LOG.md`, `APP_DOCS.md`, `ZERO_COST_GUIDE.md`, `TEAM_CHARTER.md`).
