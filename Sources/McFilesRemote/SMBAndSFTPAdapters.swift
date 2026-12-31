// SPDX-License-Identifier: MIT
import Foundation
import McFilesCore
import McFilesFileSystem
#if os(macOS)
import Darwin
import NetFS
#endif

// MARK: - SMB Share URL Builder & macOS NetFS Mounter

/// Safe SMB share URL builder and native macOS `NetFS` mounter.
/// Never uses shell string interpolation and never embeds passwords in URLs.
public enum SMBShareMounter {
    /// Builds a validated, password-free `smb://` share URL from a `RemoteConnectionConfig`.
    public static func buildShareURL(from config: RemoteConnectionConfig) throws -> URL {
        guard config.protocolType == .smb else {
            throw RemoteProviderError.unsupportedProtocol(config.protocolType.rawValue)
        }
        return try buildShareURL(
            host: config.host,
            sharePath: config.remotePath,
            username: config.username,
            port: config.port
        )
    }

    /// Builds a validated, password-free `smb://` share URL using `URLComponents`.
    public static func buildShareURL(
        host: String,
        sharePath: String,
        username: String? = nil,
        port: UInt16? = nil
    ) throws -> URL {
        let trimmedHost = stripIPv6Brackets(host.trimmingCharacters(in: .whitespacesAndNewlines))
        guard isSafeHost(trimmedHost) else {
            throw RemoteProviderError.invalidURL(host)
        }

        if let port, port == 0 {
            throw RemoteProviderError.invalidURL("\(trimmedHost):\(port)")
        }

        let trimmedUser = username?.trimmingCharacters(in: .whitespacesAndNewlines)
        if let trimmedUser, !trimmedUser.isEmpty, containsControlCharacters(trimmedUser) {
            throw RemoteProviderError.invalidURL(trimmedUser)
        }

        let normalizedPath = try validateAndNormalizeSharePath(sharePath)

        var components = URLComponents()
        components.scheme = "smb"
        if let trimmedUser, !trimmedUser.isEmpty {
            components.user = trimmedUser
        }
        components.host = trimmedHost
        if let port, port != RemoteProtocol.smb.defaultPort {
            components.port = Int(port)
        }
        components.path = normalizedPath

        guard let url = components.url else {
            throw RemoteProviderError.invalidURL("smb://\(trimmedHost)\(normalizedPath)")
        }
        return url
    }

    /// Mounts an SMB share via macOS `NetFS` (`NetFSMountURLSync`) without touching any shell.
    /// Credentials are passed directly to `NetFS` and never embedded in the URL string.
    public static func mount(
        config: RemoteConnectionConfig,
        password: String? = nil,
        mountDirectory: URL? = nil,
        allowSubMounts: Bool = false
    ) async throws -> URL {
        let shareURL = try buildShareURL(from: config)
        #if os(macOS)
        let username = config.username
        let mountTarget = mountDirectory
        return try await Task.detached(priority: .userInitiated) {
            var mountOptionsDict: [String: Any] = [:]
            if allowSubMounts {
                mountOptionsDict["AllowSubMounts"] = true
            }
            let openOptionsDict: [String: Any] = [:]
            let openOptions = openOptionsDict.isEmpty ? nil : NSMutableDictionary(dictionary: openOptionsDict) as CFMutableDictionary
            let mountOptions = mountOptionsDict.isEmpty ? nil : NSMutableDictionary(dictionary: mountOptionsDict) as CFMutableDictionary

            var mountPointsRef: Unmanaged<CFArray>?
            let status = NetFSMountURLSync(
                shareURL as CFURL,
                mountTarget as CFURL?,
                username as CFString?,
                password as CFString?,
                openOptions,
                mountOptions,
                &mountPointsRef
            )

            guard status == 0 else {
                let reason = String(cString: strerror(status))
                if status == EACCES || status == EPERM || status == EAUTH {
                    throw RemoteProviderError.authenticationFailed("SMB mount rejected (\(status)): \(reason)")
                }
                if status == ENOENT {
                    throw RemoteProviderError.pathNotFound(shareURL.path)
                }
                throw RemoteProviderError.connectionFailed("SMB mount failed (\(status)): \(reason)")
            }

            if let paths = mountPointsRef?.takeRetainedValue() as? [String], let first = paths.first {
                return URL(fileURLWithPath: first, isDirectory: true)
            }
            if let mountTarget {
                return mountTarget
            }
            throw RemoteProviderError.connectionFailed("SMB mount succeeded without returning a mount point.")
        }.value
        #else
        _ = password
        _ = mountDirectory
        _ = allowSubMounts
        throw RemoteProviderError.notImplemented("SMB mounting via NetFS requires macOS (target: \(shareURL.absoluteString)).")
        #endif
    }

