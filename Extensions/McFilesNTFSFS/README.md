# McFilesNTFSFS — FSKit User-Space NTFS Extension Blueprint

This target implements Tier 1 NTFS Read-Write support on **macOS 26+** using Apple's **FSKit** framework (no kernel extension, no SIP weakening, no admin password required after user toggle).

## Prerequisites to Run Live Driver
1. macOS 26+ & Xcode 26+ (FSKit SDK).
2. Apple Developer account with two App IDs:
   - `io.mcfiles.app` (main app)
   - `io.mcfiles.app.ntfsfs` (FSKit Module capability enabled)
3. Provisioning profile granting `com.apple.developer.fskit.fsmodule` (ad-hoc unsigned builds will run the main McFiles UI, but macOS refuses to load unsigned FSKit modules).
4. Optional App Group shared between app and extension for structured dirty/hibernated state reporting.

## Safety Invariants
- Always mount **Read-Only** if Windows Fast Startup / hibernation, `$LogFile` dirty flag, or hardware write-protect is detected.
- Map macOS extended attributes (`xattr`) to **NTFS Alternate Data Streams** instead of creating `._*` sidecar files.
- Respect `windows_names` mount option to protect Windows compatibility.

See [`docs/FILESYSTEM_AND_DRIVE_DOCTOR.md`](../../docs/FILESYSTEM_AND_DRIVE_DOCTOR.md) for the complete 3-tier design.
