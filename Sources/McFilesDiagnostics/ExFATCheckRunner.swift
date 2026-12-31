// SPDX-License-Identifier: MIT
import Foundation

/// Classified integrity outcome from a read-only `fsck_exfat -n` inspection.
public enum ExFATCheckStatus: String, Sendable, Codable, Equatable {
    case clean
    case dirtyBit
    case allocationError
    case corrupt
    case unknown
}

/// Structured result of an `fsck_exfat -n` dry-run check.
public struct ExFATCheckResult: Sendable, Codable, Equatable {
    public let deviceIdentifier: String
    public let status: ExFATCheckStatus
    public let volumeName: String?
    public let exitCode: Int32
    public let findings: [String]
    public let rawOutput: String
    public let wasDryRun: Bool
    public let summary: String

    public var isClean: Bool {
        status == .clean
    }

    public var recommendedNextStep: String {
        switch status {
        case .clean:
            return "The exFAT volume looks healthy and is safe to mount normally."
        case .dirtyBit:
            return "Copy critical files if accessible, then run a guided repair or 'chkdsk /f' on Windows to clear the dirty bit."
        case .allocationError:
            return "Back up important files before running repair; allocation table inconsistencies were detected."
        case .corrupt:
            return "Stop writes immediately and clone the drive to a healthy disk image before attempting repair."
        case .unknown:
            return "Review the raw diagnostic output before taking any repair action."
        }
    }

    public init(
        deviceIdentifier: String,
        status: ExFATCheckStatus,
        volumeName: String? = nil,
        exitCode: Int32 = 0,
        findings: [String] = [],
        rawOutput: String,
        wasDryRun: Bool = true,
        summary: String
    ) {
        self.deviceIdentifier = deviceIdentifier
        self.status = status
        self.volumeName = volumeName
        self.exitCode = exitCode
        self.findings = findings
        self.rawOutput = rawOutput
        self.wasDryRun = wasDryRun
        self.summary = summary
    }
}

/// Errors produced when validating or invoking `fsck_exfat -n`.
public enum ExFATCheckError: Error, Sendable, LocalizedError, Equatable {
    case invalidBSDIdentifier(String)
    case commandFailed(String)
    case unsupportedPlatform

    public var errorDescription: String? {
        switch self {
        case .invalidBSDIdentifier(let identifier):
            return "Invalid BSD disk identifier for exFAT check: \(identifier)"
        case .commandFailed(let message):
            return "fsck_exfat dry-run failed to execute: \(message)"
        case .unsupportedPlatform:
            return "fsck_exfat is only available on macOS."
        }
    }
}

