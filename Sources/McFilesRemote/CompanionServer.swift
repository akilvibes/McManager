// SPDX-License-Identifier: MIT
import Foundation
#if canImport(Network)
import Network
#endif

/// Errors raised by `CompanionServer`.
public enum CompanionServerError: Error, Sendable, Equatable, LocalizedError {
    case invalidPort(UInt16)
    case listenerFailed(String)
    case networkUnavailable

    public var errorDescription: String? {
        switch self {
        case .invalidPort(let port):
            return "Invalid Companion server port: \(port)."
        case .listenerFailed(let message):
            return "Companion server failed to start: \(message)"
        case .networkUnavailable:
            return "Apple Network.framework is unavailable on this platform."
        }
    }
}

/// Lifecycle state of the McFiles Mac Companion HTTP/Bonjour server.
public enum CompanionServerState: Sendable, Equatable {
    case stopped
    case starting
    case running(port: UInt16)
    case failed(String)
}

/// Configuration for hosting the local wireless Companion & Web Explorer PWA.
public struct CompanionServerConfiguration: Sendable, Equatable {
    public var port: UInt16
    public var deviceName: String
    public var hostAddress: String
    public var pairingToken: String
    public var serviceType: String
    public var roots: [CompanionSharedRoot]
    /// Maximum incoming HTTP request size accepted before responding with 413 (default: 64 MiB).
    public var maxRequestBytes: Int

    public init(
        port: UInt16 = CompanionPairingPayload.defaultPort,
        deviceName: String,
        hostAddress: String,
        pairingToken: String = CompanionSecurity.generatePairingToken(),
        serviceType: String = CompanionProtocol.bonjourServiceType,
        roots: [CompanionSharedRoot] = [],
        maxRequestBytes: Int = 64 * 1024 * 1024
    ) {
        self.port = port
        self.deviceName = deviceName
        self.hostAddress = hostAddress
        self.pairingToken = pairingToken
        self.serviceType = serviceType
        self.roots = roots
        self.maxRequestBytes = max(1_024, maxRequestBytes)
    }

    public func pairingPayload(effectivePort: UInt16? = nil) -> CompanionPairingPayload {
        CompanionPairingPayload(
            host: hostAddress,
            port: effectivePort ?? port,
            token: pairingToken,
            deviceName: deviceName,
            version: CompanionProtocol.protocolVersion
        )
    }
}

#if canImport(Network)
/// Local box allowing serialized transfer of `NWConnection` into the server actor
/// under Swift 6 strict concurrency checking across SDK versions.
private final class UncheckedConnectionBox: @unchecked Sendable {
    let connection: NWConnection

    init(_ connection: NWConnection) {
        self.connection = connection
    }
}

