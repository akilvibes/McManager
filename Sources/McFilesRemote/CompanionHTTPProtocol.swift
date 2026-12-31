// SPDX-License-Identifier: MIT
import Foundation
import McFilesCore

/// Parsed HTTP/1.1 request handled by the McFiles Mac Companion server.
public struct CompanionHTTPRequest: Sendable, Equatable {
    public let method: String
    public let rawTarget: String
    public let path: String
    public let queryItems: [String: String]
    public let httpVersion: String
    /// Lowercased header field names mapped to trimmed values.
    public let headers: [String: String]
    public let body: Data

    public init(
        method: String,
        rawTarget: String,
        path: String,
        queryItems: [String: String] = [:],
        httpVersion: String = "HTTP/1.1",
        headers: [String: String] = [:],
        body: Data = Data()
    ) {
        self.method = method.uppercased()
        self.rawTarget = rawTarget
        self.path = path
        self.queryItems = queryItems
        self.httpVersion = httpVersion
        self.headers = Dictionary(
            uniqueKeysWithValues: headers.map { ($0.key.lowercased(), $0.value) }
        )
        self.body = body
    }

    public func header(_ name: String) -> String? {
        headers[name.lowercased()]
    }

    public var contentLength: Int? {
        header("content-length").flatMap { Int($0.trimmingCharacters(in: .whitespaces)) }
    }

    public var bearerToken: String? {
        guard let auth = header("authorization") else { return nil }
        let parts = auth.split(separator: " ", maxSplits: 1, omittingEmptySubsequences: true)
        guard parts.count == 2, parts[0].caseInsensitiveCompare("Bearer") == .orderedSame else {
            return nil
        }
        return String(parts[1]).trimmingCharacters(in: .whitespacesAndNewlines)
    }

    public var cookieToken: String? {
        guard let cookieHeader = header("cookie") else { return nil }
        for pair in cookieHeader.split(separator: ";") {
            let kv = pair.split(separator: "=", maxSplits: 1)
            guard kv.count == 2 else { continue }
            let name = kv[0].trimmingCharacters(in: .whitespacesAndNewlines)
            if name == CompanionHTTPProtocol.authCookieName {
                let rawValue = String(kv[1]).trimmingCharacters(in: .whitespacesAndNewlines)
                return rawValue.removingPercentEncoding ?? rawValue
            }
        }
        return nil
    }

    /// Resolves pairing token from `Authorization: Bearer`, `X-McFiles-Token`,
    /// the `mcfiles_token` cookie, or `?token=` query parameter (fallback).
    public var authToken: String? {
        if let bearer = bearerToken, !bearer.isEmpty {
            return bearer
        }
        if let custom = header("x-mcfiles-token")?.trimmingCharacters(in: .whitespacesAndNewlines),
           !custom.isEmpty {
            return custom
        }
        if let cookie = cookieToken, !cookie.isEmpty {
            return cookie
        }
        if let queryToken = queryItems["token"], !queryToken.isEmpty {
            return queryToken
        }
        return nil
    }
}

/// Inclusive byte range (`start...end`) parsed from an HTTP `Range` header.
public struct CompanionByteRange: Sendable, Equatable {
    public let start: Int64
    public let end: Int64

    public var length: Int64 {
        end - start + 1
    }

    public init(start: Int64, end: Int64) {
        self.start = start
        self.end = end
    }

    public func contentRangeHeader(totalSize: Int64) -> String {
        "bytes \(start)-\(end)/\(totalSize)"
    }
}

/// Outcome of parsing an HTTP `Range` request header against a known file length.
public enum CompanionRangeParseResult: Sendable, Equatable {
    case satisfied(CompanionByteRange)
    case unsatisfiable
    case invalid
}

/// Serialized HTTP/1.1 response emitted by `CompanionHTTPProtocol`.
public struct CompanionHTTPResponse: Sendable, Equatable {
    public let statusCode: Int
    public let reasonPhrase: String
    public let headers: [String: String]
    public let body: Data

    public init(
        statusCode: Int,
        reasonPhrase: String? = nil,
        headers: [String: String] = [:],
        body: Data = Data()
    ) {
        self.statusCode = statusCode
        self.reasonPhrase = reasonPhrase ?? Self.defaultReasonPhrase(for: statusCode)
        self.headers = headers
        self.body = body
    }

    public func header(_ name: String) -> String? {
        headers.first { $0.key.caseInsensitiveCompare(name) == .orderedSame }?.value
    }

    /// Serializes the response into wire-format HTTP/1.1 bytes.
    public func serialized() -> Data {
        var mergedHeaders = headers
        if header("Content-Length") == nil {
            mergedHeaders["Content-Length"] = String(body.count)
        }
        if header("Connection") == nil {
            mergedHeaders["Connection"] = "close"
        }
        if header("X-Content-Type-Options") == nil {
            mergedHeaders["X-Content-Type-Options"] = "nosniff"
        }

        var head = "HTTP/1.1 \(statusCode) \(reasonPhrase)\r\n"
        for key in mergedHeaders.keys.sorted() {
            if let value = mergedHeaders[key] {
                let safeValue = value
                    .replacingOccurrences(of: "\r", with: "")
                    .replacingOccurrences(of: "\n", with: "")
                head += "\(key): \(safeValue)\r\n"
            }
        }
        head += "\r\n"

        var output = Data(head.utf8)
        output.append(body)
        return output
    }

