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

    private func makeTempDirectory() throws -> URL {
        let url = FileManager().temporaryDirectory
            .appendingPathComponent("McFilesTransferTests-\(UUID().uuidString)")
        try FileManager().createDirectory(at: url, withIntermediateDirectories: true, attributes: nil)
        return url
    }
}
