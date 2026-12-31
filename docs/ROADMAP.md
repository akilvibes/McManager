# McFiles Product Roadmap

## Phase 0 — Foundation & Spec *(Completed 2026-12-31)*
- [x] Research open-source macOS/cross-platform file managers & late-2026 NTFS/FSKit state
- [x] Write master spec (`docs/SPEC.md`), competitive analysis, Drive Doctor spec, architecture, UX system, ADRs, and prompt playbook
- [x] Scaffold clean Swift 6 multiplatform SPM + XcodeGen project structure with real domain models, sorting, sanitizer, diagnostics rules, transfer contracts, and SwiftUI shells
- [x] Initialize engineering log (`docs/DEVLOG.md`) and GitHub CI/templates

## Phase 1 — MVP (`v0.5.0`: "Explorer on Mac")
**Goal:** Daily-driver Windows Explorer simplicity on macOS + read-only Drive Doctor.
- [ ] `LocalFileSystemProvider` streaming enumeration + `FSEvents` live watching
- [ ] `TransferEngine` actor (copy, verified cross-volume move, pause/resume/cancel, conflict dialog, `._*` hygiene filter)
- [ ] `UndoJournal` (Create, Rename, Copy, Move, Trash)
- [ ] macOS Explorer shell: Tabs, Omnibar (breadcrumbs + `⌘L` edit + autocomplete), Command Toolbar, Sidebar, Status Bar
- [ ] `NSTableView` virtualized Details View (100k+ files at 60/120 fps), Grid View, List View
- [ ] Windows Explorer keyboard preset (`F2`, `Enter`, `⌘X/C/V` ghosted, `Delete`, `⇧Delete`, `F5`) + Finder preset toggle
- [ ] Quick Look (`Space`) & Preview Pane (`⌘P`)
- [ ] Read-only **Drive Doctor** (`DiskArbitration` + `IOKit` + magic-byte probe + `fsck_exfat -n` + plain-English cards)
- [ ] **Copy-Off & Convert Wizard** (Backup → Verify → Format exFAT/APFS → Restore)

## Phase 2 — Public Launch (`v1.0.0`: "NTFS + iPhone + Power")
**Goal:** Top-of-the-segment open-source release across macOS & iOS.
- [ ] Signed `McFilesNTFSFS.appex` **FSKit** user-space NTFS RW driver (macOS 26+) with NTFS named streams (no `._*`) & dirty/hibernated safety lock
- [ ] Optional Tier 2 fallback adapter (`macFUSE 5.3+` FSKit / `ntfs-3g` helper) for macOS 13–15
- [ ] Full **iOS & iPadOS App** (adaptive iPhone bottom bar + iPad `NavigationSplitView` + USB-C exFAT/APFS + `UIDocumentPicker` bookmarks)
- [ ] **McFiles Mac Companion Bridge** (`_mcfiles._tcp` Bonjour + QR TLS pairing + seekable media streaming) — browse Mac's NTFS/ext4 drives from iPhone!
- [ ] **Dual-Pane Mode** (`⌘⇧D`) with cross-pane drag/drop
- [ ] **Command Palette** (`⌘⇧P` / `⌘K`)
- [ ] **Batch Rename** with live Before/After preview
- [ ] **Checksum Inspector** (MD5/SHA-1/SHA-256/CRC32) & Archive browse/extract (ZIP/TAR/7z)
- [ ] **SMB / SFTP / WebDAV** graphical mount (Keychain backed)
- [ ] **Native Android MTP Browser** (`MTPProvider` via lightweight `go-mtpx` helper — replaces OpenMTP & discontinued Android File Transfer with zero Electron bloat!) + **MTP Conflict Doctor** (`ptpcamerad`/Photos/cable detector)
- [ ] **Zero-Cost (`\$0`) Distribution:** Ad-hoc universal builds via free GitHub Actions `macos-15` CI + transparent first-launch instructions + Local Web Explorer PWA for iPhone/Android (see `docs/ZERO_COST_GUIDE.md`)
- [ ] Accessibility (VoiceOver/Dynamic Type) & Localization catalog pass

## Phase 3 — Power Ecosystem (`v1.5–v2.0`)
- [ ] Optional **ADB wired/wireless Android mode** + crowdsourced VID:PID MTP device quirk registry (`\$0` alternative to MacDroid)
- [ ] Git branch badge & inline modified/untracked file indicators
- [ ] Visual Disk Space Analyzer (treemap/sunburst) & Duplicate File Finder
- [ ] Folder Sync & Diff preview (dry-run mirror/two-way)
- [ ] Named Workspaces & Finder Sync extension ("Open in McFiles")
- [ ] Optional read-only Linux `ext4` / BitLocker reader plugins (via separate community extensions)
- [ ] Optional drive benchmark & SMART history graphs
- [ ] Community localization (15+ languages)