    public static func text(
        _ string: String,
        statusCode: Int = 200,
        contentType: String = "text/plain; charset=utf-8",
        extraHeaders: [String: String] = [:]
    ) -> CompanionHTTPResponse {
        var headers = extraHeaders
        headers["Content-Type"] = contentType
        return CompanionHTTPResponse(statusCode: statusCode, headers: headers, body: Data(string.utf8))
    }

    public static func json<T: Encodable>(
        _ value: T,
        statusCode: Int = 200,
        extraHeaders: [String: String] = [:]
    ) -> CompanionHTTPResponse {
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .iso8601
        encoder.outputFormatting = [.sortedKeys]
        guard let data = try? encoder.encode(value) else {
            return error(statusCode: 500, message: "Failed to encode JSON response.")
        }
        var headers = extraHeaders
        headers["Content-Type"] = "application/json; charset=utf-8"
        headers["Cache-Control"] = "no-store"
        headers["Referrer-Policy"] = "no-referrer"
        return CompanionHTTPResponse(statusCode: statusCode, headers: headers, body: data)
    }

    public static func error(statusCode: Int, message: String) -> CompanionHTTPResponse {
        struct ErrorPayload: Encodable {
            let error: String
            let status: Int
        }
        return json(ErrorPayload(error: message, status: statusCode), statusCode: statusCode)
    }

    public static func defaultReasonPhrase(for statusCode: Int) -> String {
        switch statusCode {
        case 200: return "OK"
        case 201: return "Created"
        case 204: return "No Content"
        case 206: return "Partial Content"
        case 400: return "Bad Request"
        case 401: return "Unauthorized"
        case 403: return "Forbidden"
        case 404: return "Not Found"
        case 405: return "Method Not Allowed"
        case 409: return "Conflict"
        case 413: return "Payload Too Large"
        case 416: return "Range Not Satisfiable"
        case 500: return "Internal Server Error"
        case 501: return "Not Implemented"
        default: return "HTTP"
        }
    }
}

/// Shared host directory exposed by the McFiles Mac Companion server.
public struct CompanionSharedRoot: Identifiable, Hashable, Sendable, Codable {
    public let id: String
    public let name: String
    public let url: URL
    public let filesystemType: FilesystemType
    public let isReadOnly: Bool
    public let totalBytes: Int64
    public let freeBytes: Int64

    public init(
        id: String,
        name: String,
        url: URL,
        filesystemType: FilesystemType = .unknown,
        isReadOnly: Bool = false,
        totalBytes: Int64 = 0,
        freeBytes: Int64 = 0
    ) {
        self.id = id
        self.name = name
        self.url = url
        self.filesystemType = filesystemType
        self.isReadOnly = isReadOnly
        self.totalBytes = totalBytes
        self.freeBytes = freeBytes
    }
}

/// Public volume summary returned by `/api/volumes` (never exposes absolute host paths).
public struct CompanionVolumeDTO: Codable, Equatable, Sendable {
    public let id: String
    public let name: String
    public let filesystem: String
    public let isReadOnly: Bool
    public let totalBytes: Int64
    public let freeBytes: Int64
}

/// Public directory entry returned by `/api/list`.
public struct CompanionFileEntryDTO: Codable, Equatable, Sendable {
    public let name: String
    public let relativePath: String
    public let isDirectory: Bool
    public let isSymlink: Bool
    public let sizeBytes: Int64
    public let modifiedAt: Date?
    public let mimeType: String
    public let fileExtension: String
}

/// Server context passed to `CompanionHTTPProtocol.handle(request:context:)`.
public struct CompanionRequestContext: Sendable {
    public let pairingToken: String
    public let roots: [CompanionSharedRoot]
    public let hostName: String

    public init(pairingToken: String, roots: [CompanionSharedRoot], hostName: String = "McManager Mac") {
        self.pairingToken = pairingToken
        self.roots = roots
        self.hostName = hostName
    }
}

/// Pure HTTP/1.1 parser, RFC 9110 Byte-Range parser, MIME resolver, and REST router
/// powering the McFiles Companion PWA and iOS wireless bridge.
public enum CompanionHTTPProtocol {
    public static let authCookieName = "mcfiles_token"
    /// Default max chunk size (8 MiB) returned for open-ended Range requests (`bytes=start-`).
    public static let defaultStreamingChunkBytes: Int64 = 8 * 1024 * 1024

    private static let headerTerminator = Data([0x0D, 0x0A, 0x0D, 0x0A]) // \r\n\r\n
    private static let chunkedTerminator = Data("0\r\n\r\n".utf8)

    /// Returns true once a full HTTP/1.1 request (headers + declared body) has been received.
    public static func isRequestComplete(_ data: Data) -> Bool {
        guard let separatorRange = data.range(of: headerTerminator) else {
            return false
        }
        let headerData = data[data.startIndex..<separatorRange.lowerBound]
        guard let headerString = String(data: headerData, encoding: .utf8) else {
            return true // Let parseRequest reject malformed header bytes.
        }
        let bodyCount = data.distance(from: separatorRange.upperBound, to: data.endIndex)
        let lines = headerString.components(separatedBy: "\r\n")
        for line in lines.dropFirst() {
            guard let colonIndex = line.firstIndex(of: ":") else { continue }
            let key = line[..<colonIndex].trimmingCharacters(in: .whitespaces).lowercased()
            let value = line[line.index(after: colonIndex)...].trimmingCharacters(in: .whitespaces)
            if key == "transfer-encoding", value.lowercased().contains("chunked") {
                return data[separatorRange.upperBound...].range(of: chunkedTerminator) != nil
            }
            if key == "content-length", let expected = Int(value) {
                return bodyCount >= max(0, expected)
            }
        }
        return true
    }

