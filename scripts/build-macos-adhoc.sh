#!/usr/bin/env bash
# SPDX-License-Identifier: MIT
# Build an ad-hoc signed ($0, no paid Apple Developer account) Universal macOS release artifact.
set -euo pipefail

ROOT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
BUILD_DIR="${ROOT_DIR}/build"
APP_NAME="McManager"
VERSION="${1:-0.1.0}"

cd "${ROOT_DIR}"

echo "==> Running static audit..."
python3 "${ROOT_DIR}/scripts/static-audit.py"

echo "==> Building & testing shared Swift 6 package..."
swift test

echo "==> Generating Xcode project via XcodeGen..."
command -v xcodegen >/dev/null 2>&1 || {
  echo "ERROR: xcodegen not found. Install via: brew install xcodegen" >&2
  exit 1
}
xcodegen generate

echo "==> Building ${APP_NAME} (Release, ad-hoc signed)..."
rm -rf "${BUILD_DIR}"
mkdir -p "${BUILD_DIR}"
xcodebuild \
  -project "${ROOT_DIR}/McFiles.xcodeproj" \
  -scheme McFilesMac \
  -configuration Release \
  -derivedDataPath "${BUILD_DIR}/DerivedData" \
  ARCHS="arm64 x86_64" \
  ONLY_ACTIVE_ARCH=NO \
  CODE_SIGN_IDENTITY="-" \
  CODE_SIGNING_ALLOWED=YES \
  AD_HOC_CODE_SIGNING_ALLOWED=YES \
  build

APP_PATH="${BUILD_DIR}/DerivedData/Build/Products/Release/McManager.app"
if [[ ! -d "${APP_PATH}" ]]; then
  APP_PATH="$(find "${BUILD_DIR}/DerivedData/Build/Products/Release" -maxdepth 2 -name '*.app' | head -n 1)"
fi

NTFSPROGS_DEST="${APP_PATH}/Contents/Resources/ntfsprogs"
NTFS_BIN_DIR=""
if command -v ntfscp >/dev/null 2>&1; then
  NTFS_BIN_DIR="$(dirname "$(command -v ntfscp)")"
elif [[ -x /opt/homebrew/bin/ntfscp ]]; then
  NTFS_BIN_DIR="/opt/homebrew/bin"
elif [[ -x /usr/local/bin/ntfscp ]]; then
  NTFS_BIN_DIR="/usr/local/bin"
fi

if [[ -n "${NTFS_BIN_DIR}" ]]; then
  echo "==> Bundling user-space ntfsprogs from ${NTFS_BIN_DIR}..."
  mkdir -p "${NTFSPROGS_DEST}"
  for tool in ntfscp ntfsmkdir ntfsrm ntfsmv ntfsinfo ntfsls ntfsfix; do
    if [[ -x "${NTFS_BIN_DIR}/${tool}" ]]; then
      cp -fL "${NTFS_BIN_DIR}/${tool}" "${NTFSPROGS_DEST}/${tool}"
      chmod +x "${NTFSPROGS_DEST}/${tool}"
    fi
  done
  if command -v dylibbundler >/dev/null 2>&1; then
    for bin in "${NTFSPROGS_DEST}"/*; do
      dylibbundler -of -cd -b -x "${bin}" -d "${NTFSPROGS_DEST}/libs" -p "@executable_path/libs" || true
    done
  fi
fi

echo "==> Re-signing ad-hoc..."
codesign --force --deep --sign - "${APP_PATH}"

OUT_ZIP="${BUILD_DIR}/${APP_NAME}-${VERSION}-macOS-universal-adhoc.zip"
ditto -c -k --sequesterRsrc --keepParent "${APP_PATH}" "${OUT_ZIP}"
shasum -a 256 "${OUT_ZIP}" > "${OUT_ZIP}.sha256"

echo "==> Done!"
echo "    Artifact: ${OUT_ZIP}"
echo "    Checksum: ${OUT_ZIP}.sha256"
echo "    First-launch note for users (unsigned \$0 build):"
echo "      System Settings -> Privacy & Security -> Open Anyway"
echo "      or: xattr -cr /Applications/$(basename "${APP_PATH}")"
