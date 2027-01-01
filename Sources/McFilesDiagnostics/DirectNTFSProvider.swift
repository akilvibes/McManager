// SPDX-License-Identifier: MIT
import Foundation
import McFilesCore
import McFilesFileSystem

/// Zero-cost (\$0) NTFS write strategies aligned with ADR-010 (no paid Apple Developer certificate required).
public enum NTFSBackendOption: String, Sendable, Codable, Equatable, CaseIterable {
    case freePreSignedFSKit
    case directUserSpaceNTFS3G
    case copyOffConvertExFAT
    case macFUSEFallback

    public var displayName: String {
        switch self {
        case .freePreSignedFSKit:
            return "Free Pre-Signed FSKit Driver (e.g., NTFSTool Mac App Store)"
        case .directUserSpaceNTFS3G:
            return "Direct User-Space NTFS Helper (ntfs-3g / ntfsprogs)"
        case .copyOffConvertExFAT:
            return "Copy-Off & Convert to exFAT (Zero Drivers)"
        case .macFUSEFallback:
            return "macFUSE Fallback (Optional Legacy Bridge)"
        }
    }

    public var detail: String {
        switch self {
        case .freePreSignedFSKit:
            return "Coexists with a free, already-signed FSKit extension for native Finder/McManager read-write with zero SIP changes."
        case .directUserSpaceNTFS3G:
            return "Runs isolated GPL user-space tools in a separate process (ADR-002). No FSKit certificate, no kext, and no SIP downgrade."
        case .copyOffConvertExFAT:
            return "Backs up with SHA-256 verification and converts to exFAT for native Mac, Windows, and iPhone/iPad read-write forever."
        case .macFUSEFallback:
            return "Optional fallback when macFUSE is already installed; not recommended as default on macOS 26.6+/27 due to upstream FSKit regressions."
        }
    }

    public var requiresPaidCertificate: Bool {
        false
    }

    public var isZeroCost: Bool {
        true
    }
}

/// Snapshot of free NTFS backends and user-space utilities detected on the host.
public struct NTFSDriverStatus: Sendable, Codable, Equatable {
    public let ntfs3gPath: String?
    public let ntfsProgsAvailable: [String]
    public let detectedFSKitMountTypes: [String]
    public let macFUSEInstalled: Bool
    public let availableBackends: [NTFSBackendOption]
    public let recommendedBackend: NTFSBackendOption

    public init(
        ntfs3gPath: String?,
        ntfsProgsAvailable: [String] = [],
        detectedFSKitMountTypes: [String] = [],
        macFUSEInstalled: Bool = false,
        availableBackends: [NTFSBackendOption],
        recommendedBackend: NTFSBackendOption
    ) {
        self.ntfs3gPath = ntfs3gPath
        self.ntfsProgsAvailable = ntfsProgsAvailable
        self.detectedFSKitMountTypes = detectedFSKitMountTypes
        self.macFUSEInstalled = macFUSEInstalled
        self.availableBackends = availableBackends
        self.recommendedBackend = recommendedBackend
    }
}

/// Detects installed free NTFS tools (`ntfs-3g`, `ntfsprogs`, known FSKit mount types, macFUSE).
public enum NTFSDriverStatusDetector {
    public static let knownNTFS3GPaths = [
        "/opt/homebrew/bin/ntfs-3g",
        "/usr/local/bin/ntfs-3g",
        "/opt/local/bin/ntfs-3g",
        "/usr/bin/ntfs-3g"
    ]

    public static let knownNTFSProgsDirectories = [
        "/opt/homebrew/bin",
        "/usr/local/bin",
        "/opt/homebrew/sbin",
        "/usr/local/sbin",
        "/opt/local/bin",
        "/usr/bin",
        "/usr/sbin"
    ]

    public static let ntfsProgNames = [
        "ntfsls",
        "ntfsinfo",
        "ntfscat",
        "ntfscp",
        "ntfsmkdir",
        "ntfsrm",
        "ntfsmv",
        "ntfsfix"
    ]

