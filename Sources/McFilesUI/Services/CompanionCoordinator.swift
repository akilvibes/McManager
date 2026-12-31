// SPDX-License-Identifier: MIT
#if canImport(SwiftUI)
import Foundation
import McFilesCore
import McFilesRemote
import Observation
import SwiftUI
#if canImport(Darwin)
import Darwin
#endif

/// Coordinates the Mac Companion HTTP/Bonjour server lifecycle, Keychain-backed remote
/// credentials, persisted non-secret remote bookmarks, and remote client factories.
@Observable
@MainActor
public final class CompanionCoordinator {
    public static let savedConnectionsDefaultsKey = "io.mcfiles.remote.savedConnections"

    // MARK: - Observable State

    public private(set) var isRunning: Bool = false
    public private(set) var serverState: CompanionServerState = .stopped
    public private(set) var activeURL: URL?
    public private(set) var pairingPayload: CompanionPairingPayload?
    public private(set) var pairingURLString: String?
    public private(set) var lastError: String?
    public private(set) var savedConnections: [RemoteConnectionConfig] = []

    // MARK: - Dependencies

    private var server: CompanionServer?
    private let userDefaults: UserDefaults
    private let keychain: any KeychainStore

    #if canImport(Security)
    public init(
        userDefaults: UserDefaults = .standard,
        keychain: any KeychainStore = AppleKeychainStore()
    ) {
        self.userDefaults = userDefaults
        self.keychain = keychain
        loadSavedConnections()
    }
    #else
    public init(
        userDefaults: UserDefaults = .standard,
        keychain: any KeychainStore = UnavailableKeychainStore()
    ) {
        self.userDefaults = userDefaults
        self.keychain = keychain
        loadSavedConnections()
    }
    #endif

    // MARK: - Companion Server Lifecycle

    /// Starts the local wireless Companion & Web Explorer PWA server exposing `roots`.
    public func startSharing(
        roots: [CompanionSharedRoot],
        port: UInt16 = CompanionPairingPayload.defaultPort,
        deviceName: String? = nil,
        hostAddress: String? = nil
    ) async {
        await stopSharing()

        let resolvedHost = hostAddress?.trimmingCharacters(in: .whitespacesAndNewlines)
        let host = (resolvedHost?.isEmpty == false)
            ? resolvedHost ?? "127.0.0.1"
            : (Self.detectLocalLANAddress() ?? ProcessInfo.processInfo.hostName)
        let resolvedName = deviceName?.trimmingCharacters(in: .whitespacesAndNewlines)
        let finalDeviceName = (resolvedName?.isEmpty == false)
            ? resolvedName ?? "McManager Mac"
            : ProcessInfo.processInfo.hostName

        let config = CompanionServerConfiguration(
            port: port,
            deviceName: finalDeviceName,
            hostAddress: host,
            roots: roots
        )

        let newServer = CompanionServer(configuration: config)
        self.server = newServer
        self.lastError = nil
        self.serverState = .starting

        do {
            try await newServer.start()

            // NWListener transitions from `.starting` to `.running(port:)` asynchronously.
            var state = await newServer.currentState
            var attempts = 0
            while case .starting = state, attempts < 10 {
                try? await Task.sleep(for: .milliseconds(20))
                state = await newServer.currentState
                attempts += 1
            }

            if case .failed(let message) = state {
                self.server = nil
                self.isRunning = false
                self.serverState = .failed(message)
                self.lastError = message
                self.activeURL = nil
                self.pairingPayload = nil
                self.pairingURLString = nil
                return
            }

            let payload = await newServer.pairingPayload()
            let url = payload.pairingURL()

            self.serverState = state
            self.pairingPayload = payload
            self.activeURL = url
            self.pairingURLString = url?.absoluteString
            self.isRunning = true
            self.lastError = nil
        } catch {
            self.server = nil
            self.isRunning = false
            self.serverState = .failed(error.localizedDescription)
            self.lastError = error.localizedDescription
            self.activeURL = nil
            self.pairingPayload = nil
            self.pairingURLString = nil
        }
    }

    /// Stops the Companion server and clears the active pairing QR payload.
    public func stopSharing() async {
        if let activeServer = server {
            await activeServer.stop()
        }
        server = nil
        isRunning = false
        serverState = .stopped
        activeURL = nil
        pairingPayload = nil
        pairingURLString = nil
    }

    /// Updates the shared root directories exposed by the running Companion server.
    public func updateSharedRoots(_ roots: [CompanionSharedRoot]) async {
        guard let activeServer = server else { return }
        await activeServer.updateRoots(roots)
    }

    /// Rotates the active pairing token and refreshes the QR pairing URL.
    public func rotatePairingToken() async {
        guard let activeServer = server else { return }
        _ = await activeServer.rotatePairingToken()
        let payload = await activeServer.pairingPayload()
        let url = payload.pairingURL()
        pairingPayload = payload
        activeURL = url
        pairingURLString = url?.absoluteString
    }

    // MARK: - Keychain Password Wrappers

    public func savePassword(_ password: String, for config: RemoteConnectionConfig) throws {
        try keychain.savePassword(
            password,
            service: RemoteConnectionConfig.keychainServiceName,
            account: config.keychainAccountKey
        )
    }

    public func loadPassword(for config: RemoteConnectionConfig) throws -> String? {
        try keychain.readPassword(
            service: RemoteConnectionConfig.keychainServiceName,
            account: config.keychainAccountKey
        )
    }

