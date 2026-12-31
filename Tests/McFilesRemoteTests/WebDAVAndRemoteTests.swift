// SPDX-License-Identifier: MIT
import Foundation
import McFilesCore
import McFilesRemote
import Testing

@Suite("WebDAV, SFTP & SMB Remote Tests")
struct WebDAVAndRemoteTests {
    // MARK: - WebDAV PROPFIND XML Parser & Helpers

    @Test("WebDAVClient.parsePropfindXML parses collections, files, dates, and ignores 404 propstats")
    func webDAVPropfindParsing() throws {
        let xml = """
        <?xml version="1.0" encoding="utf-8"?>
        <D:multistatus xmlns:D="DAV:">
          <D:response>
            <D:href>/dav/docs/</D:href>
            <D:propstat>
              <D:prop>
                <D:displayname>docs</D:displayname>
                <D:resourcetype><D:collection/></D:resourcetype>
                <D:getlastmodified>Mon, 21 Oct 2024 14:22:00 GMT</D:getlastmodified>
              </D:prop>
              <D:status>HTTP/1.1 200 OK</D:status>
            </D:propstat>
          </D:response>
          <D:response>
            <D:href>/dav/docs/Reports/</D:href>
            <D:propstat>
              <D:prop>
                <D:displayname>Reports</D:displayname>
                <D:resourcetype><D:collection/></D:resourcetype>
              </D:prop>
              <D:status>HTTP/1.1 200 OK</D:status>
            </D:propstat>
          </D:response>
          <D:response>
            <D:href>/dav/docs/Budget%202026.pdf</D:href>
            <D:propstat>
              <D:prop>
                <D:displayname>Budget 2026.pdf</D:displayname>
                <D:getcontentlength>4096</D:getcontentlength>
                <D:getcontenttype>application/pdf</D:getcontenttype>
                <D:getlastmodified>Tue, 22 Oct 2024 09:15:30 GMT</D:getlastmodified>
                <D:creationdate>2024-10-01T08:00:00Z</D:creationdate>
                <D:resourcetype/>
              </D:prop>
              <D:status>HTTP/1.1 200 OK</D:status>
            </D:propstat>
            <D:propstat>
              <D:prop>
                <D:getcontentlength>999999</D:getcontentlength>
              </D:prop>
              <D:status>HTTP/1.1 404 Not Found</D:status>
            </D:propstat>
          </D:response>
          <D:response>
            <D:href>/dav/docs/.env</D:href>
            <D:propstat>
              <D:prop>
                <D:getcontentlength>128</D:getcontentlength>
                <D:resourcetype/>
              </D:prop>
              <D:status>HTTP/1.1 200 OK</D:status>
            </D:propstat>
          </D:response>
        </D:multistatus>
        """

        let baseURL = try #require(URL(string: "https://cloud.example.com/dav/docs/"))
        let data = Data(xml.utf8)

        let children = try WebDAVClient.parsePropfindXML(data, baseURL: baseURL)
        #expect(children.count == 3)

        let folder = try #require(children.first { $0.name == "Reports" })
        #expect(folder.kind == .directory)
        #expect(folder.sizeBytes == 0)

        let pdf = try #require(children.first { $0.name == "Budget 2026.pdf" })
        #expect(pdf.kind == .file)
        #expect(pdf.sizeBytes == 4_096) // 404 propstat must not overwrite 200 OK value
        #expect(pdf.typeDescription == "application/pdf")
        #expect(pdf.fileExtension == "pdf")
        #expect(pdf.modifiedAt != nil)
        #expect(pdf.createdAt != nil)
        #expect(!pdf.isHidden)

        let hidden = try #require(children.first { $0.name == ".env" })
        #expect(hidden.isHidden)
        #expect(hidden.sizeBytes == 128)

        let withSelf = try WebDAVClient.parsePropfindXML(data, baseURL: baseURL, includeSelf: true)
        #expect(withSelf.count == 4)
        #expect(withSelf.contains { $0.name == "docs" && $0.kind == .directory })
    }

