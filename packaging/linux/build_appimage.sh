#!/usr/bin/env bash
set -euo pipefail

# Stages a Freedesktop-compliant Linux AppDir for Pulse X and builds an
# x86-64 AppImage when `appimagetool` is installed (or specified via APPIMAGETOOL).
# Does NOT download third-party binaries automatically.

SCRIPT_DIR="$(CDPATH= cd -- "$(dirname -- "$0")" && pwd)"
REPO_ROOT="$(CDPATH= cd -- "$SCRIPT_DIR/../.." && pwd)"
cd "$REPO_ROOT"

RAW_VERSION="$(awk '/^version:/ {print $2; exit}' pubspec.yaml | cut -d+ -f1)"
BUNDLE_DIR="$REPO_ROOT/build/linux/x64/release/bundle"
PKG_DIR="$REPO_ROOT/packaging/linux"
DIST_DIR="$REPO_ROOT/dist"
APPDIR="$DIST_DIR/PulseX.AppDir"

if [ ! -x "$BUNDLE_DIR/pulse_x" ]; then
  echo "ERROR: Build Linux release bundle first (flutter build linux --release)." >&2
  exit 1
fi

rm -rf "$APPDIR"
mkdir -p "$APPDIR/usr/lib/pulse-x" \
         "$APPDIR/usr/share/applications" \
         "$APPDIR/usr/share/metainfo" \
         "$APPDIR/usr/share/icons/hicolor/scalable/apps"

cp -a "$BUNDLE_DIR/." "$APPDIR/usr/lib/pulse-x/"
cp -a "$REPO_ROOT/LICENSE" "$REPO_ROOT/THIRD-PARTY-NOTICES.md" "$APPDIR/usr/lib/pulse-x/"
cp -a "$PKG_DIR/icons/hicolor/." "$APPDIR/usr/share/icons/hicolor/"
cp -a "$PKG_DIR/icons/scalable/pulse-x.svg" "$APPDIR/usr/share/icons/hicolor/scalable/apps/pulse-x.svg"
cp -a "$PKG_DIR/icons/hicolor/256x256/apps/pulse-x.png" "$APPDIR/pulse-x.png"
ln -sf pulse-x.png "$APPDIR/.DirIcon"

sed 's|^Exec=.*|Exec=pulse-x|' "$PKG_DIR/io.pulsex.PulseX.desktop" > "$APPDIR/io.pulsex.PulseX.desktop"
cp -a "$APPDIR/io.pulsex.PulseX.desktop" "$APPDIR/usr/share/applications/io.pulsex.PulseX.desktop"
cp -a "$PKG_DIR/io.pulsex.PulseX.metainfo.xml" "$APPDIR/usr/share/metainfo/io.pulsex.PulseX.metainfo.xml"

cat <<'EOF' > "$APPDIR/AppRun"
#!/bin/sh
set -eu
HERE="$(CDPATH= cd -- "$(dirname -- "$0")" && pwd)"
exec "$HERE/usr/lib/pulse-x/pulse_x" "$@"
EOF
chmod 0755 "$APPDIR/AppRun"

APPIMAGETOOL_BIN="${APPIMAGETOOL:-$(command -v appimagetool || true)}"
if [ -n "$APPIMAGETOOL_BIN" ] && [ -x "$APPIMAGETOOL_BIN" ]; then
  OUT_APPIMAGE="$DIST_DIR/Pulse_X-${RAW_VERSION}-x86_64.AppImage"
  echo "==> Building AppImage: dist/$(basename "$OUT_APPIMAGE")"
  ARCH=x86_64 "$APPIMAGETOOL_BIN" "$APPDIR" "$OUT_APPIMAGE"
  rm -rf "$APPDIR"
else
  echo "INFO: appimagetool not found in PATH; staged verified AppDir at dist/PulseX.AppDir."
  echo "      To package the AppImage, install appimagetool and run:"
  echo "      ARCH=x86_64 appimagetool dist/PulseX.AppDir dist/Pulse_X-${RAW_VERSION}-x86_64.AppImage"
fi
