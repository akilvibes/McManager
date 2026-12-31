// SPDX-License-Identifier: MIT
import Foundation
import McFilesCore
import Testing

@Suite("McFilesCore Unit Tests")
struct McFilesCoreTests {
    @Test("Folders sort before files with natural numeric ordering")
    func foldersFirstNaturalSort() {
        let items = [
            FileItem(url: URL(fileURLWithPath: "/tmp/file10.txt"), kind: .file),
            FileItem(url: URL(fileURLWithPath: "/tmp/file2.txt"), kind: .file),
            FileItem(url: URL(fileURLWithPath: "/tmp/Zebra"), kind: .directory),
            FileItem(url: URL(fileURLWithPath: "/tmp/Alpha"), kind: .directory)
        ]

        let descriptor = FileSortDescriptor(field: .name, direction: .ascending, foldersFirst: true)
        let sorted = FileSorter.sort(items, using: descriptor)
        #expect(sorted.map(\.name) == ["Alpha", "Zebra", "file2.txt", "file10.txt"])
    }

    @Test("WindowsFilenameSanitizer flags illegal chars, trailing dots, and reserved names")
    func sanitizerChecks() {
        #expect(!WindowsFilenameSanitizer.issues(for: "report:2026?.pdf").isEmpty)
        #expect(!WindowsFilenameSanitizer.issues(for: "CON.txt").isEmpty)
        #expect(!WindowsFilenameSanitizer.issues(for: "notes.").isEmpty)
        #expect(WindowsFilenameSanitizer.sanitize("report:2026?.pdf") == "report_2026_.pdf")
        #expect(WindowsFilenameSanitizer.sanitize("CON.txt") == "CON_file.txt")
        #expect(WindowsFilenameSanitizer.sanitize("notes.") == "notes")
        #expect(WindowsFilenameSanitizer.isMacMetadataFile(named: "._photo.jpg"))
        #expect(WindowsFilenameSanitizer.isMacMetadataFile(named: ".DS_Store"))
        #expect(!WindowsFilenameSanitizer.isMacMetadataFile(named: "photo.jpg"))
    }

    @Test("PathTokenizer expands ~ and builds breadcrumbs")
    func pathTokenizer() {
        let home = URL(fileURLWithPath: "/Users/demo")
        let expanded = PathTokenizer.expandUserPath("~/Documents/Work", homeDirectory: home)
        #expect(expanded.path == "/Users/demo/Documents/Work")

        let crumbs = PathTokenizer.breadcrumbs(for: URL(fileURLWithPath: "/Volumes/SSD/Projects"))
        #expect(crumbs.map(\.title) == ["This Mac", "Volumes", "SSD", "Projects"])
    }

    @Test("Preferences models default values and Codable round-trip")
    func preferencesModels() throws {
        let defaults = AppPreferences()
        #expect(defaults.keybindingPreset == .macNative)
        #expect(defaults.foldersFirst)
        #expect(!defaults.showHiddenFiles)
        #expect(defaults.skipMacMetadataOnWindowsDrives)
        #expect(defaults.defaultViewMode == .details)
        #expect(defaults.restoreSessionOnLaunch)
        #expect(defaults.confirmPermanentDelete)
        #expect(defaults.preferredTerminal == .terminal)
        #expect(TerminalApp.allCases.count == 5)

        let custom = AppPreferences(
            keybindingPreset: .windowsExplorer,
            foldersFirst: false,
            showHiddenFiles: true,
            skipMacMetadataOnWindowsDrives: false,
            defaultViewMode: .grid,
            restoreSessionOnLaunch: false,
            confirmPermanentDelete: false,
            preferredTerminal: .ghostty
        )
        let data = try JSONEncoder().encode(custom)
        let decoded = try JSONDecoder().decode(AppPreferences.self, from: data)
        #expect(decoded == custom)

        let bookmark = SidebarBookmark(
            label: "Projects",
            url: URL(fileURLWithPath: "/Users/demo/Projects"),
            iconName: "folder.fill",
            order: 2
        )
        let decodedBookmark = try JSONDecoder().decode(
            SidebarBookmark.self,
            from: JSONEncoder().encode(bookmark)
        )
        #expect(decodedBookmark == bookmark)

        let tab = TabSnapshot(
            url: URL(fileURLWithPath: "/Volumes/Work"),
            viewMode: .list,
            sortDescriptor: FileSortDescriptor(field: .sizeBytes, direction: .descending),
            filterText: "pdf"
        )
        let workspace = WorkspaceSnapshot(name: "Video Edit", tabs: [tab], isDualPane: true)
        let decodedWorkspace = try JSONDecoder().decode(
            WorkspaceSnapshot.self,
            from: JSONEncoder().encode(workspace)
        )
        #expect(decodedWorkspace == workspace)
    }

