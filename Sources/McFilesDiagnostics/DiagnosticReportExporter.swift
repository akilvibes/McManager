// SPDX-License-Identifier: MIT
import Foundation
import McFilesCore

/// Options controlling anonymization and metadata in exported Drive Doctor reports.
public struct DiagnosticExportOptions: Sendable, Codable, Equatable {
    public let redactSerialNumbers: Bool
    public let redactUserPaths: Bool
    public let appVersion: String
    public let osDescription: String

    public init(
        redactSerialNumbers: Bool = true,
        redactUserPaths: Bool = true,
        appVersion: String = "0.1.0",
        osDescription: String = ProcessInfo.processInfo.operatingSystemVersionString
    ) {
        self.redactSerialNumbers = redactSerialNumbers
        self.redactUserPaths = redactUserPaths
        self.appVersion = appVersion
        self.osDescription = osDescription
    }
}

/// Structured JSON-exportable diagnostic payload safe to attach to GitHub Issues when anonymized.
public struct DiagnosticExportPayload: Sendable, Codable, Equatable {
    public let schemaVersion: Int
    public let generatedAt: Date
    public let appVersion: String
    public let osDescription: String
    public let anonymized: Bool
    public let report: DiagnosticReport
    public let exfatCheck: ExFATCheckResult?
    public let usbLinkHealth: USBLinkHealth?
    public let ntfsDriverStatus: NTFSDriverStatus?

    public init(
        schemaVersion: Int = 1,
        generatedAt: Date = Date(),
        appVersion: String,
        osDescription: String,
        anonymized: Bool,
        report: DiagnosticReport,
        exfatCheck: ExFATCheckResult? = nil,
        usbLinkHealth: USBLinkHealth? = nil,
        ntfsDriverStatus: NTFSDriverStatus? = nil
    ) {
        self.schemaVersion = schemaVersion
        self.generatedAt = generatedAt
        self.appVersion = appVersion
        self.osDescription = osDescription
        self.anonymized = anonymized
        self.report = report
        self.exfatCheck = exfatCheck
        self.usbLinkHealth = usbLinkHealth
        self.ntfsDriverStatus = ntfsDriverStatus
    }
}

/// Exports anonymized Markdown & JSON Drive Doctor reports with serial-number and home-path redaction.
public enum DiagnosticReportExporter {
    public static let redactedSerialPlaceholder = "<redacted-serial>"
    public static let redactedUserPlaceholder = "<redacted>"

    /// Redacts user home paths and serial numbers from arbitrary text.
    public static func redact(
        _ text: String,
        knownSerials: [String] = [],
        redactSerialNumbers: Bool = true,
        redactUserPaths: Bool = true
    ) -> String {
        var result = text

        if redactUserPaths {
            result = replacingRegex(
                pattern: #"/Users/[^/\s"'`,;:)\]]+"#,
                in: result,
                with: "/Users/\(redactedUserPlaceholder)"
            )
            result = replacingRegex(
                pattern: #"/home/[^/\s"'`,;:)\]]+"#,
                in: result,
                with: "/home/\(redactedUserPlaceholder)"
            )
            result = replacingRegex(
                pattern: #"(?i)C:\\Users\\[^\\\s"'`,;:)\]]+"#,
                in: result,
                with: "C:\\\\Users\\\\\(redactedUserPlaceholder)"
            )
        }

        if redactSerialNumbers {
            for serial in knownSerials {
                let trimmed = serial.trimmingCharacters(in: .whitespacesAndNewlines)
                guard trimmed.count >= 4 else { continue }
                result = result.replacingOccurrences(of: trimmed, with: redactedSerialPlaceholder)
            }

            result = replacingRegex(
                pattern: #"(?i)((?:serial(?:[_\s-]?number|num)?|s/n)["']?\s*[:=]\s*["']?)([A-Za-z0-9._-]{4,})(["']?)"#,
                in: result,
                with: "$1\(redactedSerialPlaceholder)$3"
            )
        }

        return result
    }

