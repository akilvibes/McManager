<!-- SPDX-License-Identifier: MIT -->
# McManager — Engineering & Owner Handoff Guide

> **Last Updated:** 2026-12-31  
> **Prepared By:** Alex (Tech Lead) & Alexandria (PM / Devil's Advocate)  
> **Repository:** [`akilvibes/McManager`](https://github.com/akilvibes/McManager) (Public · MIT + isolated GPL process boundary)

---

## 1. Current State & Honest Verification Status
- **Codebase Size:** **84 Swift files · 35,649 lines · 248 public types** across 7 SwiftPM targets (`McFilesCore`, `McFilesFileSystem`, `McFilesDiagnostics`, `McFilesTransfers`, `McFilesMTP`, `McFilesRemote`, `McFilesUI`), macOS/iOS app targets (`PRODUCT_NAME: McManager`), and 2 extensions.
- **Verified on Linux Container:**
  - `python3 scripts/static-audit.py` → **0 collisions, 0 issues**
  - `bash -n scripts/build-macos-adhoc.sh` → **Passed**
  - Embedded PWA JavaScript (`node --check`) & `.plist`/`.xcassets` JSON validation → **Passed**
- **NOT Yet Verified on Real macOS:**
  - This cloud VM runs Ubuntu 24.04 (no `swift` / Xcode).
  - Manual GitHub Actions Run `#52968926203` was cancelled by GitHub's free `macos-15` runner queue timeout before starting.
  - **First milestone when you compile:** run `swift build -Xswiftc -warnings-as-errors` and `swift test` (locally on Mac or via manual `workflow_dispatch`), and log any compiler/SwiftLint/test findings in `docs/RCA_LOG.md`.

---

## 2. How to Compile & Run on Your Mac (Zero Cost, \$0)

### Option A — 1-Click GitHub Actions Release Build (No Local Xcode Needed to Package)
1. Open [`https://github.com/akilvibes/McManager/actions`](https://github.com/akilvibes/McManager/actions).
2. Select **`Build McManager macOS App (Ad-Hoc $0)`** → click **Run workflow**.
3. Download `McManager-0.5.0-beta-macOS-universal-adhoc.zip` from the completed run artifacts.
4. Unzip, drag `McManager.app` into `/Applications`, and on first launch clear the unsigned ad-hoc Gatekeeper attribute:
   ```bash
   xattr -cr /Applications/McManager.app
   ```
   *(Or right-click → Open → System Settings → Privacy & Security → Open Anyway.)*

### Option B — Build Directly on Your Mac
```bash
git clone https://github.com/akilvibes/McManager.git
cd McManager

# Optional: install XcodeGen + ntfsprogs so McManager.app bundles NTFS RW tools inside itself
brew install xcodegen dylibbundler gromgit/fuse/ntfs-3g-mac

# Run unit tests & build McManager.app
./scripts/build-macos-adhoc.sh 0.5.0-beta
```

---

## 3. Hardware Testing Checklist (Your Real Devices)

1. **Seagate 2 TB HDD (NTFS):**
   - Plug in via USB. Check Sidebar / Status Bar badge (`NTFS RO` or `NTFS RW`).
   - Open **Drive Doctor**: verify Windows Fast Startup / dirty flag detection. If clean and `ntfsprogs` is bundled, test **New Folder**, **Copy/Paste**, **Rename**, and **Delete** inside McManager.
   - *(Note: If macOS prompts for disk access or unmount when writing raw blocks via `ntfsprogs`, follow the prompt or use the **Copy-Off & Convert to exFAT Wizard** for permanent native Finder + Mac + Windows RW.)*
2. **Unreadable 500 GB SSD:**
   - Plug in via USB. **Do NOT click Apple's "Initialize" button.**
   - Verify `ExplorerStore.refreshDiskInventoryFromDiagnostics()` surfaces the unmounted partition automatically in Drive Doctor with the **DO NOT CLICK INITIALIZE** banner.
   - Run **Read-Only exFAT Dry-Run (`fsck_exfat -n`)** and **USB Link Probe**; export the anonymized report if needed.
3. **Android Phone (MTP / ADB):**
   - Open **Sidebar → USB Devices (MTP)** (or `⌘⇧M`).
   - Verify `MTPConflictDoctor` detects `ptpcamerad`/Photos/Image Capture if open, and test **MTP** or **$0 ADB Wired/Wi-Fi** browsing.
4. **iPhone Wireless Bridge (Zero 7-Day Expiry):**
   - Open **More → Companion Share (iPhone)…** → **Start Bridge**.
   - Scan the `CoreImage` QR code with iPhone Camera → open in Safari → **Share → Add to Home Screen** (`McManager` PWA).

---

## 4. Key Architecture & Safety Rules (Do Not Break)
- **CI Cost Guard:** Both `.github/workflows/ci.yml` and `.github/workflows/release-adhoc.yml` use **`workflow_dispatch` only** — do not switch to `push` triggers without owner approval.
- **License Boundary (`ADR-002`):** Keep `McFiles*` Swift targets MIT; invoke GPL `ntfs-3g`/`ntfsprogs` strictly out-of-process (`Process` argument arrays, zero `/bin/sh -c`).
- **Data Safety (`ADR-004`):** Drive Doctor stays read-only (`-n`, `O_RDONLY`); cross-volume moves copy → `fsync` → verify → delete source only on success; archives enforce zip-slip guard; secrets live only in Apple Keychain.
- **Daily Docs Automation:** Scheduled trigger `79a247fd` runs daily at **09:00 IST** to keep `TASK_SHEET.md`, `DEVLOG.md`, `TECH_STACK.md`, `ERROR_CATALOG.md`, `RCA_LOG.md`, and `APP_DOCS.md` updated.
