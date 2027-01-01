// SPDX-License-Identifier: MIT
#if canImport(Observation)
import Foundation
import McFilesCore
import McFilesDiagnostics
import McFilesMTP
import Observation

/// Bundled anonymized Drive Doctor report containing Markdown, JSON, and the sanitized payload.
public struct DiagnosticExportBundle: Sendable, Equatable {
    public let markdown: String
    public let json: String
    public let payload: DiagnosticExportPayload

    public init(markdown: String, json: String, payload: DiagnosticExportPayload) {
        self.markdown = markdown
        self.json = json
        self.payload = payload
    }
}

/// Coordinates all read-only Drive Doctor diagnostics (`McFilesDiagnostics`) and
/// zero-Electron MTP/ADB device services (`McFilesMTP`) for the McFiles SwiftUI layer.
///
/// Strictly read-only by design: never runs destructive repairs, formats, or silent `pkill`.
@Observable
@MainActor
public final class HardwareDiagnosticsCoordinator {
    // MARK: - Wrapped Diagnostics & MTP/ADB Services
    public let diskUtil: DiskUtilClient
    public let exfatRunner: ExFATCheckRunner
    public let usbProbe: HardwareLinkProbe
    public let storageAnalyzer: StorageUsageAnalyzer
    public let mtpProvider: MTPProvider
    public let adbProvider: ADBProvider
    public let quirkDB: MTPDeviceQuirkDB

    private let mtpTransport: any MTPHelperTransport
    private let adbTransport: any ADBCommandTransport

    // MARK: - Diagnostics State
    public private(set) var diskInventory: [DiskPartitionInfo] = []
    public private(set) var lastExFATCheck: ExFATCheckResult?
    public private(set) var usbLinks: [USBLinkHealth] = []
    public private(set) var ntfsDriverStatus: NTFSDriverStatus?
    public private(set) var isScanningDisks: Bool = false
    public private(set) var isCheckingExFAT: Bool = false
    public private(set) var isProbingUSB: Bool = false
    public private(set) var lastDiagnosticsError: String?

    // MARK: - MTP / ADB State
    public private(set) var mtpDevices: [MTPDeviceInfo] = []
    public private(set) var adbDeviceRecords: [ADBDeviceRecord] = []
    public private(set) var adbDevices: [MTPDeviceInfo] = []
    public private(set) var conflictReport: MTPConflictReport?
    public private(set) var isScanningMTPConflicts: Bool = false
    public private(set) var isRefreshingMTP: Bool = false
    public private(set) var isRefreshingADB: Bool = false
    public private(set) var isConnectingWirelessADB: Bool = false
    public private(set) var isMTPHelperAvailable: Bool = false
    public private(set) var isADBAvailable: Bool = false
    public private(set) var lastMTPError: MTPError?
    public private(set) var lastADBError: MTPError?

    // MARK: - User Preferences (UI-Bound)
    public var preferredConnectionMode: MTPConnectionMode = .mtp
    public var adbWirelessEnabled: Bool = false

    // MARK: - Computed Helpers
    public var allConnectedDevices: [MTPDeviceInfo] {
        mtpDevices + adbDevices
    }

    public var mtpHelperInstallInstructions: String {
        ProcessMTPHelperTransport.helperInstallInstructions
    }

    public var hasActiveMTPConflicts: Bool {
        conflictReport?.hasConflicts ?? false
    }

