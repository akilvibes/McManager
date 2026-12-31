// SPDX-License-Identifier: MIT
#if canImport(Darwin)
import Darwin
#elseif canImport(Glibc)
import Glibc
#endif
import Foundation
import McFilesCore
import McFilesFileSystem
import Testing

@Suite("McFilesFileSystem Unit Tests")
struct McFilesFileSystemTests {
    @Test("LocalFileSystemProvider streams batches of 250 items and filters hidden files")
    func streamingBatchListingAndHiddenFilter() async throws {
        let tempDir = try makeTempDirectory()
        defer { try? FileManager().removeItem(at: tempDir) }

        let totalVisible = 520
        for index in 0..<totalVisible {
            let fileURL = tempDir.appendingPathComponent("item_\(index).txt")
            try Data("x".utf8).write(to: fileURL)
        }
        try Data("secret".utf8).write(to: tempDir.appendingPathComponent(".hidden"))

        let provider = LocalFileSystemProvider(batchSize: 250)
        var visibleBatches: [[FileItem]] = []
        for try await batch in provider.listDirectory(at: tempDir, includeHidden: false) {
            visibleBatches.append(batch)
        }

        let visibleItems = visibleBatches.flatMap { $0 }
        #expect(visibleItems.count == totalVisible)
        #expect(visibleBatches.count == 3)
        #expect(visibleBatches[0].count == 250)
        #expect(visibleBatches[1].count == 250)
        #expect(visibleBatches[2].count == 20)
        #expect(!visibleItems.contains(where: { $0.name == ".hidden" }))

        var allItems: [FileItem] = []
        for try await batch in provider.listDirectory(at: tempDir, includeHidden: true) {
            allItems.append(contentsOf: batch)
        }
        #expect(allItems.count == totalVisible + 1)
        #expect(allItems.contains(where: { $0.name == ".hidden" }))
    }

    @Test("LocalFileSystemProvider handles CRUD, stat, POSIX permissions, and errors")
    func crudAndPermissions() async throws {
        let tempDir = try makeTempDirectory()
        defer { try? FileManager().removeItem(at: tempDir) }

        let provider = LocalFileSystemProvider()
        let folder = tempDir.appendingPathComponent("Docs")
        try await provider.createDirectory(at: folder)

        let fileURL = folder.appendingPathComponent("notes.txt")
        let payload = Data("hello mcfiles".utf8)
        try await provider.createFile(at: fileURL, contents: payload)

        _ = fileURL.path.withCString { chmod($0, 0o644) }
        let fileStat = try await provider.stat(at: fileURL)
        #expect(fileStat.kind == .file)
        #expect(fileStat.sizeBytes == Int64(payload.count))
        #expect(fileStat.posixPermissions == 0o644)

        let renamedURL = try await provider.rename(at: fileURL, to: "renamed.txt")
        #expect(renamedURL.lastPathComponent == "renamed.txt")
        #expect(FileManager().fileExists(atPath: renamedURL.path))

        await #expect(throws: LocalFileSystemError.invalidName("bad/name")) {
            _ = try await provider.rename(at: renamedURL, to: "bad/name")
        }

