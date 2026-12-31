// SPDX-License-Identifier: MIT
import Foundation
import McFilesCore
import McFilesDiagnostics
import McFilesFileSystem
import Testing

private actor MockNTFSHelperExecutor: NTFSHelperExecutor {
    private(set) var recordedRequests: [NTFSCommandRequest] = []
    private let response: (stdout: Data, stderr: Data, exitCode: Int32)

    init(stdout: Data = Data(), stderr: Data = Data(), exitCode: Int32 = 0) {
        self.response = (stdout, stderr, exitCode)
    }

    func execute(_ request: NTFSCommandRequest) async throws -> (stdout: Data, stderr: Data, exitCode: Int32) {
        recordedRequests.append(request)
        return response
    }
}

@Suite("McFilesDiagnostics Unit Tests")
struct McFilesDiagnosticsTests {
    // MARK: - DriveSignatureProbe

    @Test("Magic-byte probe identifies all supported filesystems and GPT")
    func magicByteDetectionAllSignatures() {
        var ntfs = Data(repeating: 0, count: 512)
        ntfs.replaceSubrange(3..<11, with: Array("NTFS    ".utf8))
        #expect(DriveSignatureProbe.detectFilesystem(from: ntfs) == .ntfs)

        var exfat = Data(repeating: 0, count: 512)
        exfat.replaceSubrange(3..<11, with: Array("EXFAT   ".utf8))
        #expect(DriveSignatureProbe.detectFilesystem(from: exfat) == .exFAT)

        var fat32 = Data(repeating: 0, count: 512)
        fat32.replaceSubrange(82..<90, with: Array("FAT32   ".utf8))
        #expect(DriveSignatureProbe.detectFilesystem(from: fat32) == .fat32)

        var apfs = Data(repeating: 0, count: 512)
        apfs.replaceSubrange(32..<36, with: Array("NXSB".utf8))
        #expect(DriveSignatureProbe.detectFilesystem(from: apfs) == .apfs)

        var hfsPlus = Data(repeating: 0, count: 2048)
        hfsPlus.replaceSubrange(1024..<1026, with: Array("H+".utf8))
        #expect(DriveSignatureProbe.detectFilesystem(from: hfsPlus) == .hfsPlus)

        var hfsx = Data(repeating: 0, count: 2048)
        hfsx.replaceSubrange(1024..<1026, with: Array("HX".utf8))
        #expect(DriveSignatureProbe.detectFilesystem(from: hfsx) == .hfsPlus)

        var ext4 = Data(repeating: 0, count: 2048)
        ext4.replaceSubrange(1080..<1082, with: [0x53, 0xEF])
        #expect(DriveSignatureProbe.detectFilesystem(from: ext4) == .ext4)

        var btrfs = Data(repeating: 0, count: 70_000)
        btrfs.replaceSubrange(65_600..<65_608, with: Array("_BHRfS_M".utf8))
        #expect(DriveSignatureProbe.detectFilesystem(from: btrfs) == .btrfs)

        var xfs = Data(repeating: 0, count: 512)
        xfs.replaceSubrange(0..<4, with: Array("XFSB".utf8))
        #expect(DriveSignatureProbe.detectFilesystem(from: xfs) == .xfs)

        var refs = Data(repeating: 0, count: 512)
        refs.replaceSubrange(3..<7, with: Array("ReFS".utf8))
        #expect(DriveSignatureProbe.detectFilesystem(from: refs) == .refs)

        var bitlocker = Data(repeating: 0, count: 512)
        bitlocker.replaceSubrange(3..<11, with: Array("-FVE-FS-".utf8))
        #expect(DriveSignatureProbe.detectFilesystem(from: bitlocker) == .bitLocker)

        var luks = Data(repeating: 0, count: 512)
        luks.replaceSubrange(0..<6, with: [0x4C, 0x55, 0x4B, 0x53, 0xBA, 0xBE])
        #expect(DriveSignatureProbe.detectFilesystem(from: luks) == .luks)

        var gpt = Data(repeating: 0, count: 1024)
        gpt.replaceSubrange(512..<520, with: Array("EFI PART".utf8))
        #expect(DriveSignatureProbe.hasValidGPTHeader(in: gpt))

        let empty = Data(repeating: 0, count: 64)
        #expect(DriveSignatureProbe.detectFilesystem(from: empty) == .unknown)
        #expect(!DriveSignatureProbe.hasValidGPTHeader(in: empty))
    }

