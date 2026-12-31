# McManager — Application Manual & Feature Guide

> **Last Updated:** 2026-12-31 (IST)  
> **App Name:** McManager *(Repository: [`akilvibes/McManager`](https://github.com/akilvibes/McManager))*  
> **Cost:** **\$0 Forever** · Open Source (MIT + isolated GPL helpers) · Zero Telemetry

---

## 1. What McManager Does
McManager brings **Windows File Explorer's clarity and feature depth** to **macOS** and **iOS/iPadOS** with **native macOS keyboard shortcuts** and built-in solutions for the three biggest Apple storage headaches:
1. **External NTFS Hard Drives (Read-Only → Editable inside McManager)**
2. **Unreadable External SSDs (Drive Doctor — Auto-Discovers Unmounted Disks & Never Blindly Erases!)**
3. **Android Phones & Cameras on Mac (Native MTP/ADB — Replaces Dead Android File Transfer & Bloated OpenMTP)**

---

## 2. Quick Keyboard Reference (Native macOS Default)
| Action | Shortcut | Optional Windows Preset |
| :--- | :--- | :--- |
| Rename selected | `Return` | `F2` |
| Open selected | `⌘O` / `⌘↓` | `Return` |
| Focus Address Bar (Omnibar) | `⌘L` / `⌘⇧G` | `Alt+D` |
| Real Cut / Copy / Paste | `⌘X` / `⌘C` / `⌘V` *(ghosts cut items!)* | `⌘X` / `⌘C` / `⌘V` |
| Move to Trash / Permanent Delete | `⌘Delete` / `⌥⌘Delete` | `Delete` / `⇧Delete` |
| Refresh folder | `⌘R` | `F5` |
| Quick Look Preview / Preview Pane | `Space` / `⌥⌘P` | `Space` / `Alt+P` |
| Dual-Pane / Command Palette | `⌘⇧D` / `⌘⇧P` (`⌘K`) | `F3` / `⌘⇧P` |
| New Tab / Close / Reopen Tab | `⌘T` / `⌘W` / `⌘⇧T` | `⌘T` / `⌘W` / `⌘⇧T` |
| Hidden Files / Get Info | `⌘⇧.` / `⌘I` | `⌘⇧.` / `Alt+Return` |

Switch presets or customize individual shortcuts anytime in **Settings → Customize Individual Shortcuts…**.

---

## 3. Solving Unreadable Drives & NTFS (Zero Cost, Zero Extra Installs!)

### A. External Hard Disk is NTFS Read-Only
Open the clickable **`NTFS RO`** badge in the Sidebar or Status Bar to launch **Drive Doctor**:
1. **Built-In User-Space NTFS Engine (`DirectNTFSProvider`):** McManager checks `McManager.app/Contents/Resources/ntfsprogs/` first so copy/paste, new folder/file, rename, and delete work inside McManager without extra app installs or paid Apple certificates.
2. **Permanent Universal Fix:** Run the **Copy-Off & Convert Wizard** to back up → verify SHA-256 → format as **`exFAT`** (native RW on Mac, Windows, iPhone, iPad, Android!) → restore.

> **Important:** If Windows Fast Startup or hibernation left a dirty flag, McManager **forces Read-Only** to protect your files and shows the 3-step Windows fix (`powercfg /h off` / full shutdown / `chkdsk /f`).

### B. External SSD Says "Not Readable by This Computer"
**NEVER click macOS's "Initialize / Erase" button if the SSD has important files!**
McManager automatically discovers **unmounted external SSDs/HDDs** via `diskutil` and surfaces them in **Drive Doctor** with a **100% read-only** check for:
- `exFAT` dirty bit (unplugged without ejecting) → dry-run `fsck_exfat -n` check first!
- Linux filesystems (`ext4`, `Btrfs`, `XFS`) or Windows `ReFS`
- Encrypted drives (`BitLocker`, `LUKS`)
- Degraded/charge-only USB-C cables (`480 Mbps` warning)
- Corrupt GPT headers or macOS permission flags

### C. Accessing Your Mac's NTFS / ext4 Drives from iPhone (No 7-Day Expiry!)
1. Open **McManager → More → Companion Share (iPhone)…** on macOS.
2. Scan the real QR code with your iPhone/Android camera (same Wi-Fi or USB tether).
3. Browse, stream videos (206 seekable), upload, and download right in **Safari** → tap **Share → Add to Home Screen** for a permanent app icon!
4. Optionally connect via built-in iOS **Files → Connect to Server (`smb://...`)**, or install the native iOS McManager app via **SideStore / Xcode (free Apple ID)**.

### D. Android Phones & Cameras (MTP / ADB)
1. Plug in via a **data-capable** USB cable, unlock your phone, tap the USB notification, and select **File Transfer (MTP)**.
2. Click your phone under **Android / Devices** in McFiles' sidebar.
3. If it fails to appear, open **MTP Conflict Doctor** — it spots `ptpcamerad`, Photos, Image Capture, Preview, Dropbox, or Smart Switch grabbing the USB port.

---

## 4. Building from Source (on macOS, \$0)
```bash
git clone https://github.com/akilvibes/McManager.git
cd McManager
swift test                 # Run shared Swift 6 package unit tests
brew install xcodegen      # Once
xcodegen generate          # Generate McFiles.xcodeproj
open McFiles.xcodeproj     # Build McFilesMac or McFilesiOS
```
For ad-hoc downloaded builds, if macOS Gatekeeper warns: open **System Settings → Privacy & Security → Open Anyway**, or run `xattr -cr /Applications/McFiles.app`.

---

## 5. Privacy & Security Guarantee
- **Zero telemetry**, zero analytics SDKs, zero accounts, zero cloud uploads.
- All remote/Companion credentials live strictly in **Apple Keychain**.
- All diagnostic probes are **strictly read-only** by default.