    @Test("WebDAVClient rejects empty or malformed PROPFIND XML")
    func webDAVMalformedXML() throws {
        let baseURL = try #require(URL(string: "https://cloud.example.com/dav/"))
        #expect(throws: RemoteProviderError.self) {
            try WebDAVClient.parsePropfindXML(Data(), baseURL: baseURL)
        }
        #expect(throws: RemoteProviderError.self) {
            try WebDAVClient.parsePropfindXML(Data("<broken><xml".utf8), baseURL: baseURL)
        }
    }

    @Test("WebDAVClient builds RFC 7617 Basic Auth headers and HTTPS warnings")
    func webDAVAuthAndTLSWarnings() throws {
        let header = WebDAVClient.basicAuthHeader(username: "alice", password: "secret")
        #expect(header == "Basic YWxpY2U6c2VjcmV0")

        let insecureURL = try #require(URL(string: "http://nas.example.com/dav"))
        #expect(WebDAVClient.httpsWarning(for: insecureURL) != nil)

        let webdavPlain = try #require(URL(string: "webdav://nas.example.com/dav"))
        #expect(WebDAVClient.httpsWarning(for: webdavPlain) != nil)

        let secureURL = try #require(URL(string: "https://nas.example.com/dav"))
        #expect(WebDAVClient.httpsWarning(for: secureURL) == nil)

        let webdavsURL = try #require(URL(string: "webdavs://nas.example.com/dav"))
        #expect(WebDAVClient.httpsWarning(for: webdavsURL) == nil)

        let loopbackURL = try #require(URL(string: "http://127.0.0.1:8080/dav"))
        #expect(WebDAVClient.httpsWarning(for: loopbackURL) == nil)
    }

    // MARK: - SFTP Output Parser & Argument Builder

    @Test("SFTPClient.parseSFTPLsOutput parses POSIX listings, spaces, symlinks, and permissions")
    func sftpLsParsing() throws {
        let sample = """
        sftp> ls -la "/home/akilesh"
        total 24
        drwxr-xr-x    4 akilesh staff       128 Oct 21 14:22 .
        drwxr-xr-x    8 akilesh staff       256 Oct 20 09:00 ..
        drwxr-xr-x    2 akilesh staff        64 Oct 21 14:20 Projects
        -rw-r--r--    1 akilesh staff      2048 Oct 21 14:22 My Report 2026.pdf
        -rw-------    1 akilesh staff        64 May  3  2023 .secret_key
        lrwxrwxrwx    1 akilesh staff        18 Oct 21 14:22 latest -> My Report 2026.pdf
        """

        let items = SFTPClient.parseSFTPLsOutput(sample, parentPath: "/home/akilesh")
        #expect(items.count == 4)

        let projects = try #require(items.first { $0.name == "Projects" })
        #expect(projects.kind == .directory)
        #expect(projects.posixPermissions == 0o755)
        #expect(projects.modifiedAt != nil)

        let report = try #require(items.first { $0.name == "My Report 2026.pdf" })
        #expect(report.kind == .file)
        #expect(report.sizeBytes == 2_048)
        #expect(report.posixPermissions == 0o644)
        #expect(report.fileExtension == "pdf")
        #expect(!report.isHidden)

        let hidden = try #require(items.first { $0.name == ".secret_key" })
        #expect(hidden.isHidden)
        #expect(hidden.posixPermissions == 0o600)
        #expect(hidden.modifiedAt != nil)

        let link = try #require(items.first { $0.name == "latest" })
        #expect(link.kind == .symlink)
    }

    @Test("SFTPClient.buildSFTPArguments uses BatchMode and never embeds passwords")
    func sftpArgumentBuilderSafety() {
        let config = RemoteConnectionConfig(
            displayName: "Build Server",
            protocolType: .sftp,
            host: "box.example.com",
            port: 2222,
            username: "deploy",
            remotePath: "/srv/data"
        )
        let keyURL = URL(fileURLWithPath: "/Users/dev/.ssh/id_ed25519")
        let args = SFTPClient.buildSFTPArguments(config: config, identityFile: keyURL)

        #expect(args.contains("-b"))
        #expect(args.contains("BatchMode=yes"))
        #expect(args.contains("-P"))
        #expect(args.contains("2222"))
        #expect(args.contains("-i"))
        #expect(args.contains(keyURL.path))
        #expect(args.last == "deploy@box.example.com")
    }

    @Test("SFTPClient.quoteBatchPath rejects control characters and escapes quotes")
    func sftpBatchPathQuoting() throws {
        #expect(try SFTPClient.quoteBatchPath("/srv/My \"Docs\"") == "\"/srv/My \\\"Docs\\\"\"")
        #expect(throws: RemoteProviderError.self) {
            try SFTPClient.quoteBatchPath("/srv/bad\nrm -rf /")
        }
        #expect(throws: RemoteProviderError.self) {
            try SFTPClient.quoteBatchPath("/srv/bad\0name")
        }
    }

    // MARK: - SMBShareMounter URL Safety

    @Test("SMBShareMounter builds safe URLs, omits default port, and encodes spaces")
    func smbURLBuilderValidCases() throws {
        let defaultPortConfig = RemoteConnectionConfig(
            displayName: "NAS",
            protocolType: .smb,
            host: "nas.local",
            port: 445,
            username: "alice",
            remotePath: "/Media Files"
        )
        let url = try SMBShareMounter.buildShareURL(from: defaultPortConfig)
        #expect(url.absoluteString == "smb://alice@nas.local/Media%20Files")

        let customPortConfig = RemoteConnectionConfig(
            displayName: "Custom NAS",
            protocolType: .smb,
            host: "192.168.1.10",
            port: 1445,
            remotePath: "Backups"
        )
        let customURL = try SMBShareMounter.buildShareURL(from: customPortConfig)
        #expect(customURL.absoluteString == "smb://192.168.1.10:1445/Backups")
    }

    @Test("SMBShareMounter rejects non-SMB protocols and unsafe hosts or traversal paths")
    func smbURLBuilderRejectsUnsafeInputs() {
        let sftpConfig = RemoteConnectionConfig(
            displayName: "SSH",
            protocolType: .sftp,
            host: "nas.local"
        )
        #expect(throws: RemoteProviderError.unsupportedProtocol("sftp")) {
            try SMBShareMounter.buildShareURL(from: sftpConfig)
        }

        let unsafeHosts = [
            "",
            "nas.local;id",
            "nas.local/evil",
            "user@nas.local",
            "nas.local\nX-Injected: 1",
            "nas.local?foo=bar"
        ]
        for badHost in unsafeHosts {
            #expect(throws: RemoteProviderError.self) {
                try SMBShareMounter.buildShareURL(host: badHost, sharePath: "/Share")
            }
        }

        #expect(throws: RemoteProviderError.self) {
            try SMBShareMounter.buildShareURL(host: "nas.local", sharePath: "/Share/../../etc")
        }
        #expect(throws: RemoteProviderError.self) {
            try SMBShareMounter.buildShareURL(host: "nas.local", sharePath: "/Share", port: 0)
        }
    }
}
