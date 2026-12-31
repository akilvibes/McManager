// SPDX-License-Identifier: MIT
import McFilesCore
import McFilesTransfers
import Testing

@Suite("McFilesTransfers Unit Tests")
struct McFilesTransfersTests {
    @Test("Preflight validates free space and FAT32 4 GiB limit")
    func preflightChecks() {
        #expect(TransferPreflight.validateFreeSpace(requiredBytes: 1_000, availableBytes: 2_000))
        #expect(!TransferPreflight.validateFreeSpace(requiredBytes: 5_000, availableBytes: 2_000))

        let fiveGB: Int64 = 5 * 1024 * 1024 * 1024
        #expect(TransferPreflight.exceedsFAT32Limit(fileSizeBytes: fiveGB, maxBytes: FilesystemType.fat32.maxSingleFileBytes))
        #expect(!TransferPreflight.exceedsFAT32Limit(fileSizeBytes: fiveGB, maxBytes: FilesystemType.exFAT.maxSingleFileBytes))
    }

    @Test("TransferJobSnapshot computes progress fraction cleanly")
    func snapshotProgress() {
        let job = TransferJobSnapshot(
            operation: .copy,
            title: "Copying Footage",
            state: .running,
            bytesCompleted: 500,
            bytesTotal: 1_000
        )
        #expect(job.fractionCompleted == 0.5)
    }
}
