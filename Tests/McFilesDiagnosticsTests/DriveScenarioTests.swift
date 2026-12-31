// SPDX-License-Identifier: MIT
import Foundation
import McFilesCore
import McFilesDiagnostics
import McFilesFileSystem
import Testing

private actor ScenarioMockNTFSExecutor: NTFSHelperExecutor {
    private(set) var recordedRequests: [NTFSCommandRequest] = []
    private let exitCode: Int32

    init(exitCode: Int32 = 0) {
        self.exitCode = exitCode
    }

    func execute(_ request: NTFSCommandRequest) async throws -> (stdout: Data, stderr: Data, exitCode: Int32) {
        recordedRequests.append(request)
        return (Data(), Data(), exitCode)
    }
}

@Suite("Seagate 2TB NTFS & Unreadable 500GB SSD Scenarios")
struct DriveScenarioTests {
    @Test("Seagate 2TB clean NTFS volume routes copyLocalFile, mkdir, rename, and remove to bundled ntfsprogs")
    func seagate2TB_CleanNTFS_WritesViaBundledNTFSProgs() async throws {
        let seagate = VolumeInfo(
            id: "/Volumes/Seagate2TB",
            name: "Seagate 2TB",
            mountURL: URL(fileURLWithPath: "/Volumes/Seagate2TB"),
            filesystemType: .ntfs,
            mountAccess: .readOnlyNativeNTFS,
            mediaKind: .externalHDD,
            totalBytes: 2_000_000_000_000,
            freeBytes: 850_000_000_000,
            isEjectable: true,
            bsdIdentifier: "disk4s1"
        )
        let executor = ScenarioMockNTFSExecutor()
        let provider = DirectNTFSProvider(
            volume: seagate,
            helperBinaryPath: "/Applications/McManager.app/Contents/Resources/ntfsprogs/ntfscp",
            ntfsProgsDirectory: "/Applications/McManager.app/Contents/Resources/ntfsprogs",
            executor: executor
        )

        #expect(provider.isWriteAllowed == true)

        try await provider.createDirectory(at: URL(fileURLWithPath: "/Volumes/Seagate2TB/Projects"))
        try await provider.copyLocalFile(
            from: URL(fileURLWithPath: "/Users/akil/Desktop/invoice.pdf"),
            to: URL(fileURLWithPath: "/Volumes/Seagate2TB/Projects/invoice.pdf")
        )
        let renamed = try await provider.rename(
            at: URL(fileURLWithPath: "/Volumes/Seagate2TB/Projects/invoice.pdf"),
            to: "invoice-final.pdf"
        )
        try await provider.remove(at: renamed, moveToTrash: true)

        let requests = await executor.recordedRequests
        #expect(requests.count == 4)
        #expect(requests[0].executablePath.hasSuffix("/ntfsmkdir"))
        #expect(requests[0].arguments == ["disk4s1", "/Projects"])
        #expect(requests[1].executablePath.hasSuffix("/ntfscp"))
        #expect(requests[1].arguments == ["disk4s1", "/Users/akil/Desktop/invoice.pdf", "/Projects/invoice.pdf"])
        #expect(requests[2].executablePath.hasSuffix("/ntfsmv"))
        #expect(requests[2].arguments == ["disk4s1", "/Projects/invoice.pdf", "/Projects/invoice-final.pdf"])
        #expect(requests[3].executablePath.hasSuffix("/ntfsrm"))
        #expect(requests[3].arguments == ["disk4s1", "/Projects/invoice-final.pdf"])
    }

    @Test("Seagate 2TB hibernated or dirty NTFS unconditionally blocks writes to prevent corruption")
    func seagate2TB_HibernatedOrDirtyNTFS_RefusesWrites() async throws {
        for blockedAccess in [VolumeMountAccess.readOnlyHibernated, .readOnlyDirty, .readOnlyWriteProtected] {
            let volume = VolumeInfo(
                id: "/Volumes/Seagate2TB",
                name: "Seagate 2TB",
                mountURL: URL(fileURLWithPath: "/Volumes/Seagate2TB"),
                filesystemType: .ntfs,
                mountAccess: blockedAccess,
                mediaKind: .externalHDD,
                totalBytes: 2_000_000_000_000,
                freeBytes: 500_000_000_000,
                isEjectable: true,
                bsdIdentifier: "disk4s1"
            )
            let executor = ScenarioMockNTFSExecutor()
            let provider = DirectNTFSProvider(volume: volume, executor: executor)

            #expect(provider.isWriteAllowed == false)
            await #expect(throws: DirectNTFSError.self) {
                try await provider.copyLocalFile(
                    from: URL(fileURLWithPath: "/tmp/test.txt"),
                    to: URL(fileURLWithPath: "/Volumes/Seagate2TB/test.txt")
                )
            }
            let executedCount = await executor.recordedRequests.count
            #expect(executedCount == 0)
        }
    }

    @Test("Unreadable 500GB SSD triggers DO NOT INITIALIZE warning and classifies fsck_exfat -n dry-run")
    func unreadable500GBSSD_TriggersSafetyBannerAndExFATClassification() {
        let ssd500 = VolumeInfo(
            id: "bsd-disk5s1",
            name: "Unmounted Disk (disk5s1)",
            mountURL: nil,
            filesystemType: .exFAT,
            mountAccess: .unmounted,
            mediaKind: .externalSSD,
            totalBytes: 500_107_862_016,
            freeBytes: 0,
            isEjectable: true,
            bsdIdentifier: "disk5s1",
            busDescription: "Microsoft Basic Data"
        )

        let report = DiagnosticRuleEvaluator.evaluate(volume: ssd500)
        #expect(report.doNotInitializeWarning == true)
        #expect(report.severity == .critical || report.severity == .warning)

        let dirtyOutput = """
        ** /dev/rdisk5s1 (NO WRITE)
        ** Checking file system.
        Volume was not properly unmounted. Some data may be corrupt.
        """
        let parsed = ExFATCheckRunner.parseOutput(dirtyOutput, exitCode: 1, deviceIdentifier: "disk5s1")
        #expect(parsed.wasDryRun == true)
        #expect(parsed.status == .dirtyBit)
    }

    @Test("Copy-Off Convert Planner refuses conversion when backup drive lacks safety margin")
    func copyOffPlanner_BlocksInsufficientSpace() {
        let ssd500 = VolumeInfo(
            id: "/Volumes/SSD500",
            name: "SSD 500GB",
            mountURL: URL(fileURLWithPath: "/Volumes/SSD500"),
            filesystemType: .ntfs,
            mountAccess: .readOnlyNativeNTFS,
            mediaKind: .externalSSD,
            totalBytes: 500_000_000_000,
            freeBytes: 100_000_000_000, // 400GB used
            isEjectable: true,
            bsdIdentifier: "disk5s1"
        )

        let plan = CopyOffConvertPlanner.buildPlan(
            for: ssd500,
            backupDestinationURL: URL(fileURLWithPath: "/Volumes/SmallUSB"),
            targetFormat: .exFAT,
            backupFreeBytes: 250_000_000_000,
            typedConfirmationName: "SSD 500GB"
        )
        #expect(plan.canProceed == false)
    }
}