    @Test("SearchFilter matches text, regex, extensions, kind, size, dates, and hidden flag")
    func searchFilterMatching() {
        let baseDate = Date(timeIntervalSince1970: 1_760_000_000)
        let earlier = baseDate.addingTimeInterval(-3_600)
        let later = baseDate.addingTimeInterval(3_600)

        let pdf = FileItem(
            url: URL(fileURLWithPath: "/tmp/Café_Report_2026.PDF"),
            kind: .file,
            sizeBytes: 2_048,
            modifiedAt: baseDate
        )
        let hidden = FileItem(
            url: URL(fileURLWithPath: "/tmp/.secret.txt"),
            kind: .file,
            sizeBytes: 128,
            modifiedAt: baseDate,
            isHidden: true
        )
        let folder = FileItem(
            url: URL(fileURLWithPath: "/tmp/Reports"),
            kind: .directory,
            sizeBytes: 0,
            modifiedAt: nil
        )

        #expect(SearchFilter.matches(item: pdf, query: SearchQuery(text: "cafe")))
        #expect(SearchFilter.matches(item: pdf, query: SearchQuery(extensions: [".PDF"])))
        #expect(!SearchFilter.matches(item: pdf, query: SearchQuery(extensions: ["png"])))
        #expect(SearchFilter.matches(item: pdf, query: SearchQuery(text: "report_\\d{4}", useRegex: true)))
        #expect(!SearchFilter.matches(item: pdf, query: SearchQuery(text: "[invalid(", useRegex: true)))
        #expect(!SearchFilter.isValidRegex("[invalid("))
        #expect(SearchFilter.isValidRegex("^report_\\d+$"))

        #expect(!SearchFilter.matches(item: hidden, query: SearchQuery(text: "secret", includeHidden: false)))
        #expect(SearchFilter.matches(item: hidden, query: SearchQuery(text: "secret", includeHidden: true)))

        #expect(SearchFilter.matches(item: folder, query: SearchQuery(kind: .directory)))
        #expect(!SearchFilter.matches(item: pdf, query: SearchQuery(kind: .directory)))

        #expect(SearchFilter.matches(item: pdf, query: SearchQuery(minBytes: 1_000, maxBytes: 4_000)))
        #expect(!SearchFilter.matches(item: pdf, query: SearchQuery(minBytes: 4_000, maxBytes: 1_000)))

        let dateQuery = SearchQuery(modifiedAfter: earlier, modifiedBefore: later)
        #expect(SearchFilter.matches(item: pdf, query: dateQuery))
        #expect(!SearchFilter.matches(item: folder, query: dateQuery))

        let result = SearchResult(item: pdf, matchedContentSnippet: "Q4 summary", relativeDepth: 2)
        #expect(result.id == pdf.id)
        #expect(result.relativeDepth == 2)
    }

