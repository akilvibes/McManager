// SPDX-License-Identifier: MIT
import Foundation
#if canImport(Security)
import Security
#endif

/// Supported network and wireless bridge protocols in McFiles.
public enum RemoteProtocol: String, Sendable, Codable, CaseIterable, Equatable, Hashable {
    case smb
    case sftp
    case ftp
    case webdav
    case companion

    public var displayName: String {
        switch self {
        case .smb: return "SMB"
        case .sftp: return "SFTP"
        case .ftp: return "FTP"
        case .webdav: return "WebDAV"
        case .companion: return "Mac Companion"
        }
    }

    public var defaultPort: UInt16 {
        switch self {
        case .smb: return 445
        case .sftp: return 22
        case .ftp: return 21
        case .webdav: return 443
        case .companion: return CompanionPairingPayload.defaultPort
        }
    }

    public func defaultPort(useTLS: Bool) -> UInt16 {
        switch self {
        case .smb: return 445
        case .sftp: return 22
        case .ftp: return useTLS ? 990 : 21
        case .webdav: return useTLS ? 443 : 80
        case .companion: return CompanionPairingPayload.defaultPort
        }
    }

    public func urlScheme(useTLS: Bool) -> String {
        switch self {
        case .smb: return "smb"
        case .sftp: return "sftp"
        case .ftp: return useTLS ? "ftps" : "ftp"
        case .webdav: return useTLS ? "webdavs" : "webdav"
        case .companion: return useTLS ? "https" : "http"
        }
    }

    public var supportsTLS: Bool {
        switch self {
        case .ftp, .webdav, .companion:
            return true
        case .smb, .sftp:
            return false
        }
    }
}

/// Errors emitted by remote share configuration, parsing, transport, and Keychain layers.
public enum RemoteProviderError: Error, Sendable, Equatable, LocalizedError {
    case invalidURL(String)
    case unsupportedProtocol(String)
    case authenticationFailed(String)
    case connectionFailed(String)
    case pathNotFound(String)
    case permissionDenied(String)
    case readOnlyVolume(String)
    case keychainFailure(status: Int32, message: String)
    case keychainItemNotFound
    case notImplemented(String)

    public var errorDescription: String? {
        switch self {
        case .invalidURL(let raw):
            return "Invalid remote share URL: \(raw)"
        case .unsupportedProtocol(let scheme):
            return "Unsupported remote protocol: \(scheme)"
        case .authenticationFailed(let reason):
            return "Authentication failed: \(reason)"
        case .connectionFailed(let reason):
            return "Connection failed: \(reason)"
        case .pathNotFound(let path):
            return "Remote path not found: \(path)"
        case .permissionDenied(let path):
            return "Permission denied for remote path: \(path)"
        case .readOnlyVolume(let name):
            return "Remote volume is read-only: \(name)"
        case .keychainFailure(let status, let message):
            return "Keychain error (\(status)): \(message)"
        case .keychainItemNotFound:
            return "No saved credential found in Keychain."
        case .notImplemented(let feature):
            return "Not implemented on this platform: \(feature)"
        }
    }
}

/// Non-secret connection metadata for SMB, SFTP, FTP, WebDAV, and Mac Companion shares.
/// Passwords, SSH key passphrases, and pairing tokens MUST be stored via `KeychainStore`.
public struct RemoteConnectionConfig: Identifiable, Hashable, Sendable, Codable {
    public static let keychainServiceName = "io.mcfiles.remote"

    public let id: UUID
    public var displayName: String
    public var protocolType: RemoteProtocol
    public var host: String
    public var port: UInt16?
    public var username: String?
    public var remotePath: String
    public var useTLS: Bool

    public init(
        id: UUID = UUID(),
        displayName: String,
        protocolType: RemoteProtocol,
        host: String,
        port: UInt16? = nil,
        username: String? = nil,
        remotePath: String = "/",
        useTLS: Bool = false
    ) {
        self.id = id
        self.displayName = displayName
        self.protocolType = protocolType
        self.host = host.trimmingCharacters(in: .whitespacesAndNewlines)
        self.port = port
        let trimmedUser = username?.trimmingCharacters(in: .whitespacesAndNewlines)
        self.username = (trimmedUser?.isEmpty == false) ? trimmedUser : nil
        self.remotePath = Self.normalizePath(remotePath)
        self.useTLS = useTLS
    }

    /// Effective TCP port (configured port, or the protocol's default port).
    public var effectivePort: UInt16 {
        port ?? protocolType.defaultPort(useTLS: useTLS)
    }

    /// Stable, password-free Keychain account key uniquely identifying this share endpoint.
    public var keychainAccountKey: String {
        let normalizedHost = Self.stripIPv6Brackets(host).lowercased()
        let hostPart = normalizedHost.contains(":") ? "[\(normalizedHost)]" : normalizedHost
        let userPart: String
        if let username, !username.isEmpty {
            userPart = "\(username)@"
        } else {
            userPart = ""
        }
        return "\(protocolType.rawValue)://\(userPart)\(hostPart):\(effectivePort)\(remotePath)"
    }

    /// Formats the connection as a safe URL (never embeds passwords).
    /// Non-default ports are included; default ports are omitted for clean display.
    public func formattedURL(includeUsername: Bool = true) -> URL? {
        let cleanHost = Self.stripIPv6Brackets(host)
        guard !cleanHost.isEmpty else {
            return nil
        }

        let scheme = protocolType.urlScheme(useTLS: useTLS)
        let hostLiteral = cleanHost.contains(":") ? "[\(cleanHost)]" : cleanHost

        var authority = ""
        if includeUsername, let username, !username.isEmpty {
            let encodedUser = username.addingPercentEncoding(withAllowedCharacters: .urlUserAllowed) ?? username
            authority += "\(encodedUser)@"
        }
        authority += hostLiteral

        let defaultPort = protocolType.defaultPort(useTLS: useTLS)
        if let configuredPort = port, configuredPort != defaultPort {
            authority += ":\(configuredPort)"
        }

        let encodedPath = remotePath.addingPercentEncoding(withAllowedCharacters: .urlPathAllowed) ?? remotePath
        let urlString = "\(scheme)://\(authority)\(encodedPath)"
        return URL(string: urlString)
    }

