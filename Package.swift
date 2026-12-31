// swift-tools-version: 6.0
import PackageDescription

let package = Package(
    name: "McFiles",
    defaultLocalization: "en",
    platforms: [
        .macOS(.v14),
        .iOS(.v17)
    ],
    products: [
        .library(name: "McFilesCore", targets: ["McFilesCore"]),
        .library(name: "McFilesFileSystem", targets: ["McFilesFileSystem"]),
        .library(name: "McFilesDiagnostics", targets: ["McFilesDiagnostics"]),
        .library(name: "McFilesTransfers", targets: ["McFilesTransfers"]),
        .library(name: "McFilesMTP", targets: ["McFilesMTP"]),
        .library(name: "McFilesRemote", targets: ["McFilesRemote"]),
        .library(name: "McFilesUI", targets: ["McFilesUI"])
    ],
    targets: [
        // Pure domain models, sorting, path utilities, Windows filename sanitizer, batch rename, keybindings.
        .target(
            name: "McFilesCore",
            dependencies: []
        ),

        // Virtual filesystem abstraction, LocalFS streaming provider, directory watcher, hygiene guard, search.
        .target(
            name: "McFilesFileSystem",
            dependencies: ["McFilesCore"]
        ),

        // Drive Doctor: read-only magic-byte signatures, diskutil/IOKit probes, Copy-Off Wizard, Direct NTFS adapter.
        .target(
            name: "McFilesDiagnostics",
            dependencies: ["McFilesCore", "McFilesFileSystem"]
        ),

        // Smart actor transfer engine, conflict resolution, checksums (SHA-256/MD5/CRC32), Undo journal.
        .target(
            name: "McFilesTransfers",
            dependencies: ["McFilesCore", "McFilesFileSystem"]
        ),

        // Android & camera USB MTP/ADB provider (zero Electron; isolated go-mtpx/adb helper + Conflict Doctor).
        .target(
            name: "McFilesMTP",
            dependencies: ["McFilesCore", "McFilesFileSystem"]
        ),

        // McFiles Mac Companion (_mcfiles._tcp), zero-expiry Local Web Explorer PWA, SMB/SFTP/WebDAV, Keychain.
        .target(
            name: "McFilesRemote",
            dependencies: ["McFilesCore", "McFilesFileSystem"]
        ),

        // Shared adaptive SwiftUI Explorer UI (macOS + iOS/iPadOS).
        .target(
            name: "McFilesUI",
            dependencies: [
                "McFilesCore",
                "McFilesFileSystem",
                "McFilesDiagnostics",
                "McFilesTransfers",
                "McFilesMTP",
                "McFilesRemote"
            ]
        ),

        // Test Suites
        .testTarget(
            name: "McFilesCoreTests",
            dependencies: ["McFilesCore"]
        ),
        .testTarget(
            name: "McFilesFileSystemTests",
            dependencies: ["McFilesFileSystem", "McFilesCore"]
        ),
        .testTarget(
            name: "McFilesDiagnosticsTests",
            dependencies: ["McFilesDiagnostics", "McFilesCore", "McFilesFileSystem"]
        ),
        .testTarget(
            name: "McFilesTransfersTests",
            dependencies: ["McFilesTransfers", "McFilesCore", "McFilesFileSystem"]
        ),
        .testTarget(
            name: "McFilesMTPTests",
            dependencies: ["McFilesMTP", "McFilesCore", "McFilesFileSystem"]
        ),
        .testTarget(
            name: "McFilesRemoteTests",
            dependencies: ["McFilesRemote", "McFilesCore", "McFilesFileSystem"]
        )
    ]
)
