# McFiles

**Windows File Explorer simplicity. Native Apple speed. Zero unreadable drives. Open source for everyone.**

McFiles is a free, open-source, native **Swift 6 + SwiftUI** file manager for **macOS** and **iOS/iPadOS** built to solve the three biggest frustrations of switching to Mac:

1. **NTFS External Hard Drives stuck Read-Only** — Designed around Apple's sandboxed **FSKit** user-space extension (`macOS 26+`, zero kernel extensions, zero SIP changes, NTFS named streams instead of `._*` junk files), plus safe dirty/hibernation detection, optional `macFUSE 5.3+` fallback (`macOS 13–15`), and a verified **Copy-Off & Convert Wizard** (`exFAT` / `APFS`).
2. **Unreadable External SSDs** — Built-in **Drive Doctor** diagnoses `exFAT` dirty bits, Windows Fast Startup flags, unsupported Linux filesystems (`ext4`/`Btrfs`/`XFS`/`ReFS`), `BitLocker`/`LUKS` encryption, corrupt GPT headers, USB-C cable/power faults, and macOS permission issues — **100% read-only by default** (never flashes a blind *"Erase?"* trap!).
3. **Counter-intuitive Finder UX** — Editable breadcrumb **Omnibar** (`⌘L` / `Alt+D`), real **Cut & Paste (`⌘X`/`⌘V`)** with ghosted visuals, **folders sorted first**, **`F2` rename / `Enter` open**, single-row **Command Toolbar**, **Status Bar** with free space & filesystem pill, managed **Transfer Queue**, optional **Dual-Pane (`⌘⇧D`)**, and a zero-config **Mac Companion Bridge** so your iPhone/iPad can browse your Mac's NTFS/ext4 drives wirelessly over local Wi-Fi!

> **Status:** `v0.1.0-scaffold` — Architecture, full specification, Swift 6 multiplatform package scaffold, and XcodeGen blueprint are ready.

---

## Documentation

Start here before writing code:

- **[`docs/SPEC.md`](docs/SPEC.md)** — Master Product & Engineering Specification
- **[`docs/COMPETITIVE_ANALYSIS.md`](docs/COMPETITIVE_ANALYSIS.md)** — Open-source file managers compared (pros, cons, how McFiles solves every gap)
- **[`docs/FILESYSTEM_AND_DRIVE_DOCTOR.md`](docs/FILESYSTEM_AND_DRIVE_DOCTOR.md)** — NTFS FSKit engine, SSD unreadable diagnostics, magic-byte table, Format Advisor & iOS Companion Bridge
- **[`docs/ZERO_COST_GUIDE.md`](docs/ZERO_COST_GUIDE.md)** — **\$0 Forever Strategy** (NTFS RW, builds, Gatekeeper & iPhone access with zero paid Apple Developer account)
- **[`docs/ARCHITECTURE.md`](docs/ARCHITECTURE.md)** — Module graph, Swift 6 concurrency, hybrid SwiftUI + AppKit/UIKit, entitlements
- **[`docs/UX_DESIGN_SYSTEM.md`](docs/UX_DESIGN_SYSTEM.md)** — Wireframes (macOS, iPhone, iPad) & Windows vs Finder keyboard shortcut matrix
- **[`docs/VIBE_CODING_PROMPTS.md`](docs/VIBE_CODING_PROMPTS.md)** — Copy-pasteable milestone prompts for AI coding sessions
- **[`docs/DECISIONS.md`](docs/DECISIONS.md)** — Architecture Decision Records (`ADR-001`–`ADR-009`)
- **[`docs/ROADMAP.md`](docs/ROADMAP.md)** — Phase 0 → v1.0 → v2.0 roadmap
- **[`docs/DEVLOG.md`](docs/DEVLOG.md)** — Running engineering log

---

## Repository Structure

```text
McFiles/
├── Package.swift                 # Shared Swift 6 multiplatform package
├── project.yml                   # XcodeGen spec → McFiles.xcodeproj
├── Apps/
│   ├── McFilesMac/               # macOS 14+ app entry & AppKit/DiskArbitration bridges
│   └── McFilesiOS/               # iOS/iPadOS 17+ app entry & DocumentPicker/QuickLook
├── Extensions/
│   ├── McFilesNTFSFS/            # FSKit user-space NTFS extension blueprint (macOS 26+)
│   └── McFilesFinderSync/        # Finder "Open in McFiles" context menu blueprint
├── Sources/
│   ├── McFilesCore/              # Models, sorting, path parser, Windows sanitizer, presets
│   ├── McFilesFileSystem/        # FileSystemProvider protocol, LocalFS, HygieneGuard
│   ├── McFilesDiagnostics/       # Drive Doctor rule engine & magic-byte signatures
│   ├── McFilesTransfers/         # Actor transfer queue, conflict policy, Undo journal
│   ├── McFilesRemote/            # Bonjour Companion protocol & remote adapters
│   └── McFilesUI/                # Shared SwiftUI views (Omnibar, Sidebar, DriveDoctor, Theme)
├── Tests/                        # Unit tests for Core, Diagnostics, and Transfers
└── docs/                         # Full specs, ADRs, prompts, roadmap, devlog
```

---

## Getting Started (on macOS)

### Prerequisites
- macOS 14+ (macOS 26+ to test live FSKit NTFS physical-disk writes)
- Xcode 16.3+ (Xcode 26+ recommended for FSKit SDK)
- [XcodeGen](https://github.com/yonaskolb/XcodeGen) (`brew install xcodegen`)
- [SwiftLint](https://github.com/realm/SwiftLint) (`brew install swiftlint`, optional)

### Run Tests & Generate Xcode Project
```bash
# 1. Run shared Swift Package tests
swift test

# 2. Generate Xcode project for macOS + iOS + Extensions
xcodegen generate

# 3. Open in Xcode
open McFiles.xcodeproj
```

> **Note on FSKit NTFS Extension:** Apple requires a provisioned Developer account with the restricted `com.apple.developer.fskit.fsmodule` entitlement to load the live NTFS FSKit driver. Ad-hoc local builds still run 100% of the McFiles UI, file operations, Drive Doctor read-only probes, and Copy-Off & Convert Wizard.

---

## License

Proposed: **MIT License** (Core & App) with a strict separate-process boundary for any optional GPL filesystem helper. See [`LICENSE`](LICENSE) and [`docs/DECISIONS.md`](docs/DECISIONS.md) (`ADR-002`).

## Contributing

Contributions of all sizes are welcome! See [`CONTRIBUTING.md`](CONTRIBUTING.md) and our [`CODE_OF_CONDUCT.md`](CODE_OF_CONDUCT.md). Zero telemetry, zero paywalls, community owned.
