// SPDX-License-Identifier: MIT
import Foundation
import McFilesCore

/// Health severity surfaced by Drive Doctor banners and status pills.
public enum DiagnosticSeverity: String, Sendable, Codable, Equatable {
    case healthy
    case warning
    case critical
    case unsupported
}

/// Safe remediation actions presented as plain-English cards in Drive Doctor.
public enum DiagnosticActionKind: String, Sendable, Codable, Equatable {
    case enableFSKitNTFSExtension
    case mountReadOnlyAndRescue
    case runExFATDryRunCheck
    case runExFATRepairWithAuth
    case openCopyOffConvertWizard
    case showWindowsFastStartupGuide
    case showHardwareCableChecklist
    case showPermissionSettingsGuide
    case cloneDiskBeforeRecovery
    case explainEncryptedVolume
    case explainUnsupportedLinuxFS
}

/// Individual actionable suggestion shown to the user.
public struct DiagnosticAction: Identifiable, Sendable, Codable, Equatable {
    public let id: String
    public let title: String
    public let detail: String
    public let kind: DiagnosticActionKind
    public let isDestructive: Bool

    public init(
        id: String,
        title: String,
        detail: String,
        kind: DiagnosticActionKind,
        isDestructive: Bool = false
    ) {
        self.id = id
        self.title = title
        self.detail = detail
        self.kind = kind
        self.isDestructive = isDestructive
    }
}

/// Full non-destructive diagnostic summary for a single storage volume.
public struct DiagnosticReport: Identifiable, Sendable, Codable, Equatable {
    public let id: UUID
    public let volume: VolumeInfo
    public let timestamp: Date
    public let severity: DiagnosticSeverity
    public let headline: String
    public let explanation: String
    public let doNotInitializeWarning: Bool
    public let safeToMountReadOnly: Bool
    public let recommendedActions: [DiagnosticAction]

    public init(
        id: UUID = UUID(),
        volume: VolumeInfo,
        timestamp: Date = Date(),
        severity: DiagnosticSeverity,
        headline: String,
        explanation: String,
        doNotInitializeWarning: Bool = false,
        safeToMountReadOnly: Bool = false,
        recommendedActions: [DiagnosticAction]
    ) {
        self.id = id
        self.volume = volume
        self.timestamp = timestamp
        self.severity = severity
        self.headline = headline
        self.explanation = explanation
        self.doNotInitializeWarning = doNotInitializeWarning
        self.safeToMountReadOnly = safeToMountReadOnly
        self.recommendedActions = recommendedActions
    }
}