    /// Parses raw HTTP/1.1 request bytes into a `CompanionHTTPRequest`.
    public static func parseRequest(_ data: Data) -> CompanionHTTPRequest? {
        guard let separatorRange = data.range(of: headerTerminator) else {
            return nil
        }

        let headerData = data[data.startIndex..<separatorRange.lowerBound]
        guard let headerString = String(data: headerData, encoding: .utf8) else {
            return nil
        }

        let lines = headerString.components(separatedBy: "\r\n")
        guard let requestLine = lines.first, !requestLine.isEmpty else {
            return nil
        }

        let requestParts = requestLine.split(separator: " ", omittingEmptySubsequences: true)
        guard requestParts.count == 3 else {
            return nil
        }

        let method = String(requestParts[0]).uppercased()
        let rawTarget = String(requestParts[1])
        let httpVersion = String(requestParts[2])

        var headers: [String: String] = [:]
        for line in lines.dropFirst() {
            guard let colonIndex = line.firstIndex(of: ":") else {
                continue
            }
            let key = line[..<colonIndex].trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
            let value = line[line.index(after: colonIndex)...].trimmingCharacters(in: .whitespacesAndNewlines)
            if key == "cookie", let existing = headers[key] {
                headers[key] = "\(existing); \(value)"
            } else {
                headers[key] = value
            }
        }

        let rawBody = Data(data[separatorRange.upperBound...])
        let finalBody: Data
        if let te = headers["transfer-encoding"], te.lowercased().contains("chunked") {
            guard let decoded = decodeChunkedBody(rawBody) else {
                return nil
            }
            finalBody = decoded
        } else if let lengthString = headers["content-length"], let expected = Int(lengthString), expected >= 0 {
            finalBody = rawBody.count > expected ? Data(rawBody.prefix(expected)) : rawBody
        } else {
            finalBody = rawBody
        }

        let (path, queryItems) = splitTarget(rawTarget)

        return CompanionHTTPRequest(
            method: method,
            rawTarget: rawTarget,
            path: path,
            queryItems: queryItems,
            httpVersion: httpVersion,
            headers: headers,
            body: finalBody
        )
    }

    /// Parses an HTTP `Range` header (e.g. `bytes=0-1023`, `bytes=1024-`, `bytes=-512`)
    /// per RFC 9110 §14.1.2 for seekable video/audio streaming.
    public static func parseRangeHeader(_ headerValue: String, totalSize: Int64) -> CompanionRangeParseResult {
        guard totalSize > 0 else {
            return .unsatisfiable
        }

        let trimmed = headerValue.trimmingCharacters(in: .whitespacesAndNewlines)
        guard trimmed.lowercased().hasPrefix("bytes=") else {
            return .invalid
        }

        let spec = String(trimmed.dropFirst("bytes=".count)).trimmingCharacters(in: .whitespaces)
        // Reject empty or multi-range specs for predictable single-range streaming.
        guard !spec.isEmpty, !spec.contains(",") else {
            return .invalid
        }

        let parts = spec.split(separator: "-", maxSplits: 1, omittingEmptySubsequences: false)
        guard parts.count == 2 else {
            return .invalid
        }

        let startPart = parts[0].trimmingCharacters(in: .whitespaces)
        let endPart = parts[1].trimmingCharacters(in: .whitespaces)

        if startPart.isEmpty {
            // Suffix range: bytes=-N (last N bytes)
            guard let suffixLength = Int64(endPart), suffixLength > 0 else {
                return .invalid
            }
            let clamped = min(suffixLength, totalSize)
            return .satisfied(CompanionByteRange(start: totalSize - clamped, end: totalSize - 1))
        }

        guard let start = Int64(startPart), start >= 0 else {
            return .invalid
        }

        guard start < totalSize else {
            return .unsatisfiable
        }

        if endPart.isEmpty {
            // Open-ended range: bytes=start-
            return .satisfied(CompanionByteRange(start: start, end: totalSize - 1))
        }

        guard let requestedEnd = Int64(endPart), requestedEnd >= start else {
            return .invalid
        }

        let clampedEnd = min(requestedEnd, totalSize - 1)
        return .satisfied(CompanionByteRange(start: start, end: clampedEnd))
    }

    /// Resolves a MIME type from a file path or filename.
    public static func mimeType(forPath path: String) -> String {
        let ext = (path as NSString).pathExtension.lowercased()
        return mimeType(forExtension: ext)
    }