    // MARK: - DiagnosticRuleEvaluator

    @Test("Rule evaluator warns against initializing BitLocker and dirty exFAT SSDs")
    func ruleEvaluatorSafetyWarnings() {
        let dirtySSD = VolumeInfo(
            id: "disk4s1",
            name: "Samsung T7",
            mountURL: nil,
            bsdIdentifier: "/dev/disk4s1",
            filesystemType: .exFAT,
            mountAccess: .unmounted,
            mediaKind: .externalSSD
        )
        let ssdReport = DiagnosticRuleEvaluator.evaluate(volume: dirtySSD)
        #expect(ssdReport.severity == .critical)
        #expect(ssdReport.doNotInitializeWarning)
        #expect(ssdReport.recommendedActions.contains(where: { $0.kind == .runExFATDryRunCheck }))

        let hibernatedHDD = VolumeInfo(
            id: "disk5s1",
            name: "WD Passport",
            mountURL: URL(fileURLWithPath: "/Volumes/WD"),
            filesystemType: .ntfs,
            mountAccess: .readOnlyHibernated,
            mediaKind: .externalHDD
        )
        let hddReport = DiagnosticRuleEvaluator.evaluate(volume: hibernatedHDD)
        #expect(hddReport.safeToMountReadOnly)
        #expect(hddReport.recommendedActions.contains(where: { $0.kind == .showWindowsFastStartupGuide }))
    }

    // MARK: - DiskUtilClient

