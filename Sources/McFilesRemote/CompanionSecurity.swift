// SPDX-License-Identifier: MIT
import Foundation
#if canImport(Security)
import Security
#endif

/// Errors thrown when encoding, decoding, or validating Companion pairing payloads.
public enum CompanionPairingError: Error, Equatable, Sendable, LocalizedError {
    case invalidJSON
    case invalidURL
    case missingHost
    case missingToken
    case invalidPort

    public var errorDescription: String? {
        switch self {
        case .invalidJSON:
            return "The pairing payload is not valid JSON."
        case .invalidURL:
            return "The pairing URL could not be parsed."
        case .missingHost:
            return "The pairing URL is missing a host."
        case .missingToken:
            return "The pairing payload is missing a pairing token."
        case .invalidPort:
            return "The pairing port is out of range."
        }
    }
}

/// Errors thrown by `CompanionPathJail` when rejecting unsafe or escaping paths.
public enum CompanionPathJailError: Error, Equatable, Sendable, LocalizedError {
    case nullByteDetected
    case invalidEncoding
    case absolutePathNotAllowed
    case traversalDetected
    case symlinkEscape
    case invalidRoot

    public var errorDescription: String? {
        switch self {
        case .nullByteDetected:
            return "Path contains a forbidden null byte."
        case .invalidEncoding:
            return "Path contains invalid percent-encoding."
        case .absolutePathNotAllowed:
            return "Absolute paths are not permitted."
        case .traversalDetected:
            return "Directory traversal outside the shared root is not permitted."
        case .symlinkEscape:
            return "Symbolic link target escapes the shared root."
        case .invalidRoot:
            return "Shared root path is invalid."
        }
    }
}

/// Pairing payload encoded into the QR code shown by McFiles on macOS.
public struct CompanionPairingPayload: Codable, Equatable, Hashable, Sendable {
    public static let defaultPort: UInt16 = 8765

    public let host: String
    public let port: UInt16
    public let token: String
    public let deviceName: String
    public let version: Int

    public init(
        host: String,
        port: UInt16 = CompanionPairingPayload.defaultPort,
        token: String,
        deviceName: String,
        version: Int = CompanionProtocol.protocolVersion
    ) {
        self.host = host
        self.port = port
        self.token = token
        self.deviceName = deviceName
        self.version = version
    }

