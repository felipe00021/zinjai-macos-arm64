#!/usr/bin/env bash
set -euo pipefail

# Packages the compiled ZinjaI macOS ARM64 binaries into a self-contained
# ZinjaI.app bundle and creates a compressed .dmg disk image.
#
# Must be run on macOS after `make mac`.

ROOT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
cd "$ROOT_DIR"

VERSION="$(grep -E '^#define[[:space:]]+VERSION[[:space:]]+' src/version.h | awk '{print $3}')"
VERSION="${VERSION:-unknown}"

APP_NAME="ZinjaI.app"
DIST_DIR="${ROOT_DIR}/dist"
APP_DIR="${DIST_DIR}/${APP_NAME}"
CONTENTS_DIR="${APP_DIR}/Contents"
MACOS_DIR="${CONTENTS_DIR}/MacOS"
RESOURCES_DIR="${CONTENTS_DIR}/Resources"
FRAMEWORKS_DIR="${CONTENTS_DIR}/Frameworks"
DMG_STAGING="${DIST_DIR}/dmg-staging"
ARCH="$(uname -m)"
MACOS_VER="$(sw_vers -productVersion)"
DMG_NAME="ZinjaI-${VERSION}-macOS-${MACOS_VER}-${ARCH}.dmg"
DMG_PATH="${DIST_DIR}/${DMG_NAME}"

echo "==> Packaging ${APP_NAME} (version ${VERSION}, ${ARCH}, macOS ${MACOS_VER})"

test -x "${ROOT_DIR}/zinjai" || { echo "ERROR: ./zinjai binary not found. Run 'make mac' first." >&2; exit 1; }

rm -rf "${DIST_DIR}"
mkdir -p "${MACOS_DIR}" "${RESOURCES_DIR}/bin" "${FRAMEWORKS_DIR}"

# Main binary
cp "${ROOT_DIR}/zinjai" "${MACOS_DIR}/zinjai"
chmod +x "${MACOS_DIR}/zinjai"

# Helper binaries
for helper in cbrowser.bin runner.bin mac-terminal-wrapper.bin updatem.bin complement.bin complement_wrap.bin img_viewer.bin; do
  if [[ -f "${ROOT_DIR}/bin/${helper}" ]]; then
    cp "${ROOT_DIR}/bin/${helper}" "${RESOURCES_DIR}/bin/${helper}"
    chmod +x "${RESOURCES_DIR}/bin/${helper}"
  else
    echo "WARNING: bin/${helper} missing, skipping"
  fi
done

# Runtime metadata & docs
for f in zinjai.dir compiling.txt readme.txt; do
  [[ -f "${ROOT_DIR}/${f}" ]] && cp "${ROOT_DIR}/${f}" "${RESOURCES_DIR}/${f}"
done

# Runtime resource directories expected alongside zinjai.dir
for d in autocomp colours complements cppreference guihelp imgs lang samples skins templates third toolchains; do
  if [[ -d "${ROOT_DIR}/${d}" ]]; then
    cp -R "${ROOT_DIR}/${d}" "${RESOURCES_DIR}/${d}"
  fi
done

# Generate ZinjaI.icns from existing PNG icons using built-in sips + iconutil
ICONSET_DIR="${DIST_DIR}/ZinjaI.iconset"
mkdir -p "${ICONSET_DIR}"
SRC_ICON_256="${ROOT_DIR}/imgs/icons/256/zinjai.png"
if [[ -f "${SRC_ICON_256}" ]]; then
  for sz in 16 32 128 256; do
    if [[ -f "${ROOT_DIR}/imgs/icons/${sz}/zinjai.png" ]]; then
      cp "${ROOT_DIR}/imgs/icons/${sz}/zinjai.png" "${ICONSET_DIR}/icon_${sz}x${sz}.png"
    else
      sips -z "${sz}" "${sz}" "${SRC_ICON_256}" --out "${ICONSET_DIR}/icon_${sz}x${sz}.png" >/dev/null
    fi
    sz2=$((sz * 2))
    sips -z "${sz2}" "${sz2}" "${SRC_ICON_256}" --out "${ICONSET_DIR}/icon_${sz}x${sz}@2x.png" >/dev/null
  done
  sips -z 512 512 "${SRC_ICON_256}" --out "${ICONSET_DIR}/icon_512x512.png" >/dev/null
  sips -z 1024 1024 "${SRC_ICON_256}" --out "${ICONSET_DIR}/icon_512x512@2x.png" >/dev/null
  iconutil -c icns "${ICONSET_DIR}" -o "${RESOURCES_DIR}/ZinjaI.icns"
  rm -rf "${ICONSET_DIR}"