    /// Produces a sanitized `DiagnosticExportPayload` ready for JSON serialization or Markdown formatting.
    public static func makePayload(
        report: DiagnosticReport,
        exfatCheck: ExFATCheckResult? = nil,
        usbLinkHealth: USBLinkHealth? = nil,
        ntfsDriverStatus: NTFSDriverStatus? = nil,
        options: DiagnosticExportOptions = .init()
    ) -> DiagnosticExportPayload {
        var knownSerials: [String] = []
        if let serial = usbLinkHealth?.device.serialNumber, !serial.isEmpty {
            knownSerials.append(serial)
        }

        func clean(_ value: String) -> String {
            redact(
                value,
                knownSerials: knownSerials,
                redactSerialNumbers: options.redactSerialNumbers,
                redactUserPaths: options.redactUserPaths
            )
        }

        let sanitizedMountURL: URL? = report.volume.mountURL.map { url in
            URL(fileURLWithPath: clean(url.path))
        }
        let sanitizedVolume = VolumeInfo(
            id: clean(report.volume.id),
            name: clean(report.volume.name),
            mountURL: sanitizedMountURL,
            bsdIdentifier: report.volume.bsdIdentifier,
            filesystemType: report.volume.filesystemType,
            mountAccess: report.volume.mountAccess,
            mediaKind: report.volume.mediaKind,
            busDescription: report.volume.busDescription.map(clean),
            totalBytes: report.volume.totalBytes,
            freeBytes: report.volume.freeBytes,
            isEjectable: report.volume.isEjectable,
            ignoreOwnershipEnabled: report.volume.ignoreOwnershipEnabled
        )

        let sanitizedActions = report.recommendedActions.map { action in
            DiagnosticAction(
                id: action.id,
                title: clean(action.title),
                detail: clean(action.detail),
                kind: action.kind,
                isDestructive: action.isDestructive
            )
        }

        let sanitizedReport = DiagnosticReport(
            id: report.id,
            volume: sanitizedVolume,
            timestamp: report.timestamp,
            severity: report.severity,
            headline: clean(report.headline),
            explanation: clean(report.explanation),
            doNotInitializeWarning: report.doNotInitializeWarning,
            safeToMountReadOnly: report.safeToMountReadOnly,
            recommendedActions: sanitizedActions
        )

        let sanitizedExFAT: ExFATCheckResult? = exfatCheck.map { check in
            ExFATCheckResult(
                deviceIdentifier: check.deviceIdentifier,
                status: check.status,
                volumeName: check.volumeName.map(clean),
                exitCode: check.exitCode,
                findings: check.findings.map(clean),
                rawOutput: clean(check.rawOutput),
                wasDryRun: check.wasDryRun,
                summary: clean(check.summary)
            )
        }

        let sanitizedUSB: USBLinkHealth? = usbLinkHealth.map { health in
            let d = health.device
            let sanitizedSerial: String? = {
                guard let serial = d.serialNumber else { return nil }
                return options.redactSerialNumbers ? redactedSerialPlaceholder : serial
            }()
            let sanitizedDevice = USBDeviceSnapshot(
                id: clean(d.id),
                name: clean(d.name),
                vendorID: d.vendorID,
                productID: d.productID,
                manufacturer: d.manufacturer.map(clean),
                serialNumber: sanitizedSerial,
                linkSpeedMbps: d.linkSpeedMbps,
                speedDescription: d.speedDescription,
                busPowerMA: d.busPowerMA,
                busPowerRequiredMA: d.busPowerRequiredMA,
                extraOperatingCurrentMA: d.extraOperatingCurrentMA,
                bsdName: d.bsdName,
                mediaNames: d.mediaNames.map(clean),
                bridgeChipsetHint: d.bridgeChipsetHint,
                isLikelySSDOrNVMeBridge: d.isLikelySSDOrNVMeBridge
            )
            let sanitizedWarnings = health.warnings.map { warning in
                USBLinkWarning(
                    id: clean(warning.id),
                    kind: warning.kind,
                    title: clean(warning.title),
                    detail: clean(warning.detail)
                )
            }
            return USBLinkHealth(
                device: sanitizedDevice,
                speedTier: health.speedTier,
                isDowngradedToUSB2: health.isDowngradedToUSB2,
                hasBusPowerWarning: health.hasBusPowerWarning,
                warnings: sanitizedWarnings,
                summary: clean(health.summary)
            )
        }

        let sanitizedNTFS: NTFSDriverStatus? = ntfsDriverStatus.map { status in
            NTFSDriverStatus(
                ntfs3gPath: status.ntfs3gPath.map(clean),
                ntfsProgsAvailable: status.ntfsProgsAvailable,
                detectedFSKitMountTypes: status.detectedFSKitMountTypes,
                macFUSEInstalled: status.macFUSEInstalled,
                availableBackends: status.availableBackends,
                recommendedBackend: status.recommendedBackend
            )
        }

        return DiagnosticExportPayload(
            appVersion: options.appVersion,
            osDescription: clean(options.osDescription),
            anonymized: options.redactSerialNumbers || options.redactUserPaths,
            report: sanitizedReport,
            exfatCheck: sanitizedExFAT,
            usbLinkHealth: sanitizedUSB,
            ntfsDriverStatus: sanitizedNTFS
        )
    }