    /// Encodes the pairing payload as UTF-8 JSON data.
    public func encodeJSONData() throws -> Data {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys]
        return try encoder.encode(self)
    }

    /// Encodes the pairing payload as a JSON string.
    public func encodeJSON() throws -> String {
        let data = try encodeJSONData()
        guard let string = String(data: data, encoding: .utf8) else {
            throw CompanionPairingError.invalidJSON
        }
        return string
    }

    /// Decodes a pairing payload from UTF-8 JSON data.
    public static func decodeJSON(_ data: Data) throws -> CompanionPairingPayload {
        let decoder = JSONDecoder()
        let payload: CompanionPairingPayload
        do {
            payload = try decoder.decode(CompanionPairingPayload.self, from: data)
        } catch {
            throw CompanionPairingError.invalidJSON
        }
        guard !payload.host.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
            throw CompanionPairingError.missingHost
        }
        guard !payload.token.isEmpty else {
            throw CompanionPairingError.missingToken
        }
        guard payload.port > 0 else {
            throw CompanionPairingError.invalidPort
        }
        return payload
    }

    /// Decodes a pairing payload from a JSON string.
    public static func decodeJSON(_ json: String) throws -> CompanionPairingPayload {
        guard let data = json.data(using: .utf8) else {
            throw CompanionPairingError.invalidJSON
        }
        return try decodeJSON(data)
    }

    /// Formats a QR-friendly URL using a URL fragment (`#token=...`) so the pairing token
    /// is never sent in HTTP request lines or `Referer` headers when opened in a browser.
    public func pairingURL(scheme: String = "http") -> URL? {
        guard !host.isEmpty, !token.isEmpty, port > 0 else {
            return nil
        }

        var components = URLComponents()
        components.scheme = scheme
        components.host = host
        components.port = Int(port)
        components.path = "/"

        let fragmentItems = [
            URLQueryItem(name: "token", value: token),
            URLQueryItem(name: "name", value: deviceName),
            URLQueryItem(name: "v", value: String(version))
        ]
        var helper = URLComponents()
        helper.queryItems = fragmentItems
        components.percentEncodedFragment = helper.percentEncodedQuery
        return components.url
    }

    /// Formats a native app deep-link URL (`mcfiles://pair?host=...&port=...&token=...`).
    public func deepLinkURL() -> URL? {
        guard !host.isEmpty, !token.isEmpty, port > 0 else {
            return nil
        }

        var components = URLComponents()
        components.scheme = "mcfiles"
        components.host = "pair"
        components.queryItems = [
            URLQueryItem(name: "host", value: host),
            URLQueryItem(name: "port", value: String(port)),
            URLQueryItem(name: "token", value: token),
            URLQueryItem(name: "name", value: deviceName),
            URLQueryItem(name: "v", value: String(version))
        ]
        return components.url
    }

    /// Parses either an HTTP(S) QR URL (`http://mac.local:8765/#token=...`)
    /// or a native `mcfiles://pair?...` deep link.
    public static func decodeURL(_ url: URL) throws -> CompanionPairingPayload {
        guard let components = URLComponents(url: url, resolvingAgainstBaseURL: false),
              let scheme = components.scheme?.lowercased() else {
            throw CompanionPairingError.invalidURL
        }

        let queryMap = parseParameters(from: components.queryItems)
        var fragmentMap: [String: String] = [:]
        if let fragment = components.percentEncodedFragment, !fragment.isEmpty {
            var helper = URLComponents()
            helper.percentEncodedQuery = fragment
            fragmentMap = parseParameters(from: helper.queryItems)
        }

        func value(for key: String) -> String? {
            fragmentMap[key] ?? queryMap[key]
        }

        let resolvedHost: String
        let resolvedPort: UInt16

        if scheme == "mcfiles" {
            guard let hostParam = value(for: "host"),
                  !hostParam.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
                throw CompanionPairingError.missingHost
            }
            resolvedHost = hostParam
            if let portString = value(for: "port") {
                guard let parsedPort = UInt16(portString), parsedPort > 0 else {
                    throw CompanionPairingError.invalidPort
                }
                resolvedPort = parsedPort
            } else {
                resolvedPort = defaultPort
            }
        } else if scheme == "http" || scheme == "https" {
            guard let hostValue = components.host,
                  !hostValue.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
                throw CompanionPairingError.missingHost
            }
            resolvedHost = hostValue
            if let rawPort = components.port {
                guard rawPort > 0, rawPort <= Int(UInt16.max) else {
                    throw CompanionPairingError.invalidPort
                }
                resolvedPort = UInt16(rawPort)
            } else {
                resolvedPort = defaultPort
            }
        } else {
            throw CompanionPairingError.invalidURL
        }

        guard let token = value(for: "token"), !token.isEmpty else {
            throw CompanionPairingError.missingToken
        }

        let deviceName = value(for: "name").flatMap { $0.isEmpty ? nil : $0 } ?? resolvedHost
        let version = value(for: "v").flatMap(Int.init) ?? CompanionProtocol.protocolVersion

        return CompanionPairingPayload(
            host: resolvedHost,
            port: resolvedPort,
            token: token,
            deviceName: deviceName,
            version: version
        )
    }

    private static func parseParameters(from items: [URLQueryItem]?) -> [String: String] {
        guard let items else { return [:] }
        var map: [String: String] = [:]
        for item in items {
            if let value = item.value {
                map[item.name] = value
            }
        }
        return map
    }
}

/// Cryptographic token generation and constant-time comparison helpers for Companion auth.
public enum CompanionSecurity {
    /// Byte count for a 256-bit pairing token.
    public static let tokenByteCount = 32

    private static let hexDigits: [UInt8] = Array("0123456789abcdef".utf8)

