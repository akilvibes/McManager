// SPDX-License-Identifier: MIT
import Foundation
import McFilesCore
import McFilesRemote
import Testing

@Suite("McFilesRemote Unit Tests")
struct McFilesRemoteTests {
    // MARK: - Pairing Payload & Security

    @Test("Pairing token generator produces unique 256-bit lowercase hex tokens")
    func pairingTokenGeneration() {
        let tokenA = CompanionSecurity.generatePairingToken()
        let tokenB = CompanionSecurity.generatePairingToken()

        #expect(tokenA.count == 64)
        #expect(tokenB.count == 64)
        #expect(tokenA != tokenB)

        let hexSet = CharacterSet(charactersIn: "0123456789abcdef")
        #expect(tokenA.unicodeScalars.allSatisfy { hexSet.contains($0) })
    }

    @Test("CompanionPairingPayload round-trips JSON and URL encodings")
    func pairingPayloadRoundTrip() throws {
        let token = CompanionSecurity.generatePairingToken()
        let payload = CompanionPairingPayload(
            host: "akilesh-mac.local",
            port: 8765,
            token: token,
            deviceName: "Akilesh's MacBook Pro",
            version: CompanionProtocol.protocolVersion
        )

        // JSON round-trip
        let json = try payload.encodeJSON()
        let decodedJSON = try CompanionPairingPayload.decodeJSON(json)
        #expect(decodedJSON == payload)

        // HTTP QR URL round-trip (token kept inside fragment `#token=...`)
        let qrURL = try #require(payload.pairingURL())
        #expect(qrURL.query == nil)
        #expect(qrURL.fragment?.contains("token=\(token)") == true)
        let decodedQR = try CompanionPairingPayload.decodeURL(qrURL)
        #expect(decodedQR == payload)

        // Native deep-link URL round-trip
        let deepLink = try #require(payload.deepLinkURL())
        let decodedDeepLink = try CompanionPairingPayload.decodeURL(deepLink)
        #expect(decodedDeepLink == payload)

        // Reject missing token
        let badURL = try #require(URL(string: "http://mac.local:8765/"))
        #expect(throws: CompanionPairingError.missingToken) {
            try CompanionPairingPayload.decodeURL(badURL)
        }
    }

    @Test("Constant-time token comparison handles equal, mismatched, and differing lengths")
    func constantTimeTokenComparison() {
        let token = "0123456789abcdef0123456789abcdef"
        #expect(CompanionSecurity.constantTimeEquals(token, token))
        #expect(!CompanionSecurity.constantTimeEquals(token, "0123456789abcdef0123456789abcdee"))
        #expect(!CompanionSecurity.constantTimeEquals(token, "0123456789abcdef"))
        #expect(CompanionSecurity.constantTimeEquals("", ""))
        #expect(!CompanionSecurity.verifyToken("", expected: ""))
        #expect(!CompanionSecurity.verifyToken(nil, expected: token))
        #expect(CompanionSecurity.verifyToken(token, expected: token))
    }

    // MARK: - CompanionPathJail

    @Test("CompanionPathJail permits safe relative paths and rejects traversal attacks")
    func pathJailTraversalProtection() throws {
        let fm = FileManager.default
        let base = fm.temporaryDirectory.appendingPathComponent("mcfiles-jail-\(UUID().uuidString)", isDirectory: true)
        let root = base.appendingPathComponent("shared", isDirectory: true)
        try fm.createDirectory(at: root, withIntermediateDirectories: true)
        defer { try? fm.removeItem(at: base) }

        let canonicalRoot = root.standardizedFileURL.resolvingSymlinksInPath().path

        // Valid paths
        let resolvedRoot = try CompanionPathJail.resolve(relativePath: "", within: root)
        #expect(resolvedRoot.path == canonicalRoot)

        let resolvedDot = try CompanionPathJail.resolve(relativePath: ".", within: root)
        #expect(resolvedDot.path == canonicalRoot)

        let resolvedNested = try CompanionPathJail.resolve(relativePath: "Docs/2026/a..b.txt", within: root)
        #expect(resolvedNested.path == "\(canonicalRoot)/Docs/2026/a..b.txt")

        // Blocked traversal vectors
        let traversalCases = [
            "../secret.txt",
            "Docs/../../secret.txt",
            "Docs/..",
            "%2e%2e/secret.txt",
            "%2E%2E%2Fsecret.txt",
            "%252e%252e/secret.txt",
            "Docs/%252e%252e/%252e%252e/etc/passwd",
            "..\\secret.txt"
        ]
        for vector in traversalCases {
            #expect(throws: CompanionPathJailError.traversalDetected) {
                try CompanionPathJail.resolve(relativePath: vector, within: root)
            }
        }

        // Blocked absolute paths
        #expect(throws: CompanionPathJailError.absolutePathNotAllowed) {
            try CompanionPathJail.resolve(relativePath: "/etc/passwd", within: root)
        }
        #expect(throws: CompanionPathJailError.absolutePathNotAllowed) {
            try CompanionPathJail.resolve(relativePath: "%2fetc%2fpasswd", within: root)
        }

        // Blocked null bytes
        #expect(throws: CompanionPathJailError.nullByteDetected) {
            try CompanionPathJail.resolve(relativePath: "photo.jpg\0.txt", within: root)
        }
        #expect(throws: CompanionPathJailError.nullByteDetected) {
            try CompanionPathJail.resolve(relativePath: "photo.jpg%00.txt", within: root)
        }
    }

    @Test("CompanionPathJail blocks symlink escapes including dangling symlinks")
    func pathJailSymlinkEscapeProtection() throws {
        let fm = FileManager.default
        let base = fm.temporaryDirectory.appendingPathComponent("mcfiles-symlink-\(UUID().uuidString)", isDirectory: true)
        let root = base.appendingPathComponent("shared", isDirectory: true)
        let outsideDir = base.appendingPathComponent("outside", isDirectory: true)
        try fm.createDirectory(at: root, withIntermediateDirectories: true)
        try fm.createDirectory(at: outsideDir, withIntermediateDirectories: true)
        defer { try? fm.removeItem(at: base) }

        let outsideSecret = outsideDir.appendingPathComponent("secret.txt")
        try Data("top-secret".utf8).write(to: outsideSecret)

        let insideFile = root.appendingPathComponent("notes.txt")
        try Data("safe".utf8).write(to: insideFile)

        // Symlink pointing outside jail
        let escapeFileLink = root.appendingPathComponent("escape.txt")
        try fm.createSymbolicLink(atPath: escapeFileLink.path, withDestinationPath: outsideSecret.path)
        #expect(throws: CompanionPathJailError.symlinkEscape) {
            try CompanionPathJail.resolve(relativePath: "escape.txt", within: root)
        }

        // Symlink directory pointing outside jail (uploading a brand-new child inside it)
        let escapeDirLink = root.appendingPathComponent("escape_dir")
        try fm.createSymbolicLink(atPath: escapeDirLink.path, withDestinationPath: outsideDir.path)
        #expect(throws: CompanionPathJailError.symlinkEscape) {
            try CompanionPathJail.resolve(relativePath: "escape_dir/new-file.txt", within: root)
        }

        // Dangling symlink pointing outside jail
        let danglingLink = root.appendingPathComponent("dangling_out")
        try fm.createSymbolicLink(
            atPath: danglingLink.path,
            withDestinationPath: outsideDir.appendingPathComponent("missing-dir").path
        )
        #expect(throws: CompanionPathJailError.symlinkEscape) {
            try CompanionPathJail.resolve(relativePath: "dangling_out", within: root)
        }
        #expect(throws: CompanionPathJailError.symlinkEscape) {
            try CompanionPathJail.resolve(relativePath: "dangling_out/upload.bin", within: root)
        }

        // Safe internal symlink stays permitted
        let safeLink = root.appendingPathComponent("notes_link.txt")
        try fm.createSymbolicLink(atPath: safeLink.path, withDestinationPath: insideFile.path)
        let resolvedSafe = try CompanionPathJail.resolve(relativePath: "notes_link.txt", within: root)
        #expect(resolvedSafe.path == insideFile.standardizedFileURL.resolvingSymlinksInPath().path)
    }

    // MARK: - HTTP Protocol & Byte-Range Streaming

    @Test("CompanionHTTPProtocol parses HTTP/1.1 requests and headers")
    func httpRequestParsing() throws {
        let raw = "POST /api/mkdir?volume=ntfs1&path=My%20Docs HTTP/1.1\r\n" +
            "Host: mac.local:8765\r\n" +
            "Authorization: Bearer abc123\r\n" +
            "Content-Type: application/json\r\n" +
            "Content-Length: 14\r\n" +
            "\r\n" +
            "{\"name\":\"New\"}"
        let data = Data(raw.utf8)

        #expect(CompanionHTTPProtocol.isRequestComplete(data))
        #expect(!CompanionHTTPProtocol.isRequestComplete(Data(raw.dropLast(3).utf8)))

        let req = try #require(CompanionHTTPProtocol.parseRequest(data))
        #expect(req.method == "POST")
        #expect(req.path == "/api/mkdir")
        #expect(req.queryItems["volume"] == "ntfs1")
        #expect(req.queryItems["path"] == "My Docs")
        #expect(req.bearerToken == "abc123")
        #expect(req.authToken == "abc123")
        #expect(String(data: req.body, encoding: .utf8) == "{\"name\":\"New\"}")
    }

    @Test("CompanionHTTPProtocol parses RFC 9110 Range headers accurately")
    func byteRangeHeaderParsing() {
        #expect(
            CompanionHTTPProtocol.parseRangeHeader("bytes=0-99", totalSize: 1_000) ==
                .satisfied(CompanionByteRange(start: 0, end: 99))
        )
        #expect(
            CompanionHTTPProtocol.parseRangeHeader("bytes=500-", totalSize: 1_000) ==
                .satisfied(CompanionByteRange(start: 500, end: 999))
        )
        #expect(
            CompanionHTTPProtocol.parseRangeHeader("bytes=-128", totalSize: 1_000) ==
                .satisfied(CompanionByteRange(start: 872, end: 999))
        )
        #expect(
            CompanionHTTPProtocol.parseRangeHeader("bytes=900-5000", totalSize: 1_000) ==
                .satisfied(CompanionByteRange(start: 900, end: 999))
        )
        #expect(CompanionHTTPProtocol.parseRangeHeader("bytes=1000-1005", totalSize: 1_000) == .unsatisfiable)
        #expect(CompanionHTTPProtocol.parseRangeHeader("bytes=0-10", totalSize: 0) == .unsatisfiable)
        #expect(CompanionHTTPProtocol.parseRangeHeader("items=0-10", totalSize: 1_000) == .invalid)
        #expect(CompanionHTTPProtocol.parseRangeHeader("bytes=0-5, 10-15", totalSize: 1_000) == .invalid)
        #expect(CompanionHTTPProtocol.parseRangeHeader("bytes=50-20", totalSize: 1_000) == .invalid)
        #expect(CompanionHTTPProtocol.parseRangeHeader("bytes=-0", totalSize: 1_000) == .invalid)
    }

    @Test("CompanionHTTPProtocol resolves MIME types cleanly")
    func mimeTypeResolution() {
        #expect(CompanionHTTPProtocol.mimeType(forPath: "clip.mp4") == "video/mp4")
        #expect(CompanionHTTPProtocol.mimeType(forPath: "movie.MOV") == "video/quicktime")
        #expect(CompanionHTTPProtocol.mimeType(forPath: "scan.pdf") == "application/pdf")
        #expect(CompanionHTTPProtocol.mimeType(forPath: "photo.png") == "image/png")
        #expect(CompanionHTTPProtocol.mimeType(forPath: "icon.svg") == "image/svg+xml")
        #expect(CompanionHTTPProtocol.mimeType(forPath: "manifest.webmanifest") == "application/manifest+json; charset=utf-8")
        #expect(CompanionHTTPProtocol.mimeType(forPath: "notes.txt") == "text/plain; charset=utf-8")
        #expect(CompanionHTTPProtocol.mimeType(forPath: "blob.unknownext") == "application/octet-stream")
    }

    @Test("CompanionHTTPProtocol serves PWA, enforces auth, streams 206, and completes CRUD")
    func httpEndToEndRouter() throws {
        let fm = FileManager.default
        let root = fm.temporaryDirectory.appendingPathComponent("mcfiles-http-\(UUID().uuidString)", isDirectory: true)
        try fm.createDirectory(at: root, withIntermediateDirectories: true)
        defer { try? fm.removeItem(at: root) }

        try fm.createDirectory(at: root.appendingPathComponent("ZFolder"), withIntermediateDirectories: true)
        try Data("0123456789ABCDEF".utf8).write(to: root.appendingPathComponent("video.mp4"))
        try Data("secret".utf8).write(to: root.appendingPathComponent(".hidden"))

        let token = CompanionSecurity.generatePairingToken()
        let rwRoot = CompanionSharedRoot(
            id: "wd-ntfs",
            name: "WD NTFS",
            url: root,
            filesystemType: .ntfs,
            isReadOnly: false,
            totalBytes: 1_000_000,
            freeBytes: 500_000
        )
        let roRoot = CompanionSharedRoot(
            id: "ro-disk",
            name: "ReadOnly Drive",
            url: root,
            filesystemType: .ntfs,
            isReadOnly: true
        )
        let context = CompanionRequestContext(pairingToken: token, roots: [rwRoot, roRoot], hostName: "Test Mac")

        // Public PWA shell & manifest
        let indexRes = CompanionHTTPProtocol.handle(
            request: CompanionHTTPRequest(method: "GET", rawTarget: "/", path: "/"),
            context: context
        )
        #expect(indexRes.statusCode == 200)
        #expect(indexRes.header("Content-Type")?.contains("text/html") == true)

        let manifestRes = CompanionHTTPProtocol.handle(
            request: CompanionHTTPRequest(method: "GET", rawTarget: "/manifest.webmanifest", path: "/manifest.webmanifest"),
            context: context
        )
        #expect(manifestRes.statusCode == 200)

        // Auth enforcement
        let unauthRes = CompanionHTTPProtocol.handle(
            request: CompanionHTTPRequest(method: "GET", rawTarget: "/api/volumes", path: "/api/volumes"),
            context: context
        )
        #expect(unauthRes.statusCode == 401)

        let badTokenRes = CompanionHTTPProtocol.handle(
            request: CompanionHTTPRequest(
                method: "GET",
                rawTarget: "/api/volumes",
                path: "/api/volumes",
                headers: ["Authorization": "Bearer wrong"]
            ),
            context: context
        )
        #expect(badTokenRes.statusCode == 401)

        // Cookie auth + folder-first listing
        let listRes = CompanionHTTPProtocol.handle(
            request: CompanionHTTPRequest(
                method: "GET",
                rawTarget: "/api/list?volume=wd-ntfs&path=",
                path: "/api/list",
                queryItems: ["volume": "wd-ntfs", "path": ""],
                headers: ["Cookie": "\(CompanionHTTPProtocol.authCookieName)=\(token)"]
            ),
            context: context
        )
        #expect(listRes.statusCode == 200)
        let listJSON = try JSONSerialization.jsonObject(with: listRes.body) as? [String: Any]
        let entries = listJSON?["entries"] as? [[String: Any]]
        #expect(entries?.count == 2) // Dotfile excluded by default
        #expect(entries?.first?["name"] as? String == "ZFolder") // Folder sorted before video.mp4

        // 206 Partial Content byte-range streaming
        let rangeRes = CompanionHTTPProtocol.handle(
            request: CompanionHTTPRequest(
                method: "GET",
                rawTarget: "/api/download?volume=wd-ntfs&path=video.mp4&inline=1",
                path: "/api/download",
                queryItems: ["volume": "wd-ntfs", "path": "video.mp4", "inline": "1"],
                headers: [
                    "Authorization": "Bearer \(token)",
                    "Range": "bytes=2-5"
                ]
            ),
            context: context
        )
        #expect(rangeRes.statusCode == 206)
        #expect(rangeRes.header("Content-Range") == "bytes 2-5/16")
        #expect(rangeRes.header("Accept-Ranges") == "bytes")
        #expect(String(data: rangeRes.body, encoding: .utf8) == "2345")

        // 416 Range Not Satisfiable
        let badRangeRes = CompanionHTTPProtocol.handle(
            request: CompanionHTTPRequest(
                method: "GET",
                rawTarget: "/api/download?volume=wd-ntfs&path=video.mp4",
                path: "/api/download",
                queryItems: ["volume": "wd-ntfs", "path": "video.mp4"],
                headers: [
                    "Authorization": "Bearer \(token)",
                    "Range": "bytes=100-200"
                ]
            ),
            context: context
        )
        #expect(badRangeRes.statusCode == 416)

        // 403 traversal block
        let travRes = CompanionHTTPProtocol.handle(
            request: CompanionHTTPRequest(
                method: "GET",
                rawTarget: "/api/download?volume=wd-ntfs&path=../secret",
                path: "/api/download",
                queryItems: ["volume": "wd-ntfs", "path": "../secret"],
                headers: ["Authorization": "Bearer \(token)"]
            ),
            context: context
        )
        #expect(travRes.statusCode == 403)

        // Read-only enforcement
        let roUpload = CompanionHTTPProtocol.handle(
            request: CompanionHTTPRequest(
                method: "POST",
                rawTarget: "/api/upload?volume=ro-disk&path=&name=blocked.txt",
                path: "/api/upload",
                queryItems: ["volume": "ro-disk", "path": "", "name": "blocked.txt"],
                headers: ["Authorization": "Bearer \(token)"],
                body: Data("nope".utf8)
            ),
            context: context
        )
        #expect(roUpload.statusCode == 403)

        // Upload -> Rename -> Delete lifecycle
        let uploadRes = CompanionHTTPProtocol.handle(
            request: CompanionHTTPRequest(
                method: "POST",
                rawTarget: "/api/upload?volume=wd-ntfs&path=&name=hello.txt",
                path: "/api/upload",
                queryItems: ["volume": "wd-ntfs", "path": "", "name": "hello.txt"],
                headers: ["Authorization": "Bearer \(token)"],
                body: Data("hi mac".utf8)
            ),
            context: context
        )
        #expect(uploadRes.statusCode == 201)

        let renameRes = CompanionHTTPProtocol.handle(
            request: CompanionHTTPRequest(
                method: "POST",
                rawTarget: "/api/rename",
                path: "/api/rename",
                headers: ["Authorization": "Bearer \(token)"],
                body: Data(#"{"volume":"wd-ntfs","path":"hello.txt","newName":"greet.txt"}"#.utf8)
            ),
            context: context
        )
        #expect(renameRes.statusCode == 200)
        #expect(fm.fileExists(atPath: root.appendingPathComponent("greet.txt").path))

        let deleteRes = CompanionHTTPProtocol.handle(
            request: CompanionHTTPRequest(
                method: "DELETE",
                rawTarget: "/api/delete?volume=wd-ntfs&path=greet.txt",
                path: "/api/delete",
                queryItems: ["volume": "wd-ntfs", "path": "greet.txt"],
                headers: ["Authorization": "Bearer \(token)"]
            ),
            context: context
        )
        #expect(deleteRes.statusCode == 200)
        #expect(!fm.fileExists(atPath: root.appendingPathComponent("greet.txt").path))

        // Absolute path rejected on upload
        let absUpload = CompanionHTTPProtocol.handle(
            request: CompanionHTTPRequest(
                method: "POST",
                rawTarget: "/api/upload?volume=wd-ntfs&path=/etc&name=evil.txt",
                path: "/api/upload",
                queryItems: ["volume": "wd-ntfs", "path": "/etc", "name": "evil.txt"],
                headers: ["Authorization": "Bearer \(token)"],
                body: Data("x".utf8)
            ),
            context: context
        )
        #expect(absUpload.statusCode == 403)
    }

    // MARK: - PWA Asset Sanity Checks

    @Test("Embedded Local Web Explorer PWA is valid, self-contained, and CDN-free")
    func pwaAssetSanityChecks() throws {
        let html = LocalWebPWAAssets.indexHTML
        #expect(html.contains("<!DOCTYPE html>"))
        #expect(html.contains("viewport-fit=cover"))
        #expect(html.contains("/manifest.webmanifest"))
        #expect(html.contains("/api/volumes"))
        #expect(html.contains("/api/list"))
        #expect(html.contains("/api/download"))
        #expect(html.contains("/api/upload"))
        #expect(html.contains("sessionStorage"))
        #expect(html.contains("mcfiles_token"))

        // Zero external scripts, stylesheets, or fonts
        #expect(!html.contains("https://"))
        let httpMatches = html.components(separatedBy: "http://").count - 1
        #expect(httpMatches == 1) // Only the SVG xmlns identifier
        #expect(html.contains("http://www.w3.org/2000/svg"))

        let manifestData = Data(LocalWebPWAAssets.manifestJSON.utf8)
        let manifest = try JSONSerialization.jsonObject(with: manifestData) as? [String: Any]
        #expect(manifest?["display"] as? String == "standalone")
        #expect(manifest?["short_name"] as? String == "McFiles")
        #expect((manifest?["icons"] as? [[String: Any]])?.isEmpty == false)
    }

    // MARK: - RemoteConnectionConfig

    @Test("RemoteConnectionConfig formats, parses, omits default ports, and strips passwords")
    func remoteConnectionURLFormattingAndParsing() throws {
        let smb = RemoteConnectionConfig(
            displayName: "Home NAS",
            protocolType: .smb,
            host: "nas.local",
            username: "akilesh",
            remotePath: "/Media"
        )
        #expect(smb.effectivePort == 445)
        #expect(smb.formattedURL()?.absoluteString == "smb://akilesh@nas.local/Media")
        #expect(smb.keychainAccountKey == "smb://akilesh@nas.local:445/Media")

        let sftpCustom = RemoteConnectionConfig(
            displayName: "Linux Box",
            protocolType: .sftp,
            host: "::1",
            port: 2222,
            username: "dev",
            remotePath: "projects"
        )
        #expect(sftpCustom.effectivePort == 2222)
        #expect(sftpCustom.formattedURL()?.absoluteString == "sftp://dev@[::1]:2222/projects")

        let webdavTLS = RemoteConnectionConfig(
            displayName: "Nextcloud",
            protocolType: .webdav,
            host: "cloud.example.com",
            remotePath: "/remote.php/dav",
            useTLS: true
        )
        #expect(webdavTLS.effectivePort == 443)
        #expect(webdavTLS.formattedURL()?.absoluteString == "webdavs://cloud.example.com/remote.php/dav")

        let ftps = RemoteConnectionConfig(
            displayName: "Archive FTP",
            protocolType: .ftp,
            host: "ftp.example.com",
            useTLS: true
        )
        #expect(ftps.effectivePort == 990)
        #expect(ftps.formattedURL()?.absoluteString == "ftps://ftp.example.com/")

        // Password in URL is discarded on parse and never formatted back
        let parsedURL = try #require(URL(string: "smb://alice:supersecret@nas.local:445/Backup"))
        let parsed = try RemoteConnectionConfig.parse(url: parsedURL, displayName: "Backup")
        #expect(parsed.protocolType == .smb)
        #expect(parsed.host == "nas.local")
        #expect(parsed.username == "alice")
        #expect(parsed.remotePath == "/Backup")
        #expect(parsed.formattedURL()?.absoluteString.contains("supersecret") == false)
        #expect(parsed.keychainAccountKey.contains("supersecret") == false)

        // Unsupported scheme rejected
        let gopherURL = try #require(URL(string: "gopher://old.example.com/"))
        #expect(throws: RemoteProviderError.unsupportedProtocol("gopher")) {
            try RemoteConnectionConfig.parse(url: gopherURL)
        }
    }

    @Test("LocalWebPWAAssets includes accessibility labels, ARIA tabs, and safe JSON error handling")
    func pwaAccessibilityAndErrorHandling() {
        let html = LocalWebPWAAssets.indexHTML
        #expect(html.contains("McManager Web Explorer"))
        #expect(html.contains("aria-label=\"Mac pairing token\""))
        #expect(html.contains("aria-label=\"Filter this folder\""))
        #expect(html.contains("role=\"tab\""))
        #expect(html.contains("aria-selected"))
        #expect(html.contains("aria-label\", \"Download \""))
        #expect(html.contains("aria-label\", \"Rename \""))
        #expect(html.contains("aria-label\", \"Delete \""))
        #expect(html.contains("parseJSONResponse"))
    }
}
