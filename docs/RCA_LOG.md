# McFiles / McManager — Root Cause Analysis (RCA) Log

> **Last Updated:** 2027-01-01 (IST)  
> Every significant technical blocker, ecosystem trap, or regression gets a concise RCA so the team never repeats the same mistake.

---

## RCA Template (Copy for New Entries)
```markdown
## RCA-XXX: <Short Title>
- **Date:** YYYY-MM-DD
- **Severity:** Low / Medium / High / Critical
- **Symptom:** What failed or looked broken.
- **Root Cause:** Exact verified underlying cause.
- **Fix / Mitigation:** What we changed or decided.
- **Preventive Action:** Guard, test, or doc added so it never recurs.
```

---

## RCA-001: GitHub Push Returned HTTP 403 Despite Valid `gh` Auth
- **Date:** 2026-12-31
- **Severity:** High (blocked pushing initial commits)
- **Symptom:** `gh repo list` showed `akilvibes/McManager`, and `gh api repos/akilvibes/McManager` returned `200 OK` metadata, yet `gh api .../contents` and `git push` returned HTTP `403` (`Resource not accessible by integration` / `Write access to repository not granted`).
- **Root Cause:** The conversation was **not yet inside an Antigravity Project**, so the project-scoped GitHub App installation token (`X-Oauth-Scopes` empty) did not include `akilvibes/McManager` in its repository contents scope.
- **Fix / Mitigation:** Created Antigravity Project **`McManager`**, moved the conversation into it, and called `attach_project_resource` (`type: "github/repo"`, `resource: "akilvibes/McManager"`). Push immediately succeeded (`38d31cd..fece864`).
- **Preventive Action:** Logged in `DEVLOG.md` Entry 008 and `ERROR_CATALOG.md` (`ERR-CI-001`). Always verify project attachment before diagnosing GitHub 403 errors as credential expiry.

## RCA-002: `macFUSE 5.3.x` FSKit Backend Regressions & `FUSE-T` Corruption Reports
- **Date:** 2026-12-31
- **Severity:** High (data-integrity risk)
- **Symptom:** Naive plans assume `FUSE-T` or `macFUSE` FSKit backend are drop-in, zero-risk free NTFS backends on Apple Silicon macOS 26+.
- **Root Cause:**
  1. `FUSE-T` routes FUSE over a local NFSv4 proxy; 2024–2026 user reports document freezes, metadata loss, and 0-byte file overwrites under sustained I/O.
  2. `macFUSE 5.3.x` FSKit backend has open regressions on macOS 26.6.2 / 27 beta 6 (`macfuse#1192`: `fskitd` fails to report `macfuse-local`).
- **Fix / Mitigation:** Excluded `FUSE-T` as a default; demoted `macFUSE` to strictly opt-in fallback. Prioritized: (1) free pre-signed FSKit apps (e.g., NTFSTool free Mac App Store edition), (2) isolated `DirectNTFSProvider` (`ntfs-3g` user-space helper with dirty-flag refusal), and (3) Copy-Off & Convert to `exFAT`.
- **Preventive Action:** Recorded in `ADR-003`, `ADR-010`, `ZERO_COST_GUIDE.md`, and `TECH_STACK.md`.

## RCA-003: Why Google Android File Transfer & OpenMTP Fail Mac Users
- **Date:** 2026-12-31
- **Severity:** Medium (major UX pain point)
- **Symptom:** Users plugging Android phones into Mac get `"No Android device found"`, frozen transfers, or massive RAM usage.
- **Root Cause:**
  1. Google officially discontinued & pulled **Android File Transfer** in **May 2024**.
  2. **OpenMTP** ships a heavy Electron/Chromium runtime and provides no integrated Explorer workflow or ADB fallback.
  3. macOS background daemons (**`ptpcamerad`**, Photos, Image Capture, Preview, Dropbox, Smart Switch) silently claim the USB MTP interface first, locking out third-party tools.
- **Fix / Mitigation:** Designed **`McFilesMTP`** (`MTP-01`–`MTP-05`) with a native Swift UI + isolated lightweight `go-mtpx` helper (zero Electron), **`MTPConflictDoctor`**, and optional **\$0 ADB** fallback.
- **Preventive Action:** Added to `COMPETITIVE_ANALYSIS.md` §2.10–2.13 and `ERROR_CATALOG.md` (`ERR-MTP-001`–`005`).

## RCA-004: Paid Apple Developer Account (\$99/yr) Blocks Self-Signed FSKit, Notarization & App Store
- **Date:** 2026-12-31
- **Severity:** High (budget constraint)
- **Symptom:** Owner has a strict **\$0 budget**; Apple requires a paid Developer Program membership to provision `com.apple.developer.fskit.fsmodule`, notarize DMGs, and publish to App Store/TestFlight.
- **Root Cause:** Apple platform signing policy.
- **Fix / Mitigation:** Locked in **`ADR-010`** (`docs/ZERO_COST_GUIDE.md`): public repo for free GitHub Actions `macos-15` CI, ad-hoc signing + transparent first-launch Gatekeeper guide, zero-expiry **Local Web Explorer PWA** for iPhone/Android (plus optional SideStore), and zero-cert NTFS paths.
- **Preventive Action:** Keep `McFilesNTFSFS` commented out of `project.yml` default embedding so ad-hoc builds never fail signing.

## RCA-005: Remote Linux Dev Container Lacks Swift Compiler / Xcode
- **Date:** 2026-12-31
- **Severity:** Medium (verification gap during coding)
- **Symptom:** `swift test` and `xcodegen` cannot run inside the Ubuntu 24.04 container.
- **Root Cause:** Apple SwiftUI, `AppKit`, `UIKit`, `DiskArbitration`, `IOKit`, and `FSKit` SDKs only run on macOS.
- **Fix / Mitigation:** Flipped `akilvibes/McManager` to **PUBLIC** for free unlimited GitHub Actions `macos-15` runners. Per owner direction, kept `.github/workflows/ci.yml` on **manual `workflow_dispatch`** so CI runs cleanly in batches once code is ready rather than burning runs on every doc commit.
- **Preventive Action:** Run strict cross-module static reviews before triggering CI; log every CI compile/test result as a new RCA if non-trivial.

## RCA-006: Manual `macos-15` CI Run `#52968926203` Cancelled by Runner Queue Timeout
- **Date:** 2026-12-31
- **Severity:** Medium (delayed first real Swift 6 compile)
- **Symptom:** Both `SwiftLint` and `Build & Test Shared Swift Package` jobs in `workflow_dispatch` Run `#52968926203` stayed `queued` for >11 minutes and were marked `cancelled` without executing.
- **Root Cause:** Free-tier GitHub Actions `macos-15` runner pool congestion during peak queue hours timed out the job allocation.
- **Fix / Mitigation:** Added `docs/HANDOFF.md` and `.github/workflows/release-adhoc.yml` (`workflow_dispatch`) so the owner can either run `./scripts/build-macos-adhoc.sh` locally on Mac or re-trigger off-peak on GitHub.
- **Preventive Action:** Logged as `ERR-CI-003` in `ERROR_CATALOG.md`; never treat a queued-timeout cancellation as a Swift compiler failure.