        try await provider.remove(at: renamedURL, moveToTrash: false)
        await #expect(throws: LocalFileSystemError.notFound(renamedURL)) {
            _ = try await provider.stat(at: renamedURL)
        }
    }

    @Test("calculateDirectorySize terminates cleanly on symlink loops and computes exact bytes")
    func directorySizeSymlinkLoopSafe() async throws {
        let tempDir = try makeTempDirectory()
        defer { try? FileManager().removeItem(at: tempDir) }

        let subDir = tempDir.appendingPathComponent("sub")
        try FileManager().createDirectory(at: subDir, withIntermediateDirectories: true)
        try Data(repeating: 0x41, count: 1_000).write(to: tempDir.appendingPathComponent("root.bin"))
        try Data(repeating: 0x42, count: 2_500).write(to: subDir.appendingPathComponent("nested.bin"))

        // Create a cyclic symlink pointing back to root.
        let loopLink = subDir.appendingPathComponent("loop_to_root")
        try FileManager().createSymbolicLink(at: loopLink, withDestinationURL: tempDir)

        let provider = LocalFileSystemProvider()
        let total = try await provider.calculateDirectorySize(at: tempDir)
        #expect(total == 3_500)
    }

    @Test("MetadataHygieneGuard detects macOS clutter, Windows-illegal names, and FAT32 limits")
    func hygieneGuardScanAndFilter() {
        let fiveGB: Int64 = 5 * 1024 * 1024 * 1024
        let items = [
            FileItem(url: URL(fileURLWithPath: "/tmp/._photo.jpg"), kind: .file, sizeBytes: 4_096),
            FileItem(url: URL(fileURLWithPath: "/tmp/.DS_Store"), kind: .file, sizeBytes: 6_148),
            FileItem(url: URL(fileURLWithPath: "/tmp/report:2026?.pdf"), kind: .file, sizeBytes: 1_000),
            FileItem(url: URL(fileURLWithPath: "/tmp/CON.txt"), kind: .file, sizeBytes: 100),
            FileItem(url: URL(fileURLWithPath: "/tmp/backup.iso"), kind: .file, sizeBytes: fiveGB),
            FileItem(url: URL(fileURLWithPath: "/tmp/clean.jpg"), kind: .file, sizeBytes: 2_000)
        ]

        let filteredNTFS = MetadataHygieneGuard.filterItems(items, targetFilesystem: .ntfs)
        #expect(filteredNTFS.count == 4)
        #expect(!filteredNTFS.contains(where: { $0.name == "._photo.jpg" || $0.name == ".DS_Store" }))

        let keptAPFS = MetadataHygieneGuard.filterItems(items, targetFilesystem: .apfs)
        #expect(keptAPFS.count == items.count)

        let report = MetadataHygieneGuard.scan(items: items, targetFilesystem: .fat32)
        #expect(!report.isClean)
        #expect(report.metadataIssues.count == 2)
        #expect(report.reclaimableMetadataBytes == 10_244)
        #expect(report.illegalNameIssues.count == 2)
        #expect(report.fileSizeLimitIssues.count == 1)
    }

    @Test("RecursiveSearchEngine respects depth, extensions, regex, and UTF-8 content matching")
    func recursiveSearchFeatures() async throws {
        let tempDir = try makeTempDirectory()
        defer { try? FileManager().removeItem(at: tempDir) }

        let nested = tempDir.appendingPathComponent("a/b")
        try FileManager().createDirectory(at: nested, withIntermediateDirectories: true)

        try Data("Swift 6 strict concurrency".utf8).write(to: tempDir.appendingPathComponent("readme.md"))
        try Data("needle inside nested note".utf8).write(to: nested.appendingPathComponent("deep.txt"))
        try Data([0x00, 0x01, 0x02]).write(to: tempDir.appendingPathComponent("binary.bin"))

        let engine = RecursiveSearchEngine(maxConcurrentWorkers: 2)

        // Depth 0 should see readme.md but not a/b/deep.txt.
        var depthResults: [SearchResult] = []
        let depthQuery = SearchQuery(extensions: ["md", ".txt"], maxDepth: 0)
        for try await hit in engine.search(in: tempDir, query: depthQuery) {
            depthResults.append(hit)
        }
        #expect(depthResults.map(\.item.name) == ["readme.md"])

        // Content search finds "needle" inside deep.txt with snippet.
        var contentResults: [SearchResult] = []
        let contentQuery = SearchQuery(text: "needle", matchContent: true)
        for try await hit in engine.search(in: tempDir, query: contentQuery) {
            contentResults.append(hit)
        }
        #expect(contentResults.count == 1)
        #expect(contentResults.first?.item.name == "deep.txt")
        #expect(contentResults.first?.matchedContentSnippet?.contains("needle") == true)

        // Invalid regex throws SearchError.invalidRegex.
        await #expect(throws: SearchError.self) {
            let badQuery = SearchQuery(text: "[unclosed", useRegex: true)
            for try await _ in engine.search(in: tempDir, query: badQuery) {}
        }

        // Spotlight argument builder never invokes /bin/sh.
        let args = RecursiveSearchEngine.spotlightArguments(
            in: tempDir,
            query: SearchQuery(text: "report", extensions: ["pdf"])
        )
        #expect(args.first == "-onlyin")
        #expect(args.count == 3)
    }

    @Test("ArchiveService zip-slip guard, format detection, and unzip output parser")
    func archiveValidationAndParsing() throws {
        #expect(ArchiveFormat.detect(from: URL(fileURLWithPath: "/tmp/a.tar.gz")) == .tarGz)
        #expect(ArchiveFormat.detect(from: URL(fileURLWithPath: "/tmp/a.tgz")) == .tarGz)
        #expect(ArchiveFormat.detect(from: URL(fileURLWithPath: "/tmp/a.zip")) == .zip)
        #expect(ArchiveFormat.detect(from: URL(fileURLWithPath: "/tmp/a.7z")) == .sevenZip)
        #expect(ArchiveFormat.detect(from: URL(fileURLWithPath: "/tmp/a.rar")) == .rar)
        #expect(ArchiveFormat.detect(from: URL(fileURLWithPath: "/tmp/a.tar")) == .tar)

        #expect(ArchiveService.isSafeEntryPath("docs/readme.md"))
        #expect(ArchiveService.isSafeEntryPath("folder/sub/file (1).txt"))
        #expect(!ArchiveService.isSafeEntryPath(""))
        #expect(!ArchiveService.isSafeEntryPath("../evil.txt"))
        #expect(!ArchiveService.isSafeEntryPath("a/../../etc/passwd"))
        #expect(!ArchiveService.isSafeEntryPath("/etc/passwd"))
        #expect(!ArchiveService.isSafeEntryPath("..\\windows\\system32\\cmd.exe"))
        #expect(!ArchiveService.isSafeEntryPath("C:\\temp\\escape.txt"))
        #expect(!ArchiveService.isSafeEntryPath("bad\0name.txt"))

        let root = URL(fileURLWithPath: "/tmp/extract-root")
        let safeURL = try ArchiveService.validateExtractDestination(entryPath: "sub/item.txt", destinationRoot: root)
        #expect(safeURL.path == "/tmp/extract-root/sub/item.txt")
        #expect(throws: ArchiveError.unsafePath(entryPath: "../escape.txt")) {
            _ = try ArchiveService.validateExtractDestination(entryPath: "../escape.txt", destinationRoot: root)
        }

        let sample = """
        Archive:  demo.zip
          Length      Date    Time    Name
        ---------  ---------- -----   ----
                0  01-15-2026 10:30   docs/
             1234  01-15-2026 10:31   docs/my report.pdf
        ---------                     -------
             1234                     2 files
        """
        let parsed = ArchiveService.parseUnzipListOutput(sample)
        #expect(parsed.count == 2)
        #expect(parsed[0].isDirectory)
        #expect(parsed[0].path == "docs/")
        #expect(!parsed[1].isDirectory)
        #expect(parsed[1].sizeBytes == 1_234)
        #expect(parsed[1].path == "docs/my report.pdf")
    }

    #if os(macOS)
    @Test("ArchiveService round-trips zip creation, listing, and extraction on macOS")
    func archiveRoundTripMacOS() async throws {
        let tempDir = try makeTempDirectory()
        defer { try? FileManager().removeItem(at: tempDir) }

        let srcFile = tempDir.appendingPathComponent("hello.txt")
        try Data("zip roundtrip".utf8).write(to: srcFile)
        let archiveURL = tempDir.appendingPathComponent("test.zip")
        let extractDir = tempDir.appendingPathComponent("out")

        try await ArchiveService.createZip(from: [srcFile], to: archiveURL)
        let entries = try await ArchiveService.listEntries(in: archiveURL)
        #expect(entries.contains(where: { $0.path == "hello.txt" }))

        try await ArchiveService.extract(archiveURL: archiveURL, to: extractDir)
        let extracted = try Data(contentsOf: extractDir.appendingPathComponent("hello.txt"))
        #expect(String(data: extracted, encoding: .utf8) == "zip roundtrip")
    }
    #endif

    private func makeTempDirectory() throws -> URL {
        let url = FileManager().temporaryDirectory
            .appendingPathComponent("McFilesFSTests-\(UUID().uuidString)")
        try FileManager().createDirectory(at: url, withIntermediateDirectories: true, attributes: nil)
        return url
    }
}
