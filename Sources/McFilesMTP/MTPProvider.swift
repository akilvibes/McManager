// SPDX-License-Identifier: MIT
import Foundation
import McFilesCore
import McFilesFileSystem

/// Captured result from executing an external helper binary via `Process`.
public struct MTPProcessOutput: Sendable, Equatable {
    public let exitCode: Int32
    public let stdout: String
    public let stderr: String

    public init(exitCode: Int32, stdout: String, stderr: String) {
        self.exitCode = exitCode
        self.stdout = stdout
        self.stderr = stderr
    }
}

#if os(macOS)
private final class LockedDataBox: @unchecked Sendable {
    private let lock = NSLock()
    private var data = Data()

    func set(_ value: Data) {
        lock.lock()
        data = value
        lock.unlock()
    }

    func get() -> Data {
        lock.lock()
        defer { lock.unlock() }
        return data
    }
}

private final class LockedBoolBox: @unchecked Sendable {
    private let lock = NSLock()
    private var value = false

    func setTrue() {
        lock.lock()
        value = true
        lock.unlock()
    }

    func get() -> Bool {
        lock.lock()
        defer { lock.unlock() }
        return value
    }
}

private final class LockedTimeoutBox: @unchecked Sendable {
    private let lock = NSLock()
    private var cancelClosure: (() -> Void)?

    func set(_ workItem: DispatchWorkItem) {
        lock.lock()
        cancelClosure = { workItem.cancel() }
        lock.unlock()
    }

    func cancel() {
        lock.lock()
        let action = cancelClosure
        cancelClosure = nil
        lock.unlock()
        action?()
    }
}

private final class ProcessExecutionBox: @unchecked Sendable {
    private let lock = NSLock()
    private let process: Process
    private let stdoutHandle: FileHandle
    private let stderrHandle: FileHandle
    private var finished = false

    init(process: Process, stdoutHandle: FileHandle, stderrHandle: FileHandle) {
        self.process = process
        self.stdoutHandle = stdoutHandle
        self.stderrHandle = stderrHandle
    }

    func readStdout() -> Data {
        (try? stdoutHandle.readToEnd()) ?? Data()
    }

    func readStderr() -> Data {
        (try? stderrHandle.readToEnd()) ?? Data()
    }

    func markFinished() {
        lock.lock()
        finished = true
        lock.unlock()
    }

    func terminateIfRunning() -> Bool {
        lock.lock()
        let shouldTerminate = !finished && process.isRunning
        lock.unlock()
        if shouldTerminate {
            process.terminate()
        }
        return shouldTerminate
    }

    func terminationStatus() -> Int32 {
        lock.lock()
        defer { lock.unlock() }
        return process.terminationStatus
    }
}

/// Safe `Process` runner using strict argument arrays (zero shell interpolation),
/// concurrent pipe draining (prevents 64 KB pipe deadlocks), and optional timeouts.
enum MTPProcessRunner {
    static func run(
        executableURL: URL,
        arguments: [String],
        timeoutSeconds: TimeInterval? = nil
    ) async throws -> MTPProcessOutput {
        guard FileManager.default.isExecutableFile(atPath: executableURL.path) else {
            throw MTPError.helperNotInstalled
        }

        return try await withCheckedThrowingContinuation { continuation in
            let queue = DispatchQueue.global(qos: .userInitiated)
            queue.async {
                let process = Process()
                let stdoutPipe = Pipe()
                let stderrPipe = Pipe()

                process.executableURL = executableURL
                process.arguments = arguments
                process.standardOutput = stdoutPipe
                process.standardError = stderrPipe
                process.standardInput = FileHandle.nullDevice

                let executionBox = ProcessExecutionBox(
                    process: process,
                    stdoutHandle: stdoutPipe.fileHandleForReading,
                    stderrHandle: stderrPipe.fileHandleForReading
                )
                let stdoutBox = LockedDataBox()
                let stderrBox = LockedDataBox()
                let timedOutBox = LockedBoolBox()
                let timeoutBox = LockedTimeoutBox()
                let group = DispatchGroup()

                // Enter for termination, stdout drain, and stderr drain before spawning
                // so a fast-exiting child cannot race ahead of pipe draining.
                group.enter()
                group.enter()
                group.enter()

                process.terminationHandler = { _ in
                    executionBox.markFinished()
                    group.leave()
                }

                do {
                    try process.run()
                } catch {
                    process.terminationHandler = nil
                    group.leave()
                    group.leave()
                    group.leave()
                    continuation.resume(throwing: error)
                    return
                }

                if let timeoutSeconds, timeoutSeconds > 0 {
                    let workItem = DispatchWorkItem {
                        if executionBox.terminateIfRunning() {
                            timedOutBox.setTrue()
                        }
                    }
                    timeoutBox.set(workItem)
                    queue.asyncAfter(deadline: .now() + timeoutSeconds, execute: workItem)
                }

                queue.async {
                    stdoutBox.set(executionBox.readStdout())
                    group.leave()
                }

                queue.async {
                    stderrBox.set(executionBox.readStderr())
                    group.leave()
                }

                group.notify(queue: queue) {
                    timeoutBox.cancel()
                    if timedOutBox.get() {
                        continuation.resume(throwing: MTPError.disconnectedMidTransfer)
                        return
                    }
                    let stdout = String(decoding: stdoutBox.get(), as: UTF8.self)
                    let stderr = String(decoding: stderrBox.get(), as: UTF8.self)
                    continuation.resume(
                        returning: MTPProcessOutput(
                            exitCode: executionBox.terminationStatus(),
                            stdout: stdout,
                            stderr: stderr
                        )
                    )
                }
            }
        }
    }
}
#endif