    private static func stripIPv6Brackets(_ raw: String) -> String {
        if raw.hasPrefix("[") && raw.hasSuffix("]") && raw.count >= 2 {
            return String(raw.dropFirst().dropLast())
        }
        return raw
    }

    private static func isSafeHost(_ host: String) -> Bool {
        guard !host.isEmpty, !containsControlCharacters(host) else {
            return false
        }
        let forbidden: Set<Character> = ["/", "\\", "?", "#", "@", " ", "\t", ";", "'", "\"", "`", "$", "|", "&"]
        if host.contains(where: { forbidden.contains($0) }) {
            return false
        }
        return true
    }

    private static func validateAndNormalizeSharePath(_ rawPath: String) throws -> String {
        let trimmed = rawPath.trimmingCharacters(in: .whitespacesAndNewlines)
        if containsControlCharacters(trimmed) || trimmed.contains("\\") || trimmed.contains("?") || trimmed.contains("#") {
            throw RemoteProviderError.invalidURL(rawPath)
        }
        guard !trimmed.isEmpty, trimmed != "/" else {
            return "/"
        }
        let segments = trimmed.split(separator: "/", omittingEmptySubsequences: true)
        for segment in segments {
            if segment == ".." {
                throw RemoteProviderError.invalidURL(rawPath)
            }
        }
        return "/" + segments.joined(separator: "/")
    }

    private static func containsControlCharacters(_ value: String) -> Bool {
        value.unicodeScalars.contains { scalar in
            scalar.value < 0x20 || scalar.value == 0x7F
        }
    }
}

// MARK: - SFTP Batch Client (Key/Agent Auth Only)

