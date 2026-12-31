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
        .library(name: "McFilesRemote", targets: ["McFilesRemote"]),
        .library(name: "McFilesUI", targets: ["McFilesUI"])
    ],
    targets: [
        // Pure domain models, sorting, path utilities, Windows filename sanitizer, keybindings.
        // Zero external dependencies; Swift 6 strict concurrency clean.
        .target(
            name: "McFilesCore",
            dependencies: [],
            swiftSettings: [.enableExperimentalFeature("StrictConcurrency")]
        ),

        // Virtual filesystem abstraction, LocalFS streaming provider, hygiene guard.
        .target(
            name: "McFilesFileSystem",
            dependencies: ["McFilesCore"],
            swiftSettings: [.enableExperimentalFeature("StrictConcurrency")]
        ),

        // Drive Doctor: read-only magic-byte signatures, rule evaluator, report exporter.
        .target(
            name: "McFilesDiagnostics",
            dependencies: ["McFilesCore", "McFilesFileSystem"],
            swiftSettings: [.enableExperimentalFeature("StrictConcurrency")]
        ),

        // Smart actor transfer engine, conflict resolution, checksums, Undo journal.
        .target(
            name: "McFilesTransfers",
            dependencies: ["McFilesCore", "McFilesFileSystem"],
            swiftSettings: [.enableExperimentalFeature("StrictConcurrency")]
        ),

        // McFiles Mac Companion protocol (_mcfiles._tcp) & remote provider stubs (SMB/SFTP/WebDAV).
        .target(
            name: "McFilesRemote",
            dependencies: ["McFilesCore", "McFilesFileSystem"],
            swiftSettings: [.enableExperimentalFeature("StrictConcurrency")]
        ),

        // Shared adaptive SwiftUI components (Omnibar, Sidebar, DriveDoctorView, TransferSheet).
        .target(
            name: "McFilesUI",
            dependencies: [
                "McFilesCore",
                "McFilesFileSystem",
                "McFilesDiagnostics",
                "McFilesTransfers",
                "McFilesRemote"
            ],
            swiftSettings: [.enableExperimentalFeature("StrictConcurrency")]
        ),

        // Tests
        .testTarget(
            name: "McFilesCoreTests",
            dependencies: ["McFilesCore"]
        ),
        .testTarget(
            name: "McFilesDiagnosticsTests",
            dependencies: ["McFilesDiagnostics", "McFilesCore"]
        ),
        .testTarget(
            name: "McFilesTransfersTests",
            dependencies: ["McFilesTransfers", "McFilesCore", "McFilesFileSystem"]
        )
    ]
)