/// Auto-retry policy for transient MTP failures (such as a phone screen locking mid-transfer).
public struct MTPRetryPolicy: Sendable, Equatable {
    public let maxAttempts: Int
    public let initialDelayNanoseconds: UInt64
    public let backoffMultiplier: Double
    public let retryOnLocked: Bool
    public let retryOnDisconnect: Bool

    public static let `default` = MTPRetryPolicy()

    public static let immediate = MTPRetryPolicy(
        maxAttempts: 3,
        initialDelayNanoseconds: 0,
        backoffMultiplier: 1.0,
        retryOnLocked: true,
        retryOnDisconnect: true
    )

    public init(
        maxAttempts: Int = 3,
        initialDelayNanoseconds: UInt64 = 300_000_000,
        backoffMultiplier: Double = 2.0,
        retryOnLocked: Bool = true,
        retryOnDisconnect: Bool = true
    ) {
        self.maxAttempts = max(1, maxAttempts)
        self.initialDelayNanoseconds = initialDelayNanoseconds
        self.backoffMultiplier = max(1.0, backoffMultiplier)
        self.retryOnLocked = retryOnLocked
        self.retryOnDisconnect = retryOnDisconnect
    }

    public func shouldRetry(error: MTPError, attempt: Int) -> Bool {
        guard attempt < maxAttempts else { return false }
        switch error {
        case .deviceLocked:
            return retryOnLocked
        case .disconnectedMidTransfer:
            return retryOnDisconnect
        default:
            return false
        }
    }

    public func delayNanoseconds(forAttempt attempt: Int) -> UInt64 {
        guard initialDelayNanoseconds > 0, attempt > 1 else {
            return initialDelayNanoseconds
        }
        let maxDelay = Double(UInt64.max / 2)
        var scaled = Double(initialDelayNanoseconds)
        for _ in 1..<attempt {
            scaled *= backoffMultiplier
            if scaled >= maxDelay {
                return UInt64(maxDelay)
            }
        }
        return UInt64(max(0, scaled))
    }
}

/// Clean boundary around an external MTP helper (`go-mtpx` / Kalam CLI) or test mock.
public protocol MTPHelperTransport: Sendable {
    func isHelperAvailable() async -> Bool
    func listDevices() async throws -> [MTPDeviceInfo]
    func listDirectory(deviceID: String, path: String) async throws -> [MTPDirectoryEntry]
    func stat(deviceID: String, path: String) async throws -> MTPDirectoryEntry
    func createDirectory(deviceID: String, path: String) async throws
    func createFile(deviceID: String, path: String, contents: Data?) async throws
    func rename(deviceID: String, path: String, to newName: String) async throws -> String
    func remove(deviceID: String, path: String) async throws
    func downloadFile(deviceID: String, remotePath: String, to localURL: URL) async throws
    func uploadFile(deviceID: String, localURL: URL, to remotePath: String) async throws
}