    public static let knownFSKitNTFSMountTypes: Set<String> = [
        "ntfs_fskit",
        "fskit_ntfs",
        "ntfstool",
        "com.apple.fskit.ntfs"
    ]

    public static let knownMacFUSEPaths = [
        "/Library/Filesystems/macfuse.fs",
        "/Library/Filesystems/osxfuse.fs"
    ]

    /// True if a mount type string matches a known third-party FSKit NTFS driver.
    public static func isKnownFSKitNTFSMountType(_ mountType: String) -> Bool {
        let normalized = mountType.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        if knownFSKitNTFSMountTypes.contains(normalized) {
            return true
        }
        return normalized.contains("ntfs") && (normalized.contains("fskit") || normalized.contains("ntfstool"))
    }

    /// Pure detection method accepting filesystem predicate closures for deterministic unit testing.
    public static func detect(
        mountTypes: [String] = [],
        executableExists: (String) -> Bool,
        directoryExists: (String) -> Bool
    ) -> NTFSDriverStatus {
        var bundleDirs: [String] = []
        if let resPath = Bundle.main.resourceURL?.appendingPathComponent("ntfsprogs").path {
            bundleDirs.append(resPath)
        }
        if let execDir = Bundle.main.executableURL?.deletingLastPathComponent().appendingPathComponent("ntfsprogs").path {
            bundleDirs.append(execDir)
        }

        let allNTFS3GPaths = bundleDirs.map { "\($0)/ntfs-3g" } + knownNTFS3GPaths
        let ntfs3gPath = allNTFS3GPaths.first(where: executableExists)

        let allProgsDirs = bundleDirs + knownNTFSProgsDirectories
        var foundProgs: [String] = []
        var seenProgs = Set<String>()
        for dir in allProgsDirs {
            for prog in ntfsProgNames where !seenProgs.contains(prog) {
                let path = "\(dir)/\(prog)"
                if executableExists(path) {
                    foundProgs.append(prog)
                    seenProgs.insert(prog)
                }
            }
        }

        let detectedFSKit = mountTypes.filter(isKnownFSKitNTFSMountType)
        let macFUSEInstalled = knownMacFUSEPaths.contains(where: directoryExists)

        var available: [NTFSBackendOption] = []
        if !detectedFSKit.isEmpty {
            available.append(.freePreSignedFSKit)
        }
        if ntfs3gPath != nil || !foundProgs.isEmpty {
            available.append(.directUserSpaceNTFS3G)
        }
        if macFUSEInstalled {
            available.append(.macFUSEFallback)
        }
        // Copy-Off & Convert to exFAT is always available at $0 with zero drivers.
        available.append(.copyOffConvertExFAT)

        let recommended: NTFSBackendOption
        if !detectedFSKit.isEmpty {
            recommended = .freePreSignedFSKit
        } else if ntfs3gPath != nil || !foundProgs.isEmpty {
            recommended = .directUserSpaceNTFS3G
        } else {
            recommended = .copyOffConvertExFAT
        }

        return NTFSDriverStatus(
            ntfs3gPath: ntfs3gPath,
            ntfsProgsAvailable: foundProgs.sorted(),
            detectedFSKitMountTypes: detectedFSKit,
            macFUSEInstalled: macFUSEInstalled,
            availableBackends: available,
            recommendedBackend: recommended
        )
    }

    /// Probes the current host using `FileManager.default`.
    public static func detectInstalled(mountTypes: [String] = []) -> NTFSDriverStatus {
        let fileManager = FileManager.default
        return detect(
            mountTypes: mountTypes,
            executableExists: { fileManager.isExecutableFile(atPath: $0) },
            directoryExists: { path in
                var isDir: ObjCBool = false
                return fileManager.fileExists(atPath: path, isDirectory: &isDir) && isDir.boolValue
            }
        )
    }
}

