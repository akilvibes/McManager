// SPDX-License-Identifier: MIT
import Foundation
import McFilesCore

/// Errors thrown by `RecursiveSearchEngine`.
public enum SearchError: LocalizedError, Sendable, Equatable {
    case invalidRegex(pattern: String, message: String)
    case rootNotFound(URL)
    case notADirectory(URL)

    public var errorDescription: String? {
        switch self {
        case .invalidRegex(let pattern, let message):
            return "Invalid regex '\(pattern)': \(message)"
        case .rootNotFound(let url):
            return "Search root does not exist: \(url.path)"
        case .notADirectory(let url):
            return "Search root is not a directory: \(url.path)"
        }
    }
}

/// Async streaming recursive search engine with bounded parallel directory walking,
/// symlink-loop protection, and optional UTF-8 content matching capped at 2 MB per file.
///
/// Reuses `SearchQuery`, `SearchResult`, and `SearchFilter` from `McFilesCore`.
public struct RecursiveSearchEngine: Sendable {
    /// Maximum UTF-8 bytes inspected per file when `SearchQuery.matchContent` is enabled (2 MB).
    public static let defaultMaxContentBytesPerFile = 2 * 1024 * 1024

    public let maxConcurrentWorkers: Int

    public init(maxConcurrentWorkers: Int = 4) {
        self.maxConcurrentWorkers = max(1, maxConcurrentWorkers)
    }

