<!-- SPDX-License-Identifier: MIT -->
# McManager

**Windows File Explorer power & clarity. Native Apple speed. Zero unreadable drives. \$0 forever, open source for everyone.**

**McManager** (`akilvibes/McManager`) is a free, open-source, native **Swift 6 + SwiftUI** (+ AppKit `NSTableView`) file manager for **macOS 14+** and **iOS/iPadOS 17+** built to bring **Windows File Explorer end-to-end** to Mac while solving Apple's four biggest external-device headaches:

1. **NTFS External Hard Drives stuck Read-Only (e.g., Seagate 2 TB HDD)** — Self-contained user-space NTFS engine (`DirectNTFSProvider` + bundled `ntfsprogs` inside `McManager.app/Contents/Resources/ntfsprogs/`) for zero-install, zero-Apple-fee Read/Write inside McManager, strict dirty/hibernated NTFS write refusal to protect data, plus a verified **Copy-Off & Convert Wizard** (`exFAT` / `APFS`).
2. **Unreadable External SSDs (e.g., 500 GB SSD)** — Built-in **Drive Doctor** automatically discovers unmounted external partitions via `diskutil`, warns **"DO NOT CLICK INITIALIZE"**, runs **100% read-only** `fsck_exfat -n` dry-runs & USB link-speed probes, and exports anonymized diagnostic reports.
3. **Android Phones & Cameras on Mac** — Native **MTP + ADB (USB & Wi-Fi)** (`MTPProvider`, `ADBProvider`, `MTPConflictDoctor` for `ptpcamerad`/Photos, `MTPDeviceQuirkDB`) replacing dead *Android File Transfer* and Electron-bloated *OpenMTP*.
4. **Windows File Explorer UX on Mac** — Multi-tab bar (drop-to-tab, reorder, duplicate, close others), Home Dashboard + **Details** default view, **Per-Folder View Memory**, **Item Checkboxes**, **Show File Name Extensions** toggle, **Gallery**, **Columns**, **Grid**, **List**, **Compact**, **Preview & Properties Pane** (w/ SHA-256/MD5/CRC-32), **Real Cut & Paste (`⌘X`/`⌘V`)**, **Undo/Redo (`⌘Z`/`⌘⇧Z`)**, **ZIP Compress & zip-slip-guarded Extract**, **3-stage SHA-256 Duplicate Finder**, **Storage Usage Visualizer**, **Command Palette (`⌘K`)**, **Shortcut Editor** (native macOS default + 1-click Windows Explorer preset), and **Zero-Expiry iPhone Local Web Explorer PWA** (`CoreImage` QR + SMB/SFTP/WebDAV).

> **Status:** Full application implemented & wired (**84 Swift files · 35,649 lines · 248 public types · 0 static-audit issues**). Verified statically on Linux; ready for macOS compilation via Xcode / manual GitHub Actions (`workflow_dispatch`).

---

## Documentation & Handoffs

- **[`docs/HANDOFF.md`](docs/HANDOFF.md)** — **Start here to compile, package `McManager.app`, and test on real hardware**
- **[`DESIGN.md`](DESIGN.md)** — FileFlow Design System & Visual Source of Truth (colors, typography, spacing, official layered icon)
- **[`docs/WINDOWS_EXPLORER_PARITY_CHECKLIST.md`](docs/WINDOWS_EXPLORER_PARITY_CHECKLIST.md)** — End-to-end Windows File Explorer parity matrix
- **[`docs/SPEC.md`](docs/SPEC.md)** — Master Product & Engineering Specification
- **[`docs/COMPETITIVE_ANALYSIS.md`](docs/COMPETITIVE_ANALYSIS.md)** — Open-source file managers & MTP tools compared
- **[`docs/FILESYSTEM_AND_DRIVE_DOCTOR.md`](docs/FILESYSTEM_AND_DRIVE_DOCTOR.md)** — NTFS engine, SSD diagnostics, magic-byte table, Format Advisor & Companion Bridge
- **[`docs/ZERO_COST_GUIDE.md`](docs/ZERO_COST_GUIDE.md)** — **\$0 Forever Strategy** (no \$99/yr Apple Developer account required)
- **[`docs/TASK_SHEET.md`](docs/TASK_SHEET.md)** · **[`docs/DEVLOG.md`](docs/DEVLOG.md)** · **[`docs/TECH_STACK.md`](docs/TECH_STACK.md)** · **[`docs/ERROR_CATALOG.md`](docs/ERROR_CATALOG.md)** · **[`docs/RCA_LOG.md`](docs/RCA_LOG.md)** · **[`docs/APP_DOCS.md`](docs/APP_DOCS.md)**

