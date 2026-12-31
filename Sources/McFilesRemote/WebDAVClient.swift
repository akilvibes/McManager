// SPDX-License-Identifier: MIT
import Foundation
import McFilesCore
import McFilesFileSystem
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif
#if canImport(FoundationXML)
import FoundationXML
#endif

/// Native async WebDAV client implementing `FileSystemProvider` over `URLSession`.
/// Supports `PROPFIND` (Depth: 0/1), `GET`, `PUT`, `MKCOL`, `DELETE`, and `MOVE`
/// with HTTP Basic authentication and explicit TLS downgrade warnings.
public actor WebDAVClient: FileSystemProvider {
    public let baseURL: URL
    public let username: String?
    private let password: String?
    private let session: URLSession
    private let requestTimeout: TimeInterval

    /// Non-nil warning when connecting over unencrypted HTTP (`http://` or `webdav://`).
    public nonisolated var securityWarning: String? {
        Self.httpsWarning(for: baseURL)
    }

    /// True when the configured base URL uses TLS (`https://` or `webdavs://`).
    public nonisolated var usesTLS: Bool {
        guard let scheme = baseURL.scheme?.lowercased() else { return false }
        return scheme == "https" || scheme == "webdavs" || scheme == "davs"
    }

    public nonisolated var scheme: String {
        usesTLS ? "webdavs" : "webdav"
    }

    public nonisolated var capabilities: FileSystemCapabilities {
        [.read, .write, .atomicRename]
    }

    public init(
        baseURL: URL,
        username: String? = nil,
        password: String? = nil,
        session: URLSession = .shared,
        requestTimeout: TimeInterval = 30
    ) throws {
        let normalized = try Self.normalizeHTTPURL(baseURL)
        self.baseURL = normalized
        let trimmedUser = username?.trimmingCharacters(in: .whitespacesAndNewlines)
        self.username = (trimmedUser?.isEmpty == false) ? trimmedUser : nil
        self.password = password
        self.session = session
        self.requestTimeout = max(5, requestTimeout)
    }

    /// Convenience initializer from a `RemoteConnectionConfig` and optional Keychain password.
    public init(
        config: RemoteConnectionConfig,
        password: String? = nil,
        session: URLSession = .shared,
        requestTimeout: TimeInterval = 30
    ) throws {
        guard config.protocolType == .webdav else {
            throw RemoteProviderError.unsupportedProtocol(config.protocolType.rawValue)
        }
        guard let formatted = config.formattedURL(includeUsername: false) else {
            throw RemoteProviderError.invalidURL(config.host)
        }
        try self.init(
            baseURL: formatted,
            username: config.username,
            password: password,
            session: session,
            requestTimeout: requestTimeout
        )
    }

    // MARK: - Security & Auth Helpers

    /// Builds an RFC 7617 HTTP Basic `Authorization` header value.
    public static func basicAuthHeader(username: String, password: String) -> String {
        let raw = "\(username):\(password)"
        let encoded = Data(raw.utf8).base64EncodedString()
        return "Basic \(encoded)"
    }

    /// Returns a user-facing warning when a WebDAV endpoint is not protected by HTTPS.
    public static func httpsWarning(for url: URL) -> String? {
        guard let scheme = url.scheme?.lowercased() else {
            return "WebDAV URL is missing a scheme; HTTPS is recommended."
        }
        switch scheme {
        case "https", "webdavs", "davs":
            return nil
        case "http", "webdav", "dav":
            let host = url.host?.lowercased() ?? ""
            if host == "localhost" || host == "127.0.0.1" || host == "::1" {
                return nil
            }
            return "Connection uses unencrypted HTTP. Credentials and files may be exposed on the network; use HTTPS (webdavs://) instead."
        default:
            return "Unrecognized WebDAV scheme '\(scheme)'; HTTPS (webdavs://) is recommended."
        }
    }

    /// Normalizes `webdav`/`dav` -> `http` and `webdavs`/`davs` -> `https`.
    public static func normalizeHTTPURL(_ url: URL) throws -> URL {
        guard var components = URLComponents(url: url, resolvingAgainstBaseURL: true),
              let rawScheme = components.scheme?.lowercased(),
              let host = components.host,
              !host.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
            throw RemoteProviderError.invalidURL(url.absoluteString)
        }

        switch rawScheme {
        case "http", "webdav", "dav":
            components.scheme = "http"
        case "https", "webdavs", "davs":
            components.scheme = "https"
        default:
            throw RemoteProviderError.unsupportedProtocol(rawScheme)
        }

        // Never embed credentials inside the URL object; use Authorization header instead.
        components.user = nil
        components.password = nil

        guard let normalized = components.url else {
            throw RemoteProviderError.invalidURL(url.absoluteString)
        }
        return normalized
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

    /// Performs a `PROPFIND` with `Depth: 1` and returns the directory's entries.
    public func listItems(at url: URL, includeHidden: Bool = false) async throws -> [FileItem] {
        let targetURL = try Self.normalizeHTTPURL(url)
        var request = makeRequest(url: targetURL, method: "PROPFIND")
        request.setValue("1", forHTTPHeaderField: "Depth")
        request.setValue("application/xml; charset=utf-8", forHTTPHeaderField: "Content-Type")
        request.httpBody = Self.propfindRequestBody

        let (data, httpResponse) = try await perform(request)
        try Self.validateStatus(httpResponse.statusCode, path: targetURL.path, allowed: 200...299)

        let parsed = try Self.parsePropfindXML(data, baseURL: targetURL, includeSelf: false)
        return includeHidden ? parsed : parsed.filter { !$0.isHidden }
    }

    public func stat(at url: URL) async throws -> FileItem {
        let targetURL = try Self.normalizeHTTPURL(url)
        var request = makeRequest(url: targetURL, method: "PROPFIND")
        request.setValue("0", forHTTPHeaderField: "Depth")
        request.setValue("application/xml; charset=utf-8", forHTTPHeaderField: "Content-Type")
        request.httpBody = Self.propfindRequestBody

        let (data, httpResponse) = try await perform(request)
        try Self.validateStatus(httpResponse.statusCode, path: targetURL.path, allowed: 200...299)

        let parsed = try Self.parsePropfindXML(data, baseURL: targetURL, includeSelf: true)
        guard let item = parsed.first else {
            throw RemoteProviderError.pathNotFound(targetURL.path)
        }
        return item
    }

    /// Downloads a remote file's raw contents using HTTP `GET`.
    public func downloadFile(at url: URL) async throws -> Data {
        let targetURL = try Self.normalizeHTTPURL(url)
        let request = makeRequest(url: targetURL, method: "GET")
        let (data, httpResponse) = try await perform(request)
        try Self.validateStatus(httpResponse.statusCode, path: targetURL.path, allowed: 200...299)
        return data
    }

    public func createDirectory(at url: URL) async throws {
        let targetURL = try Self.normalizeHTTPURL(url)
        let request = makeRequest(url: targetURL, method: "MKCOL")
        let (_, httpResponse) = try await perform(request)
        try Self.validateStatus(httpResponse.statusCode, path: targetURL.path, allowed: 200...299)
    }

    public func createFile(at url: URL, contents: Data?) async throws {
        let targetURL = try Self.normalizeHTTPURL(url)
        var request = makeRequest(url: targetURL, method: "PUT")
        request.setValue("application/octet-stream", forHTTPHeaderField: "Content-Type")
        request.httpBody = contents ?? Data()
        let (_, httpResponse) = try await perform(request)
        try Self.validateStatus(httpResponse.statusCode, path: targetURL.path, allowed: 200...299)
    }

    public func rename(at url: URL, to newName: String) async throws -> URL {
        let safeName = try CompanionPathJail.validateSingleEntryName(newName)
        let sourceURL = try Self.normalizeHTTPURL(url)
        let destinationURL = sourceURL
            .deletingLastPathComponent()
            .appendingPathComponent(safeName, isDirectory: sourceURL.hasDirectoryPath)
        try await move(from: sourceURL, to: destinationURL, overwrite: false)
        return destinationURL
    }

    /// Moves or renames a resource on the WebDAV server using HTTP `MOVE`.
    public func move(from sourceURL: URL, to destinationURL: URL, overwrite: Bool = false) async throws {
        let normalizedSource = try Self.normalizeHTTPURL(sourceURL)
        let normalizedDestination = try Self.normalizeHTTPURL(destinationURL)
        var request = makeRequest(url: normalizedSource, method: "MOVE")
        request.setValue(normalizedDestination.absoluteString, forHTTPHeaderField: "Destination")
        request.setValue(overwrite ? "T" : "F", forHTTPHeaderField: "Overwrite")
        let (_, httpResponse) = try await perform(request)
        try Self.validateStatus(httpResponse.statusCode, path: normalizedSource.path, allowed: 200...299)
    }

    /// Deletes a resource using HTTP `DELETE`. WebDAV does not provide a standardized Trash.
    public func remove(at url: URL, moveToTrash: Bool) async throws {
        _ = moveToTrash
        let targetURL = try Self.normalizeHTTPURL(url)
        let request = makeRequest(url: targetURL, method: "DELETE")
        let (_, httpResponse) = try await perform(request)
        try Self.validateStatus(httpResponse.statusCode, path: targetURL.path, allowed: 200...299)
    }

    public nonisolated func watchDirectory(at url: URL) -> AsyncStream<DirectoryChangeEvent> {
        _ = url
        // WebDAV does not have a universal server-push directory watch channel.
        return AsyncStream { continuation in
            continuation.finish()
        }
    }

    // MARK: - Private Networking

    private static let propfindRequestBody = Data(
        """
        <?xml version="1.0" encoding="utf-8"?>
        <D:propfind xmlns:D="DAV:">
          <D:prop>
            <D:displayname/>
            <D:getcontentlength/>
            <D:getlastmodified/>
            <D:creationdate/>
            <D:getcontenttype/>
            <D:resourcetype/>
          </D:prop>
        </D:propfind>
        """.utf8
    )

    private func makeRequest(url: URL, method: String) -> URLRequest {
        var request = URLRequest(url: url, cachePolicy: .reloadIgnoringLocalCacheData, timeoutInterval: requestTimeout)
        request.httpMethod = method
        request.setValue("McManager/1.0", forHTTPHeaderField: "User-Agent")
        if let username, !username.isEmpty {
            let header = Self.basicAuthHeader(username: username, password: password ?? "")
            request.setValue(header, forHTTPHeaderField: "Authorization")
        }
        return request
    }

    private func perform(_ request: URLRequest) async throws -> (Data, HTTPURLResponse) {
        let data: Data
        let response: URLResponse
        do {
            (data, response) = try await session.data(for: request)
        } catch {
            throw RemoteProviderError.connectionFailed(error.localizedDescription)
        }
        guard let httpResponse = response as? HTTPURLResponse else {
            throw RemoteProviderError.connectionFailed("Server returned a non-HTTP response.")
        }
        return (data, httpResponse)
    }

    private static func validateStatus(_ statusCode: Int, path: String, allowed: ClosedRange<Int>) throws {
        if allowed.contains(statusCode) {
            return
        }
        switch statusCode {
        case 401:
            throw RemoteProviderError.authenticationFailed("Server returned HTTP 401 for \(path).")
        case 403:
            throw RemoteProviderError.permissionDenied(path)
        case 404:
            throw RemoteProviderError.pathNotFound(path)
        default:
            throw RemoteProviderError.connectionFailed("Server returned HTTP \(statusCode) for \(path).")
        }
    }

    // MARK: - PROPFIND XML Parser

    /// Parses a WebDAV `PROPFIND` `multistatus` XML response into `FileItem` entries.
    /// - Parameters:
    ///   - data: Raw UTF-8 XML payload returned by the WebDAV server.
    ///   - baseURL: Directory or target URL used to resolve relative `<href>` values and filter self entries.
    ///   - includeSelf: When `false` (default for `Depth: 1` listings), omits the collection matching `baseURL`.
    public static func parsePropfindXML(
        _ data: Data,
        baseURL: URL,
        includeSelf: Bool = false
    ) throws -> [FileItem] {
        guard !data.isEmpty else {
            throw RemoteProviderError.connectionFailed("Empty WebDAV PROPFIND response.")
        }

        let delegate = PropfindXMLDelegate()
        let parser = XMLParser(data: data)
        parser.shouldProcessNamespaces = false
        parser.shouldReportNamespacePrefixes = false
        parser.delegate = delegate

        guard parser.parse() else {
            let reason = parser.parserError?.localizedDescription ?? "Malformed WebDAV XML."
            throw RemoteProviderError.connectionFailed(reason)
        }

        let normalizedBasePath = normalizedComparisonPath(for: baseURL)
        var items: [FileItem] = []
        items.reserveCapacity(delegate.records.count)

        for record in delegate.records {
            let trimmedHref = record.href.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !trimmedHref.isEmpty,
                  let resolvedURL = resolveHref(trimmedHref, relativeTo: baseURL, isDirectory: record.isCollection) else {
                continue
            }

            if !includeSelf && normalizedComparisonPath(for: resolvedURL) == normalizedBasePath {
                continue
            }

            let rawDisplayName = record.displayName.trimmingCharacters(in: .whitespacesAndNewlines)
            let urlName = resolvedURL.lastPathComponent
            let resolvedName = urlName.isEmpty ? rawDisplayName : urlName
            let displayName = rawDisplayName.isEmpty ? resolvedName : rawDisplayName
            let kind: FileKind = record.isCollection ? .directory : .file
            let size = record.isCollection ? 0 : (Int64(record.contentLength) ?? 0)
            let typeDescription: String
            if record.isCollection {
                typeDescription = "Folder"
            } else if !record.contentType.isEmpty {
                typeDescription = record.contentType
            } else {
                typeDescription = "File"
            }

            items.append(
                FileItem(
                    url: resolvedURL,
                    name: resolvedName,
                    displayName: displayName,
                    kind: kind,
                    sizeBytes: max(0, size),
                    allocatedSizeBytes: max(0, size),
                    createdAt: parseISO8601Date(record.creationDate),
                    modifiedAt: parseHTTPDate(record.lastModified),
                    typeDescription: typeDescription,
                    isHidden: resolvedName.hasPrefix("."),
                    isReadOnly: false,
                    isWritable: true
                )
            )
        }

        return items
    }

    private static func resolveHref(_ href: String, relativeTo baseURL: URL, isDirectory: Bool) -> URL? {
        if let absolute = URL(string: href), absolute.scheme != nil {
            if isDirectory && !absolute.hasDirectoryPath {
                var components = URLComponents(url: absolute, resolvingAgainstBaseURL: false)
                if let path = components?.path, !path.hasSuffix("/") {
                    components?.path = path + "/"
                }
                return components?.url ?? absolute
            }
            return absolute
        }

        guard let baseComponents = URLComponents(url: baseURL, resolvingAgainstBaseURL: true) else {
            return nil
        }

        let resolved: URL?
        if href.hasPrefix("/") {
            var components = URLComponents()
            components.scheme = baseComponents.scheme
            components.host = baseComponents.host
            components.port = baseComponents.port
            let decodedPath = href.removingPercentEncoding ?? href
            let finalPath = (isDirectory && !decodedPath.hasSuffix("/")) ? decodedPath + "/" : decodedPath
            components.path = finalPath
            resolved = components.url
        } else {
            resolved = URL(string: href, relativeTo: baseURL)?.absoluteURL
        }

        guard let finalURL = resolved else {
            return nil
        }
        if isDirectory && !finalURL.hasDirectoryPath {
            var components = URLComponents(url: finalURL, resolvingAgainstBaseURL: false)
            if let path = components?.path, !path.hasSuffix("/") {
                components?.path = path + "/"
            }
            return components?.url ?? finalURL
        }
        return finalURL
    }

    private static func normalizedComparisonPath(for url: URL) -> String {
        let decoded = url.path.removingPercentEncoding ?? url.path
        var path = decoded
        while path.count > 1 && path.hasSuffix("/") {
            path.removeLast()
        }
        return path.isEmpty ? "/" : path
    }

    private static func parseHTTPDate(_ raw: String) -> Date? {
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return nil }

        let formats = [
            "EEE, dd MMM yyyy HH:mm:ss zzz",
            "EEEE, dd-MMM-yy HH:mm:ss zzz",
            "EEE MMM d HH:mm:ss yyyy"
        ]
        for format in formats {
            let formatter = DateFormatter()
            formatter.locale = Locale(identifier: "en_US_POSIX")
            formatter.timeZone = TimeZone(secondsFromGMT: 0)
            formatter.dateFormat = format
            if let date = formatter.date(from: trimmed) {
                return date
            }
        }
        return parseISO8601Date(trimmed)
    }

    private static func parseISO8601Date(_ raw: String) -> Date? {
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return nil }

        let withFractional = ISO8601DateFormatter()
        withFractional.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        if let date = withFractional.date(from: trimmed) {
            return date
        }

        let standard = ISO8601DateFormatter()
        standard.formatOptions = [.withInternetDateTime]
        return standard.date(from: trimmed)
    }
}

