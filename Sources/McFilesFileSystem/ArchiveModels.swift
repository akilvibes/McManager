// SPDX-License-Identifier: MIT
import Foundation

/// Archive container formats recognized by McFiles.
public enum ArchiveFormat: String, Sendable, Codable, Equatable, CaseIterable {
    case zip
    case tar
    case tarGz
    case sevenZip
    case rar

    public var fileExtensions: [String] {
        switch self {
        case .zip: return ["zip"]
        case .tar: return ["tar"]
        case .tarGz: return ["tar.gz", "tgz"]
        case .sevenZip: return ["7z"]
        case .rar: return ["rar"]
        }
    }

    public var defaultExtension: String {
        switch self {
        case .zip: return "zip"
        case .tar: return "tar"
        case .tarGz: return "tar.gz"
        case .sevenZip: return "7z"
        case .rar: return "rar"
        }
    }

    /// True when McFiles provides built-in inspect/extract/create support on macOS.
    public var supportsNativeReadWrite: Bool {
        self == .zip
    }

    /// Detects archive format from a file URL, checking compound `.tar.gz` before single extensions.
    public static func detect(from url: URL) -> ArchiveFormat? {
        let lowerName = url.lastPathComponent.lowercased()
        if lowerName.hasSuffix(".tar.gz") || lowerName.hasSuffix(".tgz") {
            return .tarGz
        }
        let ext = url.pathExtension.lowercased()
        switch ext {
        case "zip": return .zip
        case "tar": return .tar
        case "7z": return .sevenZip
        case "rar": return .rar
        default: return nil
        }
    }
}

/// Metadata entry inside an archive container.
public struct ArchiveEntry: Identifiable, Hashable, Sendable, Codable {
    public let id: String
    public let path: String
    public let sizeBytes: Int64
    public let isDirectory: Bool
    public let modifiedAt: Date?

    public init(
        path: String,
        sizeBytes: Int64 = 0,
        isDirectory: Bool = false,
        modifiedAt: Date? = nil
    ) {
        self.id = path
        self.path = path
        self.sizeBytes = sizeBytes
        self.isDirectory = isDirectory
        self.modifiedAt = modifiedAt
    }
}

/// Errors produced by `ArchiveService`.
public enum ArchiveError: LocalizedError, Sendable, Equatable {
    case unsupportedFormat(ArchiveFormat)
    case unsupportedPlatform(String)
    case archiveNotFound(URL)
    case unsafePath(entryPath: String)
    case commandFailed(tool: String, exitCode: Int32, stderr: String)
    case emptySourceList

    public var errorDescription: String? {
        switch self {
        case .unsupportedFormat(let format):
            return "Archive format is not yet supported for this operation: \(format.rawValue)"
        case .unsupportedPlatform(let reason):
            return reason
        case .archiveNotFound(let url):
            return "Archive file does not exist: \(url.path)"
        case .unsafePath(let entryPath):
            return "Blocked unsafe archive entry path (zip-slip protection): \(entryPath)"
        case .commandFailed(let tool, let exitCode, let stderr):
            let detail = stderr.trimmingCharacters(in: .whitespacesAndNewlines)
            return detail.isEmpty
                ? "\(tool) failed with exit code \(exitCode)"
                : "\(tool) failed (\(exitCode)): \(detail)"
        case .emptySourceList:
            return "Cannot create an archive from an empty source list"
        }
    }
}

/// Safe archive inspection, extraction, and creation with zip-slip path traversal protection.
public enum ArchiveService {
    /// Returns `true` when an archive entry path cannot escape the extraction root.
    public static func isSafeEntryPath(_ entryPath: String) -> Bool {
        guard !entryPath.isEmpty, !entryPath.contains("\0") else {
            return false
        }
        if entryPath.hasPrefix("/") || entryPath.hasPrefix("\\") {
            return false
        }
        let normalized = entryPath.replacingOccurrences(of: "\\", with: "/")
        if hasWindowsDrivePrefix(normalized) {
            return false
        }
        let components = normalized.split(separator: "/", omittingEmptySubsequences: true)
        return !components.contains("..")
    }

