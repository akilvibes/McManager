# McFiles — Vibe Coding Prompt Playbook

> Your original prompt had a fantastic product vision. This playbook **sharpens and expands it into copy-pasteable milestone prompts** tailored for AI coding agents (Xcode + Cursor / Antigravity / Claude Code / Codex) so every iteration builds clean, shippable, **top-of-the-segment** software instead of messy spaghetti code.

---

## Master Context Prompt (Paste at Start of Any New Coding Session)

```text
You are a staff Apple-platforms engineer building **McFiles** — an open-source, native
Swift 6 + SwiftUI multiplatform file manager for macOS 14+ and iOS/iPadOS 17+.

Before editing any file, read:
- docs/SPEC.md (product requirements & invariants)
- docs/ARCHITECTURE.md (strict module graph & Swift 6 concurrency rules)
- docs/FILESYSTEM_AND_DRIVE_DOCTOR.md (NTFS FSKit + SSD diagnostic rules)
- docs/UX_DESIGN_SYSTEM.md (Explorer UX & Windows-first shortcuts)
- docs/DECISIONS.md (ADRs — respect existing architectural decisions)

Non-negotiable engineering rules:
1. Keep McFilesCore dependency-free and Swift 6 strict-concurrency clean (Sendable, actors).
2. Never do filesystem I/O, hashing, or diskutil probes on @MainActor.
3. Cross-volume moves MUST copy -> flush -> verify -> delete source only on success.
4. Drive Doctor is 100% READ-ONLY by default. Never trigger destructive commands silently.
5. Zero shell string interpolation (always Process argument arrays).
6. Use @Observable (Observation framework), not legacy ObservableObject.
7. Update docs/DEVLOG.md and CHANGELOG.md after every completed milestone, and add unit
   tests for every non-UI invariant you introduce.
8. When finished, run `swift test` (or `xcodebuild test` on macOS) and report exact output.
```

---

## Milestone Prompts (Run in Order)

### Prompt 1 — Core Domain & Windows Explorer Sorting Engine (`McFilesCore`)
```text
Implement and thoroughly unit-test McFilesCore:
1. Complete FileItem, VolumeInfo, TransferJob, DiagnosticReport, and KeybindingPreset models.
2. Implement FileSorter with:
   - folders-first grouping (toggleable)
   - locale-aware natural numeric comparison (localizedStandardCompare: "file2" < "file10")
   - stable tie-breaking by full filename
   - ascending/descending across name, size, modifiedAt, createdAt, kind, and extension
3. Implement WindowsFilenameSanitizer:
   - detect/sanitize illegal Windows chars (: * ? " < > | \), trailing dots/spaces,
     and reserved names (CON, PRN, AUX, NUL, COM1-9, LPT1-9)
   - detect macOS junk files (._*, .DS_Store, .Spotlight-V100, .Trashes)
4. Implement PathTokenizer & autocomplete prefix matching (~ expansion, breadcrumbs, parent URL).
5. Write Swift Testing / XCTest unit tests covering all edge cases. Update docs/DEVLOG.md.
```

### Prompt 2 — Local Virtual Filesystem & Transfer Engine (`McFilesFileSystem` + `McFilesTransfers`)
```text
Build the async filesystem and safe transfer subsystems:
1. Implement LocalFileSystemProvider conforming to FileSystemProvider with incremental
   directory streaming (AsyncThrowingStream batching 250 items per yield for instant UI on
   100k+ folders) and cancellation support.
2. Implement DirectoryWatcher (FSEvents on macOS with kqueue fallback; DispatchSource on iOS).
3. Implement TransferEngine actor:
   - adaptive 1–4 MB buffered chunk copy with real-time bytes/sec & ETA snapshots (throttled ≤15 Hz)
   - cooperative pause, resume, cancel (cleans up .mcfiles-partial), and retry failed items
   - true cross-volume Move safety invariant: copy -> fsync -> verify size (+ optional SHA-256)
     -> delete source only after 100% verification
   - pre-flight checks: free disk space, FAT32 4 GB file limit, case-sensitivity collision,
     Windows filename sanitizer, skip macOS junk (._*, .DS_Store) when destination is NTFS/exFAT/FAT32
   - conflict resolution state machine (Replace, Skip, Keep Both, Replace If Newer, Apply to All)
4. Implement UndoJournal supporting Create, Rename, Copy, Move, and Move to Trash.
5. Add tests using temporary directories + mock filesystem volumes. Update docs/DEVLOG.md.
```

### Prompt 3 — macOS Explorer Shell (`Apps/McFilesMac` + `McFilesUI`)
```text
Build the clean, native macOS Windows-Explorer-style interface:
1. Main Window with:
   - Multi-tab bar (+ reopen closed tab Cmd+Shift+T, drag files onto tab)
   - Unified Omnibar: interactive breadcrumb chips, click/Cmd+L/Alt+D edit mode with
     ~ expansion and Tab autocomplete, inline instant filter
   - Explorer Command Toolbar (+ New, Cut, Copy, Paste, Rename, Delete, Sort, View,
     Dual Pane, Preview, Drive Status)
   - Collapsible Sidebar (Quick Access, This Mac, Drives with live capacity bar & FS badge,
     Network/Cloud, Tags, Trash)
   - Status Bar (item count, selected count/size, volume free space, clickable FS pill,
     active transfer pill)
2. Details Table View via NSViewRepresentable wrapping NSTableView for 60/120 fps scrolling
   at 100,000+ rows, resizable/sortable columns, ghosted opacity for Cut items, drag & drop
   with Finder, and rubber-band multi-select.
3. Grid View & Compact List View toggles.
4. Windows Explorer default keybindings: F2 rename, Enter opens file, Cmd+X/C/V real move,
   Delete trashes, Shift+Delete permanent delete with confirm, F5 refresh, Space Quick Look.
5. Native QLPreviewPanel & Preview Pane (Cmd+P).
6. Polish light/dark mode, VoiceOver labels, and Open in Terminal. Log everything in DEVLOG.md.
```

