// SPDX-License-Identifier: MIT
import Foundation
import McFilesCore

/// Pure rule engine converting volume state + read-only probe facts into plain-English guidance.
public enum DiagnosticRuleEvaluator {
    public static func evaluate(volume: VolumeInfo) -> DiagnosticReport {
        switch (volume.filesystemType, volume.mountAccess) {
        case (_, .readWrite):
            return DiagnosticReport(
                volume: volume,
                severity: .healthy,
                headline: "\(volume.name) is ready",
                explanation: "Mounted read-write as \(volume.filesystemType.rawValue).",
                recommendedActions: []
            )

        case (.ntfs, .readOnlyNativeNTFS):
            return DiagnosticReport(
                volume: volume,
                severity: .warning,
                headline: "NTFS drive is Read-Only on macOS",
                explanation: """
                macOS can read NTFS drives natively but refuses to write to them. Enable the \
                McFiles FSKit NTFS extension (macOS 26+, no kernel extension) or copy off and \
                convert the drive to exFAT for native Mac, Windows, and iPhone editing.
                """,
                safeToMountReadOnly: true,
                recommendedActions: [
                    DiagnosticAction(
                        id: "enable-fskit",
                        title: "Enable NTFS Write Extension (FSKit)",
                        detail: "Sandboxed user-space driver — no reboot or reduced security required.",
                        kind: .enableFSKitNTFSExtension
                    ),
                    DiagnosticAction(
                        id: "convert-exfat",
                        title: "Copy-Off & Convert to exFAT",
                        detail: "Safely backs up files, verifies checksums, and formats for Mac + Windows + iPhone.",
                        kind: .openCopyOffConvertWizard,
                        isDestructive: true
                    )
                ]
            )

        case (.ntfs, .readOnlyHibernated), (.ntfs, .readOnlyDirty):
            return DiagnosticReport(
                volume: volume,
                severity: .warning,
                headline: "Windows did not close this NTFS drive cleanly",
                explanation: """
                Windows Fast Startup, hibernation, or an unsafe unplug left a dirty flag on this drive. \
                McFiles keeps it Read-Only to protect your files from corruption.
                """,
                safeToMountReadOnly: true,
                recommendedActions: [
                    DiagnosticAction(
                        id: "rescue-ro",
                        title: "Browse & Copy Files Read-Only",
                        detail: "Safely copy anything you need right now without modifying the drive.",
                        kind: .mountReadOnlyAndRescue
                    ),
                    DiagnosticAction(
                        id: "win-fix",
                        title: "How to Fix on Windows (3 Steps)",
                        detail: "Disable Fast Startup (powercfg /h off), run chkdsk /f, and eject safely.",
                        kind: .showWindowsFastStartupGuide
                    )
                ]
            )

        case (.exFAT, .unmounted), (.exFAT, .readOnlyDirty):
            return DiagnosticReport(
                volume: volume,
                severity: .critical,
                headline: "exFAT SSD needs a safe check before mounting",
                explanation: """
                This SSD appears to have an exFAT dirty bit (common when unplugged without ejecting \
                between Mac and Windows). Do NOT erase it — run a read-only check first.
                """,
                doNotInitializeWarning: true,
                safeToMountReadOnly: false,
                recommendedActions: [
                    DiagnosticAction(
                        id: "exfat-dry",
                        title: "Run Safe Read-Only Check (fsck_exfat -n)",
                        detail: "Inspects allocation tables without writing a single byte.",
                        kind: .runExFATDryRunCheck
                    ),
                    DiagnosticAction(
                        id: "exfat-repair",
                        title: "Repair exFAT Volume",
                        detail: "Clears the dirty bit after reviewing the dry-run report.",
                        kind: .runExFATRepairWithAuth,
                        isDestructive: true
                    )
                ]
            )

        case (.bitLocker, _), (.luks, _):
            return DiagnosticReport(
                volume: volume,
                severity: .unsupported,
                headline: "This SSD is encrypted (\(volume.filesystemType.rawValue))",
                explanation: """
                Your drive is NOT broken — it is encrypted with \(volume.filesystemType.rawValue). \
                macOS cannot unlock it natively. Do NOT click Initialize/Erase!
                """,
                doNotInitializeWarning: true,
                recommendedActions: [
                    DiagnosticAction(
                        id: "explain-enc",
                        title: "Unlock or Decrypt Safely",
                        detail: "Open on Windows/Linux with your recovery key, or copy data to an exFAT/APFS drive.",
                        kind: .explainEncryptedVolume
                    )
                ]
            )

        case (.ext4, _), (.btrfs, _), (.xfs, _), (.refs, _):
            return DiagnosticReport(
                volume: volume,
                severity: .unsupported,
                headline: "Unsupported filesystem detected (\(volume.filesystemType.rawValue))",
                explanation: """
                macOS does not natively mount \(volume.filesystemType.rawValue) volumes, which is why \
                Finder says the disk is unreadable. Do NOT click Initialize/Erase!
                """,
                doNotInitializeWarning: true,
                recommendedActions: [
                    DiagnosticAction(
                        id: "explain-fs",
                        title: "View Read Options for \(volume.filesystemType.rawValue)",
                        detail: "Keep your data intact and learn how to read or transfer it safely.",
                        kind: .explainUnsupportedLinuxFS
                    )
                ]
            )

        case (_, .readOnlyPermissions):
            return DiagnosticReport(
                volume: volume,
                severity: .warning,
                headline: "Volume permissions block editing",
                explanation: """
                macOS mounted the drive, but ownership settings or privacy permissions are blocking writes.
                """,
                safeToMountReadOnly: true,
                recommendedActions: [
                    DiagnosticAction(
                        id: "perm-fix",
                        title: "Open Permissions & Ownership Guide",
                        detail: "Enable 'Ignore ownership on this volume' or grant Removable Volumes access.",
                        kind: .showPermissionSettingsGuide
                    )
                ]
            )

        case (_, .readOnlyWriteProtected):
            return DiagnosticReport(
                volume: volume,
                severity: .warning,
                headline: "Hardware write-protect switch is active",
                explanation: "Unlock the physical switch on the SD card/enclosure to allow editing.",
                safeToMountReadOnly: true,
                recommendedActions: []
            )

        default:
            return DiagnosticReport(
                volume: volume,
                severity: .critical,
                headline: "Drive could not be read safely",
                explanation: """
                The partition header could not be recognized. Do NOT click macOS's Initialize/Erase \
                button if the drive contains important files.
                """,
                doNotInitializeWarning: true,
                recommendedActions: [
                    DiagnosticAction(
                        id: "hw-check",
                        title: "Check USB-C Cable, Port & Power",
                        detail: "Charge-only cables and unpowered hubs are a top cause of unreadable SSDs.",
                        kind: .showHardwareCableChecklist
                    ),
                    DiagnosticAction(
                        id: "clone-first",
                        title: "Clone Drive Before Attempting Recovery",
                        detail: "Creates a safe disk image copy so original data stays untouched.",
                        kind: .cloneDiskBeforeRecovery
                    )
                ]
            )
        }
    }
}