    public init(
        diskUtil: DiskUtilClient = DiskUtilClient(),
        exfatRunner: ExFATCheckRunner = ExFATCheckRunner(),
        usbProbe: HardwareLinkProbe = HardwareLinkProbe(),
        storageAnalyzer: StorageUsageAnalyzer = StorageUsageAnalyzer(),
        mtpTransport: any MTPHelperTransport = ProcessMTPHelperTransport(),
        adbTransport: any ADBCommandTransport = ProcessADBCommandTransport(),
        quirkDB: MTPDeviceQuirkDB = .builtIn
    ) {
        self.diskUtil = diskUtil
        self.exfatRunner = exfatRunner
        self.usbProbe = usbProbe
        self.storageAnalyzer = storageAnalyzer
        self.mtpTransport = mtpTransport
        self.adbTransport = adbTransport
        self.quirkDB = quirkDB
        self.mtpProvider = MTPProvider(transport: mtpTransport, quirkDB: quirkDB)
        self.adbProvider = ADBProvider(transport: adbTransport)
    }

    // MARK: - Disk & Filesystem Diagnostics (Read-Only)

    /// Lists disks and partitions via `diskutil list -plist` (macOS only; read-only).
    @discardableResult
    public func refreshDiskInventory() async -> [DiskPartitionInfo] {
        isScanningDisks = true
        lastDiagnosticsError = nil
        defer { isScanningDisks = false }

        do {
            let disks = try await diskUtil.listDisks()
            diskInventory = disks
            return disks
        } catch {
            lastDiagnosticsError = error.localizedDescription
            return diskInventory
        }
    }

    /// Reads detailed metadata for a single BSD device identifier via `diskutil info -plist`.
    public func volumeInfo(for bsdID: String) async throws -> VolumeInfo {
        try await diskUtil.info(for: bsdID)
    }

    /// Runs strictly read-only First Aid verification (`diskutil verifyVolume`).
    public func verifyVolumeReadOnly(bsdID: String) async throws -> String {
        try await diskUtil.verifyVolume(for: bsdID)
    }

    /// Runs a strictly read-only `fsck_exfat -n` integrity dry-run (never passes `-y` or `-p`).
    @discardableResult
    public func runExFATDryRun(bsdID: String) async -> ExFATCheckResult? {
        isCheckingExFAT = true
        lastDiagnosticsError = nil
        defer { isCheckingExFAT = false }

        do {
            let result = try await exfatRunner.dryRunCheck(bsdIdentifier: bsdID)
            lastExFATCheck = result
            return result
        } catch {
            lastDiagnosticsError = error.localizedDescription
            return nil
        }
    }

    /// Inspects attached USB topology and evaluates cable downgrades, bus power, and bridge quirks.
    @discardableResult
    public func probeUSBLinks() async -> [USBLinkHealth] {
        isProbingUSB = true
        lastDiagnosticsError = nil
        defer { isProbingUSB = false }

        do {
            let health = try await usbProbe.probeUSBLinkHealth()
            usbLinks = health
            return health
        } catch {
            lastDiagnosticsError = error.localizedDescription
            return usbLinks
        }
    }

    /// Classifies raw leading partition bytes without writing to the drive.
    public func detectFilesystemSignature(from header: Data) -> (filesystem: FilesystemType, hasValidGPT: Bool) {
        (
            filesystem: DriveSignatureProbe.detectFilesystem(from: header),
            hasValidGPT: DriveSignatureProbe.hasValidGPTHeader(in: header)
        )
    }

    /// Evaluates a volume using Drive Doctor's pure plain-English rule engine.
    public func evaluateVolume(_ volume: VolumeInfo) -> DiagnosticReport {
        DiagnosticRuleEvaluator.evaluate(volume: volume)
    }

    /// Analyzes directory storage usage without mutating any files.
    public func analyzeStorage(
        at url: URL,
        maxDepth: Int = 3,
        maxChildrenPerNode: Int = 20,
        maxLargestFiles: Int = 25,
        includeHidden: Bool = true,
        skipMacMetadata: Bool = false
    ) async throws -> StorageAnalysisResult {
        try await storageAnalyzer.analyze(
            url: url,
            maxDepth: maxDepth,
            maxChildrenPerNode: maxChildrenPerNode,
            maxLargestFiles: maxLargestFiles,
            includeHidden: includeHidden,
            skipMacMetadata: skipMacMetadata
        )
    }