    @Test("DiskUtilClient validates BSD identifiers and rejects unsafe input")
    func diskUtilBSDValidation() throws {
        #expect(try DiskUtilClient.validateBSDIdentifier("disk4s1") == "disk4s1")
        #expect(try DiskUtilClient.validateBSDIdentifier("/dev/disk4s1") == "/dev/disk4s1")
        #expect(try DiskUtilClient.validateBSDIdentifier("/dev/rdisk3s1s1") == "/dev/rdisk3s1s1")

        #expect(throws: DiskUtilError.self) {
            _ = try DiskUtilClient.validateBSDIdentifier("-y")
        }
        #expect(throws: DiskUtilError.self) {
            _ = try DiskUtilClient.validateBSDIdentifier("/dev/disk4s1; rm -rf /")
        }
        #expect(throws: DiskUtilError.self) {
            _ = try DiskUtilClient.validateBSDIdentifier("../etc/passwd")
        }
    }

    @Test("DiskUtilClient parses diskutil list -plist and info -plist XML")
    func diskUtilPlistParsing() throws {
        let listXML = """
        <?xml version="1.0" encoding="UTF-8"?>
        <!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
        <plist version="1.0">
        <dict>
            <key>AllDisksAndPartitions</key>
            <array>
                <dict>
                    <key>Content</key>
                    <string>GUID_partition_scheme</string>
                    <key>DeviceIdentifier</key>
                    <string>disk4</string>
                    <key>External</key>
                    <true/>
                    <key>Size</key>
                    <integer>1000204886016</integer>
                    <key>Partitions</key>
                    <array>
                        <dict>
                            <key>Content</key>
                            <string>Microsoft Basic Data</string>
                            <key>DeviceIdentifier</key>
                            <string>disk4s1</string>
                            <key>MountPoint</key>
                            <string>/Volumes/ExtremeSSD</string>
                            <key>Size</key>
                            <integer>1000202043392</integer>
                            <key>VolumeName</key>
                            <string>ExtremeSSD</string>
                        </dict>
                    </array>
                </dict>
                <dict>
                    <key>Content</key>
                    <string>EF57347C-0000-11AA-AA11-00306543ECAC</string>
                    <key>DeviceIdentifier</key>
                    <string>disk3</string>
                    <key>Internal</key>
                    <true/>
                    <key>Size</key>
                    <integer>500000000000</integer>
                    <key>APFSVolumes</key>
                    <array>
                        <dict>
                            <key>DeviceIdentifier</key>
                            <string>disk3s1</string>
                            <key>MountPoint</key>
                            <string>/</string>
                            <key>Size</key>
                            <integer>500000000000</integer>
                            <key>VolumeName</key>
                            <string>Macintosh HD</string>
                        </dict>
                    </array>
                </dict>
            </array>
        </dict>
        </plist>
        """
        let partitions = try DiskUtilClient.parseListPlist(Data(listXML.utf8))
        #expect(partitions.count == 4)
        let exfatPart = partitions.first(where: { $0.deviceIdentifier == "disk4s1" })
        #expect(exfatPart?.wholeDiskIdentifier == "disk4")
        #expect(exfatPart?.volumeName == "ExtremeSSD")
        #expect(exfatPart?.isExternal == true)
        #expect(exfatPart?.isWholeDisk == false)
        #expect(exfatPart?.isAPFSVolume == false)

        let apfsVol = partitions.first(where: { $0.deviceIdentifier == "disk3s1" })
        #expect(apfsVol?.isAPFSVolume == true)
        #expect(apfsVol?.isInternal == true)

        let infoXML = """
        <?xml version="1.0" encoding="UTF-8"?>
        <!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
        <plist version="1.0">
        <dict>
            <key>BusProtocol</key>
            <string>USB</string>
            <key>DeviceIdentifier</key>
            <string>disk5s1</string>
            <key>DeviceNode</key>
            <string>/dev/disk5s1</string>
            <key>Ejectable</key>
            <true/>
            <key>FilesystemType</key>
            <string>ntfs</string>
            <key>FreeSpace</key>
            <integer>250000000000</integer>
            <key>GlobalPermissionsEnabled</key>
            <false/>
            <key>Internal</key>
            <false/>
            <key>MediaName</key>
            <string>WD Elements</string>
            <key>MountPoint</key>
            <string>/Volumes/Elements</string>
            <key>SolidState</key>
            <false/>
            <key>TotalSize</key>
            <integer>1000000000000</integer>
            <key>VolumeName</key>
            <string>Elements</string>
            <key>VolumeReadOnly</key>
            <true/>
            <key>VolumeUUID</key>
            <string>11111111-2222-3333-4444-555555555555</string>
            <key>WritableMedia</key>
            <true/>
            <key>WritableVolume</key>
            <false/>
        </dict>
        </plist>
        """
        let volume = try DiskUtilClient.parseInfoPlist(Data(infoXML.utf8))
        #expect(volume.id == "11111111-2222-3333-4444-555555555555")
        #expect(volume.name == "Elements")
        #expect(volume.bsdIdentifier == "/dev/disk5s1")
        #expect(volume.filesystemType == .ntfs)
        #expect(volume.mountAccess == .readOnlyNativeNTFS)
        #expect(volume.mediaKind == .externalHDD)
        #expect(volume.totalBytes == 1_000_000_000_000)
        #expect(volume.freeBytes == 250_000_000_000)
        #expect(volume.ignoreOwnershipEnabled == true)
    }

    // MARK: - ExFATCheckRunner

    @Test("ExFATCheckRunner parses clean, dirtyBit, allocationError, and corrupt outputs")
    func exfatOutputParsing() {
        let cleanOutput = """
        ** Checking volume.
        ** Checking main boot region.
        ** Checking system files.
        ** Volume name is SamsungT7.
        ** Checking upper case translation table.
        ** Checking file system hierarchy.
        ** Checking active bitmap.
        ** Rechecking main boot region.
        ** Rechecking alternate boot region.
        The volume SamsungT7 appears to be OK.
        """
        let clean = ExFATCheckRunner.parseOutput(cleanOutput, exitCode: 0, deviceIdentifier: "/dev/disk4s1")
        #expect(clean.status == .clean)
        #expect(clean.isClean)
        #expect(clean.wasDryRun)
        #expect(clean.volumeName == "SamsungT7")

        let dirtyOutput = """
        ** Checking volume.
        ** Volume name is TravelSSD.
        Volume was not properly unmounted. Some data may be corrupt.
        Please run fsck.
        """
        let dirty = ExFATCheckRunner.parseOutput(dirtyOutput, exitCode: 1, deviceIdentifier: "/dev/disk4s1")
        #expect(dirty.status == .dirtyBit)
        #expect(!dirty.isClean)

        let allocOutput = """
        ** Checking active bitmap.
        Allocation bitmap does not match used clusters.
        Invalid cluster chain detected in /Videos.
        """
        let alloc = ExFATCheckRunner.parseOutput(allocOutput, exitCode: 8, deviceIdentifier: "/dev/disk4s1")
        #expect(alloc.status == .allocationError)

        let corruptOutput = """
        ** Checking main boot region.
        Main boot region and backup boot region are invalid.
        The volume WorkSSD appears to be corrupt.
        """
        let corrupt = ExFATCheckRunner.parseOutput(corruptOutput, exitCode: 8, deviceIdentifier: "/dev/disk4s1")
        #expect(corrupt.status == .corrupt)
        #expect(corrupt.volumeName == "WorkSSD")
    }

    // MARK: - HardwareLinkProbe

    @Test("HardwareLinkProbe flags USB 2.0 cable downgrade on USB-C SSD and parses profiler JSON")
    func usbLinkHealthDetection() throws {
        let json = """
        {
          "SPUSBDataType": [
            {
              "_name": "USB31Bus",
              "_items": [
                {
                  "_name": "PSSD T7 Shield",
                  "vendor_id": "0x04e8",
                  "product_id": "0x61fb",
                  "manufacturer": "Samsung",
                  "serial_num": "S6SNNS0T123456",
                  "device_speed": "Up to 480 Mb/s",
                  "bus_power": "500",
                  "bus_power_used": "900",
                  "Media": [
                    {
                      "_name": "Samsung PSSD T7 Shield Media",
                      "bsd_name": "disk4"
                    }
                  ]
                },
                {
                  "_name": "Extreme Pro SSD",
                  "vendor_id": "0x0781",
                  "product_id": "0x55af",
                  "manufacturer": "SanDisk",
                  "device_speed": "Up to 10 Gb/s",
                  "bus_power": "900",
                  "bus_power_used": "500"
                }
              ]
            }
          ]
        }
        """
        let results = try HardwareLinkProbe.inspectUSBLinks(fromJSON: Data(json.utf8))
        #expect(results.count == 2)

        let t7 = try #require(results.first(where: { $0.device.name == "PSSD T7 Shield" }))
        #expect(t7.speedTier == .usb2HighSpeed)
        #expect(t7.isDowngradedToUSB2)
        #expect(t7.hasBusPowerWarning)
        #expect(!t7.isHealthy)
        #expect(t7.warnings.contains(where: { $0.kind == .usb2CableDowngrade }))
        #expect(t7.warnings.contains(where: { $0.kind == .insufficientBusPower }))

        let sandisk = try #require(results.first(where: { $0.device.name == "Extreme Pro SSD" }))
        #expect(sandisk.speedTier == .usb3SuperSpeedPlus)
        #expect(!sandisk.isDowngradedToUSB2)
        #expect(sandisk.isHealthy)
    }

    // MARK: - CopyOffConvertPlanner & FormatAdvisor

    @Test("CopyOffConvertPlanner validates typed volume name, space check, and 5-step sequence")
    func copyOffConvertPlanning() {
        let source = VolumeInfo(
            id: "disk5s1",
            name: "My NTFS Drive",
            mountURL: URL(fileURLWithPath: "/Volumes/My NTFS Drive"),
            bsdIdentifier: "/dev/disk5s1",
            filesystemType: .ntfs,
            mountAccess: .readOnlyNativeNTFS,
            mediaKind: .externalHDD,
            totalBytes: 1_000_000_000_000,
            freeBytes: 600_000_000_000
        )

        let tightPlan = CopyOffConvertPlanner.makePlan(
            sourceVolume: source,
            targetBackupURL: URL(fileURLWithPath: "/Volumes/Backup"),
            destinationFormat: .exFAT,
            backupDestinationFreeBytes: 300_000_000_000
        )
        #expect(!tightPlan.freeSpaceCheck.hasEnoughSpace)
        #expect(!tightPlan.canProceed)
        #expect(tightPlan.steps.map(\.title) == ["Backup", "Verify SHA-256", "Confirm Format", "Restore", "Verify"])
        #expect(tightPlan.steps.first(where: { $0.kind == .confirmFormat })?.isDestructive == true)

        let readyPlan = CopyOffConvertPlanner.makePlan(
            sourceVolume: source,
            targetBackupURL: URL(fileURLWithPath: "/Volumes/Backup"),
            destinationFormat: .exFAT,
            backupDestinationFreeBytes: 500_000_000_000
        )
        #expect(readyPlan.freeSpaceCheck.hasEnoughSpace)
        #expect(readyPlan.canProceed)

        #expect(ConvertPlan.isConfirmationValid(typed: "My NTFS Drive", expectedVolumeName: "My NTFS Drive"))
        #expect(ConvertPlan.isConfirmationValid(typed: " My NTFS Drive \n", expectedVolumeName: "My NTFS Drive"))
        #expect(!ConvertPlan.isConfirmationValid(typed: "my ntfs drive", expectedVolumeName: "My NTFS Drive"))
        #expect(!ConvertPlan.isConfirmationValid(typed: "Wrong", expectedVolumeName: "My NTFS Drive"))
        #expect(!ConvertPlan.isConfirmationValid(typed: "", expectedVolumeName: ""))
    }

    @Test("FormatAdvisor recommends appropriate filesystem across device combinations")
    func formatAdvisorRecommendations() {
        #expect(FormatAdvisor.recommend(usesMac: true, usesWindows: true, usesMobile: true, maxFileOver4GB: true).recommendedFormat == .exFAT)
        #expect(FormatAdvisor.recommend(usesMac: true, usesWindows: true, usesMobile: false, maxFileOver4GB: true).recommendedFormat == .exFAT)
        #expect(FormatAdvisor.recommend(usesMac: true, usesWindows: false, usesMobile: true, maxFileOver4GB: true).recommendedFormat == .apfs)
        #expect(FormatAdvisor.recommend(usesMac: true, usesWindows: false, usesMobile: false, maxFileOver4GB: false).recommendedFormat == .apfs)
        #expect(FormatAdvisor.recommend(usesMac: false, usesWindows: true, usesMobile: false, maxFileOver4GB: true).recommendedFormat == .ntfs)
        #expect(FormatAdvisor.recommend(usesMac: false, usesWindows: true, usesMobile: true, maxFileOver4GB: true).recommendedFormat == .exFAT)
    }

    // MARK: - DirectNTFSProvider

    @Test("DirectNTFSProvider refuses writes on hibernated, dirty, and write-protected volumes")
    func directNTFSWriteRefusalGuard() async throws {
        let forbiddenStates: [VolumeMountAccess] = [.readOnlyHibernated, .readOnlyDirty, .readOnlyWriteProtected]
        for state in forbiddenStates {
            let volume = VolumeInfo(
                id: "ntfs-\(state.rawValue)",
                name: "WindowsDrive",
                mountURL: URL(fileURLWithPath: "/Volumes/WindowsDrive"),
                bsdIdentifier: "/dev/disk6s1",
                filesystemType: .ntfs,
                mountAccess: state,
                mediaKind: .externalHDD
            )
            let mock = MockNTFSHelperExecutor()
            let provider = DirectNTFSProvider(volume: volume, executor: mock)

            #expect(!provider.isWriteAllowed)
            #expect(provider.capabilities == [.read])

            await #expect(throws: DirectNTFSError.self) {
                try await provider.createDirectory(at: URL(fileURLWithPath: "/Volumes/WindowsDrive/NewFolder"))
            }
            await #expect(throws: DirectNTFSError.self) {
                try await provider.createFile(at: URL(fileURLWithPath: "/Volumes/WindowsDrive/test.txt"), contents: Data("hi".utf8))
            }
            await #expect(throws: DirectNTFSError.self) {
                _ = try await provider.rename(at: URL(fileURLWithPath: "/Volumes/WindowsDrive/a.txt"), to: "b.txt")
            }
            await #expect(throws: DirectNTFSError.self) {
                try await provider.remove(at: URL(fileURLWithPath: "/Volumes/WindowsDrive/a.txt"), moveToTrash: false)
            }
            let executedCount = await mock.recordedRequests.count
            #expect(executedCount == 0)
        }
    }

    @Test("DirectNTFSProvider delegates clean writes via strict argument arrays and detects free backends")
    func directNTFSCleanWriteAndDetector() async throws {
        let cleanNTFS = VolumeInfo(
            id: "disk6s1",
            name: "DataNTFS",
            mountURL: URL(fileURLWithPath: "/Volumes/DataNTFS"),
            bsdIdentifier: "/dev/disk6s1",
            filesystemType: .ntfs,
            mountAccess: .readOnlyNativeNTFS,
            mediaKind: .externalHDD
        )
        let mock = MockNTFSHelperExecutor()
        let provider = DirectNTFSProvider(volume: cleanNTFS, executor: mock)
        #expect(provider.isWriteAllowed)
        #expect(provider.capabilities.contains(.write))

        try await provider.createDirectory(at: URL(fileURLWithPath: "/Volumes/DataNTFS/Projects"))
        let requests = await mock.recordedRequests
        #expect(requests.count == 1)
        #expect(requests[0].executablePath == "/opt/homebrew/bin/ntfsmkdir")
        #expect(requests[0].arguments == ["/dev/disk6s1", "/Projects"])

        let status = NTFSDriverStatusDetector.detect(
            mountTypes: ["ntfs_fskit"],
            executableExists: { $0 == "/opt/homebrew/bin/ntfs-3g" || $0 == "/opt/homebrew/bin/ntfsls" },
            directoryExists: { _ in false }
        )
        #expect(status.recommendedBackend == .freePreSignedFSKit)
        #expect(status.availableBackends.contains(.directUserSpaceNTFS3G))
        #expect(status.availableBackends.contains(.copyOffConvertExFAT))
        #expect(status.ntfsProgsAvailable == ["ntfsls"])

        #expect(WindowsFastStartupGuide.steps.count == 3)
        #expect(WindowsFastStartupGuide.steps.contains(where: { $0.command == "powercfg /h off" }))
        #expect(WindowsFastStartupGuide.steps.contains(where: { $0.command == "chkdsk X: /f" }))
    }

    // MARK: - DiagnosticReportExporter

    @Test("DiagnosticReportExporter redacts serial numbers and user home paths in Markdown and JSON")
    func reportExporterRedaction() throws {
        let volume = VolumeInfo(
            id: "disk7s1",
            name: "Backup",
            mountURL: URL(fileURLWithPath: "/Users/alice/Mounts/Backup"),
            bsdIdentifier: "/dev/disk7s1",
            filesystemType: .exFAT,
            mountAccess: .readOnlyDirty,
            mediaKind: .externalSSD,
            busDescription: "USB · Serial Number: S6SNNS0T998877"
        )
        let report = DiagnosticReport(
            volume: volume,
            severity: .critical,
            headline: "Issue at /home/bob/data and C:\\Users\\Charlie\\Docs",
            explanation: "Detected serial S6SNNS0T998877 on /Users/alice/Desktop/drive.img.",
            doNotInitializeWarning: true,
            recommendedActions: []
        )
        let device = USBDeviceSnapshot(
            id: "0x04e8:0x61fb:disk7#0",
            name: "PSSD T7",
            vendorID: "0x04e8",
            productID: "0x61fb",
            serialNumber: "S6SNNS0T998877",
            linkSpeedMbps: 480,
            speedDescription: "Up to 480 Mb/s",
            isLikelySSDOrNVMeBridge: true
        )
        let usbHealth = HardwareLinkProbe.evaluateLinkHealth(for: device)

        let markdown = DiagnosticReportExporter.exportMarkdown(
            report: report,
            usbLinkHealth: usbHealth
        )
        #expect(!markdown.contains("S6SNNS0T998877"))
        #expect(!markdown.contains("/Users/alice"))
        #expect(!markdown.contains("/home/bob"))
        #expect(!markdown.contains("C:\\Users\\Charlie"))
        #expect(markdown.contains(DiagnosticReportExporter.redactedSerialPlaceholder))
        #expect(markdown.contains("/Users/\(DiagnosticReportExporter.redactedUserPlaceholder)"))

        let jsonString = try DiagnosticReportExporter.exportJSONString(
            report: report,
            usbLinkHealth: usbHealth
        )
        #expect(!jsonString.contains("S6SNNS0T998877"))
        #expect(!jsonString.contains("/Users/alice"))
        #expect(!jsonString.contains("/home/bob"))
        #expect(jsonString.contains(DiagnosticReportExporter.redactedSerialPlaceholder))
    }

    // MARK: - StorageUsageAnalyzer

    @Test("StorageCategory maps extensions accurately regardless of case or leading dot")
    func storageCategoryMapping() {
        #expect(StorageCategory.category(forExtension: "MP4") == .videos)
        #expect(StorageCategory.category(forExtension: ".mov") == .videos)
        #expect(StorageCategory.category(forExtension: "heic") == .images)
        #expect(StorageCategory.category(forExtension: ".PNG") == .images)
        #expect(StorageCategory.category(forExtension: "flac") == .audio)
        #expect(StorageCategory.category(forExtension: ".pdf") == .documents)
        #expect(StorageCategory.category(forExtension: "md") == .documents)
        #expect(StorageCategory.category(forExtension: "zip") == .archives)
        #expect(StorageCategory.category(forExtension: "dmg") == .archives)
        #expect(StorageCategory.category(forExtension: "swift") == .code)
        #expect(StorageCategory.category(forExtension: "json") == .code)
        #expect(StorageCategory.category(forExtension: "app") == .applications)
        #expect(StorageCategory.category(forExtension: "exe") == .applications)
        #expect(StorageCategory.category(forExtension: "unknownext") == .other)
        #expect(StorageCategory.category(forExtension: "") == .other)
        #expect(StorageCategory.category(for: URL(fileURLWithPath: "/tmp/Archive.TAR")) == .archives)

        for category in StorageCategory.allCases {
            #expect(!category.displayName.isEmpty)
            #expect(category.colorHex.hasPrefix("#"))
            #expect(!category.sfSymbol.isEmpty)
        }
    }

    @Test("StorageUsageAnalyzer sorts topChildren, computes largestFiles and percentages accurately")
    func storageUsageAnalyzerBreakdown() async throws {
        let tempDir = FileManager().temporaryDirectory
            .appendingPathComponent("McFilesStorageTests-\(UUID().uuidString)")
        try FileManager().createDirectory(at: tempDir, withIntermediateDirectories: true)
        defer { try? FileManager().removeItem(at: tempDir) }

        let videosDir = tempDir.appendingPathComponent("Videos")
        let docsDir = tempDir.appendingPathComponent("Docs")
        let deepDir = docsDir.appendingPathComponent("Nested/Deep")
        try FileManager().createDirectory(at: videosDir, withIntermediateDirectories: true)
        try FileManager().createDirectory(at: deepDir, withIntermediateDirectories: true)

        // Total = 500 + 300 + 150 + 50 = 1,000 bytes for clean percentage checks.
        try Data(repeating: 0x01, count: 500).write(to: videosDir.appendingPathComponent("clip.mp4"))
        try Data(repeating: 0x02, count: 300).write(to: deepDir.appendingPathComponent("spec.pdf"))
        try Data(repeating: 0x03, count: 150).write(to: tempDir.appendingPathComponent("main.swift"))
        try Data(repeating: 0x04, count: 50).write(to: tempDir.appendingPathComponent("blob.xyz"))

        let analyzer = StorageUsageAnalyzer()
        let result = try await analyzer.analyze(
            url: tempDir,
            maxDepth: 1,
            maxChildrenPerNode: 10,
            maxLargestFiles: 3
        )

        #expect(result.totalBytes == 1_000)
        #expect(result.totalFiles == 4)

        // topChildren sorted descending: Videos (500), Docs (300), main.swift (150), blob.xyz (50).
        #expect(result.topChildren.map(\.name) == ["Videos", "Docs", "main.swift", "blob.xyz"])
        #expect(result.topChildren.map(\.sizeBytes) == [500, 300, 150, 50])
        #expect(abs(result.topChildren[0].percentageOfParent - 50.0) < 0.001)
        #expect(abs(result.topChildren[1].percentageOfParent - 30.0) < 0.001)
        #expect(abs(result.topChildren[2].percentageOfParent - 15.0) < 0.001)
        #expect(abs(result.topChildren[3].percentageOfParent - 5.0) < 0.001)

        // maxDepth == 1 summarizes directory children without materializing nested nodes.
        #expect(result.topChildren[0].children.isEmpty)
        #expect(result.topChildren[1].children.isEmpty)

        // largestFiles respects limit (3) and includes files deeper than maxDepth.
        #expect(result.largestFiles.count == 3)
        #expect(result.largestFiles.map(\.name) == ["clip.mp4", "spec.pdf", "main.swift"])
        #expect(abs(result.largestFiles[0].percentageOfParent - 50.0) < 0.001)
        #expect(abs(result.largestFiles[1].percentageOfParent - 30.0) < 0.001)

        // Category summaries sorted descending by sizeBytes and sum to 100%.
        #expect(result.categories.map(\.category) == [.videos, .documents, .code, .other])
        #expect(abs(result.categories[0].percentage - 50.0) < 0.001)
        #expect(abs(result.categories[1].percentage - 30.0) < 0.001)
        #expect(abs(result.categories[2].percentage - 15.0) < 0.001)
        #expect(abs(result.categories[3].percentage - 5.0) < 0.001)
        let totalPercent = result.categories.reduce(0.0) { $0 + $1.percentage }
        #expect(abs(totalPercent - 100.0) < 0.001)
    }

    @Test("StorageUsageAnalyzer guards against symlink loops, empty directories, and invalid roots")
    func storageUsageAnalyzerSafetyAndEdgeCases() async throws {
        let tempDir = FileManager().temporaryDirectory
            .appendingPathComponent("McFilesStorageEdgeTests-\(UUID().uuidString)")
        try FileManager().createDirectory(at: tempDir, withIntermediateDirectories: true)
        defer { try? FileManager().removeItem(at: tempDir) }

        let analyzer = StorageUsageAnalyzer()

        // Empty directory yields 0 bytes and no NaN percentages.
        let emptyResult = try await analyzer.analyze(url: tempDir)
        #expect(emptyResult.totalBytes == 0)
        #expect(emptyResult.totalFiles == 0)
        #expect(emptyResult.topChildren.isEmpty)
        #expect(emptyResult.categories.isEmpty)
        #expect(emptyResult.largestFiles.isEmpty)

        // Directory with a real file and a symlink loop back to root.
        let subDir = tempDir.appendingPathComponent("sub")
        try FileManager().createDirectory(at: subDir, withIntermediateDirectories: true)
        let fileURL = subDir.appendingPathComponent("note.txt")
        try Data(repeating: 0x5A, count: 256).write(to: fileURL)
        let loopURL = subDir.appendingPathComponent("loop_to_root")
        try FileManager().createSymbolicLink(at: loopURL, withDestinationURL: tempDir)

        let loopResult = try await analyzer.analyze(url: tempDir)
        #expect(loopResult.totalBytes == 256)
        #expect(loopResult.totalFiles == 1)

        // Root missing throws notFound; regular file or symlink throws notADirectory.
        let missingURL = tempDir.appendingPathComponent("does-not-exist")
        await #expect(throws: StorageAnalysisError.notFound(missingURL)) {
            _ = try await analyzer.analyze(url: missingURL)
        }
        await #expect(throws: StorageAnalysisError.notADirectory(fileURL)) {
            _ = try await analyzer.analyze(url: fileURL)
        }
        await #expect(throws: StorageAnalysisError.notADirectory(loopURL)) {
            _ = try await analyzer.analyze(url: loopURL)
        }
    }
}