    /// Parses a remote share URL into a `RemoteConnectionConfig`, discarding any embedded password.
    public static func parse(url: URL, displayName: String? = nil) throws -> RemoteConnectionConfig {
        guard let components = URLComponents(url: url, resolvingAgainstBaseURL: false),
              let rawScheme = components.scheme?.lowercased(),
              !rawScheme.isEmpty else {
            throw RemoteProviderError.invalidURL(url.absoluteString)
        }

        let protocolType: RemoteProtocol
        let useTLS: Bool
        switch rawScheme {
        case "smb":
            protocolType = .smb
            useTLS = false
        case "sftp":
            protocolType = .sftp
            useTLS = false
        case "ftp":
            protocolType = .ftp
            useTLS = false
        case "ftps":
            protocolType = .ftp
            useTLS = true
        case "webdav", "dav", "http":
            protocolType = .webdav
            useTLS = false
        case "webdavs", "davs", "https":
            protocolType = .webdav
            useTLS = true
        case "mcfiles":
            protocolType = .companion
            useTLS = false
        default:
            throw RemoteProviderError.unsupportedProtocol(rawScheme)
        }

        guard let rawHost = components.host, !rawHost.isEmpty else {
            throw RemoteProviderError.invalidURL(url.absoluteString)
        }

        var parsedPort: UInt16?
        if let rawPort = components.port {
            guard rawPort > 0, rawPort <= Int(UInt16.max) else {
                throw RemoteProviderError.invalidURL(url.absoluteString)
            }
            parsedPort = UInt16(rawPort)
        }

        let cleanPath = normalizePath(components.path)
        let resolvedName = displayName?.trimmingCharacters(in: .whitespacesAndNewlines)
        let finalName = (resolvedName?.isEmpty == false) ? resolvedName! : rawHost

        return RemoteConnectionConfig(
            displayName: finalName,
            protocolType: protocolType,
            host: stripIPv6Brackets(rawHost),
            port: parsedPort,
            username: components.user,
            remotePath: cleanPath,
            useTLS: useTLS
        )
    }

    private static func normalizePath(_ raw: String) -> String {
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty, trimmed != "/" else {
            return "/"
        }
        return trimmed.hasPrefix("/") ? trimmed : "/\(trimmed)"
    }

    private static func stripIPv6Brackets(_ raw: String) -> String {
        var result = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        if result.hasPrefix("[") && result.hasSuffix("]") && result.count >= 2 {
            result.removeFirst()
            result.removeLast()
        }
        return result
    }
}

/// Abstract secret storage protocol for remote passwords, SSH passphrases, and pairing tokens.
public protocol KeychainStore: Sendable {
    func saveSecret(_ data: Data, service: String, account: String) throws
    func readSecret(service: String, account: String) throws -> Data?
    func deleteSecret(service: String, account: String) throws
}

public extension KeychainStore {
    func savePassword(_ password: String, service: String, account: String) throws {
        try saveSecret(Data(password.utf8), service: service, account: account)
    }

    func readPassword(service: String, account: String) throws -> String? {
        guard let data = try readSecret(service: service, account: account) else {
            return nil
        }
        return String(data: data, encoding: .utf8)
    }
}

#if canImport(Security)
/// Production Keychain backend backed by Apple `Security.framework`.
/// Stores credentials strictly as `kSecClassGenericPassword` items accessible when unlocked.
public struct AppleKeychainStore: KeychainStore, Sendable {
    public init() {}

    public func saveSecret(_ data: Data, service: String, account: String) throws {
        let query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: account
        ]

        var addQuery = query
        addQuery[kSecValueData as String] = data
        addQuery[kSecAttrAccessible as String] = kSecAttrAccessibleWhenUnlockedThisDeviceOnly

        let addStatus = SecItemAdd(addQuery as CFDictionary, nil)
        if addStatus == errSecSuccess {
            return
        }

        if addStatus == errSecDuplicateItem {
            let attributesToUpdate: [String: Any] = [
                kSecValueData as String: data
            ]
            let updateStatus = SecItemUpdate(query as CFDictionary, attributesToUpdate as CFDictionary)
            guard updateStatus == errSecSuccess else {
                throw Self.makeError(status: updateStatus)
            }
            return
        }

        throw Self.makeError(status: addStatus)
    }

    public func readSecret(service: String, account: String) throws -> Data? {
        let query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: account,
            kSecReturnData as String: true,
            kSecMatchLimit as String: kSecMatchLimitOne
        ]

        var result: CFTypeRef?
        let status = SecItemCopyMatching(query as CFDictionary, &result)

        if status == errSecItemNotFound {
            return nil
        }
        guard status == errSecSuccess else {
            throw Self.makeError(status: status)
        }
        return result as? Data
    }

    public func deleteSecret(service: String, account: String) throws {
        let query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: account
        ]

        let status = SecItemDelete(query as CFDictionary)
        guard status == errSecSuccess || status == errSecItemNotFound else {
            throw Self.makeError(status: status)
        }
    }

    private static func makeError(status: OSStatus) -> RemoteProviderError {
        let message = (SecCopyErrorMessageString(status, nil) as String?) ?? "Unknown Keychain error."
        return .keychainFailure(status: Int32(status), message: message)
    }
}
#endif