/// Zero-config LAN/USB-tether HTTP/1.1 + Bonjour (`_mcfiles._tcp`) server serving
/// the McFiles Web Explorer PWA and native iOS Companion bridge.
public actor CompanionServer {
    private var configuration: CompanionServerConfiguration
    private var listener: NWListener?
    private var activeConnections: [UUID: NWConnection] = [:]
    private var connectionBuffers: [UUID: Data] = [:]
    private var state: CompanionServerState = .stopped
    private let queue = DispatchQueue(label: "io.mcfiles.companion.server", qos: .userInitiated)

    public init(configuration: CompanionServerConfiguration) {
        self.configuration = configuration
    }

    public var currentState: CompanionServerState {
        state
    }

    public var currentConfiguration: CompanionServerConfiguration {
        configuration
    }

    public func pairingPayload() -> CompanionPairingPayload {
        let boundPort: UInt16?
        if case .running(let port) = state {
            boundPort = port
        } else {
            boundPort = nil
        }
        return configuration.pairingPayload(effectivePort: boundPort)
    }

    public func updateRoots(_ roots: [CompanionSharedRoot]) {
        configuration.roots = roots
    }

    @discardableResult
    public func rotatePairingToken() -> String {
        let token = CompanionSecurity.generatePairingToken()
        configuration.pairingToken = token
        return token
    }

    public func start() throws {
        guard listener == nil else {
            return
        }

        let parameters = NWParameters.tcp
        parameters.includePeerToPeer = true
        parameters.allowLocalEndpointReuse = true

        let newListener: NWListener
        do {
            if configuration.port == 0 {
                newListener = try NWListener(using: parameters)
            } else {
                guard let nwPort = NWEndpoint.Port(rawValue: configuration.port) else {
                    throw CompanionServerError.invalidPort(configuration.port)
                }
                newListener = try NWListener(using: parameters, on: nwPort)
            }
        } catch let error as CompanionServerError {
            state = .failed(error.localizedDescription)
            throw error
        } catch {
            state = .failed(error.localizedDescription)
            throw CompanionServerError.listenerFailed(error.localizedDescription)
        }

        var txtRecord = NWTXTRecord()
        txtRecord["v"] = String(CompanionProtocol.protocolVersion)
        txtRecord["name"] = configuration.deviceName
        newListener.service = NWListener.Service(
            name: configuration.deviceName,
            type: configuration.serviceType,
            txtRecord: txtRecord
        )

        state = .starting
        listener = newListener

        newListener.stateUpdateHandler = { [weak self] newState in
            let mappedState: CompanionServerState?
            switch newState {
            case .ready:
                mappedState = nil // Resolved inside actor from `listener?.port`.
            case .failed(let error):
                mappedState = .failed(error.localizedDescription)
            case .cancelled:
                mappedState = .stopped
            default:
                return
            }
            Task { [weak self] in
                await self?.handleListenerState(mappedState)
            }
        }

        newListener.newConnectionHandler = { [weak self] connection in
            let box = UncheckedConnectionBox(connection)
            Task { [weak self] in
                await self?.accept(box)
            }
        }

        newListener.start(queue: queue)
    }

    public func stop() {
        listener?.cancel()
        listener = nil

        for connection in activeConnections.values {
            connection.cancel()
        }
        activeConnections.removeAll()
        connectionBuffers.removeAll()
        state = .stopped
    }

    // MARK: - Private Actor Isolation Helpers

    private func handleListenerState(_ overrideState: CompanionServerState?) {
        if let overrideState {
            state = overrideState
            if case .failed = overrideState {
                listener?.cancel()
                listener = nil
            }
            return
        }
        if let port = listener?.port?.rawValue {
            state = .running(port: port)
        }
    }

    private func accept(_ box: UncheckedConnectionBox) {
        let connection = box.connection
        let id = UUID()
        activeConnections[id] = connection
        connectionBuffers[id] = Data()

        connection.stateUpdateHandler = { [weak self] connState in
            switch connState {
            case .failed, .cancelled:
                Task { [weak self] in
                    await self?.cleanupConnection(id: id)
                }
            default:
                break
            }
        }

        connection.start(queue: queue)
        receiveNextChunk(for: id)
    }

    private func receiveNextChunk(for id: UUID) {
        guard let connection = activeConnections[id] else {
            return
        }
        let maxReceiveLength = 65_536
        connection.receive(minimumIncompleteLength: 1, maximumLength: maxReceiveLength) { [weak self] data, _, isComplete, error in
            let hasError = error != nil
            Task { [weak self] in
                await self?.handleReceivedData(
                    id: id,
                    chunk: data,
                    isComplete: isComplete,
                    hasError: hasError
                )
            }
        }
    }

    private func handleReceivedData(
        id: UUID,
        chunk: Data?,
        isComplete: Bool,
        hasError: Bool
    ) {
        guard activeConnections[id] != nil else {
            return
        }

        if hasError {
            cleanupConnection(id: id)
            return
        }

        if let chunk, !chunk.isEmpty {
            var buffer = connectionBuffers[id] ?? Data()
            if buffer.count + chunk.count > configuration.maxRequestBytes {
                sendAndClose(
                    id: id,
                    response: CompanionHTTPResponse.error(
                        statusCode: 413,
                        message: "Request exceeds maximum upload limit."
                    )
                )
                return
            }
            buffer.append(chunk)
            connectionBuffers[id] = buffer
        }

        let currentBuffer = connectionBuffers[id] ?? Data()
        if CompanionHTTPProtocol.isRequestComplete(currentBuffer) {
            processRequest(id: id, rawData: currentBuffer)
            return
        }

        if isComplete {
            if currentBuffer.isEmpty {
                cleanupConnection(id: id)
            } else {
                sendAndClose(
                    id: id,
                    response: CompanionHTTPResponse.error(
                        statusCode: 400,
                        message: "Incomplete HTTP request."
                    )
                )
            }
            return
        }

        receiveNextChunk(for: id)
    }

    private func processRequest(id: UUID, rawData: Data) {
        guard let request = CompanionHTTPProtocol.parseRequest(rawData) else {
            sendAndClose(
                id: id,
                response: CompanionHTTPResponse.error(
                    statusCode: 400,
                    message: "Malformed HTTP request."
                )
            )
            return
        }

        let context = CompanionRequestContext(
            pairingToken: configuration.pairingToken,
            roots: configuration.roots,
            hostName: configuration.deviceName
        )
        let response = CompanionHTTPProtocol.handle(request: request, context: context)
        sendAndClose(id: id, response: response)
    }

    private func sendAndClose(id: UUID, response: CompanionHTTPResponse) {
        guard let connection = activeConnections[id] else {
            return
        }
        let payload = response.serialized()
        connection.send(content: payload, completion: .contentProcessed { [weak self] _ in
            Task { [weak self] in
                await self?.cleanupConnection(id: id)
            }
        })
    }

    private func cleanupConnection(id: UUID) {
        connectionBuffers.removeValue(forKey: id)
        if let connection = activeConnections.removeValue(forKey: id) {
            connection.cancel()
        }
    }
}
#else
/// Compile-safe stub for platforms without Apple `Network.framework` (such as Linux CI).
public actor CompanionServer {
    private var configuration: CompanionServerConfiguration
    private var state: CompanionServerState = .stopped

    public init(configuration: CompanionServerConfiguration) {
        self.configuration = configuration
    }

    public var currentState: CompanionServerState {
        state
    }

    public var currentConfiguration: CompanionServerConfiguration {
        configuration
    }

    public func pairingPayload() -> CompanionPairingPayload {
        configuration.pairingPayload()
    }

    public func updateRoots(_ roots: [CompanionSharedRoot]) {
        configuration.roots = roots
    }

    @discardableResult
    public func rotatePairingToken() -> String {
        let token = CompanionSecurity.generatePairingToken()
        configuration.pairingToken = token
        return token
    }

    public func start() throws {
        state = .failed(CompanionServerError.networkUnavailable.localizedDescription)
        throw CompanionServerError.networkUnavailable
    }

    public func stop() {
        state = .stopped
    }
}
#endif
