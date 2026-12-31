# McFiles System Architecture

> Clean, modular **Swift 6** architecture designed so 80%+ of business logic, state management, diagnostics, and adaptive UI components are shared between **macOS** and **iOS/iPadOS** via a single Swift Package.

---

## 1. High-Level Module Graph

```mermaid
flowchart TB
    subgraph Apps["Platform Application Targets"]
        MacApp["Apps/McFilesMac\n(macOS 14+ · SwiftUI + AppKit)"]
        iOSApp["Apps/McFilesiOS\n(iOS/iPadOS 17+ · SwiftUI + UIKit)"]
    end

    subgraph Extensions["macOS System Extensions"]
        FSKitExt["Extensions/McFilesNTFSFS\n(FSKit Module · macOS 26+ RW)"]
        FinderSync["Extensions/McFilesFinderSync\n(Finder Context Menu)"]
    end

    subgraph SharedSPM["Shared Swift Package (Sources/)"]
        UI["McFilesUI\n(Omnibar, Explorer Views, Theme,\nDriveDoctor UI, Transfer Sheet)"]
        Remote["McFilesRemote\n(Bonjour Companion, SMB/SFTP/WebDAV)"]
        Transfers["McFilesTransfers\n(Actor Queue, Checksums, Conflicts, Undo)"]
        Diagnostics["McFilesDiagnostics\n(Drive Doctor Rules, Magic Bytes, diskutil)"]
        FS["McFilesFileSystem\n(VFS Protocol, LocalFS, Hygiene Guard,\nVolume Monitor)"]
        Core["McFilesCore\n(Models, Sorting, PathUtils, Keybindings,\nPreferences, Logging)"]
    end

    MacApp --> UI
    MacApp --> Remote
    MacApp --> Diagnostics
    MacApp --> FS
    MacApp -.embeds.-> FSKitExt
    MacApp -.embeds.-> FinderSync

    iOSApp --> UI
    iOSApp --> Remote
    iOSApp --> Diagnostics
    iOSApp --> FS

    UI --> Core
    UI --> FS
    UI --> Transfers
    UI --> Diagnostics
    UI --> Remote
    Remote --> Core
    Remote --> FS
    Transfers --> Core
    Transfers --> FS
    Diagnostics --> Core
    Diagnostics --> FS
    FS --> Core
```

### Dependency Rules (Strict)
1. **`McFilesCore`** has **zero external dependencies** and imports only `Foundation` (plus `UniformTypeIdentifiers` when available) — compiles fast everywhere and is 100% unit-testable.
2. **No UI imports in Core, FileSystem, Diagnostics, Transfers, or Remote.**
3. **Platform-specific APIs (`AppKit`, `UIKit`, `DiskArbitration`, `IOKit`, `FSKit`) are strictly gated** via `#if os(macOS)` / `#if os(iOS)` and clean protocol adapters.
4. **Concurrency:** Swift 6 strict concurrency checking enabled across all targets (`-strict-concurrency=complete`). File enumeration, transfers, diagnostics, and indexing run inside dedicated `actor`s or detached structured `Task`s — **never on `@MainActor`**.

---

## 2. State Management & Data Flow

- Use Apple's modern **Observation framework (`@Observable`)** instead of legacy `ObservableObject`/`@Published` for granular, zero-wasted-render SwiftUI updates.
- **Per-Pane State (`PaneViewModel`):** Isolated state per tab/pane (current URL, back/forward stacks, sort descriptor, filter query, selection set, loaded items snapshot, error banner). Supports dual-pane and multi-tab trivially with zero shared mutable collisions.
- **App-Level Stores (`@Environment`):**
  - `VolumeStore` — live mounted/unmounted drives via `DiskArbitration` (macOS) or `FileManager` / DocumentPicker bookmarks (iOS).
  - `TransferManager` — wraps the background `TransferEngine` actor and streams throttled progress snapshots (max 15 Hz to keep UI silky smooth!).
  - `ClipboardStore` — holds Cut vs Copy items across tabs/panes + integrates with `NSPasteboard` / `UIPasteboard`.
  - `UndoJournal` — reversible operation stack.
  - `PreferencesStore` — `@AppStorage`/JSON-backed Explorer settings, keybinding preset, hygiene guard toggles.
  - `DriveDoctorStore` — active volume diagnostics & remediation cards.

---

## 3. Why Hybrid SwiftUI + Targeted AppKit/UIKit?