    @Test("BatchRenameEngine applies find/replace, regex, prefix, suffix, numbering, and extension override")
    func batchRenameTransforms() {
        let urls = [
            URL(fileURLWithPath: "/tmp/IMG_10.jpg"),
            URL(fileURLWithPath: "/tmp/IMG_20.jpg"),
            URL(fileURLWithPath: "/tmp/.gitignore")
        ]

        let rule = BatchRenameRule(
            findText: "^IMG_(\\d+)$",
            replaceText: "Trip_$1",
            useRegex: true,
            prefix: "2026_",
            suffix: "_raw",
            numbering: NumberingSequence(start: 1, step: 2, zeroPadding: 3, separator: "-", position: .suffix),
            extensionOverride: ".jpeg"
        )
        let preview = BatchRenameEngine.preview(urls: urls, rule: rule)
        #expect(preview.map(\.newName) == [
            "2026_Trip_10_raw-001.jpeg",
            "2026_Trip_20_raw-003.jpeg",
            "2026_.gitignore_raw-005.jpeg"
        ])
        #expect(preview.allSatisfy { !$0.hasCollision && $0.windowsIssues.isEmpty })
        #expect(preview.allSatisfy(\.isChanged))
    }

    @Test("BatchRenameEngine handles prefix numbering, negative step, invalid regex, and empty override")
    func batchRenameEdgeCases() {
        let urls = [
            URL(fileURLWithPath: "/tmp/alpha.txt"),
            URL(fileURLWithPath: "/tmp/beta.txt")
        ]
        let rule = BatchRenameRule(
            findText: "(unclosed",
            replaceText: "X",
            useRegex: true,
            numbering: NumberingSequence(start: 5, step: -10, zeroPadding: 3, separator: "_", position: .prefix),
            extensionOverride: "   "
        )
        let preview = BatchRenameEngine.preview(urls: urls, rule: rule)
        #expect(preview.map(\.newName) == ["005_alpha.txt", "-005_beta.txt"])
        #expect(BatchRenameEngine.preview(urls: [], rule: rule).isEmpty)
    }

    @Test("BatchRenameEngine applies all case transforms cleanly")
    func batchRenameCaseTransforms() {
        let urls = [URL(fileURLWithPath: "/tmp/XMLHttpRequest v2.md")]
        let cases: [(RenameCaseTransform, String)] = [
            (.none, "XMLHttpRequest v2.md"),
            (.lowercase, "xmlhttprequest v2.md"),
            (.uppercase, "XMLHTTPREQUEST V2.md"),
            (.titleCase, "Xmlhttprequest V2.md"),
            (.kebab, "xml-http-request-v2.md"),
            (.snake, "xml_http_request_v2.md")
        ]

        for (transform, expected) in cases {
            let preview = BatchRenameEngine.preview(urls: urls, rule: BatchRenameRule(caseTransform: transform))
            #expect(preview.first?.newName == expected)
        }
    }

    @Test("BatchRenameEngine detects collisions and Windows issues safely")
    func batchRenameCollisionsAndWindowsIssues() {
        let duplicateURLs = [
            URL(fileURLWithPath: "/dir/Photo.jpg"),
            URL(fileURLWithPath: "/dir/Other.jpg")
        ]
        let dupPreview = BatchRenameEngine.preview(
            urls: duplicateURLs,
            rule: BatchRenameRule(findText: "Other", replaceText: "photo")
        )
        #expect(dupPreview.allSatisfy(\.hasCollision))

        // Different directories do not collide.
        let crossDirURLs = [
            URL(fileURLWithPath: "/dir1/a.txt"),
            URL(fileURLWithPath: "/dir2/b.txt")
        ]
        let crossDirSame = BatchRenameEngine.preview(
            urls: crossDirURLs,
            rule: BatchRenameRule(findText: "[ab]", replaceText: "same", useRegex: true)
        )
        #expect(crossDirSame.allSatisfy { !$0.hasCollision })

        // Swap rename against existingNames is allowed; colliding with untouched sibling is flagged.
        let swapURLs = [
            URL(fileURLWithPath: "/dir/a.txt"),
            URL(fileURLWithPath: "/dir/b.txt")
        ]
        let swapPreview = BatchRenameEngine.preview(
            urls: swapURLs,
            rule: BatchRenameRule(findText: "a", replaceText: "TEMP"),
            existingNames: ["a.txt", "b.txt", "temp.txt"]
        )
        #expect(swapPreview[0].hasCollision)
        #expect(!swapPreview[1].hasCollision)

        let swapExact = BatchRenameEngine.preview(
            urls: swapURLs,
            rule: BatchRenameRule(findText: "a", replaceText: "b"),
            existingNames: ["a.txt", "b.txt"]
        )
        #expect(swapExact.allSatisfy(\.hasCollision))

        // Windows reserved names and illegal characters surface warnings.
        let windowsURLs = [URL(fileURLWithPath: "/dir/file.txt")]
        let reserved = BatchRenameEngine.preview(
            urls: windowsURLs,
            rule: BatchRenameRule(findText: "file", replaceText: "CON")
        )
        #expect(!reserved[0].windowsIssues.isEmpty)
        #expect(!reserved[0].isValid)

        let illegal = BatchRenameEngine.preview(
            urls: windowsURLs,
            rule: BatchRenameRule(prefix: "bad:")
        )
        #expect(!illegal[0].windowsIssues.isEmpty)
    }

    @Test("ByteFormatter formats decimal, binary, speeds, and ETAs consistently")
    func byteFormatterChecks() {
        #expect(ByteFormatter.format(0) == "0 B")
        #expect(ByteFormatter.format(512) == "512 B")
        #expect(ByteFormatter.format(1_000) == "1 KB")
        #expect(ByteFormatter.format(1_500) == "1.5 KB")
        #expect(ByteFormatter.format(999_999) == "1 MB")
        #expect(ByteFormatter.format(2_500_000_000) == "2.5 GB")
        #expect(ByteFormatter.format(-1_000) == "-1 KB")
        #expect(!ByteFormatter.format(Int64.min).isEmpty)

        #expect(ByteFormatter.format(1_024, style: .binary) == "1 KiB")
        #expect(ByteFormatter.format(1_536, style: .binary) == "1.5 KiB")
        #expect(ByteFormatter.format(1_048_575, style: .binary) == "1 MiB")

        #expect(ByteFormatter.formatSpeed(0) == "0 B/s")
        #expect(ByteFormatter.formatSpeed(-100) == "0 B/s")
        #expect(ByteFormatter.formatSpeed(.nan) == "0 B/s")
        #expect(ByteFormatter.formatSpeed(.infinity) == "0 B/s")
        #expect(ByteFormatter.formatSpeed(0.4) == "< 1 B/s")
        #expect(ByteFormatter.formatSpeed(42_500_000) == "42.5 MB/s")
        #expect(ByteFormatter.formatSpeed(1_048_576, style: .binary) == "1 MiB/s")

        #expect(ByteFormatter.formatETA(remainingBytes: 0, speed: 1_000) == "0s")
        #expect(ByteFormatter.formatETA(remainingBytes: 1_000, speed: 0) == "Calculating…")
        #expect(ByteFormatter.formatETA(remainingBytes: 1_000, speed: .nan) == "Calculating…")
        #expect(ByteFormatter.formatETA(remainingBytes: 500, speed: 1_000) == "< 1s")
        #expect(ByteFormatter.formatETA(remainingBytes: 45_000, speed: 1_000) == "45s")
        #expect(ByteFormatter.formatETA(remainingBytes: 120_000, speed: 1_000) == "2m")
        #expect(ByteFormatter.formatETA(remainingBytes: 125_000, speed: 1_000) == "2m 5s")
        #expect(ByteFormatter.formatETA(remainingBytes: 5_400_000, speed: 1_000) == "1h 30m")
        #expect(ByteFormatter.formatETA(remainingBytes: 93_600_000, speed: 1_000) == "1d 2h")
        #expect(ByteFormatter.formatETA(remainingBytes: Int64.max, speed: 1) == "> 1y")
    }

    @Test("CommandRegistry provides complete commands and accurate preset shortcut hints")
    func commandRegistryPresets() {
        let registeredIDs = Set(CommandRegistry.allCommands.map(\.id))
        #expect(registeredIDs == Set(AppCommandID.allCases))
        #expect(CommandRegistry.allCommands.count == AppCommandID.allCases.count)
        #expect(CommandRegistry.allCommands.allSatisfy { !$0.title.isEmpty && !$0.symbolName.isEmpty })

        // Default native macOS preset.
        #expect(CommandRegistry.shortcutHint(for: .rename, preset: .macNative) == "Return")
        #expect(CommandRegistry.shortcutHint(for: .open, preset: .macNative) == "⌘O")
        #expect(CommandRegistry.shortcutHint(for: .moveToTrash, preset: .macNative) == "⌘⌫")
        #expect(CommandRegistry.shortcutHint(for: .permanentDelete, preset: .macNative) == "⌥⌘⌫")
        #expect(CommandRegistry.shortcutHint(for: .refresh, preset: .macNative) == "⌘R")
        #expect(CommandRegistry.shortcutHint(for: .focusOmnibar, preset: .macNative) == "⌘L")
        #expect(CommandRegistry.shortcutHint(for: .goToPath, preset: .macNative) == "⌘⇧G")
        #expect(CommandRegistry.shortcutHint(for: .cut, preset: .macNative) == "⌘X")
        #expect(CommandRegistry.shortcutHint(for: .copy, preset: .macNative) == "⌘C")
        #expect(CommandRegistry.shortcutHint(for: .paste, preset: .macNative) == "⌘V")
        #expect(CommandRegistry.shortcutHint(for: .toggleDualPane, preset: .macNative) == "⌘⇧D")
        #expect(CommandRegistry.shortcutHint(for: .commandPalette, preset: .macNative) == "⌘⇧P")
        #expect(CommandRegistry.shortcutHint(for: .quickLook, preset: .macNative) == "Space")

        // Windows Explorer preset.
        #expect(CommandRegistry.shortcutHint(for: .rename, preset: .windowsExplorer) == "F2")
        #expect(CommandRegistry.shortcutHint(for: .open, preset: .windowsExplorer) == "Return")
        #expect(CommandRegistry.shortcutHint(for: .moveToTrash, preset: .windowsExplorer) == "Delete")
        #expect(CommandRegistry.shortcutHint(for: .permanentDelete, preset: .windowsExplorer) == "⇧Delete")
        #expect(CommandRegistry.shortcutHint(for: .refresh, preset: .windowsExplorer) == "F5")
        #expect(CommandRegistry.shortcutHint(for: .focusOmnibar, preset: .windowsExplorer) == "Alt+D")

        #expect(!CommandRegistry.commands(in: .navigation).isEmpty)
        #expect(CommandRegistry.search("dual").contains { $0.id == .toggleDualPane })
        #expect(CommandRegistry.search("").count == CommandRegistry.allCommands.count)
    }

    @Test("PathAutocomplete expands ~ and performs case-insensitive prefix matching")
    func pathAutocompleteChecks() {
        let home = URL(fileURLWithPath: "/Users/demo")
        let candidates = [
            URL(fileURLWithPath: "/Users/demo"),
            URL(fileURLWithPath: "/Users/demo/Documents"),
            URL(fileURLWithPath: "/Users/demo/Downloads"),
            URL(fileURLWithPath: "/Users/demo/docs"),
            URL(fileURLWithPath: "/Users/demo/docs"),
            URL(fileURLWithPath: "/Users/demo2/Other"),
            URL(fileURLWithPath: "/Volumes/SSD/Projects")
        ]

        let docMatches = PathAutocomplete.suggestions(for: "~/doc", candidates: candidates, homeDirectory: home)
        #expect(docMatches.map(\.path) == ["/Users/demo/docs", "/Users/demo/Documents"])

        let tildeMatches = PathAutocomplete.suggestions(for: "~", candidates: candidates, homeDirectory: home)
        #expect(!tildeMatches.contains { $0.path.contains("demo2") })
        #expect(tildeMatches.contains { $0.path == "/Users/demo" })

        let slashMatches = PathAutocomplete.suggestions(for: "/volumes/s", candidates: candidates, homeDirectory: home)
        #expect(slashMatches.map(\.path) == ["/Volumes/SSD/Projects"])

        let limited = PathAutocomplete.suggestions(for: "~/", candidates: candidates, homeDirectory: home, limit: 2)
        #expect(limited.count == 2)

        #expect(PathAutocomplete.suggestions(for: "   ", candidates: candidates, homeDirectory: home).isEmpty)
        #expect(PathAutocomplete.suggestions(for: "doc", candidates: candidates, homeDirectory: home).isEmpty)
    }
}
