# Filesystem Engine, NTFS Read/Write & SSD Drive Doctor Specification

> Directly solves the two hardest real-world storage pains reported by Mac users moving from Windows:
> 1. **"My hard disk is not readable and editable by my Mac (NTFS)."**
> 2. **"My external SSD is also unreadable."**

---

## 1. Why NTFS Drives Fail to Write on Mac (and Sometimes Read)

1. **Apple's Native Policy:** macOS mounts healthy NTFS volumes **read-only** (`ntfs`) out of the box. You can open/copy files *off* the drive, but you cannot create, rename, edit, or delete files on it.
2. **Windows Fast Startup / Hibernation Flag:** Windows 10/11 defaults to *Fast Startup*, which hibernates the kernel instead of cleanly unmounting external/internal NTFS volumes. When plugged into a Mac, NTFS is flagged **hibernated/dirty**. Writing to a hibernated volume *can corrupt data*, so **every safe NTFS driver forces read-only** until cleanly shut down in Windows.
3. **`chkdsk` Dirty Flag:** Unplugging an NTFS drive without *Safely Remove Hardware* marks `$LogFile` / volume bitmap dirty, requiring `chkdsk /f` on Windows (or careful read-only rescue on Mac).
4. **Hardware Write-Protect Switch:** SD cards or ruggedized enclosures with physical locks mount read-only.
5. **macOS AppleDouble Junk (`._*`):** Writing files via Finder to NTFS/exFAT creates hidden `._filename` and `.DS_Store` files everywhere, frustrating Windows users.

---

## 2. McFiles 3-Tier NTFS Strategy (macOS)

```mermaid
flowchart TD
    A["External NTFS Drive Plugged In"] --> B{"McFiles Drive Doctor\n(Read-Only Safety Probe)"}
    B -->|"Hibernated / Fast Startup\nor Dirty ($LogFile)"| C["Mount READ-ONLY\n+ Amber Warning Banner\n+ Safe Rescue Copy-Off\n+ Windows Fix Steps"]
    B -->|"Hardware Write-Protect"| D["Mount READ-ONLY\n+ Lock Icon Badge"]
    B -->|"Clean & Healthy"| E{"macOS Version &\nExtension Status"}
    E -->|"macOS 26+ & FSKit Module\nEnabled (Signed Build)"| F["Tier 1: McFilesNTFSFS.appex\n(Sandboxed FSKit User-Space RW)\nZero kext · Zero SIP changes\nNTFS Named Streams (no ._* files)"]
    E -->|"macOS 13–15 OR\nSelf-Built Without FSKit Profile"| G["Tier 2: Optional External Adapter\n(macFUSE 5.3+ FSKit / ntfs-3g)\nSeparate Process Boundary"]
    E -->|"User Wants Zero Drivers\n(Mac + Win + iPhone Universal)"| H["Tier 3: Copy-Off & Convert Wizard\nBackup → SHA-256 Verify →\nFormat exFAT (or APFS) → Restore"]
```

### Detailed Comparison of macOS NTFS Backend Options

| Backend | Kernel Extension (kext)? | SIP Reduction Needed? | Risk / Trade-offs | McFiles Role |
| :--- | :-: | :-: | :--- | :--- |
| **Apple FSKit (`FSKitModule`)** | **No** (user-space sandbox) | **No** | Physical disk write requires **macOS 26+** AND Apple Developer provisioning profile (`com.apple.developer.fskit.fsmodule`). Ad-hoc builds can't load the module. | **Primary (Tier 1)** |
| **macFUSE 5.3+ (FSKit Backend)** | **No** on macOS 15.4+/26+ (legacy kext fallback older OS) | No on FSKit backend; Yes on legacy kext | Third-party install required (`brew install --cask macfuse`). Mature compatibility with `ntfs-3g`. | **Optional Fallback (Tier 2)** |
| **OpenMacFUSE (MIT)** | **No** | **No** | Open-source user-space FUSE 2.x layer (from NTFSTool ecosystem). Good bridge for `ntfs-3g`-class engines. | **Evaluated Option (Tier 2)** |
| **FUSE-T (NFSv4 Local Server)** | No | No | **NOT recommended as default:** Multiple 2024–2026 user reports of data corruption, 0-byte overwrites, freezes, and macOS metadata breakage under heavy I/O. | **Excluded by Default** |
| **Direct Copy-Off → exFAT/APFS** | No | No | Requires temporary free space equal to used data; permanently eliminates driver dependency across **Mac, Windows, AND iPhone**! | **Universal Wizard (Tier 3)** |
| **Commercial (Paragon/Tuxera/iBoysoft)** | Legacy kext or FSKit | Varies | Paid proprietary drivers. If user already owns one, McFiles respects it seamlessly and displays its RW mount badge! | **Coexist Gracefully** |