    // MARK: - NTFS & Copy-Off Planning

    /// Probes the host for zero-cost NTFS write backends (`ntfs-3g`, `ntfsprogs`, FSKit, macFUSE).
    @discardableResult
    public func detectNTFSDrivers(mountTypes: [String] = []) -> NTFSDriverStatus {
        let status = NTFSDriverStatusDetector.detectInstalled(mountTypes: mountTypes)
        ntfsDriverStatus = status
        return status
    }

    /// Constructs a standalone, zero-cert `DirectNTFSProvider` using detected helper paths when present.
    public func makeDirectNTFSProvider(
        for volume: VolumeInfo,
        helperBinaryPath: String? = nil,
        ntfsProgsDirectory: String? = nil,
        executor: any NTFSHelperExecutor = DefaultNTFSHelperExecutor()
    ) -> DirectNTFSProvider {
        let detected = ntfsDriverStatus ?? detectNTFSDrivers()
        let bundledDir = Bundle.main.resourceURL?.appendingPathComponent("ntfsprogs").path
        let hasBundled = bundledDir.map { FileManager.default.isExecutableFile(atPath: "\($0)/ntfscp") } ?? false
        let resolvedBinary = helperBinaryPath ?? detected.ntfs3gPath ?? (hasBundled ? "\(bundledDir ?? "")/ntfscp" : "/opt/homebrew/bin/ntfs-3g")
        let resolvedDir: String
        if let ntfsProgsDirectory {
            resolvedDir = ntfsProgsDirectory
        } else if hasBundled, let bundledDir {
            resolvedDir = bundledDir
        } else {
            let parent = URL(fileURLWithPath: resolvedBinary).deletingLastPathComponent().path
            resolvedDir = parent.isEmpty ? "/opt/homebrew/bin" : parent
        }
        return DirectNTFSProvider(
            volume: volume,
            helperBinaryPath: resolvedBinary,
            ntfsProgsDirectory: resolvedDir,
            executor: executor
        )
    }

    /// Returns the plain-English 3-step remediation guide for hibernated or dirty NTFS drives.
    public func windowsFastStartupSteps() -> [WindowsRemediationStep] {
        WindowsFastStartupGuide.steps
    }

    /// Builds a non-destructive Copy-Off & Convert plan with space check and SHA-256 verification steps.
    public func buildConvertPlan(
        volume: VolumeInfo,
        backupURL: URL,
        targetFormat: ConvertTargetFormat,
        freeBytes: Int64,
        destinationVolumeName: String? = nil,
        safetyMarginPercent: Double = 0.05
    ) -> ConvertPlan {
        CopyOffConvertPlanner.makePlan(
            sourceVolume: volume,
            targetBackupURL: backupURL,
            destinationFormat: targetFormat,
            backupDestinationFreeBytes: freeBytes,
            destinationVolumeName: destinationVolumeName,
            safetyMarginPercent: safetyMarginPercent
        )
    }

    /// Recommends the safest filesystem for the user's device mix.
    public func recommendFormat(
        usesMac: Bool,
        usesWindows: Bool,
        usesMobile: Bool,
        maxFileOver4GB: Bool
    ) -> FormatRecommendation {
        FormatAdvisor.recommend(
            usesMac: usesMac,
            usesWindows: usesWindows,
            usesMobile: usesMobile,
            maxFileOver4GB: maxFileOver4GB
        )
    }