    /// Streams matching entries beneath `rootURL` without requiring Spotlight indexing.
    public func search(
        in rootURL: URL,
        query: SearchQuery,
        maxContentBytesPerFile: Int = RecursiveSearchEngine.defaultMaxContentBytesPerFile,
        maxResults: Int? = nil
    ) -> AsyncThrowingStream<SearchResult, Error> {
        let workerCount = maxConcurrentWorkers
        let contentCap = min(max(0, maxContentBytesPerFile), Self.defaultMaxContentBytesPerFile)
        return AsyncThrowingStream { continuation in
            let task = Task.detached(priority: .userInitiated) {
                do {
                    try await Self.executeSearch(
                        in: rootURL,
                        query: query,
                        contentCap: contentCap,
                        maxResults: maxResults,
                        workerCount: workerCount,
                        yield: { match in continuation.yield(match) }
                    )
                    continuation.finish()
                } catch is CancellationError {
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

    /// Builds strict argument array for `/usr/bin/mdfind` (never invoked via `/bin/sh -c`).
    public static func spotlightArguments(in rootURL: URL, query: SearchQuery) -> [String] {
        var predicates: [String] = []
        if !query.text.isEmpty && !query.useRegex {
            let escaped = escapeSpotlightString(query.text)
            if query.matchContent {
                predicates.append(
                    "(kMDItemFSName == '*\(escaped)*'c || kMDItemTextContent == '*\(escaped)*'c)"
                )
            } else {
                predicates.append("kMDItemFSName == '*\(escaped)*'c")
            }
        }
        if !query.extensions.isEmpty {
            let extClauses = query.extensions.sorted().map { ext in
                "kMDItemFSName == '*.\(escapeSpotlightString(ext))'c"
            }
            predicates.append("(\(extClauses.joined(separator: " || ")))")
        }
        if let minSize = query.minBytes {
            predicates.append("kMDItemFSSize >= \(minSize)")
        }
        if let maxSize = query.maxBytes {
            predicates.append("kMDItemFSSize <= \(maxSize)")
        }
        let combined = predicates.isEmpty ? "kMDItemFSName == '*'" : predicates.joined(separator: " && ")
        return ["-onlyin", rootURL.path, combined]
    }

    #if os(macOS)
    /// Runs a Spotlight `mdfind` query using strict `Process` argument arrays (zero `/bin/sh -c`).
    public func spotlightSearch(
        in rootURL: URL,
        query: SearchQuery,
        maxResults: Int? = nil
    ) async throws -> [URL] {
        let arguments = Self.spotlightArguments(in: rootURL, query: query)
        let output = try await SubprocessRunner.run(
            executable: "/usr/bin/mdfind",
            arguments: arguments
        )
        let lines = output.stdout
            .split(whereSeparator: \.isNewline)
            .map { URL(fileURLWithPath: String($0)) }
        if let maxResults {
            return Array(lines.prefix(maxResults))
        }
        return lines
    }
    #endif

    private static func executeSearch(
        in rootURL: URL,
        query: SearchQuery,
        contentCap: Int,
        maxResults: Int?,
        workerCount: Int,
        yield: @escaping @Sendable (SearchResult) -> Void
    ) async throws {
        let matcher = try QueryMatcher(query: query, contentCap: contentCap)
        let fileManager = FileManager()
        guard let rootNode = LocalFileSystemProvider.fileNodeID(at: rootURL) else {
            throw SearchError.rootNotFound(rootURL)
        }
        var isDir: ObjCBool = false
        guard fileManager.fileExists(atPath: rootURL.path, isDirectory: &isDir), isDir.boolValue else {
            throw SearchError.notADirectory(rootURL)
        }

        let coordinator = SearchCoordinator(
            root: rootURL,
            rootNode: rootNode,
            maxResults: maxResults
        )

        try await withThrowingTaskGroup(of: Void.self) { group in
            for _ in 0..<workerCount {
                group.addTask {
                    try await runWorker(
                        coordinator: coordinator,
                        query: query,
                        matcher: matcher,
                        yield: yield
                    )
                }
            }
            try await group.waitForAll()
        }
    }

    private static func runWorker(
        coordinator: SearchCoordinator,
        query: SearchQuery,
        matcher: QueryMatcher,
        yield: @Sendable (SearchResult) -> Void
    ) async throws {
        let fileManager = FileManager()
        while let (directory, depth) = await coordinator.nextDirectory() {
            try Task.checkCancellation()
            guard let children = try? fileManager.contentsOfDirectory(
                at: directory,
                includingPropertiesForKeys: nil,
                options: []
            ) else {
                continue
            }
            var discoveredDirs: [(URL, Int, FileNodeID)] = []
            for child in children {
                try Task.checkCancellation()
                if await coordinator.isDone {
                    return
                }
                let item = LocalFileSystemProvider.makeFileItem(at: child, fileManager: fileManager)
                if !query.includeHidden && (item.isHidden || item.name.hasPrefix(".")) {
                    continue
                }
                if let match = matcher.evaluate(item: item, depth: depth) {
                    if await coordinator.tryRecordMatch() {
                        yield(match)
                    } else {
                        return
                    }
                }
                let canDescend = query.maxDepth.map { depth < $0 } ?? true
                if item.kind == .directory && canDescend,
                   let node = LocalFileSystemProvider.fileNodeID(at: child) {
                    discoveredDirs.append((child, depth + 1, node))
                }
            }
            if !discoveredDirs.isEmpty {
                await coordinator.enqueue(discoveredDirs)
            }
        }
    }

    private static func escapeSpotlightString(_ value: String) -> String {
        value
            .replacingOccurrences(of: "\\", with: "\\\\")
            .replacingOccurrences(of: "'", with: "\\'")
    }
}

private actor SearchCoordinator {
    private var stack: [(URL, Int)]
    private var visited: Set<FileNodeID>
    private var matchCount = 0
    private let maxResults: Int?

    var isDone: Bool {
        if let maxResults {
            return matchCount >= maxResults
        }
        return false
    }

    init(root: URL, rootNode: FileNodeID, maxResults: Int?) {
        self.stack = [(root, 0)]
        self.visited = [rootNode]
        self.maxResults = maxResults
    }

    func nextDirectory() -> (URL, Int)? {
        guard !isDone else { return nil }
        return stack.popLast()
    }

    func enqueue(_ directories: [(URL, Int, FileNodeID)]) {
        for (url, depth, node) in directories where visited.insert(node).inserted {
            stack.append((url, depth))
        }
    }

    func tryRecordMatch() -> Bool {
        if let maxResults, matchCount >= maxResults {
            return false
        }
        matchCount += 1
        return true
    }
}

private struct CompiledRegex: @unchecked Sendable {
    let regex: NSRegularExpression
}

private struct QueryMatcher: Sendable {
    let query: SearchQuery
    let metadataOnlyQuery: SearchQuery
    let contentCap: Int
    let regex: CompiledRegex?

    init(query: SearchQuery, contentCap: Int) throws {
        self.query = query
        self.metadataOnlyQuery = SearchQuery(
            text: "",
            useRegex: false,
            extensions: query.extensions,
            kind: query.kind,
            minBytes: query.minBytes,
            maxBytes: query.maxBytes,
            modifiedAfter: query.modifiedAfter,
            modifiedBefore: query.modifiedBefore,
            includeHidden: query.includeHidden,
            matchContent: false,
            maxDepth: query.maxDepth
        )
        self.contentCap = contentCap
        let trimmed = query.text.trimmingCharacters(in: .whitespacesAndNewlines)
        if query.useRegex && !trimmed.isEmpty {
            do {
                let compiled = try NSRegularExpression(pattern: trimmed, options: [.caseInsensitive])
                self.regex = CompiledRegex(regex: compiled)
            } catch {
                throw SearchError.invalidRegex(pattern: trimmed, message: error.localizedDescription)
            }
        } else {
            self.regex = nil
        }
    }

    func evaluate(item: FileItem, depth: Int) -> SearchResult? {
        guard SearchFilter.matches(item: item, query: metadataOnlyQuery) else {
            return nil
        }
        let trimmed = query.text.trimmingCharacters(in: .whitespacesAndNewlines)
        if trimmed.isEmpty {
            return SearchResult(item: item, matchedContentSnippet: nil, relativeDepth: depth)
        }
        if SearchFilter.matches(item: item, query: query) {
            return SearchResult(item: item, matchedContentSnippet: nil, relativeDepth: depth)
        }
        if query.matchContent && item.kind == .file {
            if let snippet = searchContents(of: item, needle: trimmed) {
                return SearchResult(item: item, matchedContentSnippet: snippet, relativeDepth: depth)
            }
        }
        return nil
    }

    private func searchContents(of item: FileItem, needle: String) -> String? {
        guard item.sizeBytes > 0, contentCap > 0 else { return nil }
        guard let handle = try? FileHandle(forReadingFrom: item.url) else { return nil }
        defer { try? handle.close() }
        guard let data = try? handle.read(upToCount: contentCap), !data.isEmpty else {
            return nil
        }
        if data.prefix(512).contains(0) {
            return nil
        }
        guard let content = String(data: data, encoding: .utf8) else {
            return nil
        }
        return findSnippet(in: content, needle: needle)
    }

    private func findSnippet(in content: String, needle: String) -> String? {
        if let regex {
            let fullRange = NSRange(content.startIndex..., in: content)
            guard let match = regex.regex.firstMatch(in: content, options: [], range: fullRange),
                  let swiftRange = Range(match.range, in: content) else {
                return nil
            }
            return extractSnippet(in: content, around: swiftRange)
        }
        guard let range = content.range(of: needle, options: [.caseInsensitive, .diacriticInsensitive]) else {
            return nil
        }
        return extractSnippet(in: content, around: range)
    }

    private func extractSnippet(in content: String, around range: Range<String.Index>) -> String {
        let start = content.index(range.lowerBound, offsetBy: -40, limitedBy: content.startIndex) ?? content.startIndex
        let end = content.index(range.upperBound, offsetBy: 40, limitedBy: content.endIndex) ?? content.endIndex
        return content[start..<end]
            .replacingOccurrences(of: "\n", with: " ")
            .replacingOccurrences(of: "\r", with: " ")
            .trimmingCharacters(in: .whitespaces)
    }
}