fi

# Info.plist (targets macOS 12+ Apple Silicon; NSHighResolutionCapable for Retina)
cat > "${CONTENTS_DIR}/Info.plist" <<EOF
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
  <key>CFBundleName</key>
  <string>ZinjaI</string>
  <key>CFBundleDisplayName</key>
  <string>ZinjaI</string>
  <key>CFBundleIdentifier</key>
  <string>net.sourceforge.zinjai.macos-arm64</string>
  <key>CFBundleVersion</key>
  <string>${VERSION}</string>
  <key>CFBundleShortVersionString</key>
  <string>${VERSION}</string>
  <key>CFBundlePackageType</key>
  <string>APPL</string>
  <key>CFBundleExecutable</key>
  <string>zinjai</string>
  <key>CFBundleIconFile</key>
  <string>ZinjaI</string>
  <key>LSMinimumSystemVersion</key>
  <string>12.0</string>
  <key>NSHighResolutionCapable</key>
  <true/>
  <key>NSPrincipalClass</key>
  <string>NSApplication</string>
  <key>CFBundleDocumentTypes</key>
  <array>
    <dict>
      <key>CFBundleTypeName</key>
      <string>ZinjaI Project</string>
      <key>CFBundleTypeExtensions</key>
      <array>
        <string>zpr</string>
      </array>
      <key>CFBundleTypeRole</key>
      <string>Editor</string>
    </dict>
    <dict>
      <key>CFBundleTypeName</key>
      <string>C/C++ Source</string>
      <key>CFBundleTypeExtensions</key>
      <array>
        <string>c</string>
        <string>cpp</string>
        <string>cc</string>
        <string>cxx</string>
        <string>h</string>
        <string>hpp</string>
      </array>
      <key>CFBundleTypeRole</key>
      <string>Editor</string>
    </dict>
  </array>
</dict>
</plist>
EOF

# Bundle non-system dynamic libraries (e.g. Homebrew wxWidgets) so the app runs standalone
if command -v dylibbundler >/dev/null 2>&1; then
  echo "==> Bundling dylibs with dylibbundler (@rpath)"
  DYLIB_ARGS=(-od -b -cd -of -d "${FRAMEWORKS_DIR}" -p "@rpath/" -x "${MACOS_DIR}/zinjai")
  for wxbin in complement.bin img_viewer.bin; do
    if [[ -f "${RESOURCES_DIR}/bin/${wxbin}" ]]; then
      DYLIB_ARGS+=(-x "${RESOURCES_DIR}/bin/${wxbin}")
    fi
  done
  dylibbundler "${DYLIB_ARGS[@]}"

  install_name_tool -add_rpath "@executable_path/../Frameworks" "${MACOS_DIR}/zinjai" || true
  for wxbin in complement.bin img_viewer.bin; do
    if [[ -f "${RESOURCES_DIR}/bin/${wxbin}" ]]; then
      install_name_tool -add_rpath "@executable_path/../../Frameworks" "${RESOURCES_DIR}/bin/${wxbin}" || true
    fi
  done
else
  echo "WARNING: dylibbundler not installed; binary will link against Homebrew dylibs in /opt/homebrew."
fi

# Strip quarantine attributes and ad-hoc sign (required on Apple Silicon macOS)
xattr -cr "${APP_DIR}" || true
codesign --force --deep --sign - "${APP_DIR}"
codesign --verify --deep --strict --verbose=2 "${APP_DIR}"

echo "==> Inspecting main binary"
file "${MACOS_DIR}/zinjai"
otool -L "${MACOS_DIR}/zinjai"

# Create compressed DMG with Applications shortcut
mkdir -p "${DMG_STAGING}"
cp -R "${APP_DIR}" "${DMG_STAGING}/${APP_NAME}"
ln -s /Applications "${DMG_STAGING}/Applications"
hdiutil create -volname "ZinjaI" -srcfolder "${DMG_STAGING}" -ov -format UDZO "${DMG_PATH}"
rm -rf "${DMG_STAGING}"

echo "==> Done! Created: ${DMG_PATH}"
ls -lh "${DMG_PATH}"