    /// Exports a GitHub-Issue-ready anonymized Markdown report.
    public static func exportMarkdown(
        report: DiagnosticReport,
        exfatCheck: ExFATCheckResult? = nil,
        usbLinkHealth: USBLinkHealth? = nil,
        ntfsDriverStatus: NTFSDriverStatus? = nil,
        options: DiagnosticExportOptions = .init()
    ) -> String {
        let payload = makePayload(
            report: report,
            exfatCheck: exfatCheck,
            usbLinkHealth: usbLinkHealth,
            ntfsDriverStatus: ntfsDriverStatus,
            options: options
        )

        var lines: [String] = []
        lines.append("## McManager Drive Doctor Report")
        if payload.anonymized {
            lines.append("> Anonymized report — serial numbers and user home paths have been redacted.")
        }
        lines.append("")
        lines.append("- **App Version:** `\(payload.appVersion)`")
        lines.append("- **OS:** `\(payload.osDescription)`")
        lines.append("- **Severity:** `\(payload.report.severity.rawValue)`")
        lines.append("- **Headline:** \(payload.report.headline)")
        lines.append("")
        lines.append("### Volume Summary")
        lines.append("| Field | Value |")
        lines.append("| :--- | :--- |")
        lines.append("| Name | \(payload.report.volume.name) |")
        lines.append("| Filesystem | `\(payload.report.volume.filesystemType.rawValue)` |")
        lines.append("| Mount Access | `\(payload.report.volume.mountAccess.rawValue)` |")
        lines.append("| Media Kind | `\(payload.report.volume.mediaKind.rawValue)` |")
        if let bus = payload.report.volume.busDescription {
            lines.append("| Bus | \(bus) |")
        }
        if let bsd = payload.report.volume.bsdIdentifier {
            lines.append("| BSD Identifier | `\(bsd)` |")
        }
        if let mountPath = payload.report.volume.mountURL?.path {
            lines.append("| Mount Path | `\(mountPath)` |")
        }
        lines.append("| Total Bytes | `\(payload.report.volume.totalBytes)` |")
        lines.append("| Free Bytes | `\(payload.report.volume.freeBytes)` |")
        lines.append("| Do Not Initialize Warning | `\(payload.report.doNotInitializeWarning)` |")
        lines.append("| Safe to Mount Read-Only | `\(payload.report.safeToMountReadOnly)` |")
        lines.append("")
        lines.append("### Explanation")
        lines.append(payload.report.explanation)

        if !payload.report.recommendedActions.isEmpty {
            lines.append("")
            lines.append("### Recommended Actions")
            for action in payload.report.recommendedActions {
                let tag = action.isDestructive ? " *(confirmation required)*" : ""
                lines.append("- **\(action.title)**\(tag): \(action.detail)")
            }
        }

        if let exfat = payload.exfatCheck {
            lines.append("")
            lines.append("### exFAT Dry-Run Check (`fsck_exfat -n`)")
            lines.append("- **Status:** `\(exfat.status.rawValue)`")
            lines.append("- **Exit Code:** `\(exfat.exitCode)`")
            lines.append("- **Summary:** \(exfat.summary)")
            if !exfat.findings.isEmpty {
                lines.append("- **Findings:**")
                for finding in exfat.findings {
                    lines.append("  - \(finding)")
                }
            }
        }

        if let usb = payload.usbLinkHealth {
            lines.append("")
            lines.append("### USB Link Health")
            lines.append("- **Device:** \(usb.device.name)")
            lines.append("- **Speed Tier:** `\(usb.speedTier.rawValue)`")
            if let mbps = usb.device.linkSpeedMbps {
                lines.append("- **Negotiated Speed:** `\(mbps) Mbps`")
            }
            if let serial = usb.device.serialNumber {
                lines.append("- **Serial Number:** `\(serial)`")
            }
            if let bridge = usb.device.bridgeChipsetHint {
                lines.append("- **Bridge Chipset:** `\(bridge)`")
            }
            lines.append("- **Downgraded to USB 2.0:** `\(usb.isDowngradedToUSB2)`")
            if !usb.warnings.isEmpty {
                lines.append("- **Warnings:**")
                for warning in usb.warnings {
                    lines.append("  - **\(warning.title):** \(warning.detail)")
                }
            }
        }

        if let ntfs = payload.ntfsDriverStatus {
            lines.append("")
            lines.append("### NTFS Backend Status")
            lines.append("- **Recommended Backend:** `\(ntfs.recommendedBackend.rawValue)`")
            lines.append("- **ntfs-3g Path:** `\(ntfs.ntfs3gPath ?? "not installed")`")
            lines.append("- **ntfsprogs:** `\(ntfs.ntfsProgsAvailable.isEmpty ? "none" : ntfs.ntfsProgsAvailable.joined(separator: ", "))`")
            lines.append("- **macFUSE Installed:** `\(ntfs.macFUSEInstalled)`")
        }

        return lines.joined(separator: "\n")
    }