Pure SwiftUI `Table` and `List` start stuttering past ~10,000–25,000 file rows and struggle with Explorer-grade column resizing, marquee rubber-band drag selection, multi-column right-click sorting, and native `NSDraggingSource` interop with Finder/Desktop.

| Surface | Technology | Why |
| :--- | :--- | :--- |
| App chrome, Sidebar, Omnibar, Command Toolbar, Status Bar, Dual-Pane Split, Modals, Drive Doctor, Settings | **SwiftUI** | Rapid iteration, clean adaptive macOS/iOS code sharing, native Dynamic Type & materials. |
| macOS Details Table View (100k+ files) | **`NSViewRepresentable` wrapping `NSTableView`** | True cell reuse, 60–120 fps at 200k rows, native resizable/reorderable columns, rubber-band multi-select, rock-solid Finder drag-and-drop. |
| macOS Quick Look Preview | **`QLPreviewPanel` / `QLPreviewView`** | Zero-code support for PDF, video, Office, RAW photos, CAD, Markdown. |
| iOS File List / Grid | **SwiftUI `List` / `LazyVGrid` + `QLPreviewController`** | Native iOS swipe actions, haptics, context menus, pull-to-refresh. |
| iOS External Folder Picker | **`UIDocumentPickerViewController` wrapper** | Official sandboxed access with persistent security-scoped bookmarks. |

---

## 4. Virtual Filesystem Protocol (`FileSystemProvider`)

Every browsing backend conforms to one clean async protocol in `McFilesFileSystem`:

```swift
public protocol FileSystemProvider: Sendable {
    var scheme: String { get }
    var capabilities: FileSystemCapabilities { get }

    func listDirectory(at url: URL, includeHidden: Bool) -> AsyncThrowingStream<[FileItem], Error>
    func stat(at url: URL) async throws -> FileItem
    func createDirectory(at url: URL) async throws
    func createFile(at url: URL, contents: Data?) async throws
    func rename(at url: URL, to newName: String) async throws -> URL
    func remove(at url: URL, moveToTrash: Bool) async throws
    func watchDirectory(at url: URL) -> AsyncStream<DirectoryChangeEvent>
}
```