### Prompt 4 — Drive Doctor & Unreadable SSD Diagnostics (`McFilesDiagnostics`)
```text
Implement McFiles Drive Doctor so unreadable SSDs and read-only NTFS HDDs are diagnosed
calmly, accurately, and 100% read-only by default:
1. Implement DriveSignatureProbe (strict O_RDONLY, max 128 KB read) identifying:
   NTFS, exFAT, FAT32, APFS, HFS+, ext2/3/4, Btrfs, XFS, ReFS, BitLocker, LUKS, and GPT header.
2. On macOS, implement DiskArbitrationVolumeMonitor (live attach/unmount/mount events)
   and DiskUtilClient (strict Process argument arrays + plist parsing, zero shell interpolation)
   plus IOKitHardwareProbe (USB speed downgrade 480 Mbps vs 5/10/40 Gbps, bus type, NVMe/HDD).
3. Wire dry-run fsck_exfat -n check for unmounted exFAT SSDs.
4. Connect DiagnosticRuleEvaluator to produce plain-English Root Cause + Safe Action cards
   in DriveDoctorView (including the "DO NOT CLICK INITIALIZE" red safety callout for raw/ext4/BitLocker).
5. Build the step-by-step Copy-Off & Convert Wizard (Backup -> Verify -> Format exFAT/APFS -> Restore)
   with explicit typed-volume-name confirmation before ANY erase.
6. Build anonymized Markdown diagnostic report exporter. Add unit tests for all signature probes
   and rule combinations using synthetic byte buffers. Update docs/DEVLOG.md.
```

### Prompt 5 — NTFS Read/Write FSKit Extension (`Extensions/McFilesNTFSFS`)
```text
Design and scaffold the macOS 26+ FSKit NTFS user-space extension following Apple's FSKit
architecture (referencing ntfstool/ntfstool MIT patterns without copying trademarks):
1. Implement sandboxed FSKit probe/mount lifecycle skeleton detecting clean vs dirty vs
   hibernated (Windows Fast Startup) vs write-protected NTFS volumes.
2. Force safe Read-Only whenever dirty/hibernated flags are set and emit structured state to
   the shared App Group so McFiles displays the exact banner & Windows fix steps.
3. Map extended attributes to NTFS Alternate Data Streams (preventing ._* sidecar files).
4. Add guided System Settings onboarding card in McFilesMac:
   "System Settings -> General -> Login Items & Extensions -> File System Extensions".
5. Keep the main app building cleanly ad-hoc even without the restricted
   com.apple.developer.fskit.fsmodule provisioning profile.
6. Provide clear Tier 2 fallback documentation/adapter hooks for macOS 13–15 (macFUSE 5.3+ FSKit).
```

### Prompt 6 — iOS & iPadOS App + Mac Companion Bridge (`Apps/McFilesiOS` + `McFilesRemote`)
```text
Build the native iOS/iPadOS experience and zero-config Mac Companion Bridge:
1. iPhone UI: NavigationStack, breadcrumb header, instant filter, List/Grid toggle,
   sticky bottom action bar (+ New, Select, Paste, More), swipe actions, long-press menu,
   QLPreviewController, and UIDocumentPickerViewController with persistent security-scoped bookmarks.
2. iPad UI: NavigationSplitView sidebar, optional split Dual-Pane, full hardware keyboard shortcuts.
3. External USB-C Drive UX: full R/W for APFS/exFAT/FAT32 + honest inline badge & tip when
   an NTFS drive is attached (explaining iOS sandbox limits + linking to Mac Companion).
4. McFilesRemote Companion Bridge:
   - macOS host: opt-in "Share to My Devices" using NWListener (_mcfiles._tcp),
     one-time QR pairing, pinned TLS 1.3, Keychain token, HTTP range streaming (seekable video!).
   - iOS client: NWBrowser auto-discovery, browse/upload/download directly against Mac-attached
     NTFS HDDs and ext4 SSDs over local Wi-Fi or USB tether.
5. Zero cloud dependency, zero telemetry. Log tests and security review in DEVLOG.md.
```

### Prompt 7 — Power Features & Polish (v1.0 Readiness)
```text
Elevate McFiles to top-of-the-segment v1.0 polish:
1. Dual-Pane mode (Cmd+Shift+D) with independent tabs & cross-pane drag-drop.
2. Fuzzy Command Palette (Cmd+Shift+P / Cmd+K) indexing actions, drives, bookmarks, settings.
3. Batch Rename dialog with live Before/After preview (find/replace, regex, numbering, case).
4. Checksum Inspector (MD5/SHA-1/SHA-256/CRC32) + hash comparison.
5. Archive browsing/extraction (ZIP/TAR/7z) + SMB/SFTP connection sheet (Keychain backed).
6. Run a full audit for Swift 6 warnings, memory leaks, VoiceOver, dark/light contrast,
   and large-folder (100k file) performance. Prepare Universal DMG notarization & Homebrew Cask script.
```

---

## Bonus: How to Improve Any Future Prompt for McFiles
Always include **4 things**:
1. **Target Module** (e.g., `McFilesDiagnostics`, not "the app")
2. **Exact Invariant / Failure Mode** (e.g., "must not delete source if destination disconnects")
3. **Acceptance Test** (e.g., "add unit test proving BitLocker magic bytes return `.encryptedBitLocker`")
4. **Log Reminder** ("record summary & open issues in `docs/DEVLOG.md`")