    /// Exports a pretty-printed, sorted-keys ISO-8601 JSON `Data` payload.
    public static func exportJSON(
        report: DiagnosticReport,
        exfatCheck: ExFATCheckResult? = nil,
        usbLinkHealth: USBLinkHealth? = nil,
        ntfsDriverStatus: NTFSDriverStatus? = nil,
        options: DiagnosticExportOptions = .init()
    ) throws -> Data {
        let payload = makePayload(
            report: report,
            exfatCheck: exfatCheck,
            usbLinkHealth: usbLinkHealth,
            ntfsDriverStatus: ntfsDriverStatus,
            options: options
        )
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        encoder.dateEncodingStrategy = .iso8601
        return try encoder.encode(payload)
    }

    /// Convenience UTF-8 JSON string export.
    public static func exportJSONString(
        report: DiagnosticReport,
        exfatCheck: ExFATCheckResult? = nil,
        usbLinkHealth: USBLinkHealth? = nil,
        ntfsDriverStatus: NTFSDriverStatus? = nil,
        options: DiagnosticExportOptions = .init()
    ) throws -> String {
        let data = try exportJSON(
            report: report,
            exfatCheck: exfatCheck,
            usbLinkHealth: usbLinkHealth,
            ntfsDriverStatus: ntfsDriverStatus,
            options: options
        )
        return String(data: data, encoding: .utf8) ?? "{}"
    }

    private static func replacingRegex(pattern: String, in input: String, with template: String) -> String {
        guard let regex = try? NSRegularExpression(pattern: pattern, options: []) else {
            return input
        }
        let range = NSRange(location: 0, length: (input as NSString).length)
        return regex.stringByReplacingMatches(in: input, options: [], range: range, withTemplate: template)
    }
}