This single abstraction cleanly powers:
- `LocalFileSystemProvider` (APFS, HFS+, exFAT, FAT32, mounted NTFS)
- `CompanionClientProvider` (iPhone/iPad browsing Mac's NTFS/ext4 wirelessly)
- `SFTPProvider`, `SMBProvider`, `WebDAVProvider` (P1)
- `ArchiveVirtualProvider` (browsing inside `.zip`/`.7z`/`.tar` without extracting, P1)

---

## 5. Background Subsystems

### 5.1 Directory Watcher
- **macOS:** `FSEvents` (coalesced low-overhead events) + `kqueue` fallback for removable/virtual volumes that don't emit reliable FSEvents.
- **iOS:** `NSFilePresenter` / `DispatchSource.makeFileSystemObjectSource` + automatic refresh on foregrounding.

### 5.2 Smart Transfer Engine (`actor TransferEngine`)
- Chunked async streaming I/O (1–4 MB adaptive buffer tuned per media type: smaller for HDD/USB2, larger for NVMe SSD).
- Supports cooperative pause (`Task` continuation gate), clean cancel (removes `.mcfiles-partial`), and per-file error recovery without aborting whole queue.
- **Cross-volume Move Safety Invariant:** Source is **NEVER** unlinked until destination write completes, `fsync()` flushes cleanly, and byte count (+ optional SHA-256) matches!
- **Hygiene Filter:** Optionally drops `._*`, `.DS_Store`, `.Spotlight-V100`, `.Trashes` during copy when target `VolumeInfo.filesystemType` is Windows/non-Apple.

### 5.3 Drive Doctor Engine (`DiagnosticsEngine`)
- Runs strictly **read-only**.
- Pluggable probe pipeline: `DiskArbitrationProbe` → `IOKitHardwareProbe` → `MagicByteSignatureProbe` → `DryRunFSCheckProbe` → `PermissionProbe` → `SMARTProbe`.
- Pure-Swift `DiagnosticRuleEvaluator` converts raw probe facts into typed, localized `DiagnosticAction` cards — **100% unit-testable on Linux or macOS without real hardware!**

### 5.4 McFiles Mac Companion Protocol (`_mcfiles._tcp`)
- Discovery via `Network.framework` (`NWListener` on macOS, `NWBrowser` on iOS).
- Pairing: Mac displays one-time QR code encoding host fingerprint + ephemeral 256-bit secret; subsequent connections use **pinned TLS 1.3** + bearer token in Apple Keychain.
- Wire protocol: Lightweight HTTP/2 or framed JSON+binary range streaming (supports seeking 4K videos directly from Mac NTFS HDD on iPhone!).
- Strictly local network (`local` only by default, zero internet exposure).

---

## 6. Security, Entitlements & Dual Distribution Builds

| Build Profile | Entitlements | Target | Trade-offs |
| :--- | :--- | :--- | :--- |
| **Direct Release (GitHub / Homebrew DMG)** | Hardened Runtime + Developer ID + Notarization; `App Sandbox = OFF` (optional user-granted Full Disk Access for protected dirs & raw Drive Doctor) | Power users, full SSD Drive Doctor, Open in Terminal, FSKit extension | Full capabilities, zero Gatekeeper warnings. |
| **Mac App Store Build** | `App Sandbox = ON`, `com.apple.security.files.user-selected.read-write`, `com.apple.security.network.client/server`, FSKit module entitlement | Mainstream Mac users | Automatic Store updates; limited raw disk-header probing (graceful fallback to `diskutil`-level info). |
| **iOS / iPadOS App Store** | Standard iOS sandbox, `UISupportsDocumentBrowser`, Bonjour (`NSBonjourServices: _mcfiles._tcp`), local network permission | iPhone & iPad | Full local/exFAT/APFS support + Mac Companion bridge for NTFS/ext4. |
| **FSKit Extension (`McFilesNTFSFS.appex`)** | `com.apple.developer.fskit.fsmodule` (requires Apple Developer provisioning profile!) | macOS 26+ NTFS RW | Runs sandboxed in user space; zero kext; zero SIP reduction. |

---

## 7. Repository Directory Layout

```text
McFiles/
├── Package.swift                       # Shared Swift 6 multiplatform package
├── project.yml                         # XcodeGen spec → generates McFiles.xcodeproj
├── .swiftlint.yml                      # Code style & concurrency hygiene rules
├── .github/
│   ├── workflows/ci.yml                # GitHub Actions (macOS build + test + lint)
│   └── ISSUE_TEMPLATE/                 # Bug, feature, drive-compatibility report templates
├── Apps/
│   ├── McFilesMac/                     # macOS app entry point, AppKit bridges, DiskArbitration
│   └── McFilesiOS/                     # iOS/iPadOS app entry point, DocumentPicker, QuickLook
├── Extensions/
│   ├── McFilesNTFSFS/                  # FSKit user-space NTFS module blueprint (macOS 26+)
│   └── McFilesFinderSync/              # Finder "Open in McFiles" context extension
├── Sources/
│   ├── McFilesCore/                    # Models, sorting, path parser, sanitizer, keybindings
│   ├── McFilesFileSystem/              # FileSystemProvider protocol, LocalFS, HygieneGuard
│   ├── McFilesDiagnostics/             # Drive Doctor rule engine & magic-byte signatures
│   ├── McFilesTransfers/               # Actor transfer queue, conflict policy, Undo journal
│   ├── McFilesRemote/                  # Bonjour Companion protocol & remote adapters
│   └── McFilesUI/                      # Shared SwiftUI views (Omnibar, Sidebar, DriveDoctor, Theme)
├── Tests/
│   ├── McFilesCoreTests/               # Unit tests for sorting, pathing, sanitizer
│   ├── McFilesDiagnosticsTests/        # Unit tests for magic bytes & Drive Doctor rules
│   └── McFilesTransfersTests/          # Unit tests for conflict policy & Undo journal
└── docs/
    ├── SPEC.md                         # Master specification (start here!)
    ├── COMPETITIVE_ANALYSIS.md         # Open-source file managers pros/cons matrix
    ├── FILESYSTEM_AND_DRIVE_DOCTOR.md  # NTFS FSKit + SSD unreadable diagnosis guide
    ├── ARCHITECTURE.md                 # This document
    ├── UX_DESIGN_SYSTEM.md             # Wireframes, shortcuts, adaptive iOS/macOS UX
    ├── VIBE_CODING_PROMPTS.md          # Curated milestone prompt playbook
    ├── DECISIONS.md                    # Architecture Decision Records (ADRs)
    ├── ROADMAP.md                      # Phased milestones & acceptance criteria
    └── DEVLOG.md                       # Running engineering log
```