    /// Exports an anonymized Markdown + JSON Drive Doctor bundle with serials and home paths redacted.
    public func exportAnonymizedReport(
        for report: DiagnosticReport,
        usbHealth: USBLinkHealth? = nil,
        exfatResult: ExFATCheckResult? = nil,
        options: DiagnosticExportOptions = .init()
    ) -> DiagnosticExportBundle {
        let effectiveUSB = usbHealth ?? usbLinks.first(where: { health in
            guard let bsd = report.volume.bsdIdentifier else { return false }
            guard let deviceBSD = health.device.bsdName else { return false }
            return bsd.contains(deviceBSD)
        })
        let effectiveExFAT = exfatResult ?? lastExFATCheck
        let effectiveNTFS = ntfsDriverStatus

        let payload = DiagnosticReportExporter.makePayload(
            report: report,
            exfatCheck: effectiveExFAT,
            usbLinkHealth: effectiveUSB,
            ntfsDriverStatus: effectiveNTFS,
            options: options
        )
        let markdown = DiagnosticReportExporter.exportMarkdown(
            report: report,
            exfatCheck: effectiveExFAT,
            usbLinkHealth: effectiveUSB,
            ntfsDriverStatus: effectiveNTFS,
            options: options
        )
        let jsonString: String
        do {
            jsonString = try DiagnosticReportExporter.exportJSONString(
                report: report,
                exfatCheck: effectiveExFAT,
                usbLinkHealth: effectiveUSB,
                ntfsDriverStatus: effectiveNTFS,
                options: options
            )
        } catch {
            jsonString = "{}"
        }

        return DiagnosticExportBundle(markdown: markdown, json: jsonString, payload: payload)
    }

    // MARK: - MTP & ADB Device Coordination

    /// Checks whether the isolated `go-mtpx` / Kalam helper and `adb` binaries are installed.
    public func checkHelperAvailability() async {
        async let mtpAvailable = mtpTransport.isHelperAvailable()
        async let adbAvailable = adbTransport.isADBAvailable()
        isMTPHelperAvailable = await mtpAvailable
        isADBAvailable = await adbAvailable
    }

    /// Scans running macOS processes known to contend for USB MTP interfaces (read-only; never kills).
    @discardableResult
    public func scanMTPConflicts() async -> MTPConflictReport {
        isScanningMTPConflicts = true
        defer { isScanningMTPConflicts = false }

        #if os(macOS)
        do {
            let report = try await MTPConflictDoctor.detectRunningConflicts()
            conflictReport = report
            return report
        } catch {
            let fallback = MTPConflictReport(
                conflicts: [],
                summary: "Could not inspect running processes: \(error.localizedDescription)",
                steps: [
                    "Ensure Photos, Image Capture, Preview, or Android File Transfer are closed before connecting.",
                    "Keep the phone unlocked and set to File Transfer (MTP) mode."
                ],
                optInCommands: [MTPConflictDoctor.ptpCameradRestartCommand]
            )
            conflictReport = fallback
            return fallback
        }
        #else
        let fallback = MTPConflictReport(
            conflicts: [],
            summary: "Process conflict scanning runs on macOS. On iPhone/iPad, use McManager Mac Companion or the Files app.",
            steps: [
                "On macOS, open Drive Doctor / Android Devices to check for ptpcamerad, Photos, or Image Capture.",
                "Confirm your USB-C cable supports data transfer and the device is unlocked."
            ],
            optInCommands: []
        )
        conflictReport = fallback
        return fallback
        #endif
    }

    /// Refreshes connected MTP USB devices via `MTPProvider`.
    @discardableResult
    public func refreshMTPDevices() async -> [MTPDeviceInfo] {
        isRefreshingMTP = true
        lastMTPError = nil
        defer { isRefreshingMTP = false }

        isMTPHelperAvailable = await mtpTransport.isHelperAvailable()
        guard isMTPHelperAvailable else {
            mtpDevices = []
            lastMTPError = .helperNotInstalled
            return []
        }

        do {
            let devices = try await mtpProvider.listDevices()
            mtpDevices = devices
            return devices
        } catch let error as MTPError {
            lastMTPError = error
            mtpDevices = []
            return []
        } catch {
            lastMTPError = .helperFailed(exitCode: -1, message: error.localizedDescription)
            mtpDevices = []
            return []
        }
    }

