# Contributing to McFiles

Thank you for helping build a clean, fast, open-source file manager for macOS and iOS!

## Quick Guidelines

1. **Read the Docs First:** Skim [`docs/ARCHITECTURE.md`](docs/ARCHITECTURE.md) and [`docs/DECISIONS.md`](docs/DECISIONS.md) before proposing big structural changes.
2. **Respect Module Boundaries:**
   - `McFilesCore` stays dependency-free (`Foundation` only).
   - Never put filesystem I/O, hashing, or `diskutil` calls on `@MainActor`.
   - Zero `/bin/sh -c` string interpolation — always pass argument arrays to `Process`.
3. **Data Safety Is Sacred:**
   - Drive Doctor probes must remain strictly read-only (`O_RDONLY`).
   - Any cross-volume move change requires tests proving source survives partial/failed copy.
4. **License Hygiene:**
   - Do not paste GPL-2.0-only code directly into MIT Swift modules. See `ADR-002`.
   - Do not copy branding or assets from closed-source apps or `ntfstool`'s Mac App Store identity.
5. **Log & Test:**
   - Add unit tests under `Tests/` for non-UI logic.
   - Run `swift test` and `swiftlint` before opening a PR.
   - Add a short entry to `docs/DEVLOG.md` or `CHANGELOG.md` for user-facing changes.

## Commit Style
Use Conventional Commits:
- `feat(diagnostics): detect LUKS encryption header`
- `fix(transfers): clean up .mcfiles-partial on cancel`
- `docs(spec): clarify FSKit macOS 26 requirement`
- `test(core): add Windows reserved name sanitizer cases`