    /// Generates a cryptographically random 256-bit lowercase hex pairing token (64 chars).
    public static func generatePairingToken(byteCount: Int = tokenByteCount) -> String {
        precondition(byteCount > 0, "Pairing token byte count must be positive.")
        var bytes = [UInt8](repeating: 0, count: byteCount)

        #if canImport(Security)
        let status = SecRandomCopyBytes(kSecRandomDefault, byteCount, &bytes)
        if status != errSecSuccess {
            var generator = SystemRandomNumberGenerator()
            for index in bytes.indices {
                bytes[index] = UInt8.random(in: 0...UInt8.max, using: &generator)
            }
        }
        #else
        var generator = SystemRandomNumberGenerator()
        for index in bytes.indices {
            bytes[index] = UInt8.random(in: 0...UInt8.max, using: &generator)
        }
        #endif

        var hex = [UInt8]()
        hex.reserveCapacity(byteCount * 2)
        for byte in bytes {
            hex.append(hexDigits[Int(byte >> 4)])
            hex.append(hexDigits[Int(byte & 0x0F)])
        }
        return String(decoding: hex, as: UTF8.self)
    }

    /// Compares two strings in constant time over their UTF-8 byte representations
    /// to avoid leaking pairing token bytes via timing side channels.
    public static func constantTimeEquals(_ lhs: String, _ rhs: String) -> Bool {
        let lhsBytes = Array(lhs.utf8)
        let rhsBytes = Array(rhs.utf8)
        var diff: UInt8 = lhsBytes.count == rhsBytes.count ? 0 : 1
        let maxCount = max(lhsBytes.count, rhsBytes.count)

        for index in 0..<maxCount {
            let left = index < lhsBytes.count ? lhsBytes[index] : 0
            let right = index < rhsBytes.count ? rhsBytes[index] : 0
            diff |= (left ^ right)
        }
        return diff == 0
    }

    /// Validates a non-empty candidate pairing token against the expected token.
    public static func verifyToken(_ candidate: String?, expected: String) -> Bool {
        guard let candidate, !expected.isEmpty else {
            return false
        }
        return constantTimeEquals(candidate, expected)
    }
}

