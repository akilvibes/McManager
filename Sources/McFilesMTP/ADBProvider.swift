// SPDX-License-Identifier: MIT
import Foundation
import McFilesCore
import McFilesFileSystem

/// Connection state reported by `adb devices -l`.
public enum ADBDeviceState: Sendable, Equatable, Codable {
    case device
    case offline
    case unauthorized
    case noPermissions
    case recovery
    case sideload
    case unknown(String)

    public init(rawToken: String) {
        switch rawToken.lowercased() {
        case "device":
            self = .device
        case "offline":
            self = .offline
        case "unauthorized":
            self = .unauthorized
        case "no permissions", "nopermissions":
            self = .noPermissions
        case "recovery":
            self = .recovery
        case "sideload":
            self = .sideload
        default:
            self = .unknown(rawToken)
        }
    }

    public var isReady: Bool {
        self == .device
    }
}

/// Structured entry parsed from a single line of `adb devices -l`.
public struct ADBDeviceRecord: Identifiable, Sendable, Equatable, Codable {
    public var id: String { serial }
    public let serial: String
    public let state: ADBDeviceState
    public let usb: String?
    public let product: String?
    public let model: String?
    public let device: String?
    public let transportID: String?
    public let connectionMode: MTPConnectionMode

    public init(
        serial: String,
        state: ADBDeviceState,
        usb: String? = nil,
        product: String? = nil,
        model: String? = nil,
        device: String? = nil,
        transportID: String? = nil,
        connectionMode: MTPConnectionMode
    ) {
        self.serial = serial
        self.state = state
        self.usb = usb
        self.product = product
        self.model = model
        self.device = device
        self.transportID = transportID
        self.connectionMode = connectionMode
    }

    /// Converts this record into McFiles' sanitized `MTPDeviceInfo` model.
    public func toDeviceInfo() -> MTPDeviceInfo {
        let friendlyModel = model?.replacingOccurrences(of: "_", with: " ") ?? device ?? "Android Device"
        return MTPDeviceInfo(
            id: serial,
            vendorID: 0,
            productID: 0,
            manufacturer: "",
            model: friendlyModel,
            serialRedacted: MTPDeviceInfo.redactSerial(serial),
            storageTotalBytes: 0,
            storageFreeBytes: 0,
            connectionMode: connectionMode,
            needsUnlockOrFileTransferPrompt: state == .unauthorized || state == .noPermissions
        )
    }
}

/// Clean boundary around the `adb` CLI binary (or a test mock).
public protocol ADBCommandTransport: Sendable {
    func isADBAvailable() async -> Bool
    func execute(arguments: [String]) async throws -> MTPProcessOutput
}

/// Default macOS transport executing `adb` via strict `Process` argument arrays
/// (zero shell string interpolation). On iOS, gracefully reports unavailable.
public actor ProcessADBCommandTransport: ADBCommandTransport {
    public static let defaultSearchPaths: [String] = [
        "/opt/homebrew/bin/adb",
        "/usr/local/bin/adb",
        "/usr/bin/adb"
    ]

    private let explicitExecutableURL: URL?
    private let searchPaths: [String]
    private let commandTimeoutSeconds: TimeInterval

    public init(
        executableURL: URL? = nil,
        searchPaths: [String]? = nil,
        commandTimeoutSeconds: TimeInterval = 60
    ) {
        self.explicitExecutableURL = executableURL
        if let searchPaths {
            self.searchPaths = searchPaths
        } else {
            let homeSDKPath = FileManager.default.homeDirectoryForCurrentUser
                .appendingPathComponent("Library/Android/sdk/platform-tools/adb").path
            self.searchPaths = Self.defaultSearchPaths + [homeSDKPath]
        }
        self.commandTimeoutSeconds = commandTimeoutSeconds
    }

    public func isADBAvailable() async -> Bool {
        resolveExecutableURL() != nil
    }

    public func execute(arguments: [String]) async throws -> MTPProcessOutput {
        #if os(macOS)
        guard let executableURL = resolveExecutableURL() else {
            throw MTPError.helperNotInstalled
        }
        return try await MTPProcessRunner.run(
            executableURL: executableURL,
            arguments: arguments,
            timeoutSeconds: commandTimeoutSeconds
        )
        #else
        throw MTPError.helperNotInstalled
        #endif
    }

    private func resolveExecutableURL() -> URL? {
        #if os(macOS)
        let fm = FileManager.default
        if let explicitExecutableURL, fm.isExecutableFile(atPath: explicitExecutableURL.path) {
            return explicitExecutableURL
        }
        for path in searchPaths where fm.isExecutableFile(atPath: path) {
            return URL(fileURLWithPath: path)
        }
        return nil
        #else
        return nil
        #endif
    }
}