// MARK: - Internal XMLParser Delegate

private struct PropfindResponseRecord {
    var href: String = ""
    var displayName: String = ""
    var contentLength: String = ""
    var lastModified: String = ""
    var creationDate: String = ""
    var contentType: String = ""
    var isCollection: Bool = false
}

private final class PropfindXMLDelegate: NSObject, XMLParserDelegate {
    private(set) var records: [PropfindResponseRecord] = []

    private var elementStack: [String] = []
    private var currentText: String = ""
    private var currentRecord: PropfindResponseRecord?

    // Track per-<propstat> values so non-2xx propstats (e.g., 404 Not Found) never overwrite 200 OK values.
    private var pendingDisplayName: String?
    private var pendingContentLength: String?
    private var pendingLastModified: String?
    private var pendingCreationDate: String?
    private var pendingContentType: String?
    private var pendingIsCollection: Bool = false
    private var pendingStatus: String = ""
    private var inPropStat: Bool = false
    private var inResourceType: Bool = false

    func parser(
        _ parser: XMLParser,
        didStartElement elementName: String,
        namespaceURI: String?,
        qualifiedName qName: String?,
        attributes attributeDict: [String: String] = [:]
    ) {
        _ = parser
        _ = namespaceURI
        _ = qName
        _ = attributeDict

        let local = Self.localName(of: elementName)
        elementStack.append(local)
        currentText = ""

        switch local {
        case "response":
            currentRecord = PropfindResponseRecord()
        case "propstat":
            inPropStat = true
            pendingDisplayName = nil
            pendingContentLength = nil
            pendingLastModified = nil
            pendingCreationDate = nil
            pendingContentType = nil
            pendingIsCollection = false
            pendingStatus = ""
        case "resourcetype":
            inResourceType = true
        case "collection":
            if inResourceType && inPropStat {
                pendingIsCollection = true
            }
        default:
            break
        }
    }

