// SPDX-License-Identifier: MIT
import Foundation
import McFilesCore

/// Target destination format supported by the safe Copy-Off & Convert Wizard.
public enum ConvertTargetFormat: String, Sendable, Codable, Equatable, CaseIterable {
    case exFAT
    case apfs

    public var filesystemType: FilesystemType {
        switch self {
        case .exFAT: return .exFAT
        case .apfs: return .apfs
        }
    }

    public var displayName: String {
        switch self {
        case .exFAT: return "exFAT (Mac + Windows + iPhone/iPad)"
        case .apfs: return "APFS (Mac + iPhone/iPad Only)"
        }
    }

    public var diskUtilFormatIdentifier: String {
        switch self {
        case .exFAT: return "ExFAT"
        case .apfs: return "APFS"
        }
    }

    /// Plain-English allocation unit (cluster size) guidance based on volume capacity.
    public func recommendedClusterSizeGuidance(forTotalBytes totalBytes: Int64) -> String {
        switch self {
        case .apfs:
            return "Managed automatically by APFS (4 KB container block size with snapshots & fast clones)."
        case .exFAT:
            let gib: Int64 = 1_073_741_824
            if totalBytes < 32 * gib {
                return "32 KB allocation unit (good balance for USB sticks under 32 GB)."
            } else if totalBytes < 256 * gib {
                return "128 KB allocation unit (recommended default for SD cards and smaller SSDs)."
            } else if totalBytes < 2_048 * gib {
                return "128 KB – 256 KB allocation unit (ideal throughput for 256 GB – 2 TB external SSDs)."
            } else {
                return "512 KB – 1 MB allocation unit (best sequential speed for large 2 TB+ SSDs and video editing)."
            }
        }
    }
}

/// Ordered step kinds in the Copy-Off & Convert safety workflow.
public enum ConvertStepKind: String, Sendable, Codable, Equatable {
    case backup
    case verifySHA256
    case confirmFormat
    case restore
    case verifyRestored
}

/// Individual step displayed by the Copy-Off & Convert Wizard.
public struct ConvertStep: Identifiable, Sendable, Codable, Equatable {
    public let id: String
    public let order: Int
    public let kind: ConvertStepKind
    public let title: String
    public let detail: String
    public let isDestructive: Bool

    public init(
        id: String,
        order: Int,
        kind: ConvertStepKind,
        title: String,
        detail: String,
        isDestructive: Bool = false
    ) {
        self.id = id
        self.order = order
        self.kind = kind
        self.title = title
        self.detail = detail
        self.isDestructive = isDestructive
    }
}

/// Result of checking whether the backup location has enough free space before conversion.
public struct FreeSpaceCheck: Sendable, Codable, Equatable {
    public let requiredBytes: Int64
    public let availableBytes: Int64
    public let hasEnoughSpace: Bool
    public let shortfallBytes: Int64
    public let message: String

    public init(
        requiredBytes: Int64,
        availableBytes: Int64,
        hasEnoughSpace: Bool,
        shortfallBytes: Int64,
        message: String
    ) {
        self.requiredBytes = requiredBytes
        self.availableBytes = availableBytes
        self.hasEnoughSpace = hasEnoughSpace
        self.shortfallBytes = shortfallBytes
        self.message = message
    }
}

/// Complete non-destructive plan for safely backing up, verifying, formatting, and restoring a drive.
public struct ConvertPlan: Sendable, Codable, Equatable {
    public let sourceVolume: VolumeInfo
    public let targetBackupURL: URL
    public let destinationFormat: ConvertTargetFormat
    public let destinationVolumeName: String
    public let clusterSizeGuidance: String
    public let freeSpaceCheck: FreeSpaceCheck
    public let steps: [ConvertStep]

    public var canProceed: Bool {
        freeSpaceCheck.hasEnoughSpace
    }

    public init(
        sourceVolume: VolumeInfo,
        targetBackupURL: URL,
        destinationFormat: ConvertTargetFormat,
        destinationVolumeName: String,
        clusterSizeGuidance: String,
        freeSpaceCheck: FreeSpaceCheck,
        steps: [ConvertStep]
    ) {
        self.sourceVolume = sourceVolume
        self.targetBackupURL = targetBackupURL
        self.destinationFormat = destinationFormat
        self.destinationVolumeName = destinationVolumeName
        self.clusterSizeGuidance = clusterSizeGuidance
        self.freeSpaceCheck = freeSpaceCheck
        self.steps = steps
    }

