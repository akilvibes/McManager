# Changelog

All notable changes to **McFiles** are documented here. Format follows [Keep a Changelog](https://keepachangelog.com/en/1.1.0/).

## [Unreleased]
### Added
- Comprehensive product & engineering specification suite under `docs/` (`SPEC.md`, `COMPETITIVE_ANALYSIS.md`, `FILESYSTEM_AND_DRIVE_DOCTOR.md`, `ARCHITECTURE.md`, `UX_DESIGN_SYSTEM.md`, `VIBE_CODING_PROMPTS.md`, `DECISIONS.md`, `ROADMAP.md`, `DEVLOG.md`).
- Swift 6 multiplatform Swift Package (`Package.swift`) covering `McFilesCore`, `McFilesFileSystem`, `McFilesDiagnostics`, `McFilesTransfers`, `McFilesRemote`, and `McFilesUI`.
- XcodeGen blueprint (`project.yml`) for `McFilesMac` (macOS 14+), `McFilesiOS` (iOS/iPadOS 17+), `McFilesNTFSFS` (FSKit module), and `McFilesFinderSync`.
- Initial governance files (`README.md`, `LICENSE`, `CONTRIBUTING.md`, `CODE_OF_CONDUCT.md`, `SECURITY.md`, `.swiftlint.yml`, GitHub Actions CI & issue templates).
