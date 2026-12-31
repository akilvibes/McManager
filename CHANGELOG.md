# Changelog

All notable changes to **McFiles** are documented here. Format follows [Keep a Changelog](https://keepachangelog.com/en/1.1.0/).

## [Unreleased]
### Added
- Root [`DESIGN.md`](DESIGN.md) design system grounded in FileFlow brand boards & `docs/design_tokens.json` (Light/Dark tokens, `SF Pro`/`SF Mono` scale, `232pt` sidebar, `48pt` toolbar, `32pt` compact rows, accessibility baseline).
- **Backend & Diagnostics (`71 Swift files · 27,982 lines`):** `McFilesCore` (incl. `ThemeModels`, `BatchRenameEngine`, `CommandRegistry`), `McFilesFileSystem`, `McFilesTransfers` (incl. `TransferEngine`, `UndoJournal`, 3-stage `DuplicateFinderService`), `McFilesDiagnostics` (incl. `DriveSignatureProbe`, `DiskUtilClient`, `ExFATCheckRunner`, `HardwareLinkProbe`, `CopyOffConvertPlanner`, `DirectNTFSProvider`, `StorageUsageAnalyzer`, `DiagnosticReportExporter`), `McFilesMTP` (`MTPProvider`, `MTPConflictDoctor`, `MTPDeviceQuirkDB`, `ADBProvider`), `McFilesRemote` (`CompanionServer`, zero-CDN **Local Web Explorer PWA**, `CompanionPathJail`, `AppleKeychainStore`).
- **FileFlow-styled SwiftUI Explorer UI (`Sources/McFilesUI/`):** `HomeDashboardView` (Quick Access tiles + Recent Files), `SearchResultsView` (filter pills + Best Match), `TransferSpeedHUD` (live green `Canvas` speed graph), Details/Grid/List/Compact/Preview layouts, right-click icon action strip, `DuplicateFinderSheet`, `StorageUsageSheet`, and Theme/Appearance Settings.
- **Tooling & Governance:** `scripts/static-audit.py`, `scripts/build-macos-adhoc.sh`, `scripts/check-helpers-macos.sh`, living docs (`TASK_SHEET.md`, `TECH_STACK.md`, `ERROR_CATALOG.md`, `RCA_LOG.md`, `APP_DOCS.md`, `ZERO_COST_GUIDE.md`, `TEAM_CHARTER.md`).