/// Strictly read-only dry-run runner and output parser for `/sbin/fsck_exfat -n`.
/// Per ADR-004, this type NEVER executes `-y` or modifies disk blocks automatically.
public actor ExFATCheckRunner {
    public static let executablePath = "/sbin/fsck_exfat"

    public init() {}

    /// Parses raw stdout/stderr text emitted by `fsck_exfat -n` into a structured `ExFATCheckResult`.
    public static func parseOutput(
        _ output: String,
        exitCode: Int32 = 0,
        deviceIdentifier: String = ""
    ) -> ExFATCheckResult {
        let lines = output
            .components(separatedBy: .newlines)
            .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
            .filter { !$0.isEmpty }

        let lower = output.lowercased()
        let volumeName = extractVolumeName(from: output)

        let corruptionIndicators = [
            "corrupt",
            "invalid boot",
            "bad boot",
            "not an exfat",
            "unrecoverable",
            "main boot region and backup boot region",
            "boot region checksum",
            "too many errors",
            "cannot read",
            "can't open",
            "i/o error",
            "invalid signature",
            "damaged",
            "appears to be corrupt"
        ]

        let allocationIndicators = [
            "allocation bitmap",
            "bitmap does not match",
            "cluster chain",
            "cluster count",
            "invalid cluster",
            "cross-linked",
            "cross linked",
            "lost cluster",
            "free space mismatch",
            "invalid file size",
            "directory entry",
            "up-case table",
            "upcase table"
        ]

        let dirtyIndicators = [
            "not cleanly unmounted",
            "not properly unmounted",
            "volume is dirty",
            "dirty bit",
            "dirty flag",
            "active flag",
            "volume was not closed properly",
            "would be modified",
            "volume needs repair",
            "active bit is set"
        ]

        let cleanIndicators = [
            "appears to be ok",
            "is clean",
            "no errors found",
            "volume appears to be ok"
        ]

        let hasCorruption = corruptionIndicators.contains(where: { lower.contains($0) })
        let hasAllocationError = allocationIndicators.contains(where: { lower.contains($0) })
        let hasDirtyBit = dirtyIndicators.contains(where: { lower.contains($0) })
        let hasCleanMessage = cleanIndicators.contains(where: { lower.contains($0) })

        let status: ExFATCheckStatus
        let summary: String

        if hasCorruption {
            status = .corrupt
            summary = "exFAT volume reports severe structural or boot-region corruption."
        } else if hasAllocationError {
            status = .allocationError
            summary = "exFAT volume has allocation bitmap or cluster-chain errors."
        } else if hasDirtyBit {
            status = .dirtyBit
            summary = "exFAT volume has a dirty/active flag from an improper ejection."
        } else if hasCleanMessage && exitCode == 0 {
            status = .clean
            summary = "exFAT volume passed the read-only check with no errors."
        } else if exitCode != 0 {
            status = .unknown
            summary = "fsck_exfat exited with status \(exitCode) without a recognized clean result."
        } else {
            status = .unknown
            summary = "Could not determine exFAT health from fsck_exfat output."
        }

        let findings = lines.filter { line in
            let l = line.lowercased()
            if l.hasPrefix("** checking") || l.hasPrefix("** verifying") {
                return false
            }
            if l.hasPrefix("** phase") || l.hasPrefix("no write") {
                return false
            }
            return true
        }

        return ExFATCheckResult(
            deviceIdentifier: deviceIdentifier,
            status: status,
            volumeName: volumeName,
            exitCode: exitCode,
            findings: findings,
            rawOutput: output,
            wasDryRun: true,
            summary: summary
        )
    }

    /// Executes `/sbin/fsck_exfat -n <dev>` strictly read-only (macOS only).
    /// Never passes `-y` or `-p` flags.
    public func dryRunCheck(bsdIdentifier: String) async throws -> ExFATCheckResult {
        let sanitized: String
        do {
            sanitized = try DiskUtilClient.validateBSDIdentifier(bsdIdentifier)
        } catch {
            throw ExFATCheckError.invalidBSDIdentifier(bsdIdentifier)
        }

        #if os(macOS)
        let output: DiagnosticsCommandOutput
        do {
            output = try await DiagnosticsCommandRunner.run(
                executable: Self.executablePath,
                arguments: ["-n", sanitized]
            )
        } catch {
            throw ExFATCheckError.commandFailed(error.localizedDescription)
        }

        let combined = [
            String(data: output.stdout, encoding: .utf8) ?? "",
            String(data: output.stderr, encoding: .utf8) ?? ""
        ]
        .filter { !$0.isEmpty }
        .joined(separator: "\n")

        return Self.parseOutput(
            combined,
            exitCode: output.exitCode,
            deviceIdentifier: sanitized
        )
        #else
        throw ExFATCheckError.unsupportedPlatform
        #endif
    }

    private static func extractVolumeName(from output: String) -> String? {
        let patterns = [
            #"Volume name is ([^.\r\n]+)"#,
            #"The volume (.+?) appears to be OK"#,
            #"The volume (.+?) appears to be corrupt"#
        ]
        let nsOutput = output as NSString
        let fullRange = NSRange(location: 0, length: nsOutput.length)

        for pattern in patterns {
            guard let regex = try? NSRegularExpression(pattern: pattern, options: [.caseInsensitive]),
                  let match = regex.firstMatch(in: output, options: [], range: fullRange),
                  match.numberOfRanges >= 2 else {
                continue
            }
            let captured = nsOutput.substring(with: match.range(at: 1))
                .trimmingCharacters(in: .whitespacesAndNewlines)
            if !captured.isEmpty {
                return captured
            }
        }
        return nil
    }
}