    func parser(_ parser: XMLParser, foundCharacters string: String) {
        _ = parser
        currentText.append(string)
    }

    func parser(
        _ parser: XMLParser,
        didEndElement elementName: String,
        namespaceURI: String?,
        qualifiedName qName: String?
    ) {
        _ = parser
        _ = namespaceURI
        _ = qName

        let local = Self.localName(of: elementName)
        let text = currentText.trimmingCharacters(in: .whitespacesAndNewlines)

        switch local {
        case "href":
            if currentRecord != nil && !inPropStat && !text.isEmpty {
                currentRecord?.href = text
            }
        case "displayname":
            if inPropStat && !text.isEmpty {
                pendingDisplayName = text
            }
        case "getcontentlength":
            if inPropStat && !text.isEmpty {
                pendingContentLength = text
            }
        case "getlastmodified":
            if inPropStat && !text.isEmpty {
                pendingLastModified = text
            }
        case "creationdate":
            if inPropStat && !text.isEmpty {
                pendingCreationDate = text
            }
        case "getcontenttype":
            if inPropStat && !text.isEmpty {
                pendingContentType = text
            }
        case "status":
            if inPropStat && !text.isEmpty {
                pendingStatus = text
            }
        case "resourcetype":
            inResourceType = false
        case "propstat":
            commitPropStat()
            inPropStat = false
        case "response":
            if let record = currentRecord {
                records.append(record)
            }
            currentRecord = nil
        default:
            break
        }

        if let last = elementStack.last, last == local {
            elementStack.removeLast()
        }
        currentText = ""
    }

    private func commitPropStat() {
        let isSuccess = pendingStatus.isEmpty || pendingStatus.contains(" 2")
        guard isSuccess, var record = currentRecord else {
            return
        }
        if let value = pendingDisplayName {
            record.displayName = value
        }
        if let value = pendingContentLength {
            record.contentLength = value
        }
        if let value = pendingLastModified {
            record.lastModified = value
        }
        if let value = pendingCreationDate {
            record.creationDate = value
        }
        if let value = pendingContentType {
            record.contentType = value
        }
        if pendingIsCollection {
            record.isCollection = true
        }
        currentRecord = record
    }

    private static func localName(of elementName: String) -> String {
        if let colonIndex = elementName.lastIndex(of: ":") {
            return elementName[elementName.index(after: colonIndex)...].lowercased()
        }
        return elementName.lowercased()
    }
}
