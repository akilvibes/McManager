# McFiles — Master Product & Engineering Specification

> **Tagline:** Windows File Explorer simplicity. Native Apple speed. Zero unreadable drives. Open source for everyone.  
> **Version:** 0.1.0-draft  
> **Date:** 2026-12-31  
> **Platforms:** macOS 14+ (FSKit NTFS write on macOS 26+) · iOS 17+ / iPadOS 17+  
> **Stack:** Swift 6 · SwiftUI · AppKit/UIKit bridges · Observation (`@Observable`) · FSKit · DiskArbitration · IOKit  
> **License:** MIT (App & Shared Core) · Strict process boundary for optional GPL filesystem helpers (see [ADR-002](DECISIONS.md))  
> **Companion Docs:** [Competitive Analysis](COMPETITIVE_ANALYSIS.md) · [Filesystem & Drive Doctor](FILESYSTEM_AND_DRIVE_DOCTOR.md) · [Architecture](ARCHITECTURE.md) · [UX Design System](UX_DESIGN_SYSTEM.md) · [Vibe Coding Prompts](VIBE_CODING_PROMPTS.md) · [Decisions (ADRs)](DECISIONS.md) · [Roadmap](ROADMAP.md) · [Dev Log](DEVLOG.md)

---

## Table of Contents