    /// Resolves a MIME type from a lowercase file extension (without leading dot).
    public static func mimeType(forExtension ext: String) -> String {
        switch ext.lowercased() {
        // Web & Text
        case "html", "htm": return "text/html; charset=utf-8"
        case "css": return "text/css; charset=utf-8"
        case "js", "mjs": return "text/javascript; charset=utf-8"
        case "json": return "application/json; charset=utf-8"
        case "webmanifest": return "application/manifest+json; charset=utf-8"
        case "xml": return "application/xml; charset=utf-8"
        case "txt", "log", "md", "markdown", "swift", "py", "ts", "tsx", "jsx", "c", "h", "cpp", "rs", "go", "sh", "yml", "yaml", "toml", "ini":
            return "text/plain; charset=utf-8"
        case "csv": return "text/csv; charset=utf-8"

        // Images
        case "png": return "image/png"
        case "jpg", "jpeg": return "image/jpeg"
        case "gif": return "image/gif"
        case "webp": return "image/webp"
        case "svg": return "image/svg+xml"
        case "heic": return "image/heic"
        case "heif": return "image/heif"
        case "avif": return "image/avif"
        case "bmp": return "image/bmp"
        case "tif", "tiff": return "image/tiff"
        case "ico": return "image/x-icon"

        // Video (iPhone streaming)
        case "mp4", "m4v": return "video/mp4"
        case "mov": return "video/quicktime"
        case "webm": return "video/webm"
        case "mkv": return "video/x-matroska"
        case "avi": return "video/x-msvideo"

        // Audio
        case "mp3": return "audio/mpeg"
        case "m4a", "aac": return "audio/mp4"
        case "wav": return "audio/wav"
        case "flac": return "audio/flac"
        case "ogg", "opus": return "audio/ogg"

        // Documents & Archives
        case "pdf": return "application/pdf"
        case "zip": return "application/zip"
        case "tar": return "application/x-tar"
        case "gz", "gzip": return "application/gzip"
        case "7z": return "application/x-7z-compressed"

        default: return "application/octet-stream"
        }
    }

    /// Routes and executes a parsed HTTP/1.1 request against the provided `CompanionRequestContext`.
    public static func handle(
        request: CompanionHTTPRequest,
        context: CompanionRequestContext,
        maxChunkBytes: Int64 = defaultStreamingChunkBytes
    ) -> CompanionHTTPResponse {
        // Public zero-CDN PWA shell endpoints (contain no user data or secrets).
        if request.method == "GET" || request.method == "HEAD" {
            let isHead = request.method == "HEAD"
            switch request.path {
            case "/", "/index.html":
                return CompanionHTTPResponse(
                    statusCode: 200,
                    headers: [
                        "Content-Type": "text/html; charset=utf-8",
                        "Cache-Control": "no-cache",
                        "Referrer-Policy": "no-referrer",
                        "X-Frame-Options": "SAMEORIGIN",
                        "Content-Length": String(LocalWebPWAAssets.indexHTML.utf8.count)
                    ],
                    body: isHead ? Data() : Data(LocalWebPWAAssets.indexHTML.utf8)
                )
            case "/manifest.webmanifest":
                return CompanionHTTPResponse(
                    statusCode: 200,
                    headers: [
                        "Content-Type": "application/manifest+json; charset=utf-8",
                        "Cache-Control": "public, max-age=3600",
                        "Content-Length": String(LocalWebPWAAssets.manifestJSON.utf8.count)
                    ],
                    body: isHead ? Data() : Data(LocalWebPWAAssets.manifestJSON.utf8)
                )
            case "/icon.svg":
                return CompanionHTTPResponse(
                    statusCode: 200,
                    headers: [
                        "Content-Type": "image/svg+xml",
                        "Cache-Control": "public, max-age=86400",
                        "Content-Length": String(LocalWebPWAAssets.iconSVG.utf8.count)
                    ],
                    body: isHead ? Data() : Data(LocalWebPWAAssets.iconSVG.utf8)
                )
            default:
                break
            }
        }

        guard request.path.hasPrefix("/api/") else {
            return CompanionHTTPResponse.error(statusCode: 404, message: "Endpoint not found.")
        }

        // Strict constant-time pairing token check on every API route.
        guard CompanionSecurity.verifyToken(request.authToken, expected: context.pairingToken) else {
            return CompanionHTTPResponse.error(statusCode: 401, message: "Invalid or missing pairing token.")
        }

        switch request.path {
        case "/api/volumes":
            guard request.method == "GET" else {
                return CompanionHTTPResponse.error(statusCode: 405, message: "Method not allowed.")
            }
            return handleVolumes(context: context)

        case "/api/list":
            guard request.method == "GET" else {
                return CompanionHTTPResponse.error(statusCode: 405, message: "Method not allowed.")
            }
            return handleList(request: request, context: context)

        case "/api/download":
            guard request.method == "GET" || request.method == "HEAD" else {
                return CompanionHTTPResponse.error(statusCode: 405, message: "Method not allowed.")
            }
            return handleDownload(request: request, context: context, maxChunkBytes: maxChunkBytes)

        case "/api/upload":
            guard request.method == "POST" || request.method == "PUT" else {
                return CompanionHTTPResponse.error(statusCode: 405, message: "Method not allowed.")
            }
            return handleUpload(request: request, context: context)

        case "/api/mkdir":
            guard request.method == "POST" else {
                return CompanionHTTPResponse.error(statusCode: 405, message: "Method not allowed.")
            }
            return handleMkdir(request: request, context: context)

        case "/api/rename":
            guard request.method == "POST" else {
                return CompanionHTTPResponse.error(statusCode: 405, message: "Method not allowed.")
            }
            return handleRename(request: request, context: context)

        case "/api/delete":
            guard request.method == "DELETE" || request.method == "POST" else {
                return CompanionHTTPResponse.error(statusCode: 405, message: "Method not allowed.")
            }
            return handleDelete(request: request, context: context)

        default:
            return CompanionHTTPResponse.error(statusCode: 404, message: "API endpoint not found.")
        }
    }