    /// Strict typed-volume-name confirmation check guarding destructive format actions (ADR-004).
    public static func isConfirmationValid(typed: String, expectedVolumeName: String) -> Bool {
        let normalizedExpected = expectedVolumeName.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !normalizedExpected.isEmpty else { return false }
        let normalizedTyped = typed.trimmingCharacters(in: .whitespacesAndNewlines)
        return normalizedTyped == normalizedExpected
    }

    /// Convenience instance check against `sourceVolume.name`.
    public func isConfirmationValid(typed: String) -> Bool {
        Self.isConfirmationValid(typed: typed, expectedVolumeName: sourceVolume.name)
    }
}

/// Builds verified Copy-Off & Convert plans without ever formatting a drive directly.
public enum CopyOffConvertPlanner {
    public static func makePlan(
        sourceVolume: VolumeInfo,
        targetBackupURL: URL,
        destinationFormat: ConvertTargetFormat,
        backupDestinationFreeBytes: Int64,
        destinationVolumeName: String? = nil,
        safetyMarginPercent: Double = 0.05
    ) -> ConvertPlan {
        let usedBytes = sourceVolume.usedBytes
        let clampedMargin = max(0.0, safetyMarginPercent)
        let marginBytes = Int64((Double(usedBytes) * clampedMargin).rounded(.up))
        let requiredBytes = usedBytes + marginBytes
        let availableBytes = max(0, backupDestinationFreeBytes)
        let hasEnough = availableBytes >= requiredBytes
        let shortfall = hasEnough ? 0 : (requiredBytes - availableBytes)

        let spaceMessage: String
        if hasEnough {
            spaceMessage = "Backup destination has enough free space (\(availableBytes) bytes available for \(requiredBytes) bytes required including safety margin)."
        } else {
            spaceMessage = "Backup destination needs \(shortfall) more bytes before safely copying off \(sourceVolume.name)."
        }

        let freeSpaceCheck = FreeSpaceCheck(
            requiredBytes: requiredBytes,
            availableBytes: availableBytes,
            hasEnoughSpace: hasEnough,
            shortfallBytes: shortfall,
            message: spaceMessage
        )

        let finalName = destinationVolumeName?.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty == false
            ? destinationVolumeName!.trimmingCharacters(in: .whitespacesAndNewlines)
            : sourceVolume.name

        let clusterGuidance = destinationFormat.recommendedClusterSizeGuidance(
            forTotalBytes: max(sourceVolume.totalBytes, usedBytes)
        )

        let steps = [
            ConvertStep(
                id: "backup",
                order: 1,
                kind: .backup,
                title: "Backup",
                detail: "Copy all files from \(sourceVolume.name) to \(targetBackupURL.path) without modifying the source drive."
            ),
            ConvertStep(
                id: "verify-sha256",
                order: 2,
                kind: .verifySHA256,
                title: "Verify SHA-256",
                detail: "Generate and compare SHA-256 checksums for every backed-up file before allowing format."
            ),
            ConvertStep(
                id: "confirm-format",
                order: 3,
                kind: .confirmFormat,
                title: "Confirm Format",
                detail: "Type '\(sourceVolume.name)' to confirm erasing and formatting as \(destinationFormat.diskUtilFormatIdentifier) (\(clusterGuidance)).",
                isDestructive: true
            ),
            ConvertStep(
                id: "restore",
                order: 4,
                kind: .restore,
                title: "Restore",
                detail: "Copy verified files from \(targetBackupURL.path) back onto \(finalName)."
            ),
            ConvertStep(
                id: "verify",
                order: 5,
                kind: .verifyRestored,
                title: "Verify",
                detail: "Confirm restored file counts and SHA-256 checksums match the backup before deleting the temporary copy."
            )
        ]

        return ConvertPlan(
            sourceVolume: sourceVolume,
            targetBackupURL: targetBackupURL,
            destinationFormat: destinationFormat,
            destinationVolumeName: finalName,
            clusterSizeGuidance: clusterGuidance,
            freeSpaceCheck: freeSpaceCheck,
            steps: steps
        )
    }
}

/// Output produced by `FormatAdvisor` describing the best filesystem for a user's devices.
public struct FormatRecommendation: Sendable, Codable, Equatable {
    public let recommendedFormat: FilesystemType
    public let headline: String
    public let reason: String
    public let worksOnMac: String
    public let worksOnWindows: String
    public let worksOnMobile: String
    public let caveats: [String]