/// Default macOS transport executing an isolated `go-mtpx` / Kalam helper binary via `Process`
/// argument arrays (zero Electron, zero shell string interpolation). On iOS, gracefully reports
/// `.helperNotInstalled` so the app target compiles cleanly.
public actor ProcessMTPHelperTransport: MTPHelperTransport {
    /// Free ($0) open-source setup hints surfaced when the isolated helper binary is absent.
    public static let helperInstallInstructions: String = """
    McFiles keeps MTP transfers native and lightweight ($0, zero Electron) by isolating go-mtpx / Kalam in a small helper binary.
    • Install or place the open-source go-mtpx / Kalam CLI binary at /opt/homebrew/bin/go-mtpx (or pass a custom path in Settings).
    • Optional $0 alternative: install Android Platform Tools (`brew install android-platform-tools`) and use ADB mode over USB or Wi-Fi.
    """

    /// Default locations inspected when no explicit helper binary URL is supplied.
    public static let defaultSearchPaths: [String] = [
        "/opt/homebrew/bin/go-mtpx",
        "/usr/local/bin/go-mtpx",
        "/opt/homebrew/bin/mtpx",
        "/usr/local/bin/mtpx",
        "/opt/homebrew/bin/kalam-mtp",
        "/usr/local/bin/kalam-mtp"
    ]

    private let explicitExecutableURL: URL?
    private let searchPaths: [String]
    private let commandTimeoutSeconds: TimeInterval

    public init(
        executableURL: URL? = nil,
        searchPaths: [String] = ProcessMTPHelperTransport.defaultSearchPaths,
        commandTimeoutSeconds: TimeInterval = 60
    ) {
        self.explicitExecutableURL = executableURL
        self.searchPaths = searchPaths
        self.commandTimeoutSeconds = commandTimeoutSeconds
    }

    public func isHelperAvailable() async -> Bool {
        resolveExecutableURL() != nil
    }

    public func listDevices() async throws -> [MTPDeviceInfo] {
        let output = try await runHelper(arguments: ["devices", "--json"])
        return try decodeJSON([MTPDeviceInfo].self, from: output.stdout)
    }

    public func listDirectory(deviceID: String, path: String) async throws -> [MTPDirectoryEntry] {
        let normalized = MTPURI.normalizePath(path)
        let output = try await runHelper(arguments: [
            "ls",
            "--device", deviceID,
            "--path", normalized,
            "--json"
        ])
        return try decodeJSON([MTPDirectoryEntry].self, from: output.stdout)
    }

    public func stat(deviceID: String, path: String) async throws -> MTPDirectoryEntry {
        let normalized = MTPURI.normalizePath(path)
        let output = try await runHelper(arguments: [
            "stat",
            "--device", deviceID,
            "--path", normalized,
            "--json"
        ])
        return try decodeJSON(MTPDirectoryEntry.self, from: output.stdout)
    }

    public func createDirectory(deviceID: String, path: String) async throws {
        let normalized = MTPURI.normalizePath(path)
        _ = try await runHelper(arguments: [
            "mkdir",
            "--device", deviceID,
            "--path", normalized
        ])
    }

    public func createFile(deviceID: String, path: String, contents: Data?) async throws {
        let tempURL = FileManager.default.temporaryDirectory
            .appendingPathComponent("mcfiles-mtp-\(UUID().uuidString)")
        try (contents ?? Data()).write(to: tempURL, options: .atomic)
        defer {
            try? FileManager.default.removeItem(at: tempURL)
        }
        try await uploadFile(deviceID: deviceID, localURL: tempURL, to: path)
    }

    public func rename(deviceID: String, path: String, to newName: String) async throws -> String {
        let normalized = MTPURI.normalizePath(path)
        let safeName = try MTPURI.validateSingleFilename(newName)
        let destination = MTPURI.appendingPathComponent(safeName, to: MTPURI.parentPath(of: normalized))
        _ = try await runHelper(arguments: [
            "mv",
            "--device", deviceID,
            "--src", normalized,
            "--dst", destination
        ])
        return destination
    }

    public func remove(deviceID: String, path: String) async throws {
        let normalized = MTPURI.normalizePath(path)
        _ = try await runHelper(arguments: [
            "rm",
            "--device", deviceID,
            "--path", normalized
        ])
    }

    public func downloadFile(deviceID: String, remotePath: String, to localURL: URL) async throws {
        let normalized = MTPURI.normalizePath(remotePath)
        _ = try await runHelper(arguments: [
            "get",
            "--device", deviceID,
            "--src", normalized,
            "--dst", localURL.path
        ])
    }

    public func uploadFile(deviceID: String, localURL: URL, to remotePath: String) async throws {
        let normalized = MTPURI.normalizePath(remotePath)
        _ = try await runHelper(arguments: [
            "put",
            "--device", deviceID,
            "--src", localURL.path,
            "--dst", normalized
        ])
    }

    /// Maps helper exit status and stderr text into typed, user-friendly `MTPError` values.
    public static func mapHelperError(
        exitCode: Int32,
        stderr: String,
        detectedHolders: [String] = []
    ) -> MTPError {
        let lower = stderr.lowercased()

        if lower.contains("busy")
            || lower.contains("claim interface")
            || lower.contains("ebusy")
            || lower.contains("ptpcamerad")
            || lower.contains("access denied")
            || lower.contains("already in use") {
            return .usbInterfaceBusy(holders: detectedHolders)
        }
        if lower.contains("locked") || lower.contains("unlock") || lower.contains("screen is off") {
            return .deviceLocked
        }
        if lower.contains("no storage")
            || lower.contains("file transfer")
            || lower.contains("charging only")
            || lower.contains("mtp mode") {
            return .transferModeNotSelected
        }
        if lower.contains("charge-only") || lower.contains("no data lines") {
            return .chargeOnlyCableSuspected
        }
        if lower.contains("disconnected")
            || lower.contains("enodev")
            || lower.contains("no such device")
            || lower.contains("broken pipe")
            || lower.contains("timed out") {
            return .disconnectedMidTransfer
        }
        if lower.contains("no such file") || lower.contains("not found") || lower.contains("enoent") {
            return .pathNotFound(stderr.trimmingCharacters(in: .whitespacesAndNewlines))
        }
        if lower.contains("unsupported") || lower.contains("not implemented") {
            return .unsupportedOperation
        }

        return .helperFailed(exitCode: exitCode, message: stderr)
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

    private func runHelper(arguments: [String]) async throws -> MTPProcessOutput {
        #if os(macOS)
        guard let executableURL = resolveExecutableURL() else {
            throw MTPError.helperNotInstalled
        }
        let output = try await MTPProcessRunner.run(
            executableURL: executableURL,
            arguments: arguments,
            timeoutSeconds: commandTimeoutSeconds
        )
        guard output.exitCode == 0 else {
            let report = try? await MTPConflictDoctor.detectRunningConflicts()
            let holders = report?.holderNames ?? []
            throw Self.mapHelperError(
                exitCode: output.exitCode,
                stderr: output.stderr.isEmpty ? output.stdout : output.stderr,
                detectedHolders: holders
            )
        }
        return output
        #else
        throw MTPError.helperNotInstalled
        #endif
    }

    private func decodeJSON<T: Decodable>(_ type: T.Type, from stdout: String) throws -> T {
        let data = Data(stdout.utf8)
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        do {
            return try decoder.decode(type, from: data)
        } catch {
            throw MTPError.helperFailed(exitCode: 0, message: "Malformed helper JSON response: \(error.localizedDescription)")
        }
    }
}

/// Unified `FileSystemProvider` for Android phones, tablets, drones, and cameras via an isolated
/// `go-mtpx` / Kalam helper (`mtp://` scheme). Supports `> 4 GB` files, VID:PID quirk profiles,
/// conflict enrichment, and auto-retry on transient sleep/disconnect errors.
public actor MTPProvider: FileSystemProvider {
    public nonisolated let scheme: String = "mtp"
    public nonisolated let capabilities: FileSystemCapabilities = [.read, .write, .atomicRename]

    public let quirkDB: MTPDeviceQuirkDB
    public let retryPolicy: MTPRetryPolicy

    private let transport: MTPHelperTransport
    private let conflictDetector: @Sendable () async -> [String]

    public init(
        transport: MTPHelperTransport = ProcessMTPHelperTransport(),
        quirkDB: MTPDeviceQuirkDB = .builtIn,
        retryPolicy: MTPRetryPolicy = .default,
        conflictDetector: (@Sendable () async -> [String])? = nil
    ) {
        self.transport = transport
        self.quirkDB = quirkDB
        self.retryPolicy = retryPolicy
        if let conflictDetector {
            self.conflictDetector = conflictDetector
        } else {
            #if os(macOS)
            self.conflictDetector = {
                let report = try? await MTPConflictDoctor.detectRunningConflicts()
                return report?.holderNames ?? []
            }
            #else
            self.conflictDetector = { [] }
            #endif
        }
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

    public func listDevices() async throws -> [MTPDeviceInfo] {
        try await executeWithPolicy {
            try await transport.listDevices()
        }
    }

    public func quirkProfile(for device: MTPDeviceInfo) -> MTPDeviceQuirkProfile? {
        quirkDB.lookup(for: device)
    }

    public func troubleshoot(_ error: MTPError) -> [String] {
        MTPConflictDoctor.troubleshootingSteps(for: error)
    }

    public func stat(at url: URL) async throws -> FileItem {
        let location = try MTPURI.parse(url, expectedScheme: scheme)
        let entry = try await executeWithPolicy {
            try await transport.stat(deviceID: location.deviceID, path: location.path)
        }
        return entry.toFileItem(scheme: scheme, deviceID: location.deviceID)
    }

    public func createDirectory(at url: URL) async throws {
        let location = try MTPURI.parse(url, expectedScheme: scheme)
        try await executeWithPolicy {
            try await transport.createDirectory(deviceID: location.deviceID, path: location.path)
        }
    }

    public func createFile(at url: URL, contents: Data?) async throws {
        let location = try MTPURI.parse(url, expectedScheme: scheme)
        try await executeWithPolicy {
            try await transport.createFile(deviceID: location.deviceID, path: location.path, contents: contents)
        }
    }

    public func rename(at url: URL, to newName: String) async throws -> URL {
        let location = try MTPURI.parse(url, expectedScheme: scheme)
        let safeName = try MTPURI.validateSingleFilename(newName)
        let newPath = try await executeWithPolicy {
            try await transport.rename(deviceID: location.deviceID, path: location.path, to: safeName)
        }
        return MTPURI.makeURL(scheme: scheme, deviceID: location.deviceID, path: newPath)
    }

    public func remove(at url: URL, moveToTrash: Bool) async throws {
        if moveToTrash {
            throw MTPError.unsupportedOperation
        }
        let location = try MTPURI.parse(url, expectedScheme: scheme)
        try await executeWithPolicy {
            try await transport.remove(deviceID: location.deviceID, path: location.path)
        }
    }

    /// Streams a remote file (including `> 4 GB` videos) directly to disk without buffering in memory.
    public func downloadFile(at url: URL, to localURL: URL) async throws {
        let location = try MTPURI.parse(url, expectedScheme: scheme)
        try await executeWithPolicy {
            try await transport.downloadFile(deviceID: location.deviceID, remotePath: location.path, to: localURL)
        }
    }

    /// Streams a local file (including `> 4 GB` videos) directly to the device without buffering in memory.
    public func uploadFile(from localURL: URL, to url: URL) async throws {
        let location = try MTPURI.parse(url, expectedScheme: scheme)
        try await executeWithPolicy {
            try await transport.uploadFile(deviceID: location.deviceID, localURL: localURL, to: location.path)
        }
    }

    public nonisolated func watchDirectory(at url: URL) -> AsyncStream<DirectoryChangeEvent> {
        AsyncStream { continuation in
            continuation.onTermination = { @Sendable _ in }
        }
    }

    private func fetchDirectoryItems(at url: URL, includeHidden: Bool) async throws -> [FileItem] {
        let location = try MTPURI.parse(url, expectedScheme: scheme)
        let entries = try await executeWithPolicy {
            try await transport.listDirectory(deviceID: location.deviceID, path: location.path)
        }
        return entries
            .filter { includeHidden || !$0.isHidden }
            .map { $0.toFileItem(scheme: scheme, deviceID: location.deviceID) }
    }

    private func executeWithPolicy<T: Sendable>(
        operation: () async throws -> T
    ) async throws -> T {
        guard await transport.isHelperAvailable() else {
            throw MTPError.helperNotInstalled
        }

        var attempt = 1
        while true {
            do {
                return try await operation()
            } catch let mtpError as MTPError {
                if case .usbInterfaceBusy(let existingHolders) = mtpError, existingHolders.isEmpty {
                    let detected = await conflictDetector()
                    throw MTPError.usbInterfaceBusy(holders: detected)
                }

                if retryPolicy.shouldRetry(error: mtpError, attempt: attempt) {
                    let delay = retryPolicy.delayNanoseconds(forAttempt: attempt)
                    if delay > 0 {
                        try await Task.sleep(nanoseconds: delay)
                    }
                    attempt += 1
                    continue
                }
                throw mtpError
            }
        }
    }
}