    // MARK: - Route Handlers

    private static func handleVolumes(context: CompanionRequestContext) -> CompanionHTTPResponse {
        struct VolumesResponse: Encodable {
            let hostName: String
            let protocolVersion: Int
            let volumes: [CompanionVolumeDTO]
        }
        let dtos = context.roots.map {
            CompanionVolumeDTO(
                id: $0.id,
                name: $0.name,
                filesystem: $0.filesystemType.rawValue,
                isReadOnly: $0.isReadOnly,
                totalBytes: $0.totalBytes,
                freeBytes: $0.freeBytes
            )
        }
        return CompanionHTTPResponse.json(
            VolumesResponse(
                hostName: context.hostName,
                protocolVersion: CompanionProtocol.protocolVersion,
                volumes: dtos
            )
        )
    }

    private static func handleList(
        request: CompanionHTTPRequest,
        context: CompanionRequestContext
    ) -> CompanionHTTPResponse {
        guard let root = findRoot(id: request.queryItems["volume"], in: context.roots) else {
            return CompanionHTTPResponse.error(statusCode: 404, message: "Shared volume not found.")
        }
        let rawPath = request.queryItems["path"] ?? ""
        let includeHidden = request.queryItems["hidden"] == "1" || request.queryItems["hidden"] == "true"

        let targetURL: URL
        do {
            targetURL = try CompanionPathJail.resolve(relativePath: rawPath, within: root.url)
        } catch let err as CompanionPathJailError {
            return CompanionHTTPResponse.error(statusCode: 403, message: err.localizedDescription)
        } catch {
            return CompanionHTTPResponse.error(statusCode: 403, message: "Path rejected.")
        }

        let fm = FileManager.default
        var isDir: ObjCBool = false
        guard fm.fileExists(atPath: targetURL.path, isDirectory: &isDir), isDir.boolValue else {
            return CompanionHTTPResponse.error(statusCode: 404, message: "Directory not found.")
        }

        let names: [String]
        do {
            names = try fm.contentsOfDirectory(atPath: targetURL.path)
        } catch {
            return CompanionHTTPResponse.error(statusCode: 500, message: "Unable to read directory.")
        }

        let normalizedParent = cleanRelativePath(rawPath)
        var coreItems: [FileItem] = []
        var entryByURL: [URL: CompanionFileEntryDTO] = [:]

        for name in names {
            if !includeHidden && name.hasPrefix(".") {
                continue
            }
            let entryURL = targetURL.appendingPathComponent(name)
            guard let attrs = try? fm.attributesOfItem(atPath: entryURL.path) else {
                continue
            }
            let fileType = attrs[.type] as? FileAttributeType
            let isDirectory = fileType == .typeDirectory
            let isSymlink = fileType == .typeSymbolicLink
            let sizeBytes = (attrs[.size] as? NSNumber)?.int64Value ?? 0
            let modifiedAt = attrs[.modificationDate] as? Date
            let relPath = normalizedParent.isEmpty ? name : "\(normalizedParent)/\(name)"

            let item = FileItem(
                url: entryURL,
                name: name,
                kind: isDirectory ? .directory : (isSymlink ? .symlink : .file),
                sizeBytes: isDirectory ? 0 : sizeBytes,
                modifiedAt: modifiedAt,
                isHidden: name.hasPrefix("."),
                isReadOnly: root.isReadOnly,
                isWritable: !root.isReadOnly
            )
            coreItems.append(item)
            entryByURL[entryURL] = CompanionFileEntryDTO(
                name: name,
                relativePath: relPath,
                isDirectory: isDirectory,
                isSymlink: isSymlink,
                sizeBytes: isDirectory ? 0 : sizeBytes,
                modifiedAt: modifiedAt,
                mimeType: isDirectory ? "inode/directory" : mimeType(forPath: name),
                fileExtension: isDirectory ? "" : (name as NSString).pathExtension.lowercased()
            )
        }

        let sorted = FileSorter.sort(
            coreItems,
            using: FileSortDescriptor(field: .name, direction: .ascending, foldersFirst: true)
        )
        let entries = sorted.compactMap { entryByURL[$0.url] }

        struct ListResponse: Encodable {
            let volume: String
            let path: String
            let entries: [CompanionFileEntryDTO]
        }
        return CompanionHTTPResponse.json(
            ListResponse(volume: root.id, path: normalizedParent, entries: entries)
        )
    }