### NTFS FSKit Module Design (`Extensions/McFilesNTFSFS/`)
- Runs as a sandboxed `.appex` extension inside `McFiles.app/Contents/Extensions/`.
- **Guided Onboarding:** If the user plugs in a clean NTFS drive on macOS 26+ with the module disabled, McFiles shows a 2-line banner opening directly to:
  *System Settings → General → Login Items & Extensions → File System Extensions*.
  McFiles auto-detects when the toggle turns ON and offers a 1-click remount.
- **Metadata Hygiene:** Maps macOS extended attributes (`xattr`) to **NTFS Alternate Data Streams** instead of creating `._*` sidecar files.
- **Windows Name Safety:** Optional `windows_names` mount flag prevents saving filenames containing `: * ? " < > | \` or reserved device names (`CON`, `PRN`, `AUX`, `NUL`, `COM1–9`).
- **Case Sensitivity:** Case-sensitive POSIX view option (off by default to match Windows expectations).
- **Licensing Boundary:** Keep core `McFiles` **MIT**. Do **not** statically link GPL-2.0-only code into an MIT/Apache-2.0 binary. Any `ntfs-3g` helper (GPL-2.0-or-later) runs as an **isolated external executable/package** with SPDX SBOM tracking. Alternatively, integrate a clean MIT-licensed user-space NTFS engine (studying `ntfstool/ntfstool`'s MIT architecture without cloning its Mac App Store identity).

---

## 3. Why External SSDs Are Unreadable on Mac — Complete Diagnostic Matrix

Unlike HDDs that are usually just NTFS read-only, an external **SSD** often appears **completely unreadable** or fails to mount altogether. McFiles **Drive Doctor** checks **every single cause below in strict read-only mode** — never flashing macOS's destructive *"Initialize / Erase"* dialog!

| # | Root Cause | Symptoms | How Drive Doctor Detects It (Read-Only) | Safe Remediation Offered |
| :-: | :--- | :--- | :--- | :--- |
| **1** | **`exFAT` Dirty Bit / Improper Ejection** *(Extremely common!)* | Drive spins/lights up, shows in Disk Utility greyed out, refuses to mount or hangs. | `diskutil info -plist` shows `exFAT` + unmounted; dry-run `fsck_exfat -n /dev/diskXsY` reports dirty bitmap / allocation errors. | **(a)** Try *Non-Destructive Dry Run* report first; **(b)** Offer guided `fsck_exfat -y` repair (with admin prompt & warning); **(c)** Suggest plugging into Windows to run `chkdsk /f` if Mac repair flags complex errors. |
| **2** | **NTFS Hibernated / Dirty** | Drive mounts RO or won't mount cleanly on FSKit/macFUSE. | Read NTFS boot sector/metadata state flags (read-only) + `diskutil info`. | Mount Read-Only for immediate rescue copy-off; show 3-step Windows fix (disable Fast Startup / full shutdown / `chkdsk /f`). |
| **3** | **Unsupported Linux / Server FS (`ext4`, `Btrfs`, `XFS`, `ZFS`, `ReFS`)** | macOS pops *"The disk you attached was not readable by this computer."* | Read-only **magic byte probe** on partition offset: `ext4` (`0xEF53` at offset `1080`), `Btrfs` (`_BHRfS_M` at `65600`), `XFS` (`XFSB` at `0`), `ReFS` (`ReFS` at `3`), `APFS` (`NXSB`), `NTFS` (`NTFS    `), `exFAT` (`EXFAT   `). | Identify exact filesystem clearly! Warn **DO NOT CLICK INITIALIZE**. Show read-only options (e.g., Linux VM/container/open-source reader notes, or backup + reformat to `exFAT`). |
| **4** | **BitLocker / LUKS Encryption** | Mac says unreadable; Windows opens it normally with password. | Magic bytes: BitLocker (`-FVE-FS-` OEM ID at boot sector), LUKS (`LUKS\xBA\xBE`). | Explain clearly that the SSD is **encrypted** (NOT broken!). Warn **DO NOT ERASE**. Guide user to decrypt or unlock on Windows/Linux (future `P2` plugin slot for open-source read-only BitLocker/dislocker integration). |
| **5** | **Damaged Partition Table (GPT/MBR) or "RAW" Volume** | Disk Utility shows disk size, no usable volume or `Uninitialized`. | `diskutil list -plist` + read-only GPT signature (`EFI PART` at LBA 1) & backup GPT check + MBR `0x55AA`. | Giant red warning: **DO NOT INITIALIZE/ERASE**. Provide safe **read-only clone command** (`dd` / `ddrescue` to image file on healthy drive) so user can recover files before reformatting. |
| **6** | **Cable / Port / Power / NVMe Bridge Fault** | Drive disconnects randomly, mounts slow (USB 2.0 480 Mbps), or doesn't appear at all. | `IOKit` / `system_profiler SPUSBDataType` / `SPNVMeDataType`: detect USB speed downgrade (480 Mbps vs 5/10/40 Gbps), missing device on bus, enclosure VID/PID, sudden disconnect logs. | Actionable hardware checklist: swap **charge-only USB-C cable** for 10 Gbps+ data cable, plug directly into Mac port (bypass unpowered hub), check iPhone external power requirement, try alternate enclosure. |
| **7** | **macOS Permissions / Ownership Lock** | Drive mounts fine, folders show red minus icon or "No permission to save". | Check `Ignore ownership on this volume` flag (`diskutil info`), POSIX UID/GID mismatch, TCC Removable Volumes & Full Disk Access status. | One-click toggle to guide enabling *"Ignore ownership on this volume"* + deep link to *System Settings → Privacy & Security → Files & Folders / Full Disk Access*. |
| **8** | **APFS / HFS+ Structural Corruption** | SSD formatted on Mac suddenly stops mounting. | `diskutil verifyVolume` (read-only First Aid check). | Guided First Aid (`repairVolume`) with backup-first warning. |
| **9** | **Hardware Failure (Bad NAND / Failing Bridge)** | Very slow I/O timeouts, `I/O Error` (`EIO`), SMART critical warnings. | `IOKit` / `smartctl` (if installed) SMART health check + kernel error count. | **Stop writes immediately!** Do NOT run `chkdsk`/repair on failing flash/HDD. Direct user to copy most critical files off first or consult data recovery. |

---

## 4. Recommended Drive Format Advisor (Built into McFiles)

McFiles includes a simple interactive **Format Advisor** whenever a user prepares a *new* or *backed-up* external drive:

| Use Case | Recommended Format | Works on macOS | Works on Windows | Works on iPhone / iPad | Notes |
| :--- | :--- | :-: | :-: | :-: | :--- |
| **Mac + Windows + iPhone/iPad (Best Universal!)** | **`exFAT`** (128 KB–1 MB allocation unit for SSDs) | **RW** | **RW** | **RW** | Always **Safely Eject** to prevent dirty bit! No journaling. |
| **Mac + iPhone/iPad Only** | **`APFS`** (Encrypted option available) | **RW (Fastest)** | No | **RW** | Snapshots, clones, crash-safe journaling, optimized for SSDs. |
| **Windows Primary + Occasional Mac** | **`NTFS`** | **RW via McFiles FSKit** (macOS 26+) | **RW (Best)** | **Via McFiles Mac Companion** | Disable Windows Fast Startup for smooth cross-OS use. |
| **Old TVs / Car Stereos / Small USB (< 32 GB)** | **`FAT32`** | RW | RW | RW | **Max single file size = 4 GB** (McFiles warns before copying > 4 GB!). |

---

## 5. iPhone / iPad External Storage Reality & Mac Companion Bridge

### Why iOS Cannot Natively Write NTFS
- iOS/iPadOS does **not** ship Apple's `FSKit` framework for third-party physical-disk drivers and restricts sandboxed apps from raw block-device access (`/dev/disk*`).
- Official native R/W formats on iOS/iPadOS: **`APFS`**, **`HFS+`**, **`exFAT`**, **`FAT32`**.
- **NTFS** on iOS is **not writable** (and frequently unsupported/unreadable depending on iOS version and drive state).
- **Power Constraint:** Many spinning HDDs and high-draw NVMe SSDs exceed an iPhone's USB port power limit (especially Lightning/early adapters) and require a **powered USB-C hub**.

### McFiles' Practical Solution: Zero-Config **Mac Companion Bridge**
Instead of making impossible promises about bypassing the iOS sandbox, McFiles delivers a **seamless real-world bridge**:
1. Plug your **NTFS HDD** or **ext4 SSD** into your Mac (McFiles mounts/reads it directly).
2. Enable **Share to My Devices** inside McFiles on macOS (local LAN / USB-tethered network only — zero cloud!).
3. Open **McFiles on iPhone/iPad** → *Network & Companion* automatically discovers your Mac via Bonjour (`_mcfiles._tcp`).
4. Scan the one-time QR pairing code (establishes pinned TLS + Keychain token).
5. Browse, stream videos, preview PDFs, and **copy/save files both ways** directly between your iPhone and your Mac's NTFS HDD!

---

## 6. Magic-Byte Signature Reference (Implemented in `DriveSignatureProbe.swift`)

| Filesystem | Probe Offset (bytes) | Magic Bytes / Check | Notes |
| :--- | :-: | :--- | :--- |
| `NTFS` | `3` (boot sector) | `4E 54 46 53 20 20 20 20` (`"NTFS    "`) | Also check `VolumeName`/dirty flags when accessible |
| `exFAT` | `3` (boot sector) | `45 58 46 41 54 20 20 20` (`"EXFAT   "`) | Distinguish from FAT32 cleanly |
| `BitLocker` | `3` (boot sector) | `2D 46 56 45 2D 46 53 2D` (`"-FVE-FS-"`) | Windows full-disk encryption |
| `FAT32` | `82` (boot sector) | `46 41 54 33 32 20 20 20` (`"FAT32   "`) | Check 4 GB file limit warnings |
| `APFS` | `32` (container superblock) | `4E 58 53 42` (`"NXSB"`) | Apple File System |
| `HFS+` | `1024` | `48 2B` (`"H+"`) or `48 58` (`"HX"` HFSX) | Mac OS Extended |
| `ext2/3/4` | `1080` (`0x438`) | `53 EF` (little-endian `0xEF53`) | Linux standard SSD format |
| `Btrfs` | `65600` (`0x10040`) | `5F 42 48 52 66 53 5F 4D` (`"_BHRfS_M"`) | Linux CoW filesystem |
| `XFS` | `0` | `58 46 53 42` (`"XFSB"`) | Linux high-perf FS |
| `LUKS` | `0` | `4C 55 4B 53 BA BE` | Linux disk encryption |
| `ReFS` | `3` | `52 65 46 53` (`"ReFS"`) | Windows Resilient File System |
| `GPT` | `512` (LBA 1) | `45 46 49 20 50 41 52 54` (`"EFI PART"`) | Valid GUID Partition Table check |

> **Safety Rule:** Every probe opens the device strictly `O_RDONLY`, reads at most 128 KB, never seeks past known header bounds, and degrades gracefully if sandbox/TCC denies raw block access (falling back to `diskutil info -plist`).