/// Structured step in the Windows Fast Startup / NTFS dirty-flag remediation guide.
public struct WindowsRemediationStep: Identifiable, Sendable, Codable, Equatable {
    public let id: String
    public let order: Int
    public let title: String
    public let command: String?
    public let detail: String

    public init(id: String, order: Int, title: String, command: String?, detail: String) {
        self.id = id
        self.order = order
        self.title = title
        self.command = command
        self.detail = detail
    }
}

/// Plain-English 3-step remediation guide for hibernated or dirty NTFS drives.
public enum WindowsFastStartupGuide {
    public static let title = "Fix NTFS Drive on Windows (3 Steps)"
    public static let summary = "Windows Fast Startup, hibernation, or an unsafe unplug leaves a dirty flag on NTFS drives. McManager keeps them Read-Only until Windows closes the volume cleanly."

    public static let steps: [WindowsRemediationStep] = [
        WindowsRemediationStep(
            id: "disable-fast-startup",
            order: 1,
            title: "Disable Fast Startup & Hibernation",
            command: "powercfg /h off",
            detail: "Open Command Prompt (Run as Administrator) on Windows and run 'powercfg /h off' so Windows stops hibernating mounted NTFS drives."
        ),
        WindowsRemediationStep(
            id: "full-shutdown",
            order: 2,
            title: "Perform a Full Shutdown (or Safely Eject)",
            command: "shutdown /s /f /t 0",
            detail: "Plug the drive into Windows, use 'Safely Remove Hardware' for external disks, or run a full shutdown instead of Hybrid Sleep."
        ),
        WindowsRemediationStep(
            id: "run-chkdsk",
            order: 3,
            title: "Clear the NTFS Dirty Flag with chkdsk",
            command: "chkdsk X: /f",
            detail: "Replace X: with your drive letter in Administrator Command Prompt to replay the NTFS journal and clear the dirty flag, then safely eject."
        )
    ]
}

/// Errors thrown by `DirectNTFSProvider` across its isolated GPL helper boundary.
public enum DirectNTFSError: Error, Sendable, LocalizedError, Equatable {
    case writeRefusedDirtyOrProtected(access: VolumeMountAccess, reason: String)
    case helperNotAvailable(String)
    case invalidBSDIdentifier(String)
    case invalidPath(String)
    case operationFailed(exitCode: Int32, message: String)
    case unsupportedPlatform

    public var errorDescription: String? {
        switch self {
        case .writeRefusedDirtyOrProtected(let access, let reason):
            return "Write refused (\(access.rawValue)): \(reason)"
        case .helperNotAvailable(let path):
            return "External NTFS helper is not available at \(path)."
        case .invalidBSDIdentifier(let identifier):
            return "Invalid BSD disk identifier: \(identifier)"
        case .invalidPath(let path):
            return "Invalid NTFS path or filename: \(path)"
        case .operationFailed(let exitCode, let message):
            return "NTFS helper failed (exit \(exitCode)): \(message)"
        case .unsupportedPlatform:
            return "Direct user-space NTFS helpers are only available on macOS."
        }
    }
}

/// Immutable request sent across the ADR-002 separate-process boundary (zero shell interpolation).
public struct NTFSCommandRequest: Sendable, Equatable {
    public let executablePath: String
    public let arguments: [String]

    public init(executablePath: String, arguments: [String]) {
        self.executablePath = executablePath
        self.arguments = arguments
    }
}

/// Abstract process boundary so tests can verify argument safety and dirty-flag refusal without binaries.
public protocol NTFSHelperExecutor: Sendable {
    func execute(_ request: NTFSCommandRequest) async throws -> (stdout: Data, stderr: Data, exitCode: Int32)
}

/// Default process executor delegating strictly to `DiagnosticsCommandRunner` on macOS (ADR-002).
public struct DefaultNTFSHelperExecutor: NTFSHelperExecutor {
    public init() {}