    private static func handleDownload(
        request: CompanionHTTPRequest,
        context: CompanionRequestContext,
        maxChunkBytes: Int64
    ) -> CompanionHTTPResponse {
        guard let root = findRoot(id: request.queryItems["volume"], in: context.roots) else {
            return CompanionHTTPResponse.error(statusCode: 404, message: "Shared volume not found.")
        }
        guard let rawPath = request.queryItems["path"], !rawPath.isEmpty else {
            return CompanionHTTPResponse.error(statusCode: 400, message: "Missing file path.")
        }

        let targetURL: URL
        do {
            targetURL = try CompanionPathJail.resolve(relativePath: rawPath, within: root.url)
        } catch let err as CompanionPathJailError {
            return CompanionHTTPResponse.error(statusCode: 403, message: err.localizedDescription)
        } catch {
            return CompanionHTTPResponse.error(statusCode: 403, message: "Path rejected.")
        }

        let fm = FileManager.default
        var isDir: ObjCBool = false
        guard fm.fileExists(atPath: targetURL.path, isDirectory: &isDir), !isDir.boolValue else {
            return CompanionHTTPResponse.error(statusCode: 404, message: "File not found.")
        }

        guard let attrs = try? fm.attributesOfItem(atPath: targetURL.path) else {
            return CompanionHTTPResponse.error(statusCode: 500, message: "Unable to read file metadata.")
        }
        let totalSize = (attrs[.size] as? NSNumber)?.int64Value ?? 0
        let contentType = mimeType(forPath: targetURL.lastPathComponent)
        let inline = request.queryItems["inline"] == "1" || request.queryItems["inline"] == "true"
        let safeFilename = sanitizeHeaderFilename(targetURL.lastPathComponent)
        let disposition = "\(inline ? "inline" : "attachment"); filename=\"\(safeFilename)\""
        let isHead = request.method == "HEAD"

        var baseHeaders: [String: String] = [
            "Content-Type": contentType,
            "Accept-Ranges": "bytes",
            "Content-Disposition": disposition,
            "Cache-Control": "private, no-store",
            "Referrer-Policy": "no-referrer"
        ]

        if let rangeHeader = request.header("range") {
            switch parseRangeHeader(rangeHeader, totalSize: totalSize) {
            case .satisfied(let parsedRange):
                let isOpenEnded = rangeHeader.trimmingCharacters(in: .whitespaces).hasSuffix("-")
                let effectiveEnd: Int64
                if isOpenEnded && maxChunkBytes > 0 {
                    effectiveEnd = min(parsedRange.end, parsedRange.start + maxChunkBytes - 1)
                } else {
                    effectiveEnd = parsedRange.end
                }
                let effectiveRange = CompanionByteRange(start: parsedRange.start, end: effectiveEnd)

                baseHeaders["Content-Range"] = effectiveRange.contentRangeHeader(totalSize: totalSize)
                baseHeaders["Content-Length"] = String(effectiveRange.length)

                if isHead {
                    return CompanionHTTPResponse(statusCode: 206, headers: baseHeaders, body: Data())
                }

                guard let chunk = readSlice(from: targetURL, range: effectiveRange) else {
                    return CompanionHTTPResponse.error(statusCode: 500, message: "Failed to read byte range.")
                }
                return CompanionHTTPResponse(statusCode: 206, headers: baseHeaders, body: chunk)

            case .unsatisfiable:
                return CompanionHTTPResponse(
                    statusCode: 416,
                    headers: [
                        "Content-Range": "bytes */\(totalSize)",
                        "Content-Type": "text/plain; charset=utf-8"
                    ],
                    body: Data("Range Not Satisfiable".utf8)
                )

            case .invalid:
                // Per RFC 9110 §14.2, ignore syntactically invalid Range headers and return full 200.
                break
            }
        }

        baseHeaders["Content-Length"] = String(totalSize)
        if isHead {
            return CompanionHTTPResponse(statusCode: 200, headers: baseHeaders, body: Data())
        }

        guard let fullData = try? Data(contentsOf: targetURL, options: .mappedIfSafe) else {
            return CompanionHTTPResponse.error(statusCode: 500, message: "Failed to read file.")
        }
        return CompanionHTTPResponse(statusCode: 200, headers: baseHeaders, body: fullData)
    }

    private static func handleUpload(
        request: CompanionHTTPRequest,
        context: CompanionRequestContext
    ) -> CompanionHTTPResponse {
        guard let root = findRoot(id: request.queryItems["volume"], in: context.roots) else {
            return CompanionHTTPResponse.error(statusCode: 404, message: "Shared volume not found.")
        }
        guard !root.isReadOnly else {
            return CompanionHTTPResponse.error(statusCode: 403, message: "Volume is read-only.")
        }

        let rawDir = request.queryItems["path"] ?? ""
        let rawName = request.queryItems["name"] ?? request.header("x-filename") ?? ""
        let safeName: String
        let parentURL: URL
        let targetURL: URL
        let targetRel: String
        do {
            parentURL = try CompanionPathJail.resolve(relativePath: rawDir, within: root.url)
            safeName = try CompanionPathJail.validateSingleEntryName(rawName)
            targetRel = cleanRelativePath(rawDir).isEmpty ? safeName : "\(cleanRelativePath(rawDir))/\(safeName)"
            targetURL = try CompanionPathJail.resolve(relativePath: targetRel, within: root.url)
        } catch let err as CompanionPathJailError {
            return CompanionHTTPResponse.error(statusCode: 403, message: err.localizedDescription)
        } catch {
            return CompanionHTTPResponse.error(statusCode: 400, message: "Invalid filename or path.")
        }

        do {
            var isDir: ObjCBool = false
            guard FileManager.default.fileExists(atPath: parentURL.path, isDirectory: &isDir), isDir.boolValue else {
                return CompanionHTTPResponse.error(statusCode: 404, message: "Destination folder does not exist.")
            }
            try request.body.write(to: targetURL, options: .atomic)
        } catch {
            return CompanionHTTPResponse.error(statusCode: 500, message: "Failed to save uploaded file.")
        }

        struct UploadResponse: Encodable {
            let volume: String
            let path: String
            let name: String
            let sizeBytes: Int
        }
        return CompanionHTTPResponse.json(
            UploadResponse(volume: root.id, path: targetRel, name: safeName, sizeBytes: request.body.count),
            statusCode: 201
        )
    }