    /// Resolves and verifies that `entryPath` stays strictly inside `destinationRoot`.
    public static func validateExtractDestination(
        entryPath: String,
        destinationRoot: URL
    ) throws -> URL {
        guard isSafeEntryPath(entryPath) else {
            throw ArchiveError.unsafePath(entryPath: entryPath)
        }
        let normalized = entryPath.replacingOccurrences(of: "\\", with: "/")
        let root = destinationRoot.standardizedFileURL
        let candidate = root.appendingPathComponent(normalized).standardizedFileURL
        let rootPath = root.path
        let rootPrefix = rootPath.hasSuffix("/") ? rootPath : rootPath + "/"

        guard candidate.path == rootPath || candidate.path.hasPrefix(rootPrefix) else {
            throw ArchiveError.unsafePath(entryPath: entryPath)
        }
        return candidate
    }

    /// Parses standard Info-ZIP `unzip -l` output into `ArchiveEntry` records.
    public static func parseUnzipListOutput(_ output: String) -> [ArchiveEntry] {
        var entries: [ArchiveEntry] = []
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.dateFormat = "MM-dd-yyyy HH:mm"

        let lines = output.split(whereSeparator: \.isNewline)
        for rawLine in lines {
            let trimmed = rawLine.trimmingCharacters(in: .whitespaces)
            guard !trimmed.isEmpty,
                  !trimmed.hasPrefix("Archive:"),
                  !trimmed.hasPrefix("Length"),
                  !trimmed.hasPrefix("---"),
                  let entry = parseUnzipLine(trimmed, dateFormatter: formatter) else {
                continue
            }
            entries.append(entry)
        }
        return entries
    }

    /// Validates every entry against `destinationRoot` before extraction begins.
    public static func validateEntries(_ entries: [ArchiveEntry], destinationRoot: URL) throws {
        for entry in entries {
            _ = try validateExtractDestination(entryPath: entry.path, destinationRoot: destinationRoot)
        }
    }

    #if os(macOS)
    /// Inspects a `.zip` archive via `/usr/bin/unzip -l` using strict argument arrays.
    public static func listEntries(in archiveURL: URL) async throws -> [ArchiveEntry] {
        try validateZipPreconditions(archiveURL)
        let result = try await SubprocessRunner.run(
            executable: "/usr/bin/unzip",
            arguments: ["-l", archiveURL.standardizedFileURL.path]
        )
        return parseUnzipListOutput(result.stdout)
    }

    /// Safely extracts a `.zip` archive after verifying all entries pass zip-slip checks.
    public static func extract(archiveURL: URL, to destinationURL: URL) async throws {
        try validateZipPreconditions(archiveURL)
        let entries = try await listEntries(in: archiveURL)
        try validateEntries(entries, destinationRoot: destinationURL)

        let fileManager = FileManager()
        try fileManager.createDirectory(at: destinationURL, withIntermediateDirectories: true, attributes: nil)

        let unzipArguments = [
            "-q", "-o",
            archiveURL.standardizedFileURL.path,
            "-d", destinationURL.standardizedFileURL.path
        ]
        _ = try await SubprocessRunner.run(
            executable: "/usr/bin/unzip",
            arguments: unzipArguments
        )
    }

    /// Creates a `.zip` archive via `/usr/bin/zip` using strict argument arrays (zero `/bin/sh -c`).
    public static func createZip(from sources: [URL], to destinationURL: URL) async throws {
        guard !sources.isEmpty else {
            throw ArchiveError.emptySourceList
        }
        let destPath = destinationURL.standardizedFileURL.path
        let grouped = Dictionary(grouping: sources) { $0.standardizedFileURL.deletingLastPathComponent() }
        let sortedParents = grouped.keys.sorted { $0.path < $1.path }

        for (index, parent) in sortedParents.enumerated() {
            guard let items = grouped[parent] else { continue }
            var arguments = ["-r", "-q"]
            if index > 0 {
                arguments.append("-g")
            }
            arguments.append(destPath)
            arguments.append(contentsOf: items.map(\.lastPathComponent))
            _ = try await SubprocessRunner.run(
                executable: "/usr/bin/zip",
                arguments: arguments,
                currentDirectory: parent
            )
        }
    }

    private static func validateZipPreconditions(_ archiveURL: URL) throws {
        guard FileManager().fileExists(atPath: archiveURL.path) else {
            throw ArchiveError.archiveNotFound(archiveURL)
        }
        if let format = ArchiveFormat.detect(from: archiveURL), format != .zip {
            throw ArchiveError.unsupportedFormat(format)
        }
    }
    #else
    public static func listEntries(in archiveURL: URL) async throws -> [ArchiveEntry] {
        throw ArchiveError.unsupportedPlatform("Archive CLI operations require macOS")
    }

