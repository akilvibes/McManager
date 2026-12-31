<!-- SPDX-License-Identifier: MIT -->
# Windows File Explorer End-to-End Parity Checklist (McFiles)

> **North Star (Owner Confirmed — Dec 31, 2026):** Windows File Explorer (Win10/Win11) is the behavioral and UX blueprint for **McFiles**, built natively for **macOS 14+** (and **iOS/iPadOS 17+** / Local Web Explorer PWA) in Swift 6 + SwiftUI — while keeping macOS-native strengths (Quick Look, Touch/Trackpad fluidity, APFS/Spotlight speed, native shortcuts default with customizable Windows Explorer preset).

## Research Sources Reviewed
- **Reddit:** `r/mac`, `r/MacOS`, `r/macbookair`, `r/macapps`, `r/MacOSApps`, `r/Windows11` (Windows-to-Mac switcher complaints, Trove/FileNav/Shark Finder alternative discussions, Win11 tab/context-menu/persistence pain points)
- **Hacker News:** Native macOS Finder replacement threads (`#48814952`, `#48817787`, `#43203124`, `#28084159`, `#19903357`, `#37347997`, `#32335214`)
- **Official Microsoft Support:** Windows 11 File Explorer guide (`Home`, `Quick access`, `View > Show`, `Compact view`, `Options`, `Share`, `Cut/Paste`, `Libraries`, `MTP over USB`)
- **YouTube Tutorial Summaries & Transcripts:** Windows 11 File Explorer complete walkthroughs & navigation-pane/tabs/tips videos *(note: text summaries/transcripts were analyzed from cloud search; live video frames were not streamed)*

---

## End-to-End Use-Case Parity Matrix

