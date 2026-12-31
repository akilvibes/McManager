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

        let sorted = FileSorter.sort(items, using: FileSortDescriptor(field: .name, direction: .ascending, foldersFirst: true))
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
}
