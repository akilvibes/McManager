#!/usr/bin/env bash
# SPDX-License-Identifier: MIT
# Read-only check of optional $0 external helpers used by McFiles on macOS.
# Never installs or modifies anything automatically.
set -euo pipefail

check_bin() {
  local label="$1"
  local bin="$2"
  local hint="$3"
  if command -v "${bin}" >/dev/null 2>&1; then
    printf "  [OK]      %-18s -> %s\n" "${label}" "$(command -v "${bin}")"
  else
    printf "  [MISSING] %-18s -> Optional install: %s\n" "${label}" "${hint}"
  fi
}

echo "McFiles Optional Helper & Toolchain Check (read-only)"
echo "------------------------------------------------------"
check_bin "swift"       "swift"       "xcode-select --install (or Xcode 16.3+)"
check_bin "xcodegen"    "xcodegen"    "brew install xcodegen"
check_bin "swiftlint"   "swiftlint"   "brew install swiftlint"
check_bin "ntfs-3g"     "ntfs-3g"     "brew install gromgit/fuse/ntfs-3g-mac (GPL-2.0+, isolated helper)"
check_bin "adb"         "adb"         "brew install --cask android-platform-tools"
check_bin "go-mtpx"     "go-mtpx"     "Optional Kalam/go-mtpx helper binary for USB MTP"
check_bin "smartctl"    "smartctl"    "brew install smartmontools (optional SMART health)"
echo ""
echo "Free FSKit NTFS option (zero kext, macOS 15.6+):"
if [[ -d "/Applications/NTFSTool.app" ]]; then
  echo "  [OK]      NTFSTool.app found (McFiles auto-detects NTFS RW mounts)"
else
  echo "  [INFO]    NTFSTool free Mac App Store edition not installed (optional \$0 NTFS RW)"
fi
echo ""
echo "Done. Zero system changes were made."