---

## Repository Structure

```text
McManager/
├── Package.swift                  # Shared Swift 6.0 multiplatform package (7 targets + 6 test suites)
├── project.yml                    # XcodeGen spec → McFiles.xcodeproj (PRODUCT_NAME: McManager)
├── DESIGN.md                      # Permanent UI/UX visual source of truth
├── Apps/
│   ├── McFilesMac/                # macOS 14+ app, NativeExplorerTableView, QuickLookCoordinator, DiskMonitor
│   └── McFilesiOS/                # iOS/iPadOS 17+ app, DocumentPickerBridge, QuickLookBridge
├── Extensions/
│   ├── McFilesFinderSync/         # "Open in McManager" Finder context menu extension
│   └── McFilesNTFSFS/             # FSKit user-space NTFS extension blueprint (optional, requires Apple entitlement)
├── Sources/
│   ├── McFilesCore/               # Models, sorting, ThemeModels, BatchRenameEngine, CommandRegistry
│   ├── McFilesFileSystem/         # FileSystemProvider, LocalFS, DirectoryWatcher, HygieneGuard, Search
│   ├── McFilesDiagnostics/        # Drive Doctor, DiskUtilClient, ExFATCheckRunner, DirectNTFSProvider, StorageUsage
│   ├── McFilesTransfers/          # TransferEngine actor, ConflictResolution, ChecksumService, DuplicateFinder, UndoJournal
│   ├── McFilesMTP/                # MTPProvider, ADBProvider, MTPConflictDoctor, MTPDeviceQuirkDB
│   ├── McFilesRemote/             # CompanionServer, LocalWebPWAAssets, WebDAVClient, SMB/SFTP, Keychain
│   └── McFilesUI/                 # Adaptive SwiftUI Explorer shell, coordinators, sheets, gallery, shortcuts
├── Tests/                         # Unit tests for Core, FileSystem, Diagnostics, Transfers, MTP, Remote
├── scripts/
│   ├── static-audit.py            # Cross-module static audit (SPDX, concurrency, security, zero collisions)
│   ├── build-macos-adhoc.sh       # Builds & ad-hoc signs McManager.app + bundles ntfsprogs ($0)
│   └── check-helpers-macos.sh     # Inspects local macOS helper availability
└── docs/                          # Full specs, handoffs, ADRs, task sheet, devlog, RCA log
```

---

## Quick Compile & Package (on macOS)

```bash
# 1. Run static audit & Swift Package unit tests
python3 scripts/static-audit.py
swift test

# 2. Build Universal ad-hoc signed McManager.app (auto-bundles ntfsprogs if installed)
chmod +x scripts/build-macos-adhoc.sh
./scripts/build-macos-adhoc.sh 0.5.0-beta

# Or generate Xcode project to run directly in Xcode:
brew install xcodegen
xcodegen generate
open McFiles.xcodeproj
```

Or on GitHub: open **Actions → `Build McManager macOS App (Ad-Hoc $0)` → Run workflow** (`workflow_dispatch`) to build and download `McManager-0.5.0-beta-macOS-universal-adhoc.zip`.

---

## License

**MIT License** (Core & App) with a strict separate-process boundary for optional GPL helpers (`ntfs-3g` / `ntfsprogs`). See [`LICENSE`](LICENSE) and [`docs/DECISIONS.md`](docs/DECISIONS.md) (`ADR-002`).
