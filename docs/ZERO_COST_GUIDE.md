# Zero-Cost (\$0 Forever) Strategy — No Paid Apple Developer Account Needed

> **Constraint confirmed by user (2026-12-31):** *"I can't spend a penny — find a workaround."*  
> Every single layer of **McFiles** (NTFS read/write, unreadable SSD recovery, macOS builds, and iPhone access) has a **100% free (\$0/year), zero-kext, zero-SIP-downgrade** path.

---

## 1. The \$0 Problem & Why We Needed This Plan

Apple charges **\$99/year** for the Apple Developer Program, which is normally required for:
1. Provisioning **`com.apple.developer.fskit.fsmodule`** (so macOS loads a *custom* self-built FSKit NTFS driver).
2. **Developer ID signing & notarization** (so macOS Gatekeeper opens a `.dmg` without a warning).
3. **1-year iOS signing / App Store / TestFlight**.

**McFiles works around ALL three legally, safely, and for \$0.**

---

## 2. \$0 Workarounds for NTFS Read/Write (macOS)

| Option | Cost | kext / Reduced Security? | Works in Finder too? | Works inside McFiles? | Real-World Caveats (Late 2026) |
| :--- | :-: | :-: | :-: | :-: | :--- |
| **1. Pair with Free Pre-Signed FSKit App** *(Recommended Easiest!)* — e.g. **NTFSTool (Free Mac App Store edition, macOS 15.6+)** | **\$0** | **No** (sandboxed FSKit) | **Yes** | **Yes** (auto-detected as `NTFS RW`!) | Zero kext, zero subscription, no time limit. External app handles OS mount; McFiles gives you the Explorer UI, Transfer Queue, & Drive Doctor. *(Do NOT fork/republish their App Store identity.)* |
| **2. Direct User-Space NTFS Inside McFiles** *(100% Standalone OSS!)* — `DirectNTFSProvider` | **\$0** | **No** (runs in user space!) | McFiles only | **Yes** | Because McFiles *is* the file manager, it doesn't need FSKit to mount for Finder! An optional separate-process helper using **`ntfs-3g` / `libntfs-3g`** (GPL-2.0-or-later boundary per ADR-002) reads/writes the partition directly after cleanly unmounting Apple's RO mount with user approval. Zero \$99 cert required! |
| **3. Copy-Off & Convert to `exFAT`** *(Permanent Zero-Driver Fix!)* | **\$0** | **No** | **Yes** | **Yes** | Backup → SHA-256 verify → format `exFAT` → restore. Works natively on **macOS, Windows, iPhone, iPad, Android, Linux** forever. Needs temporary free space equal to used data. |
| **4. Classic `macFUSE` + `ntfs-3g-mac` + `Mounty`** *(Fallback for Technical Users)* | **\$0** | Depends on backend | **Yes** | **Yes** | *Caution:* `macFUSE 5.3.x` FSKit backend has open regressions on macOS 26.6+/27 (e.g., `macfuse#1192`), and legacy kext requires Reduced Security on Apple Silicon. Keep strictly opt-in! |

> **Recommendation baked into McFiles UX:** When a user plugs in a clean NTFS HDD on a fresh Mac without a writable mount, McFiles offers **all 3 zero-cost buttons side by side**:
> 1. **Use Direct Mode inside McFiles (\$0, no install)** *(Phase 2)*
> 2. **Install Free FSKit Helper (NTFSTool on Mac App Store, \$0)**
> 3. **Convert Drive to exFAT Safely (Backup → Verify → Format, \$0)**

---

## 3. \$0 Workarounds for macOS App Builds & Gatekeeper

1. **Free Public CI Builds:** If `akilvibes/McManager` is made **public** (open source!), **GitHub Actions `macos-15` runners are 100% free** for compiling Universal (`arm64` + `x86_64`) builds and publishing `.zip`/`.dmg` artifacts on GitHub Releases!
2. **Ad-Hoc Signing (\$0):** Sign binaries locally/in CI with `codesign --force --deep --sign -` (no paid cert).
3. **One-Time First-Launch Instructions (Transparent & Safe):**
   - Option A: Right-click → Open, or *System Settings → Privacy & Security → Open Anyway*.
   - Option B: `xattr -cr /Applications/McFiles.app` (single line documented right in the README / release notes).
   - Option C: Homebrew tap (`brew install --cask --no-quarantine ...`) or build from source in 1 command.

---

## 4. \$0 Workarounds for iPhone / iPad (Zero 7-Day Headaches!)

| Path | Cost | Expiry / Limits | Best For |
| :--- | :-: | :--- | :--- |
| **A. Built-in McFiles Local Web Explorer (PWA) + QR Code** | **\$0** | **Never expires!** No sideloading, no Xcode, works on ANY iPhone/Android! | Instant wireless browsing/uploading/downloading from your Mac's **NTFS HDD & ext4 SSD** via Safari (*Add to Home Screen*). |
| **B. Native iOS Files App → Connect to Server (SMB)** | **\$0** | **Never expires!** | Built into iOS; McFiles Mac shows the one-line `smb://` address & guides enabling File Sharing. |
| **C. Free Native McFiles iOS App via SideStore / AltStore** | **\$0** | Free Apple ID = 7-day cert, **auto-refreshed wirelessly by SideStore** (no PC needed after setup; max 3 active sideloaded apps). | Full native SwiftUI McFiles app experience on your personal iPhone/iPad. |
| **D. Build & Run via Free Personal Apple ID in Xcode** | **\$0** | 7-day refresh when plugged in/over Wi-Fi. | Developers already building from source on Mac. |

---

## 5. Total Annual Budget Summary

| Item | Paid Apple Route | McFiles \$0 Route |
| :--- | :-: | :-: |
| Apple Developer Program | \$99/yr | **\$0** |
| NTFS Read/Write on macOS | \$20–\$40 commercial driver | **\$0** (Free FSKit helper, Direct user-space NTFS, or exFAT Wizard) |
| SSD Diagnostics / Drive Doctor | \$30–\$90 recovery software | **\$0** (Built-in read-only Drive Doctor) |
| CI Builds & Releases | Paid build boxes | **\$0** (GitHub Actions free for public OSS repos) |
| iPhone NTFS Access | Paid TestFlight / App Store | **\$0** (LAN Web PWA / SMB + optional SideStore) |
| **TOTAL** | **~\$150+/year** | **\$0/year forever** |