    private static func handleMkdir(
        request: CompanionHTTPRequest,
        context: CompanionRequestContext
    ) -> CompanionHTTPResponse {
        struct MkdirPayload: Decodable {
            let volume: String
            let path: String?
            let name: String
        }

        let volumeId: String?
        let rawDir: String
        let rawName: String?
        if !request.body.isEmpty, let payload = try? JSONDecoder().decode(MkdirPayload.self, from: request.body) {
            volumeId = payload.volume
            rawDir = payload.path ?? ""
            rawName = payload.name
        } else {
            volumeId = request.queryItems["volume"]
            rawDir = request.queryItems["path"] ?? ""
            rawName = request.queryItems["name"]
        }

        guard let root = findRoot(id: volumeId, in: context.roots) else {
            return CompanionHTTPResponse.error(statusCode: 404, message: "Shared volume not found.")
        }
        guard !root.isReadOnly else {
            return CompanionHTTPResponse.error(statusCode: 403, message: "Volume is read-only.")
        }

        let safeName: String
        let relPath: String
        let targetURL: URL
        do {
            _ = try CompanionPathJail.resolve(relativePath: rawDir, within: root.url)
            safeName = try CompanionPathJail.validateSingleEntryName(rawName ?? "")
            relPath = cleanRelativePath(rawDir).isEmpty ? safeName : "\(cleanRelativePath(rawDir))/\(safeName)"
            targetURL = try CompanionPathJail.resolve(relativePath: relPath, within: root.url)
        } catch let err as CompanionPathJailError {
            return CompanionHTTPResponse.error(statusCode: 403, message: err.localizedDescription)
        } catch {
            return CompanionHTTPResponse.error(statusCode: 400, message: "Invalid folder name or path.")
        }

        let fm = FileManager.default
        if fm.fileExists(atPath: targetURL.path) {
            return CompanionHTTPResponse.error(statusCode: 409, message: "An item with that name already exists.")
        }

        do {
            try fm.createDirectory(at: targetURL, withIntermediateDirectories: false)
        } catch {
            return CompanionHTTPResponse.error(statusCode: 500, message: "Failed to create folder.")
        }

        struct MkdirResponse: Encodable {
            let volume: String
            let path: String
            let name: String
        }
        return CompanionHTTPResponse.json(
            MkdirResponse(volume: root.id, path: relPath, name: safeName),
            statusCode: 201
        )
    }

    private static func handleRename(
        request: CompanionHTTPRequest,
        context: CompanionRequestContext
    ) -> CompanionHTTPResponse {
        struct RenamePayload: Decodable {
            let volume: String
            let path: String
            let newName: String
        }

        guard let payload = try? JSONDecoder().decode(RenamePayload.self, from: request.body) else {
            return CompanionHTTPResponse.error(statusCode: 400, message: "Invalid rename payload.")
        }
        guard let root = findRoot(id: payload.volume, in: context.roots) else {
            return CompanionHTTPResponse.error(statusCode: 404, message: "Shared volume not found.")
        }
        guard !root.isReadOnly else {
            return CompanionHTTPResponse.error(statusCode: 403, message: "Volume is read-only.")
        }

        let sourceURL: URL
        let safeNewName: String
        let newRel: String
        let destinationURL: URL
        do {
            sourceURL = try CompanionPathJail.resolve(relativePath: payload.path, within: root.url)
            let cleanedSource = cleanRelativePath(payload.path)
            guard !cleanedSource.isEmpty else {
                return CompanionHTTPResponse.error(statusCode: 403, message: "Cannot rename the shared volume root.")
            }
            safeNewName = try CompanionPathJail.validateSingleEntryName(payload.newName)
            let parentRel = (cleanedSource as NSString).deletingLastPathComponent
            newRel = (parentRel.isEmpty || parentRel == ".") ? safeNewName : "\(parentRel)/\(safeNewName)"
            destinationURL = try CompanionPathJail.resolve(relativePath: newRel, within: root.url)
        } catch let err as CompanionPathJailError {
            return CompanionHTTPResponse.error(statusCode: 403, message: err.localizedDescription)
        } catch {
            return CompanionHTTPResponse.error(statusCode: 400, message: "Invalid rename path or name.")
        }

        let fm = FileManager.default
        guard fm.fileExists(atPath: sourceURL.path) else {
            return CompanionHTTPResponse.error(statusCode: 404, message: "Item not found.")
        }
        if fm.fileExists(atPath: destinationURL.path) && sourceURL.path != destinationURL.path {
            return CompanionHTTPResponse.error(statusCode: 409, message: "An item with the new name already exists.")
        }

        do {
            try fm.moveItem(at: sourceURL, to: destinationURL)
        } catch {
            return CompanionHTTPResponse.error(statusCode: 500, message: "Failed to rename item.")
        }

        struct RenameResponse: Encodable {
            let volume: String
            let path: String
            let name: String
        }
        return CompanionHTTPResponse.json(
            RenameResponse(volume: root.id, path: newRel, name: safeNewName)
        )
    }