/// Isolated `/usr/bin/sftp` batch adapter conforming to `FileSystemProvider`.
/// Strictly passes argument arrays to `Process` on macOS, rejects plaintext passwords
/// in CLI arguments, and relies exclusively on SSH keys / `ssh-agent`.
public actor SFTPClient: FileSystemProvider {
    public let config: RemoteConnectionConfig
    public let identityFile: URL?
    public let sftpExecutablePath: String
    public let strictHostKeyChecking: String

    public nonisolated var scheme: String { "sftp" }

    public nonisolated var capabilities: FileSystemCapabilities {
        [.read, .write, .atomicRename]
    }

    public init(
        config: RemoteConnectionConfig,
        identityFile: URL? = nil,
        sftpExecutablePath: String = "/usr/bin/sftp",
        strictHostKeyChecking: String = "accept-new"
    ) throws {
        guard config.protocolType == .sftp else {
            throw RemoteProviderError.unsupportedProtocol(config.protocolType.rawValue)
        }
        let cleanHost = config.host.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !cleanHost.isEmpty, !cleanHost.contains(where: { $0.isWhitespace || $0 == "\0" }) else {
            throw RemoteProviderError.invalidURL(config.host)
        }
        self.config = config
        self.identityFile = identityFile
        self.sftpExecutablePath = sftpExecutablePath
        self.strictHostKeyChecking = strictHostKeyChecking
    }

    /// Builds strict argument arrays for `/usr/bin/sftp` (never embeds plaintext passwords).
    public static func buildSFTPArguments(
        config: RemoteConnectionConfig,
        identityFile: URL? = nil,
        batchMode: Bool = true,
        strictHostKeyChecking: String = "accept-new"
    ) -> [String] {
        var args: [String] = []
        if batchMode {
            args.append(contentsOf: ["-b", "-"])
            args.append(contentsOf: ["-o", "BatchMode=yes"])
        }
        args.append(contentsOf: ["-o", "ConnectTimeout=15"])
        args.append(contentsOf: ["-o", "StrictHostKeyChecking=\(strictHostKeyChecking)"])

        let port = config.effectivePort
        if port != RemoteProtocol.sftp.defaultPort {
            args.append(contentsOf: ["-P", String(port)])
        }

        if let identityFile {
            args.append(contentsOf: ["-i", identityFile.path])
        }

        let cleanHost = config.host
            .trimmingCharacters(in: .whitespacesAndNewlines)
            .replacingOccurrences(of: "[", with: "")
            .replacingOccurrences(of: "]", with: "")
        let targetHost = cleanHost.contains(":") ? "[\(cleanHost)]" : cleanHost
        if let username = config.username, !username.isEmpty {
            args.append("\(username)@\(targetHost)")
        } else {
            args.append(targetHost)
        }
        return args
    }

    // MARK: - FileSystemProvider

    public nonisolated func listDirectory(
        at url: URL,
        includeHidden: Bool
    ) -> AsyncThrowingStream<[FileItem], Error> {
        AsyncThrowingStream { continuation in
            let task = Task {
                do {
                    let items = try await self.listItems(at: url, includeHidden: includeHidden)
                    continuation.yield(items)
                    continuation.finish()
                } catch {
                    continuation.finish(throwing: error)
                }
            }
            continuation.onTermination = { _ in
                task.cancel()
            }
        }
    }

    public func listItems(at url: URL, includeHidden: Bool = false) async throws -> [FileItem] {
        let remotePath = url.path.isEmpty ? config.remotePath : url.path
        let quotedPath = try Self.quoteBatchPath(remotePath)
        let output = try await runBatch(commands: ["ls -la \(quotedPath)"])
        let items = Self.parseSFTPLsOutput(output, parentPath: remotePath, baseURL: url)
        return includeHidden ? items : items.filter { !$0.isHidden }
    }

    public func stat(at url: URL) async throws -> FileItem {
        let remotePath = url.path.isEmpty ? "/" : url.path
        let parentPath = url.deletingLastPathComponent().path
        let items = try await listItems(at: url.deletingLastPathComponent(), includeHidden: true)
        let targetName = url.lastPathComponent
        if let match = items.first(where: { $0.name == targetName }) {
            return match
        }
        // Fallback when statting the directory itself.
        if remotePath == "/" || parentPath == remotePath {
            return FileItem(url: url, name: "/", kind: .directory, typeDescription: "Folder")
        }
        throw RemoteProviderError.pathNotFound(remotePath)
    }

    public func createDirectory(at url: URL) async throws {
        let quoted = try Self.quoteBatchPath(url.path)
        _ = try await runBatch(commands: ["mkdir \(quoted)"])
    }

    public func createFile(at url: URL, contents: Data?) async throws {
        #if os(macOS)
        let tempDir = FileManager.default.temporaryDirectory
        let tempFile = tempDir.appendingPathComponent("mcfiles-sftp-\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: tempFile) }

        try (contents ?? Data()).write(to: tempFile, options: [.atomic])
        let localQuoted = try Self.quoteBatchPath(tempFile.path)
        let remoteQuoted = try Self.quoteBatchPath(url.path)
        _ = try await runBatch(commands: ["put \(localQuoted) \(remoteQuoted)"])
        #else
        _ = url
        _ = contents
        throw RemoteProviderError.notImplemented("SFTP upload requires macOS /usr/bin/sftp.")
        #endif
    }

    public func rename(at url: URL, to newName: String) async throws -> URL {
        let safeName = try CompanionPathJail.validateSingleEntryName(newName)
        let destinationURL = url.deletingLastPathComponent().appendingPathComponent(safeName)
        let sourceQuoted = try Self.quoteBatchPath(url.path)
        let destQuoted = try Self.quoteBatchPath(destinationURL.path)
        _ = try await runBatch(commands: ["rename \(sourceQuoted) \(destQuoted)"])
        return destinationURL
    }

    public func remove(at url: URL, moveToTrash: Bool) async throws {
        _ = moveToTrash
        let quoted = try Self.quoteBatchPath(url.path)
        let command = url.hasDirectoryPath ? "rmdir \(quoted)" : "rm \(quoted)"
        _ = try await runBatch(commands: [command])
    }

    public nonisolated func watchDirectory(at url: URL) -> AsyncStream<DirectoryChangeEvent> {
        _ = url
        return AsyncStream { continuation in
            continuation.finish()
        }
    }

    // MARK: - Batch Execution

    private func runBatch(commands: [String]) async throws -> String {
        #if os(macOS)
        let executableURL = URL(fileURLWithPath: sftpExecutablePath)
        guard FileManager.default.isExecutableFile(atPath: executableURL.path) else {
            throw RemoteProviderError.notImplemented("Missing SFTP binary at \(executableURL.path).")
        }

        let arguments = Self.buildSFTPArguments(
            config: config,
            identityFile: identityFile,
            batchMode: true,
            strictHostKeyChecking: strictHostKeyChecking
        )
        let script = commands.joined(separator: "\n") + "\nbye\n"
        let inputData = Data(script.utf8)

        return try await Task.detached(priority: .userInitiated) {
            let process = Process()
            process.executableURL = executableURL
            process.arguments = arguments

            let stdinPipe = Pipe()
            let stdoutPipe = Pipe()
            let stderrPipe = Pipe()
            process.standardInput = stdinPipe
            process.standardOutput = stdoutPipe
            process.standardError = stderrPipe

            do {
                try process.run()
            } catch {
                throw RemoteProviderError.connectionFailed("Failed to launch sftp: \(error.localizedDescription)")
            }

            stdinPipe.fileHandleForWriting.write(inputData)
            try? stdinPipe.fileHandleForWriting.close()

            let outData = stdoutPipe.fileHandleForReading.readDataToEndOfFile()
            let errData = stderrPipe.fileHandleForReading.readDataToEndOfFile()
            process.waitUntilExit()

            let stdoutText = String(data: outData, encoding: .utf8) ?? ""
            let stderrText = String(data: errData, encoding: .utf8) ?? ""

            guard process.terminationStatus == 0 else {
                let message = stderrText.trimmingCharacters(in: .whitespacesAndNewlines)
                let lowered = message.lowercased()
                if lowered.contains("permission denied") || lowered.contains("authentication") {
                    throw RemoteProviderError.authenticationFailed(
                        message.isEmpty ? "SFTP authentication failed. Configure an SSH key or ssh-agent." : message
                    )
                }
                if lowered.contains("no such file") || lowered.contains("not found") {
                    throw RemoteProviderError.pathNotFound(message)
                }
                throw RemoteProviderError.connectionFailed(
                    message.isEmpty ? "sftp exited with status \(process.terminationStatus)." : message
                )
            }
            return stdoutText
        }.value
        #else
        _ = commands
        throw RemoteProviderError.notImplemented("SFTP batch execution requires macOS /usr/bin/sftp.")
        #endif
    }

    /// Quotes a path for `sftp` batch mode while rejecting control characters and line breaks.
    public static func quoteBatchPath(_ rawPath: String) throws -> String {
        guard !rawPath.contains("\0"), !rawPath.contains("\n"), !rawPath.contains("\r") else {
            throw RemoteProviderError.invalidURL(rawPath)
        }
        let escaped = rawPath
            .replacingOccurrences(of: "\\", with: "\\\\")
            .replacingOccurrences(of: "\"", with: "\\\"")
        return "\"\(escaped)\""
    }

    // MARK: - Pure `sftp ls -la` Parser

    /// Parses POSIX-style `sftp> ls -la` output into `FileItem` models.
    /// Skips prompt echoes, `total` lines, `.` and `..`, and preserves spaces in filenames.
    public static func parseSFTPLsOutput(
        _ output: String,
        parentPath: String,
        baseURL: URL? = nil
    ) -> [FileItem] {
        let normalizedParent: String
        if parentPath.isEmpty || parentPath == "/" {
            normalizedParent = "/"
        } else {
            normalizedParent = parentPath.hasPrefix("/") ? parentPath : "/\(parentPath)"
        }

        let resolvedBase: URL
        if let baseURL {
            resolvedBase = baseURL
        } else {
            var components = URLComponents()
            components.scheme = "sftp"
            components.host = "localhost"
            components.path = normalizedParent
            resolvedBase = components.url ?? URL(fileURLWithPath: normalizedParent)
        }

        var items: [FileItem] = []
        let lines = output.components(separatedBy: .newlines)

        for rawLine in lines {
            let line = rawLine.trimmingCharacters(in: CharacterSet(charactersIn: "\r"))
            let trimmed = line.trimmingCharacters(in: .whitespaces)
            guard !trimmed.isEmpty,
                  !trimmed.hasPrefix("sftp>"),
                  !trimmed.hasPrefix("total ") else {
                continue
            }

            guard let parsed = parseLongListingLine(line) else {
                continue
            }

            if parsed.name == "." || parsed.name == ".." {
                continue
            }

            let entryURL = resolvedBase.appendingPathComponent(parsed.name, isDirectory: parsed.kind == .directory)
            let typeDescription: String
            switch parsed.kind {
            case .directory: typeDescription = "Folder"
            case .symlink: typeDescription = "Symbolic Link"
            default: typeDescription = "File"
            }

            items.append(
                FileItem(
                    url: entryURL,
                    name: parsed.name,
                    displayName: parsed.name,
                    kind: parsed.kind,
                    sizeBytes: parsed.kind == .directory ? 0 : parsed.sizeBytes,
                    allocatedSizeBytes: parsed.kind == .directory ? 0 : parsed.sizeBytes,
                    modifiedAt: parsed.modifiedAt,
                    typeDescription: typeDescription,
                    isHidden: parsed.name.hasPrefix("."),
                    isReadOnly: false,
                    isWritable: parsed.isWritable,
                    posixPermissions: parsed.posixPermissions
                )
            )
        }

        return items
    }

    private struct ParsedListingEntry {
        let name: String
        let kind: FileKind
        let sizeBytes: Int64
        let modifiedAt: Date?
        let posixPermissions: Int?
        let isWritable: Bool
    }

    private static func parseLongListingLine(_ line: String) -> ParsedListingEntry? {
        // Expect 8 whitespace-delimited columns before the filename:
        // perms links owner group size month day (time|year) name...
        var cursor = line.startIndex
        var fields: [Substring] = []
        fields.reserveCapacity(8)

        for _ in 0..<8 {
            while cursor < line.endIndex && line[cursor].isWhitespace {
                cursor = line.index(after: cursor)
            }
            guard cursor < line.endIndex else {
                return nil
            }
            let start = cursor
            while cursor < line.endIndex && !line[cursor].isWhitespace {
                cursor = line.index(after: cursor)
            }
            fields.append(line[start..<cursor])
        }

        // Preserve any spaces inside the filename itself (only skip the separating whitespace after column 8).
        while cursor < line.endIndex && line[cursor].isWhitespace {
            cursor = line.index(after: cursor)
        }
        guard cursor < line.endIndex else {
            return nil
        }

        let perms = String(fields[0])
        guard perms.count >= 10 else {
            return nil
        }

        let typeChar = perms[perms.startIndex]
        let kind: FileKind
        switch typeChar {
        case "d": kind = .directory
        case "l": kind = .symlink
        case "-", "b", "c", "p", "s": kind = .file
        default: return nil
        }

        var rawName = String(line[cursor...])
        if kind == .symlink, let arrowRange = rawName.range(of: " -> ") {
            rawName = String(rawName[..<arrowRange.lowerBound])
        }
        guard !rawName.isEmpty else {
            return nil
        }

        let sizeBytes = Int64(fields[4]) ?? 0
        let modifiedAt = parseUnixDate(month: fields[5], day: fields[6], timeOrYear: fields[7])
        let posixPermissions = parsePOSIXMode(perms)
        let isWritable = perms.count >= 3 && perms[perms.index(perms.startIndex, offsetBy: 2)] == "w"

        return ParsedListingEntry(
            name: rawName,
            kind: kind,
            sizeBytes: max(0, sizeBytes),
            modifiedAt: modifiedAt,
            posixPermissions: posixPermissions,
            isWritable: isWritable
        )
    }

    private static func parsePOSIXMode(_ perms: String) -> Int? {
        guard perms.count >= 10 else { return nil }
        let chars = Array(perms)
        var mode = 0
        if chars[1] == "r" { mode |= 0o400 }
        if chars[2] == "w" { mode |= 0o200 }
        if chars[3] == "x" || chars[3] == "s" { mode |= 0o100 }
        if chars[4] == "r" { mode |= 0o040 }
        if chars[5] == "w" { mode |= 0o020 }
        if chars[6] == "x" || chars[6] == "s" { mode |= 0o010 }
        if chars[7] == "r" { mode |= 0o004 }
        if chars[8] == "w" { mode |= 0o002 }
        if chars[9] == "x" || chars[9] == "t" { mode |= 0o001 }
        return mode
    }

    private static func parseUnixDate(month: Substring, day: Substring, timeOrYear: Substring) -> Date? {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.timeZone = TimeZone(secondsFromGMT: 0)

        if timeOrYear.contains(":") {
            let currentYear = Calendar(identifier: .gregorian).component(.year, from: Date())
            formatter.dateFormat = "MMM d HH:mm yyyy"
            return formatter.date(from: "\(month) \(day) \(timeOrYear) \(currentYear)")
        } else {
            formatter.dateFormat = "MMM d yyyy"
            return formatter.date(from: "\(month) \(day) \(timeOrYear)")
        }
    }
}
