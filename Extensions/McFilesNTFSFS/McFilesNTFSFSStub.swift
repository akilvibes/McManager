// SPDX-License-Identifier: MIT
#if os(macOS)
import Foundation

/// Safety verdict computed before mounting an NTFS volume via the FSKit extension.
/// Mirrors the invariant documented in `docs/FILESYSTEM_AND_DRIVE_DOCTOR.md`:
/// never mount read-write if hibernation, Fast Startup, or a dirty `$LogFile` is detected.
enum NTFSMountSafetyDecision: String, Sendable, Equatable {
    case readWriteSafe
    case readOnlyHibernated
    case readOnlyDirtyLogFile
    case readOnlyHardwareWriteProtected
    case readOnlyUnsupportedHeader
}

/// Pure, read-only preflight probe checking NTFS volume flags before deciding mount mode.
enum NTFSVolumeSafetyProbe {
    /// NTFS volume flag `VOLUME_IS_DIRTY` (0x0001) stored inside `$Volume` attribute metadata.
    static let volumeIsDirtyFlag: UInt16 = 0x0001
    static let ntfsOEMIdentifier = Array("NTFS    ".utf8)

    static func evaluate(
        bootSector: Data,
        volumeFlags: UInt16,
        hiberfilePresent: Bool,
        hardwareWriteProtected: Bool
    ) -> NTFSMountSafetyDecision {
        guard bootSector.count >= 11,
              bootSector[3..<11].elementsEqual(ntfsOEMIdentifier) else {
            return .readOnlyUnsupportedHeader
        }
        if hardwareWriteProtected {
            return .readOnlyHardwareWriteProtected
        }
        if hiberfilePresent {
            return .readOnlyHibernated
        }
        if (volumeFlags & volumeIsDirtyFlag) != 0 {
            return .readOnlyDirtyLogFile
        }
        return .readWriteSafe
    }
}

#if canImport(FSKit)
import FSKit

/// Blueprint stub for McFiles' sandboxed user-space NTFS FSKit extension (`io.mcfiles.app.ntfsfs`).
///
/// Requires:
/// - macOS 26+ & Xcode 26+ (FSKit SDK)
/// - Apple Developer provisioning profile granting `com.apple.developer.fskit.fsmodule`
///
/// Mount Lifecycle Invariants:
/// 1. `probeResource`: verify `"NTFS    "` OEM signature at boot sector offset 3 (read-only).
/// 2. `loadResource`: inspect `$Volume` dirty flag, `hiberfil.sys`, and hardware write-protect state.
/// 3. Delegate to `NTFSVolumeSafetyProbe.evaluate(...)`; force Read-Only mount on any non-safe decision.
/// 4. Map macOS extended attributes (`xattr`) to NTFS Alternate Data Streams (`zone:stream`) rather
///    than emitting `._*` sidecar files on Windows drives.
@available(macOS 26.0, *)
struct McFilesNTFSFSBlueprint {
    static let moduleIdentifier = "io.mcfiles.app.ntfsfs"
    static let filesystemShortName = "ntfs"

    /// Evaluates whether the volume may safely accept writes under the FSKit driver.
    static func safetyDecision(
        bootSector: Data,
        volumeFlags: UInt16,
        hiberfilePresent: Bool,
        hardwareWriteProtected: Bool
    ) -> NTFSMountSafetyDecision {
        NTFSVolumeSafetyProbe.evaluate(
            bootSector: bootSector,
            volumeFlags: volumeFlags,
            hiberfilePresent: hiberfilePresent,
            hardwareWriteProtected: hardwareWriteProtected
        )
    }
}
#endif
#endif