/// Optional `$0` ADB backend (`adb://` scheme) supporting wired USB and wireless Wi-Fi Android
/// connections as a fast, rock-solid alternative to buggy OEM MTP stacks and paid tools like MacDroid.
public actor ADBProvider: FileSystemProvider {
    public nonisolated let scheme: String = "adb"
    public nonisolated let capabilities: FileSystemCapabilities = [.read, .write, .atomicRename]

    private let transport: ADBCommandTransport

    public init(transport: ADBCommandTransport = ProcessADBCommandTransport()) {
        self.transport = transport
    }

    public nonisolated func listDirectory(
        at url: URL,
        includeHidden: Bool
    ) -> AsyncThrowingStream<[FileItem], Error> {
        AsyncThrowingStream { continuation in
            let task = Task {
                do {
                    let items = try await self.fetchDirectoryItems(at: url, includeHidden: includeHidden)
                    if !Task.isCancelled {
                        continuation.yield(items)
                        continuation.finish()
                    }
                } catch {
                    if !Task.isCancelled {
                        continuation.finish(throwing: error)
                    }
                }
            }
            continuation.onTermination = { @Sendable _ in
                task.cancel()
            }
        }
    }

    /// Lists raw device records (including unauthorized or offline devices) from `adb devices -l`.
    public func listDeviceRecords() async throws -> [ADBDeviceRecord] {
        let output = try await runADB(arguments: ["devices", "-l"])
        return Self.parseDeviceRecords(output.stdout)
    }

    /// Lists connected ADB devices mapped to McFiles' sanitized `MTPDeviceInfo` model.
    public func listDevices() async throws -> [MTPDeviceInfo] {
        try await listDeviceRecords().map { $0.toDeviceInfo() }
    }

    /// Connects to an Android device over wireless ADB (`adb connect <host>:<port>`).
    public func connectWireless(host: String, port: Int = 5555) async throws {
        let trimmedHost = host.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmedHost.isEmpty, (1...65535).contains(port) else {
            throw MTPError.invalidURL("\(host):\(port)")
        }
        let target = "\(trimmedHost):\(port)"
        let output = try await runADB(arguments: ["connect", target])
        let combined = "\(output.stdout)\n\(output.stderr)".lowercased()
        if combined.contains("failed") || combined.contains("unable to connect") || combined.contains("cannot connect") {
            throw MTPError.helperFailed(exitCode: output.exitCode, message: output.stdout.isEmpty ? output.stderr : output.stdout)
        }
    }

    /// Disconnects a wireless ADB target (`adb disconnect <host>:<port>`).
    public func disconnectWireless(host: String, port: Int = 5555) async throws {
        let trimmedHost = host.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmedHost.isEmpty, (1...65535).contains(port) else {
            throw MTPError.invalidURL("\(host):\(port)")
        }
        _ = try await runADB(arguments: ["disconnect", "\(trimmedHost):\(port)"])
    }

    public func stat(at url: URL) async throws -> FileItem {
        let location = try MTPURI.parse(url, expectedScheme: scheme)
        let escapedPath = Self.shellEscapeRemoteArgument(location.path)
        let output = try await runADB(arguments: [
            "-s", location.deviceID,
            "shell", "ls", "-ld", escapedPath
        ])
        guard let entry = Self.parseStatOutput(output.stdout, path: location.path) else {
            throw MTPError.pathNotFound(location.path)
        }
        return entry.toFileItem(scheme: scheme, deviceID: location.deviceID)
    }

    public func createDirectory(at url: URL) async throws {
        let location = try MTPURI.parse(url, expectedScheme: scheme)
        let escapedPath = Self.shellEscapeRemoteArgument(location.path)
        _ = try await runADB(arguments: [
            "-s", location.deviceID,
            "shell", "mkdir", "-p", escapedPath
        ])
    }

    public func createFile(at url: URL, contents: Data?) async throws {
        let tempURL = FileManager.default.temporaryDirectory
            .appendingPathComponent("mcfiles-adb-\(UUID().uuidString)")
        try (contents ?? Data()).write(to: tempURL, options: .atomic)
        defer {
            try? FileManager.default.removeItem(at: tempURL)
        }
        try await uploadFile(from: tempURL, to: url)
    }

    public func rename(at url: URL, to newName: String) async throws -> URL {
        let location = try MTPURI.parse(url, expectedScheme: scheme)
        let safeName = try MTPURI.validateSingleFilename(newName)
        let destination = MTPURI.appendingPathComponent(safeName, to: MTPURI.parentPath(of: location.path))
        _ = try await runADB(arguments: [
            "-s", location.deviceID,
            "shell", "mv",
            Self.shellEscapeRemoteArgument(location.path),
            Self.shellEscapeRemoteArgument(destination)
        ])
        return MTPURI.makeURL(scheme: scheme, deviceID: location.deviceID, path: destination)
    }

    public func remove(at url: URL, moveToTrash: Bool) async throws {
        if moveToTrash {
            throw MTPError.unsupportedOperation
        }
        let location = try MTPURI.parse(url, expectedScheme: scheme)
        _ = try await runADB(arguments: [
            "-s", location.deviceID,
            "shell", "rm", "-rf",
            Self.shellEscapeRemoteArgument(location.path)
        ])
    }

    /// Pulls a file or directory directly from the device to disk (`adb -s <id> pull <remote> <local>`).
    public func downloadFile(at url: URL, to localURL: URL) async throws {
        let location = try MTPURI.parse(url, expectedScheme: scheme)
        _ = try await runADB(arguments: [
            "-s", location.deviceID,
            "pull", location.path, localURL.path
        ])
    }

    /// Pushes a local file or directory directly to the device (`adb -s <id> push <local> <remote>`).
    public func uploadFile(from localURL: URL, to url: URL) async throws {
        let location = try MTPURI.parse(url, expectedScheme: scheme)
        _ = try await runADB(arguments: [
            "-s", location.deviceID,
            "push", localURL.path, location.path
        ])
    }

    public nonisolated func watchDirectory(at url: URL) -> AsyncStream<DirectoryChangeEvent> {
        AsyncStream { continuation in
            continuation.onTermination = { @Sendable _ in }
        }
    }

    // MARK: - Pure Parsers & Safety Helpers

    /// Wraps a single remote argument in POSIX single quotes so Android's `/system/bin/sh`
    /// never interprets spaces, `$`, backticks, quotes, or command separators inside filenames.
    public static func shellEscapeRemoteArgument(_ argument: String) -> String {
        let escaped = argument.replacingOccurrences(of: "'", with: "'\\''")
        return "'\(escaped)'"
    }

    /// Parses `adb devices -l` output into structured device records.
    public static func parseDeviceRecords(_ output: String) -> [ADBDeviceRecord] {
        var records: [ADBDeviceRecord] = []

        for rawLine in output.split(whereSeparator: \.isNewline) {
            let line = rawLine.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !line.isEmpty,
                  !line.hasPrefix("*"),
                  !line.lowercased().hasPrefix("list of devices") else {
                continue
            }

            let tokens = line.split(whereSeparator: { $0 == " " || $0 == "\t" }).map(String.init)
            guard tokens.count >= 2 else { continue }

            let serial = tokens[0]
            let state: ADBDeviceState
            let metadataStartIndex: Int
            if tokens.count >= 3, tokens[1].lowercased() == "no", tokens[2].lowercased() == "permissions" {
                state = .noPermissions
                metadataStartIndex = 3
            } else {
                state = ADBDeviceState(rawToken: tokens[1])
                metadataStartIndex = 2
            }

            var usb: String?
            var product: String?
            var model: String?
            var device: String?
            var transportID: String?

            if metadataStartIndex < tokens.count {
                for token in tokens[metadataStartIndex...] {
                    guard let colon = token.firstIndex(of: ":") else { continue }
                    let key = String(token[..<colon])
                    let value = String(token[token.index(after: colon)...])
                    switch key {
                    case "usb":
                        usb = value
                    case "product":
                        product = value
                    case "model":
                        model = value
                    case "device":
                        device = value
                    case "transport_id":
                        transportID = value
                    default:
                        break
                    }
                }
            }

            let isWireless = serial.contains(":") || serial.contains("_adb-tls-connect._tcp")
            let mode: MTPConnectionMode = isWireless ? .adbWiFi : .adbUSB

            records.append(
                ADBDeviceRecord(
                    serial: serial,
                    state: state,
                    usb: usb,
                    product: product,
                    model: model,
                    device: device,
                    transportID: transportID,
                    connectionMode: mode
                )
            )
        }

        return records
    }

    /// Convenience parser converting `adb devices -l` output directly into `[MTPDeviceInfo]`.
    public static func parseDevicesOutput(_ output: String) -> [MTPDeviceInfo] {
        parseDeviceRecords(output).map { $0.toDeviceInfo() }
    }

    /// Parses Android toybox/toolbox `ls -la` output into `[MTPDirectoryEntry]`, preserving
    /// filenames with spaces and 64-bit sizes (`> 4 GB`). Skips `total`, `.`, and `..`.
    public static func parseDirectoryListing(_ output: String, parentPath: String) -> [MTPDirectoryEntry] {
        let normalizedParent = MTPURI.normalizePath(parentPath)
        var entries: [MTPDirectoryEntry] = []

        for rawLine in output.split(whereSeparator: \.isNewline) {
            let line = rawLine.trimmingCharacters(in: CharacterSet(charactersIn: "\r"))
            let trimmed = line.trimmingCharacters(in: .whitespaces)
            guard !trimmed.isEmpty,
                  !trimmed.lowercased().hasPrefix("total ") else {
                continue
            }

            guard let parsed = parseLSLine(trimmed) else { continue }
            guard parsed.name != ".", parsed.name != ".." else { continue }

            let fullPath = MTPURI.appendingPathComponent(parsed.name, to: normalizedParent)
            entries.append(
                MTPDirectoryEntry(
                    name: parsed.name,
                    path: fullPath,
                    isDirectory: parsed.isDirectory,
                    sizeBytes: parsed.sizeBytes,
                    modifiedAt: parsed.modifiedAt,
                    permissions: parsed.permissions
                )
            )
        }

        return entries
    }

    /// Parses a single-entry `adb shell ls -ld <path>` output into an `MTPDirectoryEntry`.
    public static func parseStatOutput(_ output: String, path: String) -> MTPDirectoryEntry? {
        let normalizedPath = MTPURI.normalizePath(path)
        for rawLine in output.split(whereSeparator: \.isNewline) {
            let trimmed = rawLine.trimmingCharacters(in: CharacterSet(charactersIn: " \t\r"))
            guard !trimmed.isEmpty, let parsed = parseLSLine(trimmed) else { continue }
            let resolvedName = normalizedPath == "/" ? "/" : MTPURI.lastPathComponent(of: normalizedPath)
            return MTPDirectoryEntry(
                name: resolvedName,
                path: normalizedPath,
                isDirectory: parsed.isDirectory,
                sizeBytes: parsed.sizeBytes,
                modifiedAt: parsed.modifiedAt,
                permissions: parsed.permissions
            )
        }
        return nil
    }

    /// Converts a 10-character POSIX mode string (e.g. `"drwxrwx--x"`) into its numeric octal mode (e.g. `0o771`).
    public static func parsePOSIXPermissions(_ mode: String) -> Int? {
        let chars = Array(mode)
        guard chars.count >= 10 else { return nil }

        var value = 0
        if chars[1] == "r" { value |= 0o400 }
        if chars[2] == "w" { value |= 0o200 }
        if chars[3] == "x" || chars[3] == "s" { value |= 0o100 }
        if chars[3] == "s" || chars[3] == "S" { value |= 0o4000 }

        if chars[4] == "r" { value |= 0o040 }
        if chars[5] == "w" { value |= 0o020 }
        if chars[6] == "x" || chars[6] == "s" { value |= 0o010 }
        if chars[6] == "s" || chars[6] == "S" { value |= 0o2000 }

        if chars[7] == "r" { value |= 0o004 }
        if chars[8] == "w" { value |= 0o002 }
        if chars[9] == "x" || chars[9] == "t" { value |= 0o001 }
        if chars[9] == "t" || chars[9] == "T" { value |= 0o1000 }

        return value
    }

    /// Maps non-zero `adb` exit status and stderr text into typed `MTPError` values.
    public static func mapADBError(exitCode: Int32, stderr: String) -> MTPError {
        let lower = stderr.lowercased()
        if lower.contains("unauthorized") {
            return .deviceLocked
        }
        if lower.contains("device") && (lower.contains("not found") || lower.contains("offline")) {
            return .deviceNotFound(stderr.trimmingCharacters(in: .whitespacesAndNewlines))
        }
        if lower.contains("no such file or directory") {
            return .pathNotFound(stderr.trimmingCharacters(in: .whitespacesAndNewlines))
        }
        if lower.contains("closed") || lower.contains("disconnected") || lower.contains("broken pipe") {
            return .disconnectedMidTransfer
        }
        return .helperFailed(exitCode: exitCode, message: stderr)
    }

    // MARK: - Private Helpers

    private func fetchDirectoryItems(at url: URL, includeHidden: Bool) async throws -> [FileItem] {
        let location = try MTPURI.parse(url, expectedScheme: scheme)
        let escapedPath = Self.shellEscapeRemoteArgument(location.path)
        let output = try await runADB(arguments: [
            "-s", location.deviceID,
            "shell", "ls", "-la", escapedPath
        ])
        let entries = Self.parseDirectoryListing(output.stdout, parentPath: location.path)
        return entries
            .filter { includeHidden || !$0.isHidden }
            .map { $0.toFileItem(scheme: scheme, deviceID: location.deviceID) }
    }

    private func runADB(arguments: [String]) async throws -> MTPProcessOutput {
        guard await transport.isADBAvailable() else {
            throw MTPError.helperNotInstalled
        }
        let output = try await transport.execute(arguments: arguments)
        guard output.exitCode == 0 else {
            let detail = output.stderr.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
                ? output.stdout
                : output.stderr
            throw Self.mapADBError(exitCode: output.exitCode, stderr: detail)
        }
        return output
    }

    private struct ParsedLSLine {
        let isDirectory: Bool
        let permissions: Int?
        let sizeBytes: Int64
        let modifiedAt: Date?
        let name: String
    }

    private static let validModePrefixes: Set<Character> = ["-", "d", "l", "c", "b", "p", "s"]
    private static let monthAbbreviations: Set<String> = [
        "jan", "feb", "mar", "apr", "may", "jun",
        "jul", "aug", "sep", "oct", "nov", "dec"
    ]

    private static func parseLSLine(_ line: String) -> ParsedLSLine? {
        var index = line.startIndex
        guard let modeToken = nextToken(in: line, from: &index),
              modeToken.count >= 10,
              let firstChar = modeToken.first,
              validModePrefixes.contains(firstChar) else {
            return nil
        }

        let isDirectory = firstChar == "d"
        let isSymlink = firstChar == "l"
        let permissions = parsePOSIXPermissions(String(modeToken))

        var previousTokens: [String] = []
        var dateToken: String?
        var isISODateFormat = false

        while let token = nextToken(in: line, from: &index) {
            let text = String(token)
            if isISODate(text) {
                dateToken = text
                isISODateFormat = true
                break
            }
            if monthAbbreviations.contains(text.lowercased()) {
                dateToken = text
                isISODateFormat = false
                break
            }
            previousTokens.append(text)
            if previousTokens.count > 6 {
                return nil
            }
        }

        guard let dateToken else { return nil }

        let sizeBytes: Int64
        if let lastNumeric = previousTokens.last.flatMap({ Int64($0) }) {
            sizeBytes = max(0, lastNumeric)
        } else {
            sizeBytes = 0
        }

        let modifiedAt: Date?
        if isISODateFormat {
            let timeToken = nextToken(in: line, from: &index).map(String.init)
            modifiedAt = parseISODateTime(date: dateToken, time: timeToken)
        } else {
            let dayToken = nextToken(in: line, from: &index).map(String.init)
            let timeOrYearToken = nextToken(in: line, from: &index).map(String.init)
            modifiedAt = parseLegacyDateTime(month: dateToken, day: dayToken, timeOrYear: timeOrYearToken)
        }

        skipHorizontalWhitespace(in: line, from: &index)
        guard index < line.endIndex else { return nil }

        var name = String(line[index...])
        if isSymlink, let arrowRange = name.range(of: " -> ") {
            name = String(name[..<arrowRange.lowerBound])
        }
        guard !name.isEmpty else { return nil }

        return ParsedLSLine(
            isDirectory: isDirectory,
            permissions: permissions,
            sizeBytes: sizeBytes,
            modifiedAt: modifiedAt,
            name: name
        )
    }

    private static func nextToken(in line: String, from index: inout String.Index) -> Substring? {
        skipHorizontalWhitespace(in: line, from: &index)
        guard index < line.endIndex else { return nil }
        let start = index
        while index < line.endIndex && line[index] != " " && line[index] != "\t" {
            index = line.index(after: index)
        }
        return line[start..<index]
    }

    private static func skipHorizontalWhitespace(in line: String, from index: inout String.Index) {
        while index < line.endIndex && (line[index] == " " || line[index] == "\t") {
            index = line.index(after: index)
        }
    }

    private static func isISODate(_ text: String) -> Bool {
        let chars = Array(text)
        guard chars.count == 10, chars[4] == "-", chars[7] == "-" else { return false }
        for (idx, ch) in chars.enumerated() where idx != 4 && idx != 7 {
            if !ch.isASCII || !ch.isNumber {
                return false
            }
        }
        return true
    }

    private static func parseISODateTime(date: String, time: String?) -> Date? {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.timeZone = TimeZone(secondsFromGMT: 0)

        guard let rawTime = time else {
            formatter.dateFormat = "yyyy-MM-dd"
            return formatter.date(from: date)
        }

        let cleanTime: String
        if let dot = rawTime.firstIndex(of: ".") {
            cleanTime = String(rawTime[..<dot])
        } else {
            cleanTime = rawTime
        }

        if cleanTime.count == 8 {
            formatter.dateFormat = "yyyy-MM-dd HH:mm:ss"
        } else {
            formatter.dateFormat = "yyyy-MM-dd HH:mm"
        }
        return formatter.date(from: "\(date) \(cleanTime)")
    }

    private static func parseLegacyDateTime(month: String, day: String?, timeOrYear: String?) -> Date? {
        guard let day, let timeOrYear else { return nil }
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.timeZone = TimeZone(secondsFromGMT: 0)

        if timeOrYear.contains(":") {
            let currentYear = Calendar(identifier: .gregorian).component(.year, from: Date())
            formatter.dateFormat = "yyyy MMM d HH:mm"
            return formatter.date(from: "\(currentYear) \(month) \(day) \(timeOrYear)")
        } else {
            formatter.dateFormat = "yyyy MMM d"
            return formatter.date(from: "\(timeOrYear) \(month) \(day)")
        }
    }
}