1. [Executive Summary & Vision](#1-executive-summary--vision)
2. [Problem Statement (The Three Core Pains)](#2-problem-statement-the-three-core-pains)
3. [Product Principles & Non-Goals](#3-product-principles--non-goals)
4. [Target Users & Personas](#4-target-users--personas)
5. [Competitive Analysis Summary](#5-competitive-analysis-summary)
6. [Feature Specification (Complete Matrix)](#6-feature-specification-complete-matrix)
   - 6.1 Navigation & Windows Explorer Core UX
   - 6.2 Real File Operations & Smart Transfer Engine
   - 6.3 Storage Engine: NTFS Read/Write (macOS)
   - 6.4 Drive Doctor: Unreadable SSD & External Drive Diagnostics
   - 6.5 iOS & iPadOS Companion Experience
   - 6.6 Power User Features (Progressive Disclosure)
   - 6.7 Search, Indexing & Quick Preview
   - 6.8 Security, Privacy & Open-Source Governance
7. [Functional & Non-Functional Requirements](#7-functional--non-functional-requirements)
8. [Data Models & Persistence](#8-data-models--persistence)
9. [Error Handling & Edge Cases](#9-error-handling--edge-cases)
10. [Cross-Platform Reality Matrix (macOS vs iOS)](#10-cross-platform-reality-matrix-macos-vs-ios)
11. [Testing, QA & Release Strategy](#11-testing-qa--release-strategy)
12. [Open Questions & Decisions Needed](#12-open-questions--decisions-needed)
13. [Glossary & References](#13-glossary--references)

---

## 1. Executive Summary & Vision

**McFiles** is a free, open-source, native **SwiftUI multiplatform file manager** built for **macOS** and **iOS/iPadOS** that combines:

1. **Windows File Explorer simplicity** — editable breadcrumb Omnibar, real Cut (`⌘X`) & Paste (`⌘V`) with ghosted items, folder-first natural sorting, `F2` rename, `Enter` to open, clear command toolbar, expandable sidebar tree, and an informative status bar.
2. **Native Apple performance & polish** — Swift 6, SwiftUI + targeted AppKit (`NSTableView`) virtualization for 100,000+ file directories at 60/120 fps, native Quick Look, Finder Sync integration, Liquid/modern native materials, VoiceOver, and Dynamic Type.
3. **First-class external drive support** — directly solves the #1 frustration of Windows-to-Mac switchers and dual-OS users:
   - **NTFS hard drives** stuck as read-only on macOS (via Apple's **FSKit** user-space extension on macOS 26+, with zero kernel extensions and zero SIP reduction, plus guided fallbacks).
   - **Unreadable SSDs** caused by exFAT dirty bits, Windows Fast Startup/hibernation flags, BitLocker, Linux filesystems (`ext4`/`Btrfs`), corrupt GPT headers, USB-C cable/power faults, or macOS permission flags — diagnosed non-destructively by **Drive Doctor**.
4. **Honest, seamless iPhone/iPad support** — natively manages local & exFAT/APFS/FAT32 external drives on iPhone/iPad, and wirelessly bridges NTFS/ext4 drives attached to your Mac via the zero-config **McFiles Companion (LAN/USB tether)** service, working cleanly within Apple's iOS sandbox rules.

> **Why McFiles wins:** In late 2026, existing open-source Mac file managers are either unmaintained (Nimble Commander), cross-platform non-native toolkits (Double Commander / muCommander), early keyboard-only niche tools (Shuffle), library-heavy daemons (Spacedrive), or early SwiftUI apps missing NTFS/SSD tooling and iOS support (Freeloader). Paid Windows-style clones (ComfortFiles at \$49) prove massive demand—yet remain closed source, Mac-only, and blind to NTFS/SSD hardware problems. McFiles fills that exact gap.

---

## 2. Problem Statement (The Three Core Pains)

| # | User Pain | Why It Happens Today | How McFiles Solves It |
| :- | :--- | :--- | :--- |
| **1** | **External Hard Disk (HDD) is not readable/editable on Mac (NTFS)** | macOS ships only a **read-only** NTFS driver (`ntfs`). Worse, if Windows **Fast Startup** or hibernation is enabled, or the drive was unplugged unsafely, NTFS sets a **dirty/hibernated flag**, forcing even third-party drivers into read-only mode. | **3-Tier NTFS Engine** ([details](FILESYSTEM_AND_DRIVE_DOCTOR.md)): **(1)** Native sandboxed **FSKit user-space module** (`McFilesNTFSFS.appex`, macOS 26+ — no kext, no SIP weakening, no `._*` junk files via NTFS named streams); **(2)** Guided fallback to `macFUSE 5.3+` FSKit backend / `ntfs-3g` helper on macOS 13–15; **(3)** Safe **Copy-Off & Convert Wizard** (verified backup → reformat to `exFAT` for Mac+Windows+iPhone R/W or `APFS`). Always detects Fast Startup/dirty flags and explains the fix in plain English. |
| **2** | **External SSD is completely unreadable on Mac** | macOS Finder shows only a terrifying prompt: *"The disk you attached was not readable by this computer [Initialize / Ignore / Eject]"* — clicking Initialize wipes data! Real causes: **(a)** `exFAT` dirty bit from improper ejection; **(b)** unsupported filesystem (`ext4`, `Btrfs`, `XFS`, `ReFS`, `ZFS`); **(c)** `BitLocker` encryption; **(d)** damaged GPT/MBR header; **(e)** charge-only USB-C cable, underpowered hub, or NVMe enclosure sleep fault; **(f)** macOS ownership/TCC permissions. | **Drive Doctor** (read-only by default, **never auto-erases**): Inspects USB/NVMe link status (`IOKit`), partition table (`diskutil`/read-only signature probe), filesystem magic bytes, exFAT/NTFS dirty state, BitLocker markers, and macOS permissions. Outputs a plain-English diagnosis with safe one-click actions: *Read-Only Rescue*, *Dry-Run Repair Check (`fsck_exfat -n`)*, *Safe Copy-Off*, *Permission Fix*, or *Hardware Checklist*. |
| **3** | **macOS Finder is counter-intuitive compared to Windows File Explorer** | Missing editable address bar, `⌘X` doesn't cut files, `Return` renames instead of opening, folders mix randomly with files, no clean status bar with free space, no copy pause/resume/speed graph, cryptic hidden files/permissions, and `._*` metadata files pollute Windows/exFAT/NTFS drives. | **Explorer-First UX**: Unified clickable/editable **Omnibar**, true **Cut/Paste (`⌘X`/`⌘V`)** with ghosted visuals + atomic/verified moves, **folders sorted first** by default, **`F2` rename / `Return` open** (configurable Windows/Mac preset), single-row **Command Toolbar**, optional **Dual-Pane (`⌘⇧D`)**, live **Status Bar**, smart **Transfer Queue**, and automatic toggle to **prevent `._*` & `.DS_Store`** pollution on removable Windows drives. |

---

## 3. Product Principles & Non-Goals

### Core Principles
1. **Simple First, Powerful on Demand (Progressive Disclosure):** A first-time user migrating from Windows immediately feels at home. Power features (dual-pane, command palette, checksums, archive browsing, terminal, batch rename, disk treemap) stay one shortcut away without cluttering the default UI.
2. **Never Lose User Data:** Zero silent overwrites. Cross-volume moves copy → verify → delete source. Drive Doctor defaults to **read-only inspection**. Every destructive action (reformat, repair, permanent delete) requires explicit preview, backup reminder, and typed confirmation for format/erase operations.
3. **Zero Kernel Extensions, Zero Reduced Security:** Never ask users to lower Apple Silicon security policies or disable SIP for McFiles' core experience. Prefer Apple's user-space `FSKit` framework.
4. **Honest About Platform Limits:** Never fake capabilities on iOS or macOS (e.g., iOS cannot run third-party NTFS kernel/FSKit drivers; McFiles solves this honestly via Mac Companion streaming + exFAT/APFS guidance).
5. **100% Native, Fast, Local-First & Private:** Pure Swift/SwiftUI + AppKit/UIKit bridges. Zero Electron, zero JVM, zero telemetry, zero mandatory cloud accounts, zero ads, zero paywalls.
6. **Clean Open-Source Engineering:** Clear module boundaries, permissive core license, SPDX-tracked dependencies, reproducible CI builds, welcoming `CONTRIBUTING.md`, and complete Architecture Decision Records (ADRs).

### Explicit Non-Goals (v1.0)
- Replacing Finder as the macOS Desktop icon renderer (macOS does not allow third-party apps to replace Finder's core desktop process cleanly).
- Building an Electron/Web/cross-platform Windows/Linux port in v1.0 (focus relentlessly on being the #1 Apple-ecosystem Explorer).
- Writing to BitLocker-encrypted drives without user-supplied recovery keys/legal tooling, or attempting raw data recovery on physically failing NAND/HDD platters (Drive Doctor directs users to clone first or seek professional recovery).
- Cloud-sync daemon replacement (iCloud/Dropbox/OneDrive/Google Drive are browsed natively via macOS File Provider folders rather than re-implementing sync engines).
- Built-in mandatory AI chat bloat (optional, offline/user-key plugin hook reserved only for v2.x if community requests it).

---

## 4. Target Users & Personas

1. **The Windows-to-Mac Switcher ("Rohan"):** Bought a MacBook Air/Pro, keeps years of photos/projects on a 2 TB NTFS external HDD and a SanDisk/Samsung external SSD. Frustrated by Finder and terrified of losing data on unreadable drives. Wants plug-and-play Explorer simplicity.
2. **The Dual-OS Creator / Student ("Maya"):** Moves 4K footage and assignments between a Windows desktop, MacBook, and iPhone 16/17 Pro via USB-C SSD. Hates `._*` junk files and exFAT dirty-bit unmounts. Needs reliable transfers with verification and one-tap wireless access on iPhone.
3. **The Developer / Power User ("Devon"):** Uses tabs, dual-pane, editable paths (`~/code`), `⌘⇧P` command palette, checksums, Git status badges, SFTP/SMB servers, and Open in Terminal. Tired of unmaintained or \$30–\$50 closed-source Finder replacements.
4. **The Open-Source Contributor ("Sam"):** Wants clean Swift 6 code, isolated testable packages, strict license hygiene, and clear ADRs so PRs are fun and safe to review.

---

## 5. Competitive Analysis Summary

Full matrix with every tool's advantages, disadvantages, licenses, and 2026 maintenance status is documented in **[`docs/COMPETITIVE_ANALYSIS.md`](COMPETITIVE_ANALYSIS.md)**. Summary of what McFiles inherits vs fixes:

| Reference App | Type / License | Key Advantage We Include | Key Disadvantage We Eliminate |
| :--- | :--- | :--- | :--- |
| **Apple Finder** | Built-in (Closed) | Quick Look, Spotlight, iCloud, tags, OS drag/drop | No editable path bar, no true `⌘X`, `Return` renames, NTFS RO, cryptic disk errors |
| **Double Commander** | OSS (`GPL-2.0`, Pascal) | Dual-pane, multi-rename, archives, cloud/SFTP, APFS clones | Un-Mac-like UI, Gatekeeper unsigned failure, steep orthodox UX, no iOS/NTFS |
| **Nimble Commander** | OSS (`GPL-3.0`, C++) | Blazing native speed, hex/text viewer, archive browsing, admin mode | **No longer maintained (late 2026)**, orthodox UI, no iOS, no NTFS/SSD doctor |
| **muCommander** | OSS (`GPL-3.0`, Java) | Widest remote protocols (SMB, NFS, S3, WebDAV), checksums | Heavy Java/Swing look & lag, no Explorer simplicity, no iOS/NTFS |
| **Shuffle** | OSS (`MIT`, Rust/GPUI) | GPU speed, keyboard-first palette, MIT license, SFTP | Early v0.5.x, non-native GPUI, macOS-only, no Explorer UI/NTFS/SSD doctor |
| **Freeloader** | OSS (`MIT`, SwiftUI) | Native SwiftUI, Omnibar, real `⌘X`, transfer queue, Undo, FinderSync | Early v0.3.0, macOS-only, no dual-pane, no NTFS engine, no Drive Doctor |
| **Spacedrive** | OSS (`Apache-2.0`, Rust) | Multi-device unified index, dedup, remote access | Heavy daemon/DB model, complex UX, beta churn, no NTFS/SSD doctor |
| **files-community/Files** | OSS (`MIT`, WinUI) | **Omnibar**, Explorer simplicity, tabs, dual-pane, Git badges, hashes | Windows-only, large-folder sluggishness, needs external QuickLook |
| **ComfortFiles** | Closed Shareware (\$49) | Proves Windows Explorer UX demand on macOS | Closed source, paid, macOS-only, no NTFS write, no SSD Drive Doctor |
| **NTFSTool (OSS ed.)** | OSS (`MIT`, Swift/FSKit) | Sandboxed FSKit user-space NTFS R/W, named-stream xattrs, dirty-state warnings | Utility only — **not** a file manager, no iOS bridge, requires dev profile for self-build |

---

## 6. Feature Specification (Complete Matrix)

Priority tiers: **`P0` = MVP (v0.5)** · **`P1` = v1.0 Public Launch** · **`P2` = v1.5–v2.0 Power & Ecosystem**

### 6.1 Navigation & Windows Explorer Core UX
| ID | Feature | Priority | Details |
| :--- | :--- | :-: | :--- |
| NAV-01 | **Unified Omnibar** | P0 | Shows interactive breadcrumb chips (`MacBook › External SSD › Projects`). Click empty area or press `⌘L` / `Alt+D` to edit raw POSIX path with `~` expansion, Tab autocomplete, history dropdown, and drag-path paste. Prefix `?` or click search icon to filter/search seamlessly without mode clash. |
| NAV-02 | **Back / Forward / Up / Refresh** | P0 | Browser-style navigation stack per tab (`⌘[`/`⌘]`, `Alt+Left`/`Alt+Right`, mouse side buttons 4/5!). Dedicated **Up one level** button (`Alt+Up` / `⌘↑`). Refresh (`F5` / `⌘R`). |
| NAV-03 | **Explorer Command Toolbar** | P0 | Clean single-row action bar: `+ New` (Folder, Text File, Markdown, Custom Template), `Cut`, `Copy`, `Paste`, `Rename`, `Delete`, `Sort`, `View`, `Dual Pane`, `Preview`, `Drive Status`, `More (⋯)`. Adapts labels/icons to window width. |
| NAV-04 | **Navigation Sidebar** | P0 | Collapsible sections: **Quick Access / Favorites** (drag-reorderable, persisted), **This Mac / This iPhone**, **Drives & Volumes** (shows live used/free mini-bar + FS badge: `APFS`, `exFAT`, `NTFS RW`, `NTFS RO`, `⚠`), **Network & Companion**, **Cloud Drives** (discovered File Provider roots), **Finder Tags**, **Trash**. Optional expandable folder tree under each root (`P1`). |
| NAV-05 | **View Modes** | P0 | **Details (Table)** with resizable, reorderable, sortable columns (Name, Date Modified, Type, Size, Date Created, Tags, Permissions, Extension); **Grid / Icons** with adjustable thumbnail slider; **Compact / List**; **Miller Columns** (`P1`). |
| NAV-06 | **Folder-First & Natural Sorting** | P0 | Folders always stay grouped above files (toggleable in Settings). Natural numeric sorting (`Episode 2` before `Episode 10`). Stable tie-breaking by name. Per-folder sort & view memory. |
| NAV-07 | **Tabs & Session Restore** | P0 | Multi-tab browsing (`⌘T`, `⌘W`, `⌘⇧T` reopen closed tab), drag tab out to new window, drag files onto tab title to switch/drop, middle-click folder opens in new tab. Restore previous session on relaunch (configurable). |
| NAV-08 | **Status Bar** | P0 | Live item count, selected count & computed total size, current volume free/total capacity, **Filesystem Pill** (clickable → opens Drive Doctor / mount details), active transfer indicator pill. |
| NAV-09 | **Keybinding Presets** | P0 | Visual layout & features replicate **Windows File Explorer**. Default shortcuts stay **Native macOS**: `Return` Rename, `⌘O`/`⌘↓` Open, `⌘X/C/V` real Cut/Copy/Paste (ghosted!), `⌘⌫` Trash, `⌥⌘⌫` Permanent Delete, `⌘R` Refresh, `⌘L`/`⌘⇧G` Omnibar, `Space` Quick Look. Optional 1-click **Windows Explorer Preset** (`F2` Rename, `Return` Open, `Delete` Trash, `F5` Refresh) + custom remapping (`P1`). |
| NAV-10 | **Context Menu** | P0 | Clean, fast right-click menu: Open, Open With, Open in New Tab, Quick Look, Cut/Copy/Paste, Rename, Duplicate, Move to Trash / Delete Permanently, Copy Path (POSIX / Windows-style / URL), Open in Terminal, Compress to ZIP, Properties / Get Info, Calculate Folder Size, Pin to Quick Access, Share, Checksum (`P1`). macOS Share/Services submenu preserved. |
| NAV-11 | **Keyboard Type-Ahead** | P0 | Typing letters immediately jumps to matching item in active pane (no accidental shortcut hijack). Supports multi-char buffer resetting after 800 ms. |
| NAV-12 | **Single/Double Click Mode** | P1 | Toggle in Settings between classic double-click to open and single-click (Windows accessibility option). |

### 6.2 Real File Operations & Smart Transfer Engine
| ID | Feature | Priority | Details |
| :--- | :--- | :-: | :--- |
| OPS-01 | **True Cut & Paste (`⌘X` / `⌘V`)** | P0 | Visual ghosting/opacity reduction on cut items. Pressing `Esc` cancels cut. Same-volume move is atomic (`rename`). Cross-volume move routes through Transfer Engine: **Copy → Verify byte count / optional SHA-256 → Delete source only on 100% success**. |
| OPS-02 | **Managed Transfer Queue** | P0 | Non-blocking background `actor` queue with live speed (MB/s), bytes transferred, ETA, item count, **Pause / Resume / Cancel / Retry Failed**, per-job expansion, and macOS/iOS completion notifications. Never freezes browsing UI. |
| OPS-03 | **Smart Conflict Resolution** | P0 | When destination file exists: side-by-side preview of **Source vs Destination** (size, modified date, thumbnail, optional hash match). Choices: *Replace*, *Skip*, *Keep Both (auto-suffix)*, *Replace if Newer*, plus *"Apply to all remaining conflicts"*. |
| OPS-04 | **Undo / Redo Transaction Journal** | P0 | Multi-level `⌘Z` / `⌘⇧Z` journal for Create, Rename, Copy, Move, and Move to Trash (never claims undo on irreversible permanent deletes). Survives within session (optional persistent history log in `P1`). |
| OPS-05 | **Cross-OS Hygiene Guard** | P0 | When copying/moving to **NTFS / exFAT / FAT32** drives: optional (default ON) **Skip macOS junk** (`._*`, `.DS_Store`, `.Spotlight-V100`, `.Trashes`) and **Windows-safe filename sanitizer** (flags/warns on `: * ? " < > | \` and trailing dots/spaces). |
| OPS-06 | **Safe Eject & Unmount Guard** | P0 | Before ejecting an external HDD/SSD, checks active McFiles transfers and warns if a file is open by another process (`lsof`/DiskArbitration busy error decoded into friendly app name instead of generic "in use"). |
| OPS-07 | **Permanent Delete Guard** | P1 | `⇧Delete` shows exact file count, total size, and path confirmation (bypass option in Settings for power users). Moves to Trash by default on supported volumes; warns on network/removable volumes without Trash. |
| OPS-08 | **Batch Rename** | P1 | Interactive multi-file rename dialog with live Before/After table: Find & Replace, Regex, Prefix/Suffix, Numbering Sequence (`001, 002…`), Case transform, Date/EXIF tokens, collision warning before applying, single-step Undo. |
| OPS-09 | **Folder Copy Verification & Sync** | P2 | One-way mirror / two-way diff preview with dry-run plan (New, Modified, Deleted, Identical) using size+mtime or SHA-256 checksums. |

### 6.3 Storage Engine: NTFS Read/Write (macOS)
Detailed technical design in **[`docs/FILESYSTEM_AND_DRIVE_DOCTOR.md`](FILESYSTEM_AND_DRIVE_DOCTOR.md)**.

| ID | Feature | Priority | Details |
| :--- | :--- | :-: | :--- |
| FS-01 | **Volume Filesystem Detection** | P0 | Real-time `DiskArbitration` watcher populates every attached volume's FS type (`APFS`, `HFS+`, `exFAT`, `FAT32`, `NTFS`, `ext4`, `Btrfs`, `ReFS`, `BitLocker`, `Unknown`), mount mode (`RW` / `RO`), physical media (`HDD` / `SSD` / `NVMe` / `SD`), bus (`USB 2/3/4`, `Thunderbolt`), and dirty/error status. |
| FS-02 | **NTFS FSKit User-Space Driver (`McFilesNTFSFS.appex`)** | P1 | Sandboxed Apple **FSKit** module (macOS 26+ for physical disk writes; macOS 15.6+ limited). Zero kext, zero SIP changes, zero admin password. Stores macOS xattrs as NTFS Alternate Data Streams (no `._*` files). Supports `windows_names` safety flag and optional case-insensitivity. Guided one-toggle setup for *System Settings → Login Items & Extensions → File System Extensions*. |
| FS-03 | **NTFS Safety Interlock** | P0 | Automatically forces **Read-Only** and displays plain-English reason badge when NTFS volume is: (a) **Hibernated / Windows Fast Startup active**, (b) **Dirty / needs `chkdsk`**, (c) **Hardware write-protected**, or (d) **Apple read-only driver still active**. Never risks corrupting Windows data. |
| FS-04 | **Fallback Driver Adapter (macOS 13–15 / Self-Built)** | P1 | Because Apple requires a provisioned Developer entitlement (`com.apple.developer.fskit.fsmodule`) to load FSKit modules, unsigned/self-built devs and macOS 13–15 users can opt into a clean external backend adapter (`macFUSE 5.3+` FSKit backend or user-installed `ntfs-3g`). **Does NOT default to FUSE-T** (due to documented NFSv4 proxy corruption/0-byte file reports). |
| FS-05 | **Copy-Off & Convert Wizard** | P0 | For users who want permanent native Mac+Windows+iPhone compatibility without drivers: **Step 1** Select target drive → **Step 2** Copy all files to safe destination → **Step 3** Verify byte counts/SHA-256 → **Step 4** Erase/format as **exFAT** (universal Mac+Win+iOS) or **APFS** (Mac+iOS) with typed confirmation → **Step 5** Copy files back & verify. |

### 6.4 Drive Doctor: Unreadable SSD & External Drive Diagnostics
| ID | Feature | Priority | Details |
| :--- | :--- | :-: | :--- |
| DR-01 | **Automatic Unreadable Drive Interceptor** | P0 | Detects unmounted, read-only, or unrecognized physical disks via `DiskArbitration` + `IOKit` and surfaces a calm, non-destructive **Drive Doctor Banner** (never prompts "Erase!" automatically). |
| DR-02 | **Read-Only Diagnostic Pipeline** | P0 | Runs 6-stage non-destructive probe: **(1) Link & Power** (USB speed, cable/hub warning, enclosure controller), **(2) Partition Map** (GPT/MBR validity), **(3) Filesystem Signature** (magic-byte read-only detection for `exFAT`, `NTFS`, `APFS`, `HFS+`, `ext4`, `Btrfs`, `XFS`, `ReFS`, `BitLocker`, `LUKS`, `RAW`), **(4) Dirty/Mount State** (`diskutil`, `fsck_exfat -n` dry run, NTFS hibernation flag), **(5) Ownership & Permissions** (`Ignore ownership` flag, TCC Removable Volumes / Full Disk Access status), **(6) SMART Health Summary** (when bridge exposes SMART). |
| DR-03 | **Plain-English Action Cards** | P0 | Maps every detected cause to specific safe actions — e.g., *exFAT Dirty Bit → Run Safe Check / Repair (`fsck_exfat`)*; *NTFS Fast Startup → Mount Read-Only to Rescue + Windows Fix Steps*; *ext4 Linux SSD → Explain + Companion/Driver Options*; *BitLocker → Explain Encryption*; *No Link / Low Speed → USB Cable & Powered Hub Checklist*; *Corrupt GPT → Warn Do Not Initialize + Clone Image Command*. |
| DR-04 | **Export Diagnostic Report** | P1 | Exports anonymized Markdown/JSON hardware & filesystem report (redacting volume file names & serials by default) so users can share cleanly in GitHub Issues or support forums. |
| DR-05 | **Drive Benchmark / Quick Health Check** | P2 | Optional non-destructive sequential read/write speed probe (for RW drives) using a temporary test file, immediately cleaned up. |

### 6.5 iOS & iPadOS Companion Experience
| ID | Feature | Priority | Details |
| :--- | :--- | :-: | :--- |
| IOS-01 | **Adaptive Native UI** | P0 | iPhone: Clean `NavigationStack`, Explorer-style breadcrumb header, List/Grid toggle, sticky bottom action bar (New Folder, Select, Paste, More), swipe actions, long-press context menu. iPad: `NavigationSplitView` sidebar + optional split dual-pane + hardware keyboard shortcuts (`⌘L`, `⌘X/C/V`, `F2`, `⌘F`). |
| IOS-02 | **Local & Files Integration** | P0 | Browses App Sandbox, *On My iPhone/iPad*, *iCloud Drive*, and security-scoped folders picked via `UIDocumentPickerViewController` (persisted via bookmarks). |
| IOS-03 | **USB-C / External SSD Support** | P0 | Full R/W on natively supported iOS drives (**APFS**, **HFS+**, **exFAT**, **FAT32**). Shows live format badge + clear warning card if an external drive fails to mount (bus power requirement, NTFS write restriction, or dirty exFAT). |
| IOS-04 | **McFiles Mac Companion Bridge** | P1 | Zero-config Bonjour (`_mcfiles._tcp`) discovery on local Wi-Fi or USB tether. Authenticated via one-time QR pairing code + mutual TLS. Lets iPhone/iPad browse, stream, upload, and download files directly from **any drive attached to your Mac — including NTFS HDDs and Linux `ext4` SSDs** — without reformatting or cloud uploads! |
| IOS-05 | **SMB / SFTP / WebDAV Direct Access** | P1 | Connect directly from iPhone/iPad to home NAS, Windows shares, or Linux servers with Keychain credential storage. |

### 6.6 Power User Features (Progressive Disclosure)
| ID | Feature | Priority | Details |
| :--- | :--- | :-: | :--- |
| PWR-01 | **Dual-Pane Mode** | P1 | Toggleable side-by-side panes (`⌘⇧D` / `F3`) with independent tabs, toolbar swap, drag-and-drop between panes, and one-click *Copy to Other Pane (`F5` optional) / Move to Other Pane (`F6` optional)*. |
| PWR-02 | **Command Palette** | P1 | Fuzzy launcher (`⌘⇧P` / `⌘K`) for every command, bookmark, recent folder, connected drive, Drive Doctor check, view toggle, and setting. |
| PWR-03 | **Preview Pane & Quick Look** | P0 | Right-hand live Preview Pane (`⌘P`) + macOS/iOS **Quick Look (`Space`)** for images, PDFs, audio, video, Office docs, and syntax-highlighted code/Markdown. Shows metadata (dimensions, duration, EXIF, permissions). |
| PWR-04 | **Archive Browsing & Extraction** | P1 | Open `.zip`, `.tar`, `.tar.gz`, `.7z` (and `.rar` extract via libarchive/helper) like normal folders; extract here / extract to subfolder / create ZIP with optional password. |
| PWR-05 | **Checksums & File Inspector** | P1 | Properties/Get Info panel with editable Finder tags, POSIX permissions, extended attributes viewer (including `com.apple.quarantine`), and instant MD5 / SHA-1 / SHA-256 / CRC32 calculation + hash compare. |
| PWR-06 | **Remote Protocols** | P1 | Native SMB share mounting (Keychain-backed), SFTP (SSH key/password), FTP/FTPS, WebDAV. Saved Connections appear in sidebar. |
| PWR-07 | **Open in Terminal & Copy Path** | P0 | Launches default terminal (Terminal.app, iTerm2, Ghostty, Warp, Kitty — auto-detected) at active folder. Right-click copies POSIX path, shell-escaped path, `file://` URL, or Windows path format. |
| PWR-08 | **Git Status Integration** | P2 | Subtle branch badge in Omnibar/Status Bar and clean modified/untracked/staged indicators inside Git repositories (async, non-blocking, opt-out per folder). |
| PWR-09 | **Disk Space Analyzer** | P2 | Interactive visual treemap/sunburst showing largest folders & files + duplicate file finder (size → partial hash → full SHA-256). |
| PWR-10 | **Named Workspaces & Finder Sync** | P2 | Save/restore tab + pane + sort layouts as workspaces; optional Finder Sync extension for "Open in McFiles" right-click menu. |

### 6.7 Search, Indexing & Quick Preview
| ID | Feature | Priority | Details |
| :--- | :--- | :-: | :--- |
| SRC-01 | **Instant Folder Filter** | P0 | Type in Omnibar or `⌘F` to filter the current directory in < 16 ms (zero disk crawl). |
| SRC-02 | **Scoped Recursive Search** | P0 | Uses macOS **Spotlight (`MDQuery`)** for instant indexed search when available, with automatic **parallel filesystem walker fallback** (essential for external NTFS/exFAT drives where Spotlight indexing is disabled!). Supports filters: name, extension, kind, size range, modified date, content match (text/code), regex, max depth. |
| SRC-03 | **Saved Searches / Smart Views** | P2 | Save filter queries (e.g., `*.mp4 > 1 GB in last 30 days`) as sidebar pins. |

### 6.8 Android & Camera USB / MTP Device Support *(Replaces OpenMTP & Discontinued Android File Transfer)*
| ID | Feature | Priority | Details |
| :--- | :--- | :-: | :--- |
| MTP-01 | **Native MTP Browser (`MTPProvider`)** | P1 | Browse Android phones, tablets, DJI controllers, and cameras right inside McFiles' Explorer sidebar (zero Electron bloat!). Uses an isolated lightweight `Kalam`/`go-mtpx` + `libusb` helper process conforming to `FileSystemProvider` (supports `> 4 GB` files cleanly, no USB debugging required!). |
| MTP-02 | **MTP Conflict & Cable Doctor** | P1 | Solves the #1 failure of OpenMTP & Google's discontinued Android File Transfer: detects when macOS **`ptpcamerad`**, **Photos**, **Image Capture**, **Preview**, **Dropbox**, or **Samsung Smart Switch** is hogging the USB interface, shows a plain-English card with one-click quit/retry, plus checks unlock/File Transfer (MTP) mode and charge-only USB cables. |
| MTP-03 | **Resilient Transfer Queue & Resume** | P1 | Routes MTP transfers through McFiles' standard Transfer Engine with progress, speed, conflict compare, **auto-retry on phone sleep/screen lock**, and safe copy verification before delete on Move. |
| MTP-04 | **Optional ADB Mode (Wired & Wireless)** | P2 | For power users who enable USB Debugging: faster, rock-solid **ADB** backend (`adb` over USB or Wi-Fi) bypassing buggy OEM MTP stacks — **\$0 free alternative to MacDroid (\$19.99/yr)**. |
| MTP-05 | **VID:PID Device Quirk Registry** | P2 | Crowdsourced JSON quirk profiles (Samsung, Pixel, OnePlus, Xiaomi, Nothing, Sony, cameras) submitted via GitHub issue template so edge-case USB handshakes stay reliable. |

### 6.9 Security, Privacy & Open-Source Governance
- **Zero telemetry, zero analytics SDKs, zero network calls** unless user explicitly connects to SMB/SFTP/WebDAV/Companion or checks GitHub Releases for updates (opt-in!).
- **Sandboxing Strategy:** See [ARCHITECTURE.md](ARCHITECTURE.md) §6 — dual build profiles: **Direct Release (GitHub/Homebrew DMG, notarized, Full Disk Access optional for raw Drive Doctor + full system access)** and **Mac App Store / iOS App Store (fully sandboxed, FSKit extension supported on macOS, Companion/DocumentPicker on iOS)**.
- **Secrets Storage:** All remote passwords, SSH key passphrases, and Companion TLS tokens live strictly in the **Apple Keychain** (`Security.framework`). Never logged, never stored in UserDefaults/JSON.
- **No Unverified Shell Injection:** All privileged or CLI diagnostic helpers (`diskutil`, `fsck_exfat -n`, `mdfind`) invoked via `Process` with strict **argument arrays** (never `/bin/sh -c` string interpolation) and allowlisted paths.
- **Supply Chain & Licensing:** MIT for `McFiles` app and Swift packages; SPDX license identifiers on every file; automated `SwiftLint` + GitHub Actions CI + Dependabot.

---

## 7. Functional & Non-Functional Requirements

| Category | Metric / Requirement | Target |
| :--- | :--- | :--- |
| **Cold Launch Time** | Time from icon click to interactive window (macOS Apple Silicon) | `< 400 ms` |
| **Directory Listing** | Load & sort 10,000 files on local APFS SSD | `< 150 ms` |
| **Large Folder Scrolling** | Smooth scrolling with 100,000 items (Details view via `NSTableView` bridge) | `60–120 fps`, `< 250 MB` RAM |
| **Instant Filter Latency** | Keystroke to filtered table update (10,000 items) | `< 16 ms` |
| **Idle Memory Footprint** | Single-window, 2 tabs, no active transfers | `< 80 MB` (macOS) · `< 50 MB` (iOS) |
| **Transfer Safety** | Cross-volume move data-loss incidents | `0` (source deleted strictly after verified destination flush) |
| **Drive Doctor Safety** | Unexpected disk writes during inspection | `0` (100% read-only diagnostic mode) |
| **Accessibility** | VoiceOver labels, full keyboard navigation, Dynamic Type (iOS), Reduce Motion, high contrast | WCAG 2.1 AA / Apple HIG |
| **Localization** | String Catalogs (`.xcstrings`), RTL layout readiness, English default at launch | Ready from Day 1 |
| **Crash-Free Target** | Production v1.0 release | `> 99.9%` crash-free sessions |
| **Minimum OS** | macOS / iOS / iPadOS | macOS 14.0+ (FSKit RW: macOS 26+) · iOS/iPadOS 17.0+ |

---

## 8. Data Models & Persistence

Core domain structs live in `Sources/McFilesCore/Models/` and are all `Sendable`, `Codable`, and `Equatable` (Swift 6 strict concurrency ready):

- **`FileItem`** — `id` (URL-keyed), `url`, `name`, `displayName`, `kind` (`.file`, `.directory`, `.symlink`, `.package`, `.alias`), `sizeBytes`, `allocatedSizeBytes`, `createdAt`, `modifiedAt`, `contentType` (`UTType`), `isHidden`, `isReadOnly`, `isWritable`, `permissions` (POSIX mode), `tags`, `gitState`, `isCutGhost`.
- **`VolumeInfo`** — `id` (BSD name/UUID), `name`, `mountURL`, `bsdIdentifier` (`/dev/disk4s1`), `filesystemType` (`APFS`, `HFS+`, `exFAT`, `FAT32`, `NTFS`, `ext4`, `Btrfs`, `XFS`, `ReFS`, `BitLocker`, `Unknown`), `mountAccess` (`.readWrite`, `.readOnlyNative`, `.readOnlyDirty`, `.readOnlyHibernated`, `.readOnlyWriteProtected`, `.unmounted`), `mediaKind` (`.internalSSD`, `.externalSSD`, `.externalHDD`, `.flashDrive`, `.sdCard`, `.networkShare`, `.diskImage`, `.companion`), `busType`, `totalBytes`, `freeBytes`, `isEjectable`, `ignoreOwnershipEnabled`.
- **`DiagnosticReport`** — `volume`, `timestamp`, `severity` (`.healthy`, `.warning`, `.critical`, `.unsupported`), `checks: [DiagnosticCheck]`, `detectedRootCause`, `recommendedActions: [DiagnosticAction]`, `safeToMountReadOnly: Bool`.
- **`TransferJob`** — `id`, `operation` (`.copy`, `.move`, `.delete`, `.trash`, `.extract`, `.compress`, `.verify`), `sources`, `destination`, `state` (`.queued`, `.running`, `.paused`, `.awaitingConflict`, `.verifying`, `.completed`, `.failed`, `.cancelled`), `bytesTotal`, `bytesCompleted`, `itemsTotal`, `itemsCompleted`, `speedBytesPerSecond`, `skipMacMetadata`, `verifyChecksum`, `conflictPolicy`, `errors`.
- **`UndoEntry`** — `id`, `actionType`, `timestamp`, `forwardDescription`, `inverseOperation`, `isUndoable`.
- **`NavigationTabState`** — `id`, `currentURL`, `backStack`, `forwardStack`, `viewMode`, `sortDescriptor`, `foldersFirst`, `showHidden`, `filterText`.
- **`SidebarBookmark`** — `id`, `label`, `url`, `bookmarkData` (security-scoped on sandboxed builds), `iconName`, `order`.

**Persistence Layer:** Lightweight versioned JSON / SQLite in Application Support for tabs, bookmarks, workspaces, and preferences (human-readable, trivially backupable, zero opaque database lock-in). Sensitive secrets exclusively in Apple Keychain.

---

## 9. Error Handling & Edge Cases

| Edge Case | Required Behavior |
| :--- | :--- |
| **External drive unplugged mid-copy** | Pause affected job immediately (do not crash or silently corrupt). Mark partial destination file with `.mcfiles-partial` or remove if safe; retain source untouched on Move; offer Retry once drive reconnects. |
| **NTFS drive hibernated by Windows Fast Startup** | Never force-mount RW. Mount RO, show amber banner: *"Windows left this drive in a hibernated state — mounted Read-Only to protect your files."* Provide copy-off + exact 3-step Windows fix (`powercfg /h off` or full shutdown). |
| **Case sensitivity mismatch (`README.md` vs `readme.md`)** | Detect destination volume case-sensitivity before bulk copy/move; warn user about collisions before overwriting. |
| **Illegal Windows filenames (`a:b?.txt`) copied to exFAT/NTFS** | Pre-flight scan lists offending filenames and offers *Auto-Sanitize (`_`)*, *Rename Manually*, or *Skip*. |
| **Files > 4 GB copied to FAT32** | Pre-flight check detects FAT32 4 GB limit **before** starting transfer; suggests exFAT conversion or splitting archive. |
| **Huge directory (200k files in `node_modules`)** | Incremental streaming enumeration (first batch rendered < 100 ms); virtualized table view; cancel enumeration task instantaneously when user navigates away. |
| **Symlink loops** | Track visited `(deviceID, inode)` pairs during recursive size calculation, search, and copy to prevent infinite loops. |
| **App lacks Full Disk Access / Removable Volumes permission** | Show friendly inline card with one-click deep link to the exact System Settings pane (`x-apple.systempreferences:com.apple.preference.security?Privacy_AllFiles`). |
| **Insufficient destination disk space** | Check available bytes before transfer begins; warn with exact deficit (e.g., *"Need 12.4 GB more free space on Samsung T7"*). |
| **macOS `._*` AppleDouble clutter** | Default ON toggle in Preferences & Transfer Sheet prevents creating `._*` / `.DS_Store` when writing to non-Apple drives; FSKit NTFS driver maps xattrs natively into NTFS Alternate Data Streams. |

---

## 10. Cross-Platform Reality Matrix (macOS vs iOS)

| Capability | macOS (Direct DMG) | macOS (App Store) | iOS / iPadOS |
| :--- | :-: | :-: | :-: |
| Windows Explorer UX (Omnibar, tabs, sorting, status bar) | Full | Full | Adaptive Native |
| Real Cut/Paste (`⌘X/V`) + Undo Journal | Full | Full | Full (toolbar + iPad kbd) |
| Dual-Pane Mode | Full | Full | iPad Full · iPhone Tab Toggle |
| Local Disk Full Access | Full (FDA optional) | Via Security-Scoped Bookmarks | App Sandbox + Files Picker |
| USB-C / External `APFS`, `exFAT`, `FAT32`, `HFS+` R/W | Full | Full | Full (powered hub for HDDs) |
| **External `NTFS` Read-Write** | **Full (FSKit on macOS 26+, fallback adapter on 13–15)** | **Full (FSKit on macOS 26+ w/ entitlement)** | **Via Mac Companion Bridge** (iOS forbids 3rd-party NTFS drivers) |
| **Drive Doctor (`IOKit`/`diskutil`/magic-byte probe)** | Full | Limited (non-raw sandbox APIs) | Basic (OS-reported mount/power/format guidance) |
| Safe `fsck_exfat` Repair | Guided (user auth) | Guided Terminal instructions | Guidance card (connect to Mac/Win) |
| McFiles Mac Companion (Host / Client) | Host + Client | Host + Client | **Client** (browse Mac's NTFS/ext4 wirelessly!) |
| SMB / SFTP / WebDAV | Full | Full | Full |
| Quick Look Preview | Full (`QLPreviewPanel`) | Full | Full (`QLPreviewController`) |
| Open in Terminal / Finder Sync | Full | Finder Sync only | N/A |

---

## 11. Testing, QA & Release Strategy

### Automated Testing
- **Unit Tests (`Swift Testing` / `XCTest`):** Path parsing & Omnibar completion, natural/folder-first sorting, Windows filename sanitizer, FAT32/exFAT pre-flight checks, conflict resolution state machine, Undo journal inversion, NTFS/exFAT/ext4/BitLocker magic-byte classifier, Drive Doctor rule engine, Transfer queue pause/resume/cancel/retry.
- **Filesystem Integration Tests (macOS CI):** Create ephemeral disk images (`.dmg` / sparse images formatted as APFS, HFS+, exFAT, FAT32, and NTFS when tools available) to test atomic move, cross-volume verified move, dirty-bit detection, and metadata hygiene (`._*` stripping).
- **UI & Accessibility Tests:** XCUITest smoke flows on macOS & iOS Simulator (navigation, create/rename/move/trash, keyboard shortcuts, VoiceOver labels).

### Release Channels
1. **GitHub Releases (Signed & Notarized Universal `.dmg`):** Full Direct Edition (macOS), Apple Silicon + Intel (`arm64` + `x86_64`).
2. **Homebrew Cask:** `brew install --cask mcfiles` (ensuring proper notarization so Gatekeeper NEVER flags McFiles — unlike Double Commander!).
3. **TestFlight (iOS / iPadOS + macOS beta):** Fast community feedback loop.
4. **Mac App Store & iOS App Store:** Optional sandboxed edition once FSKit module & App Store entitlements are signed.

---

## 12. Open Questions & Decisions Needed

1. **License Finalization:** Confirm **MIT (Core/UI) + isolated helper process for any GPL driver** (recommended for App Store compatibility & broad contribution; documented in [ADR-002](DECISIONS.md)) vs **GPL-3.0-or-later** for the entire repo.
2. **Repository Name & Bundle ID:** Repository confirmed as `akilvibes/McManager` (app name: **McFiles**). Confirm reverse-DNS bundle identifier (placeholder: `io.mcfiles.app`).
3. **Apple Developer Account / Budget:** Confirmed **\$0 budget** — full zero-cost strategy locked in [`docs/ZERO_COST_GUIDE.md`](ZERO_COST_GUIDE.md) and [`ADR-010`](DECISIONS.md).
4. **Default UX & Keyboard Preset:** Confirmed — **Windows File Explorer UX & feature parity** with **Native macOS keyboard shortcuts** default (`Return` rename, `⌘O` open, `⌘X/V` real cut/paste, `⌘⌫` Trash, `⌘R` refresh), plus optional Windows preset (`F2` / `Return` open).
5. **Minimum macOS Version:** Confirm **macOS 14 Sonoma** baseline (enables SwiftUI `@Observable`, modern APIs) with FSKit NTFS RW gated behind `#available(macOS 26, *)`.

---

## 13. Glossary & References

- **FSKit:** Apple's modern user-space filesystem framework (introduced macOS 15.4, full physical-disk third-party write support on macOS 26+) replacing deprecated kernel extensions (`kext`).
- **DiskArbitration:** macOS framework for observing disk attachment, mount/unmount events, and volume metadata.
- **IOKit:** macOS hardware introspection framework used read-only for USB link speed, NVMe/HDD classification, and SMART status.
- **NTFS Dirty / Hibernated Bit:** Flag set by Windows on unsafe eject, `chkdsk` schedule, or Fast Startup/hibernation that requires safe read-only mounting until resolved on Windows or checked carefully.
- **exFAT Dirty Bit:** Flag set when an exFAT SSD is unplugged without ejecting, frequently causing macOS to fail/stall mounting until `fsck_exfat` clears it.
- **AppleDouble (`._*` files):** Sidecar files macOS writes on non-Apple filesystems to store extended attributes; prevented via McFiles hygiene guard and NTFS Alternate Data Streams.
- **Key References:**
  - Apple FSKit Documentation: https://developer.apple.com/documentation/fskit
  - Apple Support — NTFS read-only on Mac: https://support.apple.com/en-in/101830
  - `ntfstool/ntfstool` (MIT FSKit reference): https://github.com/ntfstool/ntfstool
  - `macFUSE` 5.3+ FSKit backend: https://macfuse.github.io/
  - `files-community/Files` (Windows UX benchmark): https://github.com/files-community/files
  - `KopitarFan/Freeloader` (SwiftUI Mac benchmark): https://github.com/KopitarFan/Freeloader