    public func execute(_ request: NTFSCommandRequest) async throws -> (stdout: Data, stderr: Data, exitCode: Int32) {
        #if os(macOS)
        let output = try await DiagnosticsCommandRunner.run(
            executable: request.executablePath,
            arguments: request.arguments
        )
        return (output.stdout, output.stderr, output.exitCode)
        #else
        throw DirectNTFSError.unsupportedPlatform
        #endif
    }
}

/// Standalone, zero-cert user-space NTFS `FileSystemProvider` (ADR-002 + ADR-010).
/// Delegates operations to external GPL `ntfs-3g` / `ntfsprogs` binaries over a strict
/// process boundary (never statically linked) and unconditionally refuses writes when
/// the volume is hibernated, dirty, or hardware write-protected.
public struct DirectNTFSProvider: FileSystemProvider, Sendable {
    public let scheme: String = "ntfs"
    public let volume: VolumeInfo
    public let helperBinaryPath: String
    public let ntfsProgsDirectory: String
    public let executor: any NTFSHelperExecutor

    /// Mount states where writes MUST be unconditionally refused to protect user data.
    public static let forbiddenWriteStates: Set<VolumeMountAccess> = [
        .readOnlyHibernated,
        .readOnlyDirty,
        .readOnlyWriteProtected
    ]

    public init(
        volume: VolumeInfo,
        helperBinaryPath: String = "/opt/homebrew/bin/ntfs-3g",
        ntfsProgsDirectory: String = "/opt/homebrew/bin",
        executor: any NTFSHelperExecutor = DefaultNTFSHelperExecutor()
    ) {
        self.volume = volume
        self.helperBinaryPath = helperBinaryPath
        self.ntfsProgsDirectory = ntfsProgsDirectory
        self.executor = executor
    }

    /// True only when the NTFS volume is clean and not write-protected, unmounted, or unsupported.
    public var isWriteAllowed: Bool {
        switch volume.mountAccess {
        case .readWrite, .readOnlyNativeNTFS:
            return true
        case .readOnlyHibernated,
             .readOnlyDirty,
             .readOnlyWriteProtected,
             .readOnlyPermissions,
             .unmounted,
             .unsupported:
            return false
        }
    }

    public var capabilities: FileSystemCapabilities {
        if isWriteAllowed {
            return [.read, .write, .atomicRename]
        }
        return [.read]
    }

    /// Enforces the strict dirty/hibernated/write-protected refusal guard before any mutating call.
    public func ensureWriteAllowed() throws {
        switch volume.mountAccess {
        case .readWrite, .readOnlyNativeNTFS:
            return
        case .readOnlyHibernated:
            throw DirectNTFSError.writeRefusedDirtyOrProtected(
                access: .readOnlyHibernated,
                reason: "Volume is hibernated by Windows Fast Startup. Disable it with 'powercfg /h off' and shut down Windows cleanly first."
            )
        case .readOnlyDirty:
            throw DirectNTFSError.writeRefusedDirtyOrProtected(
                access: .readOnlyDirty,
                reason: "Volume has a dirty NTFS flag. Run 'chkdsk /f' on Windows before enabling writes."
            )
        case .readOnlyWriteProtected:
            throw DirectNTFSError.writeRefusedDirtyOrProtected(
                access: .readOnlyWriteProtected,
                reason: "Physical hardware write-protect switch is enabled."
            )
        case .readOnlyPermissions, .unmounted, .unsupported:
            throw DirectNTFSError.writeRefusedDirtyOrProtected(
                access: volume.mountAccess,
                reason: "Volume is not in a writable state (\(volume.mountAccess.rawValue))."
            )
        }
    }