    /// Refreshes wired and wireless Android devices via `ADBProvider`.
    @discardableResult
    public func refreshADBDevices() async -> [MTPDeviceInfo] {
        isRefreshingADB = true
        lastADBError = nil
        defer { isRefreshingADB = false }

        isADBAvailable = await adbTransport.isADBAvailable()
        guard isADBAvailable else {
            adbDeviceRecords = []
            adbDevices = []
            lastADBError = .helperNotInstalled
            return []
        }

        do {
            let records = try await adbProvider.listDeviceRecords()
            adbDeviceRecords = records
            let mapped = records.map { $0.toDeviceInfo() }
            adbDevices = mapped
            return mapped
        } catch let error as MTPError {
            lastADBError = error
            adbDeviceRecords = []
            adbDevices = []
            return []
        } catch {
            lastADBError = .helperFailed(exitCode: -1, message: error.localizedDescription)
            adbDeviceRecords = []
            adbDevices = []
            return []
        }
    }

    /// Convenience refresh for conflict scan, helper availability, MTP devices, and ADB devices.
    public func refreshAllMTPAndADB() async {
        await checkHelperAvailability()
        _ = await scanMTPConflicts()
        _ = await refreshMTPDevices()
        _ = await refreshADBDevices()
    }

    /// Connects to an Android device over wireless ADB (`adb connect <host>:<port>`).
    @discardableResult
    public func connectWirelessADB(host: String, port: Int = 5555) async -> Bool {
        isConnectingWirelessADB = true
        lastADBError = nil
        defer { isConnectingWirelessADB = false }

        do {
            try await adbProvider.connectWireless(host: host, port: port)
            adbWirelessEnabled = true
            preferredConnectionMode = .adbWiFi
            _ = await refreshADBDevices()
            return true
        } catch let error as MTPError {
            lastADBError = error
            return false
        } catch {
            lastADBError = .helperFailed(exitCode: -1, message: error.localizedDescription)
            return false
        }
    }

    /// Disconnects a wireless ADB target (`adb disconnect <host>:<port>`).
    @discardableResult
    public func disconnectWirelessADB(host: String, port: Int = 5555) async -> Bool {
        lastADBError = nil
        do {
            try await adbProvider.disconnectWireless(host: host, port: port)
            _ = await refreshADBDevices()
            return true
        } catch let error as MTPError {
            lastADBError = error
            return false
        } catch {
            lastADBError = .helperFailed(exitCode: -1, message: error.localizedDescription)
            return false
        }
    }

    /// Looks up the most specific OEM USB VID:PID quirk profile.
    public func quirks(vendorID: UInt16, productID: UInt16) -> MTPDeviceQuirkProfile? {
        quirkDB.lookup(vendorID: vendorID, productID: productID)
    }

    /// Looks up the OEM quirk profile for a connected `MTPDeviceInfo` record.
    public func quirks(for device: MTPDeviceInfo) -> MTPDeviceQuirkProfile? {
        quirkDB.lookup(for: device)
    }

    /// Returns plain-English troubleshooting steps for a typed `MTPError`.
    public func mtpTroubleshootingSteps(for error: MTPError) -> [String] {
        MTPConflictDoctor.troubleshootingSteps(for: error)
    }

    /// Returns the raw `ADBDeviceRecord` matching a mapped `MTPDeviceInfo`, if any.
    public func adbRecord(for device: MTPDeviceInfo) -> ADBDeviceRecord? {
        adbDeviceRecords.first(where: { $0.serial == device.id })
    }

    /// Builds the canonical `mtp://` or `adb://` browse URL for a device.
    public func browseURL(for device: MTPDeviceInfo, path: String = "/") -> URL {
        let scheme: String
        switch device.connectionMode {
        case .mtp:
            scheme = "mtp"
        case .adbUSB, .adbWiFi:
            scheme = "adb"
        }
        return MTPURI.makeURL(scheme: scheme, deviceID: device.id, path: path)
    }
}
#endif
