# McFiles / McManager — Error Catalog & Recovery Guide

> **Last Updated:** 2026-12-31 (IST)  
> **Purpose:** Single registry of every known error code, symptom, detection signal, plain-English user message, and safe recovery step across McFiles.

---

## 1. Storage, NTFS & Unreadable SSD Errors

| Code | Subsystem | Symptom / Cause | Detection Signal | User-Facing Message | Safe Recovery Action |
| :--- | :--- | :--- | :--- | :--- | :--- |
| `ERR-NTFS-001` | NTFS | Drive is healthy but mounted Read-Only by macOS | `filesystemType == .ntfs && mountAccess == .readOnlyNativeNTFS` | "NTFS drive is Read-Only on macOS." | Install free FSKit driver (NTFSTool), use `DirectNTFSProvider`, or run Copy-Off & Convert to `exFAT`. |
| `ERR-NTFS-002` | NTFS | Windows Fast Startup / hibernation flag set | NTFS state flag / `mountAccess == .readOnlyHibernated` | "Windows did not close this NTFS drive cleanly — kept Read-Only to protect your files." | Browse/copy files RO now; on Windows run `powercfg /h off` or full shutdown (Shift + Shut Down). |
| `ERR-NTFS-003` | NTFS | Unsafe unplug left `$LogFile` dirty | `mountAccess == .readOnlyDirty` | "NTFS drive is marked dirty and needs checking on Windows." | Copy critical files RO first; run `chkdsk /f` on Windows. |
| `ERR-NTFS-004` | NTFS | Hardware write-protect switch ON | `mountAccess == .readOnlyWriteProtected` | "Hardware write-protect switch is active." | Flip physical lock switch on SD card / enclosure. |
| `ERR-SSD-001` | SSD | `exFAT` dirty bit after improper eject | `exFAT` unmounted; `fsck_exfat -n` reports dirty bitmap | "exFAT SSD needs a safe check before mounting. Do NOT erase it!" | Run read-only `fsck_exfat -n` first; approve repair only after review, or run `chkdsk /f` on Windows. |
| `ERR-SSD-002` | SSD | Unsupported Linux/Windows FS (`ext4`, `Btrfs`, `XFS`, `ReFS`) | Magic-byte signature probe (`0xEF53`, `_BHRfS_M`, `XFSB`, `ReFS`) | "Unsupported filesystem detected — Do NOT click Initialize/Erase!" | Keep intact; read via Linux VM/container or backup + format `exFAT`. |
| `ERR-SSD-003` | SSD | Encrypted drive (`BitLocker` / `LUKS`) | Magic bytes `-FVE-FS-` or `LUKS\xBA\xBE` | "This SSD is encrypted — it is NOT broken. Do NOT erase!" | Unlock on Windows/Linux with recovery key. |
| `ERR-SSD-004` | SSD | Charge-only / degraded USB-C cable or unpowered hub | USB link at 480 Mbps on SSD or bus dropout | "Slow/unstable USB connection detected." | Swap for 10 Gbps+ data cable, plug directly into Mac port, or use powered hub (especially on iPhone). |
| `ERR-SSD-005` | SSD | Unrecognized / corrupt GPT or MBR header | Missing `EFI PART` at LBA 1 & unknown FS | "Drive could not be read safely — Do NOT initialize!" | Clone disk image read-only (`dd`/`ddrescue`) before attempting recovery. |
| `ERR-SSD-006` | SSD | macOS permissions / ownership lock | `ignoreOwnershipEnabled == false` or TCC denial | "Volume permissions block editing." | Guide user to enable *Ignore ownership on this volume* or grant *Removable Volumes* / *Full Disk Access*. |

---

## 2. File Operations & Transfer Engine Errors

| Code | Subsystem | Symptom / Cause | Prevention / Recovery |
| :--- | :--- | :--- | :--- |
| `ERR-XFER-001` | Transfers | Insufficient free space on destination | Pre-flight check blocks start and displays exact GB deficit. |
| `ERR-XFER-002` | Transfers | File > 4 GiB copied to `FAT32` | Pre-flight check blocks start and suggests `exFAT` conversion or split archive. |
| `ERR-XFER-003` | Transfers | Illegal Windows chars (`< > : " / \ | ? *`) or reserved names (`CON`, `NUL`, etc.) | `WindowsFilenameSanitizer` flags files and offers auto-sanitize (`_`), rename, or skip. |
| `ERR-XFER-004` | Transfers | Drive unplugged mid-copy/move | Pause job cleanly, remove/flag `.mcfiles-partial`, **never delete source on Move**, offer Retry on reconnect. |
| `ERR-XFER-005` | Transfers | Checksum mismatch after cross-volume copy | Abort source deletion! Retain both files and alert user with expected vs actual hash. |
| `ERR-XFER-006` | Transfers | Zip-slip path traversal (`../../`) inside archive | `ArchiveService` rejects malicious entries before writing any byte. |

---

## 3. Android MTP / ADB Errors

| Code | Subsystem | Symptom / Cause | User-Facing Recovery |
| :--- | :--- | :--- | :--- |
| `ERR-MTP-001` | MTP | `ptpcamerad` / Photos / Image Capture / Preview / Dropbox holding USB | **MTP Conflict Doctor** lists exact process name + opt-in quit/retry guidance. |
| `ERR-MTP-002` | MTP | Phone screen locked or USB mode stuck on "Charging only" | Prompt: *"Unlock phone → swipe down → tap USB notification → File Transfer (MTP)."* |
| `ERR-MTP-003` | MTP | Charge-only cable (no USB data lines) | Prompt user to swap for known data-capable cable. |
| `ERR-MTP-004` | MTP | Optional helper (`go-mtpx` / `adb`) not installed | Show exact one-line \$0 install instruction without crashing. |
| `ERR-MTP-005` | MTP | Phone slept mid-transfer | Auto-retry with backoff; suggest ADB mode for huge transfers. |

---

## 4. Companion PWA, Remote & Build/CI Errors

| Code | Subsystem | Symptom / Cause | Recovery |
| :--- | :--- | :--- | :--- |
| `ERR-PWA-001` | Remote/PWA | Invalid/expired pairing token | Constant-time rejection (HTTP `401`); re-scan QR on Mac. |
| `ERR-PWA-002` | Remote/PWA | Path traversal attempt (`../`, `%2e%2e`, null byte) | Blocked by `CompanionPathJail` (HTTP `403`). |
| `ERR-CI-001` | GitHub/CI | HTTP 403 `Write access to repository not granted` | Attach repo to Antigravity Project + verify GitHub App `Contents: Read & write` (see `RCA-001`). |
| `ERR-CI-002` | Build | Missing `com.apple.developer.fskit.fsmodule` on ad-hoc build | Expected under \$0 strategy; main app builds cleanly without FSKit target embedded (`ADR-010`). |
| `ERR-CI-003` | GitHub/CI | `macos-15` runner queued & cancelled before start | Free-tier macOS runner congestion (`RCA-006`); retry `workflow_dispatch` off-peak or run `./scripts/build-macos-adhoc.sh` on Mac. |
