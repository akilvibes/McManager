// SPDX-License-Identifier: MIT
import Foundation
import McFilesCore
import McFilesFileSystem
import McFilesTransfers
import Testing

@Suite("McFilesTransfers Unit Tests")
struct McFilesTransfersTests {
    @Test("Preflight validates free space and FAT32 4 GiB limit")
    func preflightChecks() {
        #expect(TransferPreflight.validateFreeSpace(requiredBytes: 1_000, availableBytes: 2_000))
        #expect(!TransferPreflight.validateFreeSpace(requiredBytes: 5_000, availableBytes: 2_000))

        let fiveGB: Int64 = 5 * 1024 * 1024 * 1024
        #expect(
            TransferPreflight.exceedsFAT32Limit(
                fileSizeBytes: fiveGB,
                maxBytes: FilesystemType.fat32.maxSingleFileBytes
            )
        )
        #expect(
            !TransferPreflight.exceedsFAT32Limit(
                fileSizeBytes: fiveGB,
                maxBytes: FilesystemType.exFAT.maxSingleFileBytes
            )
        )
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

    @Test("ChecksumService matches known CRC-32 and CryptoKit digest vectors")
    func checksumKnownVectors() async throws {
        let empty = Data()
        let vector = Data("123456789".utf8)

        #expect(try ChecksumService.digest(of: empty, algorithm: .crc32) == "00000000")
        #expect(try ChecksumService.digest(of: vector, algorithm: .crc32) == "cbf43926")

        #if canImport(CryptoKit)
        #expect(
            try ChecksumService.digest(of: vector, algorithm: .md5)
                == "25f9e794323b453885f5181f1b624d0b"
        )
        #expect(
            try ChecksumService.digest(of: vector, algorithm: .sha1)
                == "f7c3bc1d808e04732adf679965ccc34ca7ae3441"
        )
        #expect(
            try ChecksumService.digest(of: vector, algorithm: .sha256)
                == "15e2b0d3c33891ebb0f1ef609ec419420c20e320ce94c65fbc8c3312448eb225"
        )

        let tempDir = try makeTempDirectory()
        defer { try? FileManager().removeItem(at: tempDir) }
        let fileURL = tempDir.appendingPathComponent("vector.txt")
        try vector.write(to: fileURL)

        let sha256 = try await ChecksumService.digest(ofFileAt: fileURL, algorithm: .sha256)
        #expect(sha256 == "15e2b0d3c33891ebb0f1ef609ec419420c20e320ce94c65fbc8c3312448eb225")
        let matches = try await ChecksumService.verify(
            fileAt: fileURL,
            matches: sha256.uppercased(),
            algorithm: .sha256
        )
        #expect(matches)
        #endif
    }

    @Test("TransferEngine performs adaptive chunked copy and skips macOS metadata files")
    func chunkedCopyAndMetadataFilter() async throws {
        let tempDir = try makeTempDirectory()
        defer { try? FileManager().removeItem(at: tempDir) }

        let sourceDir = tempDir.appendingPathComponent("src")
        let destDir = tempDir.appendingPathComponent("dst")
        try FileManager().createDirectory(at: sourceDir, withIntermediateDirectories: true)

        let largeURL = sourceDir.appendingPathComponent("clip.bin")
        let largeData = Data(repeating: 0x5A, count: 2_500_000)
        try largeData.write(to: largeURL)
        try Data("junk".utf8).write(to: sourceDir.appendingPathComponent(".DS_Store"))
        try Data("sidecar".utf8).write(to: sourceDir.appendingPathComponent("._clip.bin"))

        #expect(TransferEngine.adaptiveBufferSize(forFileSize: 1_024) == 1_048_576)
        #expect(TransferEngine.adaptiveBufferSize(forFileSize: 32 * 1_048_576) == 2 * 1_048_576)
        #expect(TransferEngine.adaptiveBufferSize(forFileSize: 512 * 1_048_576) == 4_194_304)

        let engine = TransferEngine()
        #if canImport(CryptoKit)
        let options = TransferOptions(skipMacMetadata: true, verifyChecksum: true, checksumAlgorithm: .sha256)
        #else
        let options = TransferOptions(skipMacMetadata: true, verifyChecksum: true, checksumAlgorithm: .crc32)
        #endif
        let result = try await engine.copy(sources: [sourceDir], to: destDir, options: options)

        #expect(result.state == .completed)
        let copiedFile = destDir.appendingPathComponent("src/clip.bin")
        #expect(FileManager().fileExists(atPath: copiedFile.path))
        #expect(!FileManager().fileExists(atPath: destDir.appendingPathComponent("src/.DS_Store").path))
        #expect(!FileManager().fileExists(atPath: destDir.appendingPathComponent("src/._clip.bin").path))
        #expect(try Data(contentsOf: copiedFile) == largeData)
    }

    @Test("TransferEngine verified cross-volume move deletes source only after integrity check")
    func verifiedCrossVolumeMove() async throws {
        let tempDir = try makeTempDirectory()
        defer { try? FileManager().removeItem(at: tempDir) }

        let srcFile = tempDir.appendingPathComponent("master.mov")
        let destDir = tempDir.appendingPathComponent("dest")
        let payload = Data(repeating: 0x3C, count: 1_200_000)
        try payload.write(to: srcFile)

        let engine = TransferEngine()
        let options = TransferOptions(
            conflictResolution: .replace,
            verifyChecksum: true,
            checksumAlgorithm: .crc32,
            forceCrossVolumeMove: true
        )
        let result = try await engine.move(sources: [srcFile], to: destDir, options: options)
        let finalFile = destDir.appendingPathComponent("master.mov")
        let partialFile = TransferEngine.partialURL(for: finalFile)

        #expect(result.state == .completed)
        #expect(result.finalURLs == [finalFile])
        #expect(!FileManager().fileExists(atPath: srcFile.path))
        #expect(!FileManager().fileExists(atPath: partialFile.path))
        #expect(try Data(contentsOf: finalFile) == payload)
    }

    @Test("Conflict resolution Keep Both auto-numbers colliding filenames cleanly")
    func keepBothNaming() async throws {
        let tempDir = try makeTempDirectory()
        defer { try? FileManager().removeItem(at: tempDir) }

        let existing = tempDir.appendingPathComponent("report.pdf")
        try Data("v1".utf8).write(to: existing)

        let second = TransferEngine.uniqueDestinationURL(for: existing)
        #expect(second.lastPathComponent == "report (2).pdf")
        try Data("v2".utf8).write(to: second)

        let third = TransferEngine.uniqueDestinationURL(for: existing)
        #expect(third.lastPathComponent == "report (3).pdf")

        let dotfile = tempDir.appendingPathComponent(".env")
        try Data("A=1".utf8).write(to: dotfile)
        #expect(TransferEngine.uniqueDestinationURL(for: dotfile).lastPathComponent == ".env (2)")

        let srcDir = tempDir.appendingPathComponent("incoming")
        try FileManager().createDirectory(at: srcDir, withIntermediateDirectories: true)
        let srcFile = srcDir.appendingPathComponent("report.pdf")
        try Data("v3".utf8).write(to: srcFile)

        let engine = TransferEngine()
        let result = try await engine.copy(
            sources: [srcFile],
            to: tempDir,
            options: TransferOptions(conflictResolution: .keepBoth)
        )
        #expect(result.finalURLs.first?.lastPathComponent == "report (3).pdf")
    }

    @Test("TransferEngine cancel cleans up .mcfiles-partial files and preserves source")
    func cancelCleansUpPartialFiles() async throws {
        let tempDir = try makeTempDirectory()
        defer { try? FileManager().removeItem(at: tempDir) }

        let srcFile = tempDir.appendingPathComponent("big.dat")
        let destDir = tempDir.appendingPathComponent("out")
        try Data(repeating: 0xAB, count: 4_000_000).write(to: srcFile)

        let engine = TransferEngine()
        let jobID = await engine.startCopy(
            sources: [srcFile],
            to: destDir,
            options: TransferOptions(preferredBufferSize: 1_048_576)
        )
        await engine.cancel(jobID: jobID)

        let finalSnapshot = await engine.snapshot(for: jobID)
        #expect(finalSnapshot?.state == .cancelled)
        #expect(FileManager().fileExists(atPath: srcFile.path))

        let outEntries = (try? FileManager().contentsOfDirectory(atPath: destDir.path)) ?? []
        #expect(!outEntries.contains(where: { $0.hasSuffix(".mcfiles-partial") }))
    }

    @Test("UndoJournal enforces 100-entry cap and executes undo/redo with LocalFileSystemProvider")
    func undoJournalBehavior() async throws {
        let journal = UndoJournal(maxCapacity: 100)
        for index in 0..<105 {
            await journal.push(
                UndoRecord(
                    kind: .createFile,
                    destinationURL: URL(fileURLWithPath: "/tmp/file_\(index).txt")
                )
            )
        }
        #expect(await journal.undoCount == 100)
        #expect(await journal.nextUndoRecord?.destinationURL.lastPathComponent == "file_104.txt")

        let popped = await journal.popUndo()
        #expect(popped?.destinationURL.lastPathComponent == "file_104.txt")
        #expect(await journal.redoCount == 1)

        // Pushing a new record clears redo stack.
        await journal.push(
            UndoRecord(
                kind: .createDirectory,
                destinationURL: URL(fileURLWithPath: "/tmp/new_dir")
            )
        )
        #expect(await journal.redoCount == 0)

        let tempDir = try makeTempDirectory()
        defer { try? FileManager().removeItem(at: tempDir) }

        let provider = LocalFileSystemProvider()
        let liveJournal = UndoJournal()
        let createdFile = tempDir.appendingPathComponent("alpha.txt")
        try await provider.createFile(at: createdFile, contents: Data("abc".utf8))
        await liveJournal.push(UndoRecord(kind: .createFile, destinationURL: createdFile))

        let renamedURL = try await provider.rename(at: createdFile, to: "beta.txt")
        await liveJournal.push(
            UndoRecord(kind: .rename, sourceURL: createdFile, destinationURL: renamedURL)
        )

        _ = try await liveJournal.undo(using: provider)
        #expect(FileManager().fileExists(atPath: createdFile.path))
        #expect(!FileManager().fileExists(atPath: renamedURL.path))

        _ = try await liveJournal.redo(using: provider)
        #expect(FileManager().fileExists(atPath: renamedURL.path))

        _ = try await liveJournal.undo(using: provider)
        _ = try await liveJournal.undo(using: provider)
        #expect(!FileManager().fileExists(atPath: createdFile.path))
    }

    @Test("DuplicateFinderService detects exact duplicates sorted by wastedBytes")
    func duplicateFinderExactAndWastedBytes() async throws {
        let tempDir = try makeTempDirectory()
        defer { try? FileManager().removeItem(at: tempDir) }

        let subDir = tempDir.appendingPathComponent("nested")
        try FileManager().createDirectory(at: subDir, withIntermediateDirectories: true)

        // Three copies of 500 bytes -> wastedBytes = 1,000.
        let largePayload = Data(repeating: 0x42, count: 500)
        let copyA = tempDir.appendingPathComponent("a.bin")
        let copyB = subDir.appendingPathComponent("b.bin")
        let copyC = subDir.appendingPathComponent("c.bin")
        try largePayload.write(to: copyA)
        try largePayload.write(to: copyB)
        try largePayload.write(to: copyC)

        // Two copies of 200 bytes -> wastedBytes = 200.
        let smallPayload = Data(repeating: 0x7E, count: 200)
        let small1 = tempDir.appendingPathComponent("s1.bin")
        let small2 = subDir.appendingPathComponent("s2.bin")
        try smallPayload.write(to: small1)
        try smallPayload.write(to: small2)

        // Unique file of 750 bytes -> ignored.
        try Data(repeating: 0x11, count: 750).write(to: tempDir.appendingPathComponent("unique.bin"))

        let service = DuplicateFinderService()
        let groups = try await service.findDuplicates(in: [tempDir])

        #expect(groups.count == 2)
        #expect(groups[0].fileSizeBytes == 500)
        #expect(groups[0].files.count == 3)
        #expect(groups[0].wastedBytes == 1_000)
        #expect(groups[0].files == [copyA, copyB, copyC].sorted { $0.path < $1.path })

        #expect(groups[1].fileSizeBytes == 200)
        #expect(groups[1].files.count == 2)
        #expect(groups[1].wastedBytes == 200)
        #expect(groups[1].files == [small1, small2].sorted { $0.path < $1.path })
    }

    @Test("DuplicateFinderService rejects same-size differences in Stage 2 and middle differences in Stage 3")
    func duplicateFinderStage2AndStage3Rejections() async throws {
        let tempDir = try makeTempDirectory()
        defer { try? FileManager().removeItem(at: tempDir) }

        // Stage 2 rejection: same size (1,500 bytes), different content.
        let stage2A = tempDir.appendingPathComponent("s2_a.dat")
        let stage2B = tempDir.appendingPathComponent("s2_b.dat")
        try Data(repeating: 0xAA, count: 1_500).write(to: stage2A)
        try Data(repeating: 0xBB, count: 1_500).write(to: stage2B)

        // Stage 3 rejection: files > 2 * partialHashSampleBytes (4,096 > 2 * 1,024)
        // with identical 1,024-byte head and tail, differing only in the middle.
        let head = Data(repeating: 0x12, count: 1_024)
        let tail = Data(repeating: 0x34, count: 1_024)
        var middleA = head
        middleA.append(Data(repeating: 0x55, count: 2_048))
        middleA.append(tail)

        var middleB = head
        middleB.append(Data(repeating: 0x66, count: 2_048))
        middleB.append(tail)

        let stage3A = tempDir.appendingPathComponent("s3_a.dat")
        let stage3B = tempDir.appendingPathComponent("s3_b.dat")
        try middleA.write(to: stage3A)
        try middleB.write(to: stage3B)

        // True large duplicate (> 2 * 1,024) must still confirm in Stage 3.
        let stage3Copy = tempDir.appendingPathComponent("s3_a_copy.dat")
        try middleA.write(to: stage3Copy)

        let options = DuplicateScanOptions(
            partialHashSampleBytes: 1_024,
            algorithm: .crc32
        )
        let service = DuplicateFinderService()
        let groups = try await service.findDuplicates(in: [tempDir], options: options)

        #expect(groups.count == 1)
        #expect(groups[0].fileSizeBytes == 4_096)
        #expect(groups[0].wastedBytes == 4_096)
        #expect(groups[0].files == [stage3A, stage3Copy].sorted { $0.path < $1.path })
    }

    @Test("DuplicateFinderService handles metadata skip, zero-byte files, and symlink loops")
    func duplicateFinderMetadataEmptyAndSymlinks() async throws {
        let tempDir = try makeTempDirectory()
        defer { try? FileManager().removeItem(at: tempDir) }

        let dirA = tempDir.appendingPathComponent("dirA")
        let dirB = tempDir.appendingPathComponent("dirB")
        try FileManager().createDirectory(at: dirA, withIntermediateDirectories: true)
        try FileManager().createDirectory(at: dirB, withIntermediateDirectories: true)

        // Identical macOS metadata files.
        let metaPayload = Data("ds-store-data".utf8)
        try metaPayload.write(to: dirA.appendingPathComponent(".DS_Store"))
        try metaPayload.write(to: dirB.appendingPathComponent(".DS_Store"))
        try metaPayload.write(to: dirA.appendingPathComponent("._photo.jpg"))
        try metaPayload.write(to: dirB.appendingPathComponent("._photo.jpg"))

        // Identical zero-byte files.
        try Data().write(to: dirA.appendingPathComponent("empty1.txt"))
        try Data().write(to: dirB.appendingPathComponent("empty2.txt"))

        // Symlink loop pointing back to tempDir and symlink to a file.
        try FileManager().createSymbolicLink(
            at: dirA.appendingPathComponent("loop"),
            withDestinationURL: tempDir
        )

        let service = DuplicateFinderService()

        // Default options skip metadata and zero-byte files.
        let defaultGroups = try await service.findDuplicates(in: [tempDir])
        #expect(defaultGroups.isEmpty)

        // Enabling includeEmptyFiles groups empty files with wastedBytes == 0.
        let withEmpty = try await service.findDuplicates(
            in: [tempDir],
            options: DuplicateScanOptions(includeEmptyFiles: true, skipMacMetadata: true)
        )
        #expect(withEmpty.count == 1)
        #expect(withEmpty[0].fileSizeBytes == 0)
        #expect(withEmpty[0].wastedBytes == 0)
        #expect(withEmpty[0].files.count == 2)

        // Disabling skipMacMetadata includes .DS_Store and ._ sidecars.
        let withMetadata = try await service.findDuplicates(
            in: [tempDir],
            options: DuplicateScanOptions(includeEmptyFiles: false, skipMacMetadata: false)
        )
        #expect(withMetadata.count == 1)
        #expect(withMetadata[0].files.count == 4)
        #expect(withMetadata[0].wastedBytes == Int64(metaPayload.count) * 3)
    }

    private func makeTempDirectory() throws -> URL {
        let url = FileManager().temporaryDirectory
            .appendingPathComponent("McFilesTransferTests-\(UUID().uuidString)")
        try FileManager().createDirectory(at: url, withIntermediateDirectories: true, attributes: nil)
        return url
    }
}