    public func deletePassword(for config: RemoteConnectionConfig) throws {
        try keychain.deleteSecret(
            service: RemoteConnectionConfig.keychainServiceName,
            account: config.keychainAccountKey
        )
    }

    // MARK: - Saved Connection Persistence (Metadata in UserDefaults, Passwords in Keychain)

    public func loadSavedConnections() {
        guard let data = userDefaults.data(forKey: Self.savedConnectionsDefaultsKey) else {
            savedConnections = []
            return
        }
        let decoder = JSONDecoder()
        if let decoded = try? decoder.decode([RemoteConnectionConfig].self, from: data) {
            savedConnections = decoded
        } else {
            savedConnections = []
        }
    }

    public func saveConnection(_ config: RemoteConnectionConfig, password: String? = nil) throws {
        if let password, !password.isEmpty {
            try savePassword(password, for: config)
        }

        if let existingIndex = savedConnections.firstIndex(where: { $0.id == config.id }) {
            savedConnections[existingIndex] = config
        } else {
            savedConnections.append(config)
        }
        persistSavedConnections()
    }

    public func removeConnection(_ config: RemoteConnectionConfig) {
        try? deletePassword(for: config)
        savedConnections.removeAll { $0.id == config.id }
        persistSavedConnections()
    }

    private func persistSavedConnections() {
        let encoder = JSONEncoder()
        if let data = try? encoder.encode(savedConnections) {
            userDefaults.set(data, forKey: Self.savedConnectionsDefaultsKey)
        }
    }

    // MARK: - Remote Client Factories

    /// Instantiates a `WebDAVClient` for `config`, pulling the password from Keychain if omitted.
    public func createWebDAVClient(
        for config: RemoteConnectionConfig,
        password: String? = nil
    ) throws -> WebDAVClient {
        let resolvedPassword: String?
        if let password {
            resolvedPassword = password
        } else {
            resolvedPassword = try? loadPassword(for: config)
        }
        return try WebDAVClient(config: config, password: resolvedPassword)
    }

    /// Instantiates a key/agent-authenticated `SFTPClient` for `config`.
    public func createSFTPClient(
        for config: RemoteConnectionConfig,
        identityFile: URL? = nil
    ) throws -> SFTPClient {
        try SFTPClient(config: config, identityFile: identityFile)
    }

    /// Mounts an SMB share via macOS `NetFS`, pulling the password from Keychain if omitted.
    public func mountSMB(
        for config: RemoteConnectionConfig,
        password: String? = nil,
        allowSubMounts: Bool = false
    ) async throws -> URL {
        let resolvedPassword: String?
        if let password {
            resolvedPassword = password
        } else {
            resolvedPassword = try? loadPassword(for: config)
        }
        return try await SMBShareMounter.mount(
            config: config,
            password: resolvedPassword,
            allowSubMounts: allowSubMounts
        )
    }

    // MARK: - Local Network Interface Helper

    /// Detects the primary non-loopback IPv4 address (preferring `en0`, then `en1`).
    public nonisolated static func detectLocalLANAddress() -> String? {
        #if canImport(Darwin)
        var ifaddr: UnsafeMutablePointer<ifaddrs>?
        guard getifaddrs(&ifaddr) == 0, let firstAddr = ifaddr else {
            return nil
        }
        defer { freeifaddrs(ifaddr) }

        var fallback: String?
        var cursor: UnsafeMutablePointer<ifaddrs>? = firstAddr

        while let ptr = cursor {
            let interface = ptr.pointee
            if let addr = interface.ifa_addr, addr.pointee.sa_family == UInt8(AF_INET) {
                let flags = Int32(interface.ifa_flags)
                let isUp = (flags & IFF_UP) != 0
                let isLoopback = (flags & IFF_LOOPBACK) != 0
                if isUp && !isLoopback, let cName = interface.ifa_name {
                    let name = String(cString: cName)
                    var hostname = [CChar](repeating: 0, count: Int(NI_MAXHOST))
                    let result = getnameinfo(
                        addr,
                        socklen_t(addr.pointee.sa_len),
                        &hostname,
                        socklen_t(hostname.count),
                        nil,
                        0,
                        NI_NUMERICHOST
                    )
                    if result == 0 {
                        let ip = hostname.withUnsafeBufferPointer { buffer -> String in
                            guard let base = buffer.baseAddress else { return "" }
                            return String(cString: base)
                        }
                        if !ip.isEmpty && !ip.hasPrefix("169.254.") {
                            if name == "en0" {
                                return ip
                            }
                            if fallback == nil || name == "en1" {
                                fallback = ip
                            }
                        }
                    }
                }
            }
            cursor = interface.ifa_next
        }

        return fallback
        #else
        return nil
        #endif
    }
}

#if !canImport(Security)
private struct UnavailableKeychainStore: KeychainStore, Sendable {
    func saveSecret(_ data: Data, service: String, account: String) throws {
        _ = data; _ = service; _ = account
        throw RemoteProviderError.notImplemented("Apple Keychain is unavailable on this platform.")
    }

    func readSecret(service: String, account: String) throws -> Data? {
        _ = service; _ = account
        return nil
    }

    func deleteSecret(service: String, account: String) throws {
        _ = service; _ = account
    }
}
#endif
#endif