    public static func extract(archiveURL: URL, to destinationURL: URL) async throws {
        throw ArchiveError.unsupportedPlatform("Archive extraction via /usr/bin/unzip requires macOS")
    }

    public static func createZip(from sources: [URL], to destinationURL: URL) async throws {
        throw ArchiveError.unsupportedPlatform("Archive creation via /usr/bin/zip requires macOS")
    }
    #endif

    private static func hasWindowsDrivePrefix(_ path: String) -> Bool {
        let scalars = Array(path.unicodeScalars)
        guard scalars.count >= 2 else { return false }
        let first = scalars[0]
        let isASCIILetter = (first.value >= 65 && first.value <= 90) || (first.value >= 97 && first.value <= 122)
        return isASCIILetter && scalars[1] == ":"
    }

    private static func parseUnzipLine(_ line: String, dateFormatter: DateFormatter) -> ArchiveEntry? {
        let scanner = Scanner(string: line)
        scanner.charactersToBeSkipped = .whitespaces
        guard let size = scanner.scanInt64(),
              let dateToken = scanner.scanUpToCharacters(from: .whitespaces),
              let timeToken = scanner.scanUpToCharacters(from: .whitespaces),
              dateToken.contains("-") && timeToken.contains(":") else {
            return nil
        }
        let remainder = line[scanner.currentIndex...].trimmingCharacters(in: .whitespaces)
        guard !remainder.isEmpty else { return nil }
        let modifiedAt = dateFormatter.date(from: "\(dateToken) \(timeToken)")
        let isDir = remainder.hasSuffix("/")
        return ArchiveEntry(
            path: remainder,
            sizeBytes: max(0, size),
            isDirectory: isDir,
            modifiedAt: modifiedAt
        )
    }
}

#if os(macOS)
struct SubprocessOutput: Sendable {
    let exitCode: Int32
    let stdout: String
    let stderr: String
}

private final class DataBox: @unchecked Sendable {
    var data = Data()
}

private final class ProcessBox: @unchecked Sendable {
    let process: Process

    init(process: Process) {
        self.process = process
    }

    func terminateIfRunning() {
        if process.isRunning {
            process.terminate()
        }
    }
}

enum SubprocessRunner {
    static func run(
        executable: String,
        arguments: [String],
        currentDirectory: URL? = nil
    ) async throws -> SubprocessOutput {
        let process = Process()
        process.executableURL = URL(fileURLWithPath: executable)
        process.arguments = arguments
        if let currentDirectory {
            process.currentDirectoryURL = currentDirectory
        }
        let stdoutPipe = Pipe()
        let stderrPipe = Pipe()
        process.standardOutput = stdoutPipe
        process.standardError = stderrPipe

        let box = ProcessBox(process: process)

        return try await withTaskCancellationHandler {
            try await withCheckedThrowingContinuation { continuation in
                DispatchQueue.global(qos: .userInitiated).async {
                    do {
                        try process.run()
                    } catch {
                        continuation.resume(throwing: error)
                        return
                    }
                    let stdoutBox = DataBox()
                    let stderrBox = DataBox()
                    let group = DispatchGroup()
                    group.enter()
                    DispatchQueue.global(qos: .userInitiated).async {
                        stdoutBox.data = stdoutPipe.fileHandleForReading.readDataToEndOfFile()
                        group.leave()
                    }
                    group.enter()
                    DispatchQueue.global(qos: .userInitiated).async {
                        stderrBox.data = stderrPipe.fileHandleForReading.readDataToEndOfFile()
                        group.leave()
                    }
                    group.wait()
                    process.waitUntilExit()

                    let stdout = String(data: stdoutBox.data, encoding: .utf8) ?? ""
                    let stderr = String(data: stderrBox.data, encoding: .utf8) ?? ""
                    if process.terminationStatus != 0 {
                        continuation.resume(
                            throwing: ArchiveError.commandFailed(
                                tool: URL(fileURLWithPath: executable).lastPathComponent,
                                exitCode: process.terminationStatus,
                                stderr: stderr
                            )
                        )
                        return
                    }
                    continuation.resume(
                        returning: SubprocessOutput(
                            exitCode: process.terminationStatus,
                            stdout: stdout,
                            stderr: stderr
                        )
                    )
                }
            }
        } onCancel: {
            box.terminateIfRunning()
        }
    }
}
#endif
