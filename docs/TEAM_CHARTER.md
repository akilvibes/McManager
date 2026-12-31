# McFiles / McManager — Multi-Agent Operating Charter

> **Mission:** Ship **McFiles** (`akilvibes/McManager`) — a **\$0-forever**, open-source, native **Swift 6 + SwiftUI** file manager for macOS & iOS/iPadOS with **Windows File Explorer UX**, **native macOS shortcuts**, **NTFS read/write**, **non-destructive SSD Drive Doctor**, and **native Android MTP** — cleanly, fast, and with zero data loss.

---

## 1. Leadership & Governance

| Coordinator | Role | Core Responsibilities | Authority / Gate |
| :--- | :--- | :--- | :--- |
| **User (akilvibes)** | **Owner / Final Decision Maker** | Vision, scope sign-off, repo access, repo visibility, release go/no-go | Approves agent staffing & phase starts |
| **Alex** | **Technical Lead (Coordinators)** | Implementation, execution, Swift 6 architecture, concurrency safety, testing, CI/CD, devlog & status updates | Reviews every technical plan & PR; owns build/test greenness |
| **Alexandria** | **Product Manager & Devil's Advocate** | Scenarios, edge-case attacks, spec sharpening, MVP discipline, scope cutting, user-pain alignment, risk register | Challenges weak assumptions before a single line of implementation runs |

### Workflow Protocol
1. **Scenario & Spec First:** Every milestone starts with a tight spec, acceptance criteria, and test plan.
2. **Staffing Proposal Gate:** Before starting a phase, **Alex + Alexandria** propose the exact specialist agent roster (count, ownership, dependencies, and definition of done) to the **Owner**.
3. **Approve → Execute:** Once approved, specialist agents execute in parallel inside strict module boundaries (`Sources/McFilesCore`, `McFilesFileSystem`, `McFilesDiagnostics`, `McFilesTransfers`, `McFilesRemote`, `McFilesUI`, `Apps/`, `Tests/`).
4. **Devil's Advocate Review:** Alexandria red-teams UX & data-safety edge cases; Alex signs off on tests & `docs/DEVLOG.md`.
5. **Single Status Point:** Owner asks **Alex** for crisp engineering/execution updates at any time.

---

## 2. Proposed Specialist Agent Roster (Phase 1 MVP + Phase 2 Ready)

> **Right-sized & mission-focused** (no idle agent bloat).

| Squad | Agents | Owns | Key Deliverables |
| :--- | :-: | :--- | :--- |
| **Coordinators** | **2** (`Alex`, `Alexandria`) | Architecture/Execution & PM/Devil's Advocate | Specs, gating, risk attacks, sign-off, `DEVLOG.md` updates |
| **Core & Backend / FS Engine** | **3** | `McFilesCore`, `McFilesFileSystem`, `McFilesTransfers` | Streaming `LocalFileSystemProvider`, `FSEvents`/`kqueue` watcher, `TransferEngine` actor (pause/resume/verify/conflict/`._*` hygiene), `UndoJournal`, Batch Rename |
| **Storage, Drive Doctor & MTP** | **3** | `McFilesDiagnostics`, NTFS (`$0`), Android MTP | `DiskArbitration` + `IOKit` + `diskutil` plist client, `fsck_exfat -n` dry run, **Copy-Off & Convert Wizard**, `DirectNTFSProvider` (`ntfs-3g` isolated helper), `MTPProvider` (`go-mtpx` + `ptpcamerad` Conflict Doctor) |
| **UX & Native UI (macOS + iOS)** | **3** | `McFilesUI`, `Apps/McFilesMac`, `Apps/McFilesiOS` | Explorer shell (Omnibar, Command Toolbar, Sidebar w/ FS pills, Status Bar), `NSTableView` 100k-row bridge, Grid/List/Dual-Pane, Preview Pane + Quick Look, native Mac shortcuts, adaptive iPhone/iPad UI |
| **Companion & Remote** | **2** | `McFilesRemote` | Zero-expiry **Local Web Explorer PWA** (`http://<mac>.local:8765` + QR pairing), Bonjour `_mcfiles._tcp`, SMB/SFTP/WebDAV Keychain client |
| **QA, Security & Release** | **2** | `Tests/`, `.github/`, security audit | Unit/integration test suites (synthetic disk images + magic-byte buffers), `Process` injection audit, data-safety chaos tests (mid-copy unplug, dirty exFAT, FAT32 > 4 GB), free GitHub Actions CI & ad-hoc DMG pipeline |
| **Total Proposed** | **15 agents** *(2 coordinators + 13 specialists — deploy in waves per phase!)* | — | Wave 1 (MVP Core + macOS UI + Drive Doctor): **8 specialists** · Wave 2 (NTFS Direct + MTP + iOS/PWA + Remote): **5 specialists** |

### Why Wave Deployment?
- Avoids merge conflicts and wasted effort while `FileSystemProvider` and `TransferEngine` contracts stabilize.
- **Wave 1 (Fast MVP — `v0.5.0`)**: 3 Core/Transfer + 2 Drive Doctor + 2 macOS UX + 1 QA/Security = **8 specialists**.
- **Wave 2 (Differentiators — `v1.0.0`)**: 1 Direct NTFS + 1 Android MTP + 1 iOS UI + 2 Companion PWA/Remote + QA hardening.