/// Resolves client-supplied relative paths strictly inside a shared root directory,
/// blocking traversal segments (`..`), percent-encoded escapes (`%2e%2e`), absolute paths,
/// backslashes, null bytes, and symbolic link escapes (including dangling symlinks).
public enum CompanionPathJail {
    /// Resolves `relativePath` safely within `root` and returns the canonical file URL.
    public static func resolve(relativePath: String, within root: URL) throws -> URL {
        guard root.isFileURL || !root.path.isEmpty else {
            throw CompanionPathJailError.invalidRoot
        }

        if relativePath.contains("\0") {
            throw CompanionPathJailError.nullByteDetected
        }

        // Iteratively decode up to 3 passes to catch single- and double-encoded traversal
        // such as `%2e%2e`, `%2E%2E%2F`, or `%252e%252e`.
        var decoded = relativePath
        for _ in 0..<3 {
            guard let next = decoded.removingPercentEncoding else {
                throw CompanionPathJailError.invalidEncoding
            }
            if next == decoded {
                break
            }
            decoded = next
        }

        let lowerDecoded = decoded.lowercased()
        if lowerDecoded.contains("%2e") ||
           lowerDecoded.contains("%2f") ||
           lowerDecoded.contains("%5c") ||
           lowerDecoded.contains("%00") {
            throw CompanionPathJailError.traversalDetected
        }

        if decoded.contains("\0") {
            throw CompanionPathJailError.nullByteDetected
        }

        if decoded.contains("\\") {
            throw CompanionPathJailError.traversalDetected
        }

        if decoded.hasPrefix("/") {
            throw CompanionPathJailError.absolutePathNotAllowed
        }

        var safeComponents: [String] = []
        for rawPart in decoded.split(separator: "/", omittingEmptySubsequences: true) {
            let part = String(rawPart)
            if part == "." {
                continue
            }
            if part == ".." {
                throw CompanionPathJailError.traversalDetected
            }
            safeComponents.append(part)
        }

        let fileManager = FileManager.default
        let canonicalRoot = normalizeDirectoryURL(root.standardizedFileURL.resolvingSymlinksInPath())
        let rootPath = canonicalRoot.path

        var candidate = canonicalRoot
        for component in safeComponents {
            candidate.appendPathComponent(component)
        }

        guard isPath(candidate.path, containedIn: rootPath) else {
            throw CompanionPathJailError.traversalDetected
        }

        // If the candidate itself is a symlink (including a dangling symlink), verify its target stays inside the jail.
        if let linkDestination = try? fileManager.destinationOfSymbolicLink(atPath: candidate.path) {
            let resolvedTarget: URL
            if linkDestination.hasPrefix("/") {
                resolvedTarget = URL(fileURLWithPath: linkDestination)
                    .standardizedFileURL
                    .resolvingSymlinksInPath()
            } else {
                let parentResolved = candidate.deletingLastPathComponent().resolvingSymlinksInPath()
                resolvedTarget = parentResolved
                    .appendingPathComponent(linkDestination)
                    .standardizedFileURL
                    .resolvingSymlinksInPath()
            }
            guard isPath(resolvedTarget.path, containedIn: rootPath) else {
                throw CompanionPathJailError.symlinkEscape
            }
            return resolvedTarget
        }

        // Walk up to the deepest existing ancestor (including dangling symlinks) so symlinks
        // on parent directories are caught even when creating a brand-new file or folder.
        var probe = candidate
        var trailingComponents: [String] = []
        while !fileManager.fileExists(atPath: probe.path) &&
              (try? fileManager.destinationOfSymbolicLink(atPath: probe.path)) == nil {
            if probe.path == "/" || probe.path == rootPath {
                break
            }
            trailingComponents.append(probe.lastPathComponent)
            probe.deleteLastPathComponent()
        }

        var resolved: URL
        if let ancestorLink = try? fileManager.destinationOfSymbolicLink(atPath: probe.path) {
            if ancestorLink.hasPrefix("/") {
                resolved = URL(fileURLWithPath: ancestorLink)
                    .standardizedFileURL
                    .resolvingSymlinksInPath()
            } else {
                let parentResolved = probe.deletingLastPathComponent().resolvingSymlinksInPath()
                resolved = parentResolved
                    .appendingPathComponent(ancestorLink)
                    .standardizedFileURL
                    .resolvingSymlinksInPath()
            }
        } else {
            resolved = probe.standardizedFileURL.resolvingSymlinksInPath()
        }
        for component in trailingComponents.reversed() {
            resolved.appendPathComponent(component)
        }
        resolved = resolved.standardizedFileURL

        guard isPath(resolved.path, containedIn: rootPath) else {
            throw CompanionPathJailError.symlinkEscape
        }

        return resolved
    }

    /// Validates a single entry name (used for mkdir, upload, and rename) ensuring
    /// it cannot introduce path separators, null bytes, or `.` / `..`.
    public static func validateSingleEntryName(_ name: String) throws -> String {
        let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty, trimmed != ".", trimmed != ".." else {
            throw CompanionPathJailError.traversalDetected
        }
        if trimmed.contains("\0") {
            throw CompanionPathJailError.nullByteDetected
        }
        if trimmed.contains("/") || trimmed.contains("\\") {
            throw CompanionPathJailError.traversalDetected
        }
        return trimmed
    }

    private static func normalizeDirectoryURL(_ url: URL) -> URL {
        let path = url.path
        if path.count > 1 && path.hasSuffix("/") {
            return URL(fileURLWithPath: String(path.dropLast()), isDirectory: true)
        }
        return URL(fileURLWithPath: path, isDirectory: true)
    }

    private static func isPath(_ candidatePath: String, containedIn rootPath: String) -> Bool {
        if rootPath == "/" {
            return candidatePath.hasPrefix("/")
        }
        return candidatePath == rootPath || candidatePath.hasPrefix(rootPath + "/")
    }
}