| # | Category | Windows File Explorer Use Case | Forum / Switcher Pain Point | McFiles Status | Target / Owner |
|---|---|---|---|---|---|
| 1 | **Navigation** | Editable Address Bar + Clickable Breadcrumbs + Copy Path (`Alt+D` / `Cmd+L`, `F4`) | Reddit `r/macbookair`: *"Why is copying a folder path `Opt+Cmd+C` instead of clicking the address bar?"* | `Done` (Omnibar) · Phase B wires `PathAutocomplete` | Phase B |
| 2 | **Navigation** | Back / Forward / Up-one-level + Mouse Side Buttons (`Alt+←/→/↑`) | Muscle memory for navigating nested trees | `Partial` (Buttons & shortcuts) · Mouse button 4/5 queued | Phase B / S5 |
| 3 | **Navigation** | Multi-tab browsing (`Cmd+T`, `Cmd+W`, reorder, drag-file-to-tab, tear-off window) | Win11 `r/Windows11` complained early tabs lacked reorder, drag-to-tab & tear-off | `Partial` (Tabs + drag-drop exist; tear-off & drag-reorder queued) | Phase B / S5 |
| 4 | **Navigation** | Left Sidebar Tree + Pinned Quick Access (reorderable, hide Recents option) | HN & Reddit: *"Finder Recents is messy; give me Quick Access pinned folders + disk drives"* | `Partial` (Pinned sidebar + drives exist; drag-reorder & expand-tree queued) | Phase B / S5 |
| 5 | **Navigation** | Home Landing Screen vs. "This PC / Computer" configurable start location | Win11 allows switching start page between `Home` and `This PC` | `Done` (Home default) · Configurable startup toggle in Phase B | Phase B |
| 6 | **Clipboard & Ops** | **True Cut & Paste** (`Cmd+X` / `Cmd+V`, visual dim on cut items, `Esc` cancels cut) | #1 switcher complaint on Reddit & HN (Finder lacks Cut; requires `Opt+Cmd+V`) | `Done` (Model) · Phase B wires real safe TransferEngine | Phase B |
| 7 | **Clipboard & Ops** | **Safe Folder Merge** (don't wipe destination folder contents on replace) + Conflict Resolution (Replace / Keep Both / Skip / Apply-to-All / Compare size & date) | Finder historically shocked switchers by overwriting entire folders | `Phase A Ready` (`ConflictResolutionSheet`) · Phase B wires it | Phase B |
| 8 | **Clipboard & Ops** | **Multi-step Undo / Redo** (`Cmd+Z` / `Cmd+Shift+Z`) for rename, move, copy, new folder, trash | Users expect Explorer-grade Undo after accidental rename/move | `Phase A` (Agent A Coordinator) · Phase B wires it | Phase B |
| 9 | **Clipboard & Ops** | **New Item Dropdown** (New Folder auto-enters inline rename, Blank `.txt`, `.md`, etc.) | YouTube tutorials & Reddit: Finder hides "New Blank File" | `Partial` (New Folder exists; New Blank File + auto-inline rename queued) | Phase B |
| 10 | **Clipboard & Ops** | **Rename Shortcut** (`F2` in Windows preset, `Return` in Mac preset, `Enter` opens in Windows preset) + Batch Rename | HN `#28084159`: *"Enter should open, F2 should rename"* | `Phase A` (Agent D `ShortcutEditorView`) + `BatchRenameEngine` in Phase B | Phase B |
| 11 | **Selection** | **Item Checkboxes** toggle (`View > Show > Item check boxes`) + Rubber-band/lasso selection + `Select All / Invert Selection` | Essential for multi-select without accidentally losing selection | `Partial` (Selection state) · Checkboxes toggle & Invert queued | Phase B / S5 |
| 12 | **Views & Density** | Details (default folder view), List, Grid (Icons), Columns (Miller), Gallery, Preview Pane, Compact View toggle | HN: *"Columns are too narrow; I want Downloads sorted by Date, others by Name"* | `Phase A` (Agent D `GalleryView`, Miller `columnsView`, Details `NativeExplorerTableView`) | Phase B |
| 13 | **Views & Density** | **View-per-folder memory** (e.g., Downloads = Date desc, Photos = Grid/Gallery, Code = Details) | Top complaint on BOTH `r/Windows11` ("Explorer forgets!") and HN (Finder forgets) | `Queued` (`PerFolderViewPrefs` persistence) | S5 |
| 14 | **Views & Density** | **Show File Name Extensions** & **Show Hidden Files** quick toggles (`Cmd+Shift+.`) | Core Microsoft Support `View > Show` menu staples | `Partial` (Hidden files toggle) · Extension toggle queued | Phase B |
| 15 | **Views & Density** | **Ctrl/Cmd + Scroll Zoom** for thumbnail/grid sizing | Explorer muscle memory for photo/media browsing | `Queued` | S5 |
| 16 | **Inspector & Props** | Right-side **Preview & Properties Panel** + `Alt+Enter` / `Cmd+I` Properties Dialog (Permissions/POSIX, Checksums SHA-256, Open With, Folder Size) | HN: *"Finder Info window is clunky; show checksums & real permissions inline"* | `Partial` (Inspector exists; SHA-256 checksum & `QuickLookCoordinator` wired in Phase B) | Phase B |
| 17 | **Context Menu** | **Clean, flat Context Menu** — NO Win11 "Show more options" split-brain! Common actions bar (Cut/Copy/Paste/Rename/Share/Trash) + Open With + Copy Path + Compress/Extract + Terminal Here | `windowsforum.com` 2026 & `r/Windows11`: *Universal hatred of Win11 hidden legacy context menu* | `Partial` · Phase B wires full unified menu + Extract/Compress + Terminal | Phase B |
| 18 | **Archives** | **Built-in ZIP / Compress & Extract** (with zip-slip security guard) | Microsoft Support highlights built-in ZIP without 3rd-party tools | `Backend Ready` (`ArchiveService`) · Phase B adds Extract/Compress UI | Phase B |
| 19 | **Search** | Fast local search w/ **Type, Date, Size filters** + Wildcard/Regex/Content search (no slow bloated daemon, no cloud ads!) | Reddit: *"Win11 search sucks & shows ads; Finder search is confusing"* | `Done` (UI) · Phase B wires `SearchFilter` & `SearchEngine` | Phase B |
| 20 | **Power Tools** | **Built-in Duplicate File Finder** (SHA-256) & **Storage Usage Visualizer** (TreeMap/Bars) | Neither Win11 nor Finder ships a real checksum duplicate finder (The Drive AI Oct 2026) | `Done` (Wired — `DuplicateFinderService`, `StorageUsageAnalyzer`) | Done |
| 21 | **Power Tools** | **Dual-Pane Mode (`F3`)** & **Command Palette (`Cmd+K`)** & **Open Terminal Here (`F4`)** | Loved in Shark / Trove / Marta / Nimble Commander | `Partial` · Phase B wires `CommandRegistry` & Dual-Pane commands | Phase B |
| 22 | **Status Bar** | Item count, selected count + selected total size, **free disk space** | Everyday Explorer essential | `Done` (Count + selection) · Free disk space confirmed in Phase B | Phase B |
| 23 | **Hardware (Mac+)** | **NTFS Read/Write ($0)**, **Drive Doctor (read-only exFAT/SSD diagnostics)**, **Android MTP + ADB (`$0` replacement for AFT/OpenMTP)** | Reddit `r/mac`: slow APFS HDDs, unreadable NTFS/exFAT drives, broken Android transfers | `Phase A Ready` (Agent B `HardwareDiagnosticsCoordinator` + `MTPDevicesSheet`) | Phase B |
| 24 | **Themes & Privacy** | **Dark Mode & Custom Themes** · **Zero ads, Zero AI bloat, Zero telemetry** | Reddit `r/mac` & `r/Windows11`: *"We do NOT want ads or forced agentic bloat in file manager!"* | `Done` (FileFlow `DESIGN.md` tokens, Light/Dark, zero telemetry) | Done |
| 25 | **Keyboard & Prefs** | **Common/macOS Default Shortcuts** + **1-click Windows Explorer Preset** + full custom remapping | Satisfies both Mac natives & Windows switchers | `Phase A` (Agent D `ShortcutEditorView`) · Phase B wires `AppPreferences` | Phase B |
| 26 | **Cross-Device** | **Local Web Explorer PWA** (iPhone NTFS access via QR, zero expiry, `$0`) + WebDAV/SMB/SFTP | Solves iPhone-to-Mac-to-NTFS gap for `$0` | `Phase A` (Agent C `CompanionCoordinator`, `RealQRCodeView`, `WebDAVClient`) | Phase B |

---

## Anti-Patterns We Explicitly Reject (Learned from Forums)
1. **No Win11 "Show more options" split context menu** — every command stays one right-click away, cleanly grouped with a top quick-action icon strip.
2. **No ads, "Recommended" clutter, or forced cloud upsells** in Home or Search (biggest `r/Windows11` backlash).
3. **No forced "agentic AI" chat panels** blocking file management (`r/mac` strong pushback).
4. **No Electron / JS bloat** — 100% native Swift 6 + SwiftUI (+ AppKit `NSTableView` for 100k-row speed).
5. **No destructive silent overwrites or automatic disk repairs** — Drive Doctor stays read-only (`O_RDONLY` / `-n`), cross-volume moves copy → `fsync` → verify → delete.
6. **No paid requirements or `FUSE-T` corruption defaults** — `$0` forever.

## Phase B Quick-Wins Added From This Audit
While integrating the 30 unwired services in Phase B, we will prioritize checking/adding:
- `View > Show > File Name Extensions` toggle & `Startup Location` (`Home` vs `This PC / Computer`) setting
- `New Blank File` action alongside `New Folder`
- Free disk space indicator in the Status Bar
- Unified flat context menu with `Open With`, `Copy Path`, `Compress / Extract ZIP`, `Open in Terminal`
- Logged for S5 polish: **Per-folder view memory**, **drag-reorderable tabs & Quick Access**, **Ctrl/Cmd+Scroll zoom**, **item checkboxes**, **mouse side-button back/forward**.