    public init(
        recommendedFormat: FilesystemType,
        headline: String,
        reason: String,
        worksOnMac: String,
        worksOnWindows: String,
        worksOnMobile: String,
        caveats: [String] = []
    ) {
        self.recommendedFormat = recommendedFormat
        self.headline = headline
        self.reason = reason
        self.worksOnMac = worksOnMac
        self.worksOnWindows = worksOnWindows
        self.worksOnMobile = worksOnMobile
        self.caveats = caveats
    }
}

/// Plain-English format recommendation engine matching Drive Doctor compatibility guidance.
public enum FormatAdvisor {
    public static func recommend(
        usesMac: Bool,
        usesWindows: Bool,
        usesMobile: Bool,
        maxFileOver4GB: Bool
    ) -> FormatRecommendation {
        var caveats: [String] = []

        if usesMac && usesWindows {
            caveats.append("Always eject safely on both macOS and Windows — exFAT has no journal, so sudden unplugs can set the dirty bit.")
            if !maxFileOver4GB {
                caveats.append("FAT32 also works for older TVs/car stereos under 32 GB, but exFAT is strongly preferred for SSDs and HDDs.")
            }
            return FormatRecommendation(
                recommendedFormat: .exFAT,
                headline: usesMobile
                    ? "Use exFAT for Mac, Windows, and iPhone/iPad"
                    : "Use exFAT for seamless Mac + Windows read/write",
                reason: "exFAT works natively without extra drivers on macOS, Windows, and iPhone/iPad, and supports files larger than 4 GB.",
                worksOnMac: "Read/Write (Native)",
                worksOnWindows: "Read/Write (Native)",
                worksOnMobile: "Read/Write (Native on iOS/iPadOS & Android)",
                caveats: caveats
            )
        }

        if usesMac && !usesWindows {
            return FormatRecommendation(
                recommendedFormat: .apfs,
                headline: usesMobile
                    ? "Use APFS for Mac + iPhone/iPad"
                    : "Use APFS for the fastest, safest Mac drive",
                reason: "APFS provides crash-safe journaling, snapshots, instant cloning, and native SSD optimization across Apple devices.",
                worksOnMac: "Read/Write (Native, Fastest)",
                worksOnWindows: "Not supported natively",
                worksOnMobile: "Read/Write on iPhone/iPad (not Android)",
                caveats: usesMobile ? ["If you also connect to Android phones, choose exFAT instead."] : []
            )
        }

        if usesWindows && !usesMac {
            if usesMobile {
                caveats.append("iPhone/iPad cannot write to NTFS natively — exFAT avoids driver limits across both Windows and mobile.")
                return FormatRecommendation(
                    recommendedFormat: .exFAT,
                    headline: "Use exFAT for Windows + Mobile",
                    reason: "exFAT works natively on Windows, iPhone/iPad, and Android while supporting files over 4 GB.",
                    worksOnMac: "Read/Write (Native)",
                    worksOnWindows: "Read/Write (Native)",
                    worksOnMobile: "Read/Write (Native)",
                    caveats: caveats
                )
            }
            caveats.append("If you later plug into a Mac, McManager can read it safely and offer zero-cost NTFS options or exFAT conversion.")
            return FormatRecommendation(
                recommendedFormat: .ntfs,
                headline: "Use NTFS for Windows-only drives",
                reason: "NTFS offers full Windows journaling, permissions, and large-file support.",
                worksOnMac: "Read-Only natively (RW via McManager NTFS backend)",
                worksOnWindows: "Read/Write (Native, Best)",
                worksOnMobile: "Via McManager Mac Companion",
                caveats: caveats
            )
        }

        if usesMobile {
            caveats.append("For Apple-only phones/tablets and Macs, APFS is also a great crash-safe choice.")
            return FormatRecommendation(
                recommendedFormat: .exFAT,
                headline: "Use exFAT for universal mobile storage",
                reason: "exFAT handles files larger than 4 GB and works natively across iPhone, iPad, and Android.",
                worksOnMac: "Read/Write (Native)",
                worksOnWindows: "Read/Write (Native)",
                worksOnMobile: "Read/Write (Native)",
                caveats: caveats
            )
        }

        return FormatRecommendation(
            recommendedFormat: .exFAT,
            headline: "Use exFAT as the safest universal default",
            reason: "Select which devices you use to tailor this advice. exFAT works across Mac, Windows, and mobile with no 4 GB file limit.",
            worksOnMac: "Read/Write (Native)",
            worksOnWindows: "Read/Write (Native)",
            worksOnMobile: "Read/Write (Native)",
            caveats: ["Always eject safely before unplugging exFAT drives."]
        )
    }
}