    public func listDirectory(
        at url: URL,
        includeHidden: Bool
    ) -> AsyncThrowingStream<[FileItem], Error> {
        let provider = self
        return AsyncThrowingStream { continuation in
            let task = Task {
                do {
                    let device = try provider.validatedDeviceIdentifier()
                    let ntfsPath = try provider.relativeNTFSPath(for: url)
                    var args = ["-l"]
                    if includeHidden {
                        args.append("-a")
                    }
                    args.append("-p")
                    args.append(ntfsPath)
                    args.append(device)

                    let request = NTFSCommandRequest(
                        executablePath: provider.toolPath("ntfsls"),
                        arguments: args
                    )
                    let result = try await provider.executor.execute(request)
                    guard result.exitCode == 0 else {
                        let err = String(data: result.stderr, encoding: .utf8) ?? ""
                        throw DirectNTFSError.operationFailed(exitCode: result.exitCode, message: err)
                    }
                    let text = String(data: result.stdout, encoding: .utf8) ?? ""
                    let items = Self.parseNTFSLsOutput(text, directoryURL: url, includeHidden: includeHidden)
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

    public func stat(at url: URL) async throws -> FileItem {
        let device = try validatedDeviceIdentifier()
        let ntfsPath = try relativeNTFSPath(for: url)
        let request = NTFSCommandRequest(
            executablePath: toolPath("ntfsinfo"),
            arguments: ["-F", ntfsPath, device]
        )
        let result = try await executor.execute(request)
        guard result.exitCode == 0 else {
            let err = String(data: result.stderr, encoding: .utf8) ?? ""
            throw DirectNTFSError.operationFailed(exitCode: result.exitCode, message: err)
        }
        return FileItem(
            url: url,
            kind: url.hasDirectoryPath ? .directory : .file,
            isReadOnly: !isWriteAllowed,
            isWritable: isWriteAllowed
        )
    }

    public func createDirectory(at url: URL) async throws {
        try ensureWriteAllowed()
        let device = try validatedDeviceIdentifier()
        let ntfsPath = try relativeNTFSPath(for: url)
        let request = NTFSCommandRequest(
            executablePath: toolPath("ntfsmkdir"),
            arguments: [device, ntfsPath]
        )
        let result = try await executor.execute(request)
        guard result.exitCode == 0 else {
            let err = String(data: result.stderr, encoding: .utf8) ?? ""
            throw DirectNTFSError.operationFailed(exitCode: result.exitCode, message: err)
        }
    }

    public func createFile(at url: URL, contents: Data?) async throws {
        try ensureWriteAllowed()
        let device = try validatedDeviceIdentifier()
        let ntfsPath = try relativeNTFSPath(for: url)
        let tempURL = FileManager.default.temporaryDirectory
            .appendingPathComponent("mcfiles-ntfs-\(UUID().uuidString)")
        try (contents ?? Data()).write(to: tempURL, options: .atomic)
        defer {
            try? FileManager.default.removeItem(at: tempURL)
        }

        let request = NTFSCommandRequest(
            executablePath: toolPath("ntfscp"),
            arguments: [device, tempURL.path, ntfsPath]
        )
        let result = try await executor.execute(request)
        guard result.exitCode == 0 else {
            let err = String(data: result.stderr, encoding: .utf8) ?? ""
            throw DirectNTFSError.operationFailed(exitCode: result.exitCode, message: err)
        }
    }

    /// Streams an existing local file directly onto the NTFS volume via `ntfscp` without loading it into RAM.
    public func copyLocalFile(from sourceURL: URL, to destinationURL: URL) async throws {
        try ensureWriteAllowed()
        let device = try validatedDeviceIdentifier()
        let ntfsPath = try relativeNTFSPath(for: destinationURL)
        let request = NTFSCommandRequest(
            executablePath: toolPath("ntfscp"),
            arguments: [device, sourceURL.path, ntfsPath]
        )
        let result = try await executor.execute(request)
        guard result.exitCode == 0 else {
            let err = String(data: result.stderr, encoding: .utf8) ?? ""
            throw DirectNTFSError.operationFailed(exitCode: result.exitCode, message: err)
        }
    }

    public func rename(at url: URL, to newName: String) async throws -> URL {
        try ensureWriteAllowed()
        let trimmed = newName.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty,
              !trimmed.contains("/"),
              !trimmed.contains("\\"),
              !trimmed.contains("\0") else {
            throw DirectNTFSError.invalidPath(newName)
        }

        let device = try validatedDeviceIdentifier()
        let sourcePath = try relativeNTFSPath(for: url)
        let destinationURL = url.deletingLastPathComponent().appendingPathComponent(trimmed)
        let destinationPath = try relativeNTFSPath(for: destinationURL)

        let request = NTFSCommandRequest(
            executablePath: toolPath("ntfsmv"),
            arguments: [device, sourcePath, destinationPath]
        )
        let result = try await executor.execute(request)
        guard result.exitCode == 0 else {
            let err = String(data: result.stderr, encoding: .utf8) ?? ""
            throw DirectNTFSError.operationFailed(exitCode: result.exitCode, message: err)
        }
        return destinationURL
    }

    public func remove(at url: URL, moveToTrash: Bool) async throws {
        try ensureWriteAllowed()
        _ = moveToTrash
        let device = try validatedDeviceIdentifier()
        let ntfsPath = try relativeNTFSPath(for: url)
        let request = NTFSCommandRequest(
            executablePath: toolPath("ntfsrm"),
            arguments: [device, ntfsPath]
        )
        let result = try await executor.execute(request)
        guard result.exitCode == 0 else {
            let err = String(data: result.stderr, encoding: .utf8) ?? ""
            throw DirectNTFSError.operationFailed(exitCode: result.exitCode, message: err)
        }
    }

    public func watchDirectory(at url: URL) -> AsyncStream<DirectoryChangeEvent> {
        _ = url
        return AsyncStream { continuation in
            continuation.finish()
        }
    }

    /// Parses simple `ntfsls -l` style output lines into `FileItem` entries.
    public static func parseNTFSLsOutput(
        _ output: String,
        directoryURL: URL,
        includeHidden: Bool
    ) -> [FileItem] {
        var items: [FileItem] = []
        for rawLine in output.components(separatedBy: .newlines) {
            let line = rawLine.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !line.isEmpty else { continue }
            let isDirectory = line.hasSuffix("/")
            let cleaned = isDirectory ? String(line.dropLast()) : line
            guard !cleaned.isEmpty, cleaned != ".", cleaned != ".." else { continue }
            let isHidden = cleaned.hasPrefix(".")
            if isHidden && !includeHidden {
                continue
            }
            let itemURL = directoryURL.appendingPathComponent(cleaned, isDirectory: isDirectory)
            items.append(
                FileItem(
                    url: itemURL,
                    name: cleaned,
                    kind: isDirectory ? .directory : .file,
                    isHidden: isHidden
                )
            )
        }
        return items
    }

    // MARK: - Private Helpers

    private func toolPath(_ name: String) -> String {
        let base = ntfsProgsDirectory.hasSuffix("/")
            ? String(ntfsProgsDirectory.dropLast())
            : ntfsProgsDirectory
        return "\(base)/\(name)"
    }

    private func validatedDeviceIdentifier() throws -> String {
        guard let bsd = volume.bsdIdentifier else {
            throw DirectNTFSError.invalidBSDIdentifier("missing")
        }
        do {
            return try DiskUtilClient.validateBSDIdentifier(bsd)
        } catch {
            throw DirectNTFSError.invalidBSDIdentifier(bsd)
        }
    }

    private func relativeNTFSPath(for url: URL) throws -> String {
        let path = url.path
        guard !path.contains("\0") else {
            throw DirectNTFSError.invalidPath(path)
        }
        if let mountPath = volume.mountURL?.path, !mountPath.isEmpty, path.hasPrefix(mountPath) {
            let stripped = String(path.dropFirst(mountPath.count))
            return stripped.isEmpty ? "/" : (stripped.hasPrefix("/") ? stripped : "/\(stripped)")
        }
        return path.isEmpty ? "/" : path
    }
}