    private static func handleDelete(
        request: CompanionHTTPRequest,
        context: CompanionRequestContext
    ) -> CompanionHTTPResponse {
        struct DeletePayload: Decodable {
            let volume: String
            let path: String
        }

        let volumeId: String?
        let rawPath: String
        if !request.body.isEmpty, let payload = try? JSONDecoder().decode(DeletePayload.self, from: request.body) {
            volumeId = payload.volume
            rawPath = payload.path
        } else {
            volumeId = request.queryItems["volume"]
            rawPath = request.queryItems["path"] ?? ""
        }

        guard let root = findRoot(id: volumeId, in: context.roots) else {
            return CompanionHTTPResponse.error(statusCode: 404, message: "Shared volume not found.")
        }
        guard !root.isReadOnly else {
            return CompanionHTTPResponse.error(statusCode: 403, message: "Volume is read-only.")
        }

        let targetURL: URL
        do {
            targetURL = try CompanionPathJail.resolve(relativePath: rawPath, within: root.url)
        } catch let err as CompanionPathJailError {
            return CompanionHTTPResponse.error(statusCode: 403, message: err.localizedDescription)
        } catch {
            return CompanionHTTPResponse.error(statusCode: 403, message: "Path rejected.")
        }

        let cleaned = cleanRelativePath(rawPath)
        guard !cleaned.isEmpty else {
            return CompanionHTTPResponse.error(statusCode: 403, message: "Cannot delete the shared volume root.")
        }

        let canonicalRoot = root.url.standardizedFileURL.resolvingSymlinksInPath().path
        guard targetURL.path != canonicalRoot else {
            return CompanionHTTPResponse.error(statusCode: 403, message: "Cannot delete the shared volume root.")
        }

        let fm = FileManager.default
        guard fm.fileExists(atPath: targetURL.path) else {
            return CompanionHTTPResponse.error(statusCode: 404, message: "Item not found.")
        }

        do {
            try fm.removeItem(at: targetURL)
        } catch {
            return CompanionHTTPResponse.error(statusCode: 500, message: "Failed to delete item.")
        }

        struct DeleteResponse: Encodable {
            let deleted: Bool
            let path: String
        }
        return CompanionHTTPResponse.json(DeleteResponse(deleted: true, path: cleaned))
    }

    // MARK: - Helpers

    private static func findRoot(id: String?, in roots: [CompanionSharedRoot]) -> CompanionSharedRoot? {
        guard let id, !id.isEmpty else {
            return nil
        }
        return roots.first { $0.id == id }
    }

    private static func cleanRelativePath(_ raw: String) -> String {
        raw.split(separator: "/", omittingEmptySubsequences: true)
            .filter { $0 != "." }
            .map(String.init)
            .joined(separator: "/")
    }

    private static func sanitizeHeaderFilename(_ name: String) -> String {
        name.replacingOccurrences(of: "\"", with: "_")
            .replacingOccurrences(of: "\r", with: "")
            .replacingOccurrences(of: "\n", with: "")
    }

    private static func readSlice(from url: URL, range: CompanionByteRange) -> Data? {
        guard range.start >= 0, range.length >= 0 else { return nil }
        guard let handle = try? FileHandle(forReadingFrom: url) else {
            return nil
        }
        defer { try? handle.close() }
        do {
            try handle.seek(toOffset: UInt64(range.start))
            return try handle.read(upToCount: Int(range.length)) ?? Data()
        } catch {
            return nil
        }
    }

    private static func splitTarget(_ target: String) -> (path: String, queryItems: [String: String]) {
        guard let qIndex = target.firstIndex(of: "?") else {
            let decodedPath = target.removingPercentEncoding ?? target
            return (decodedPath, [:])
        }
        let pathPart = String(target[..<qIndex])
        let queryPart = String(target[target.index(after: qIndex)...])
        let decodedPath = pathPart.removingPercentEncoding ?? pathPart

        var items: [String: String] = [:]
        for pair in queryPart.split(separator: "&", omittingEmptySubsequences: true) {
            let kv = pair.split(separator: "=", maxSplits: 1, omittingEmptySubsequences: false)
            let rawKey = String(kv[0])
            let rawVal = kv.count > 1 ? String(kv[1]) : ""
            let key = rawKey.removingPercentEncoding ?? rawKey
            let val = rawVal.removingPercentEncoding ?? rawVal
            items[key] = val
        }
        return (decodedPath, items)
    }

    private static func decodeChunkedBody(_ data: Data) -> Data? {
        var result = Data()
        var cursor = data.startIndex
        let crlf = Data([0x0D, 0x0A])

        while cursor < data.endIndex {
            guard let lineEnd = data[cursor...].range(of: crlf) else {
                return nil
            }
            let sizeLineData = data[cursor..<lineEnd.lowerBound]
            guard let sizeLine = String(data: sizeLineData, encoding: .utf8) else {
                return nil
            }
            let hexPart = sizeLine.split(separator: ";", maxSplits: 1)[0].trimmingCharacters(in: .whitespaces)
            guard let chunkSize = Int(hexPart, radix: 16), chunkSize >= 0 else {
                return nil
            }
            cursor = lineEnd.upperBound
            if chunkSize == 0 {
                return result
            }
            guard let chunkEnd = data.index(cursor, offsetBy: chunkSize, limitedBy: data.endIndex) else {
                return nil
            }
            result.append(contentsOf: data[cursor..<chunkEnd])
            cursor = chunkEnd
            if let trailing = data.index(cursor, offsetBy: 2, limitedBy: data.endIndex),
               data[cursor..<trailing] == crlf {
                cursor = trailing
            } else {
                return nil
            }
        }
        return result
    }
}
