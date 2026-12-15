#!/usr/bin/env bash
set -euo pipefail

# Reproducible Linux x86-64 release packager for Pulse X.
# Produces:
#   - dist/pulse-x_<version>_amd64.deb
#   - dist/pulse-x-<version>-linux-x86_64.tar.gz
#   - dist/AppDir/ (staged AppImage tree; builds .AppImage if appimagetool is available)
#   - dist/SHA256SUMS.txt
#
# Never installs system-wide packages or modifies user desktop configuration.

SCRIPT_DIR="$(CDPATH= cd -- "$(dirname -- "$0")" && pwd)"
REPO_ROOT="$(CDPATH= cd -- "$SCRIPT_DIR/../.." && pwd)"
cd "$REPO_ROOT"

if [ ! -f "pubspec.yaml" ]; then
  echo "ERROR: Must be run from the Pulse X repository." >&2
  exit 1
fi

# Extract authoritative version from pubspec.yaml (strip +build suffix).
RAW_VERSION="$(awk '/^version:/ {print $2; exit}' pubspec.yaml | cut -d+ -f1)"
if [ -z "$RAW_VERSION" ]; then
  echo "ERROR: Could not extract version from pubspec.yaml" >&2
  exit 1
fi

# Debian prerelease version ordering: 1.0.0-beta.1 -> 1.0.0~beta.1-1
DEB_VERSION="${RAW_VERSION/-/\~}-1"
ARCH="amd64"
BUNDLE_DIR="$REPO_ROOT/build/linux/x64/release/bundle"
DIST_DIR="$REPO_ROOT/dist"
PKG_DIR="$REPO_ROOT/packaging/linux"

SKIP_BUILD="${SKIP_FLUTTER_BUILD:-0}"
if [ "$SKIP_BUILD" != "1" ]; then
  if ! command -v flutter >/dev/null 2>&1; then
    echo "ERROR: flutter not found in PATH. Add Flutter SDK to PATH or set SKIP_FLUTTER_BUILD=1." >&2
    exit 1
  fi
  echo "==> Building Flutter Linux release bundle (v${RAW_VERSION})..."
  flutter build linux --release
fi

if [ ! -x "$BUNDLE_DIR/pulse_x" ]; then
  echo "ERROR: Release executable not found at $BUNDLE_DIR/pulse_x" >&2
  exit 1
fi

if command -v desktop-file-validate >/dev/null 2>&1; then
  desktop-file-validate "$PKG_DIR/io.pulsex.PulseX.desktop"
fi

rm -rf "$DIST_DIR"
mkdir -p "$DIST_DIR"

# ==============================================================================
# 1. Portable .tar.gz bundle
# ==============================================================================
TAR_NAME="pulse-x-${RAW_VERSION}-linux-x86_64"
TAR_STAGE="$DIST_DIR/$TAR_NAME"
mkdir -p "$TAR_STAGE/bin" \
         "$TAR_STAGE/share/applications" \
         "$TAR_STAGE/share/metainfo" \
         "$TAR_STAGE/share/icons/hicolor/scalable/apps"

cp -a "$BUNDLE_DIR/." "$TAR_STAGE/bin/"
cp -a "$PKG_DIR/icons/hicolor/." "$TAR_STAGE/share/icons/hicolor/"
cp -a "$PKG_DIR/icons/scalable/pulse-x.svg" "$TAR_STAGE/share/icons/hicolor/scalable/apps/pulse-x.svg"
cp -a "$PKG_DIR/io.pulsex.PulseX.desktop" "$TAR_STAGE/share/applications/io.pulsex.PulseX.desktop"
cp -a "$PKG_DIR/io.pulsex.PulseX.metainfo.xml" "$TAR_STAGE/share/metainfo/io.pulsex.PulseX.metainfo.xml"
cp -a "$REPO_ROOT/LICENSE" "$REPO_ROOT/THIRD-PARTY-NOTICES.md" "$REPO_ROOT/README.md" "$TAR_STAGE/"

# Space-safe portable launcher
cat <<'EOF' > "$TAR_STAGE/pulse-x"
#!/bin/sh
set -eu
SCRIPT_DIR="$(CDPATH= cd -- "$(dirname -- "$0")" && pwd)"
exec "$SCRIPT_DIR/bin/pulse_x" "$@"
EOF
chmod 0755 "$TAR_STAGE/pulse-x"

# User-level menu registration helper (never touches ~/.config/pulse_x or autostart)
cat <<'EOF' > "$TAR_STAGE/install-user.sh"
#!/bin/sh
set -eu
SCRIPT_DIR="$(CDPATH= cd -- "$(dirname -- "$0")" && pwd)"
DATA_HOME="${XDG_DATA_HOME:-$HOME/.local/share}"
APP_DIR="$DATA_HOME/applications"
ICON_DIR="$DATA_HOME/icons/hicolor"

mkdir -p "$APP_DIR" "$ICON_DIR/scalable/apps"
cp -a "$SCRIPT_DIR/share/icons/hicolor/." "$ICON_DIR/"

# Quote Exec path safely for Freedesktop Desktop Entry spec (handles spaces)
ESCAPED_EXEC="$(printf '%s' "$SCRIPT_DIR/pulse-x" | sed 's/\\/\\\\/g; s/"/\\"/g')"
sed "s|^Exec=.*|Exec=\"$ESCAPED_EXEC\"|" \
  "$SCRIPT_DIR/share/applications/io.pulsex.PulseX.desktop" \
  > "$APP_DIR/io.pulsex.PulseX.desktop"

if command -v update-desktop-database >/dev/null 2>&1; then
  update-desktop-database -q "$APP_DIR" || true
fi
if command -v gtk-update-icon-cache >/dev/null 2>&1; then
  gtk-update-icon-cache -q -t -f "$ICON_DIR" || true
fi

echo "Installed Pulse X desktop menu entry at: $APP_DIR/io.pulsex.PulseX.desktop"
echo "User preferences and autostart settings were not modified."
EOF
chmod 0755 "$TAR_STAGE/install-user.sh"

# User-level menu uninstaller (preserves ~/.config/pulse_x/settings.json)
cat <<'EOF' > "$TAR_STAGE/uninstall-user.sh"
#!/bin/sh
set -eu
DATA_HOME="${XDG_DATA_HOME:-$HOME/.local/share}"
rm -f "$DATA_HOME/applications/io.pulsex.PulseX.desktop"
rm -f "$DATA_HOME/icons/hicolor/scalable/apps/pulse-x.svg"
for sz in 16x16 32x32 48x48 64x64 128x128 256x256 512x512; do
  rm -f "$DATA_HOME/icons/hicolor/$sz/apps/pulse-x.png"
done
if command -v update-desktop-database >/dev/null 2>&1; then
  update-desktop-database -q "$DATA_HOME/applications" || true
fi
if command -v gtk-update-icon-cache >/dev/null 2>&1; then
  gtk-update-icon-cache -q -t -f "$DATA_HOME/icons/hicolor" || true
fi
echo "Removed Pulse X user desktop launcher and icons."
echo "Preferences in \${XDG_CONFIG_HOME:-\$HOME/.config}/pulse_x were preserved."
EOF
chmod 0755 "$TAR_STAGE/uninstall-user.sh"

echo "==> Creating portable archive: dist/${TAR_NAME}.tar.gz"
tar -C "$DIST_DIR" -czf "$DIST_DIR/${TAR_NAME}.tar.gz" "$TAR_NAME"
rm -rf "$TAR_STAGE"

# ==============================================================================
# 2. Debian (.deb) package (Zorin OS 18 / Ubuntu 24.04 & 22.04 compatible)
# ==============================================================================
DEB_STAGE="$DIST_DIR/deb_stage"
DEB_FILE="$DIST_DIR/pulse-x_${RAW_VERSION}_${ARCH}.deb"

mkdir -p "$DEB_STAGE/DEBIAN" \
         "$DEB_STAGE/opt/pulse-x" \
         "$DEB_STAGE/usr/bin" \
         "$DEB_STAGE/usr/share/applications" \
         "$DEB_STAGE/usr/share/metainfo" \
         "$DEB_STAGE/usr/share/icons/hicolor/scalable/apps" \
         "$DEB_STAGE/usr/share/doc/pulse-x"

cp -a "$BUNDLE_DIR/." "$DEB_STAGE/opt/pulse-x/"
cp -a "$REPO_ROOT/LICENSE" "$REPO_ROOT/THIRD-PARTY-NOTICES.md" "$DEB_STAGE/opt/pulse-x/"
cp -a "$PKG_DIR/icons/hicolor/." "$DEB_STAGE/usr/share/icons/hicolor/"
cp -a "$PKG_DIR/icons/scalable/pulse-x.svg" "$DEB_STAGE/usr/share/icons/hicolor/scalable/apps/pulse-x.svg"
cp -a "$PKG_DIR/io.pulsex.PulseX.desktop" "$DEB_STAGE/usr/share/applications/io.pulsex.PulseX.desktop"
cp -a "$PKG_DIR/io.pulsex.PulseX.metainfo.xml" "$DEB_STAGE/usr/share/metainfo/io.pulsex.PulseX.metainfo.xml"

cat <<'EOF' > "$DEB_STAGE/usr/bin/pulse-x"
#!/bin/sh
set -eu
exec "/opt/pulse-x/pulse_x" "$@"
EOF
chmod 0755 "$DEB_STAGE/usr/bin/pulse-x"

{
  echo "Pulse X — System Control Module"
  echo "================================"
  echo
  cat "$REPO_ROOT/LICENSE"
  echo
  echo "Third-Party Notices Summary:"
  echo "See /opt/pulse-x/THIRD-PARTY-NOTICES.md and /opt/pulse-x/data/flutter_assets/NOTICES.Z"
} > "$DEB_STAGE/usr/share/doc/pulse-x/copyright"

INSTALLED_SIZE_KIB="$(du -sk "$DEB_STAGE/opt" "$DEB_STAGE/usr" | awk '{sum+=$1} END {print sum}')"

cat <<EOF > "$DEB_STAGE/DEBIAN/control"
Package: pulse-x
Version: ${DEB_VERSION}
Section: utils
Priority: optional
Architecture: ${ARCH}
Installed-Size: ${INSTALLED_SIZE_KIB}
Depends: libgtk-3-0t64 | libgtk-3-0, libglib2.0-0t64 | libglib2.0-0, libepoxy0, libwayland-client0, libwayland-egl1, libfontconfig1, libcairo2, libpango-1.0-0, libstdc++6, libc6
Recommends: pciutils
Maintainer: Pulse X Contributors <noreply@example.invalid>
Description: Pulse X — local hardware and AI desktop system monitor
 Standalone, read-only Linux desktop resource monitor featuring an original
 early-2000s techno-industrial Reactor Green visual identity. Displays real
 CPU, memory, swap, multi-GPU, storage, disk I/O, and network telemetry plus
 optional local Ollama, Hermes Agent, and privacy-safe Tailscale status.
EOF

cat <<'EOF' > "$DEB_STAGE/DEBIAN/postinst"
#!/bin/sh
set -e
if [ "$1" = "configure" ]; then
  if command -v update-desktop-database >/dev/null 2>&1; then
    update-desktop-database -q /usr/share/applications || true
  fi
  if command -v gtk-update-icon-cache >/dev/null 2>&1; then
    gtk-update-icon-cache -q -t -f /usr/share/icons/hicolor || true
  fi
fi
exit 0
EOF
chmod 0755 "$DEB_STAGE/DEBIAN/postinst"

cat <<'EOF' > "$DEB_STAGE/DEBIAN/postrm"
#!/bin/sh
set -e
if [ "$1" = "remove" ] || [ "$1" = "purge" ]; then
  if command -v update-desktop-database >/dev/null 2>&1; then
    update-desktop-database -q /usr/share/applications || true
  fi
  if command -v gtk-update-icon-cache >/dev/null 2>&1; then
    gtk-update-icon-cache -q -t -f /usr/share/icons/hicolor || true
  fi
fi
exit 0
EOF
chmod 0755 "$DEB_STAGE/DEBIAN/postrm"

echo "==> Building Debian package: dist/$(basename "$DEB_FILE")"
find "$DEB_STAGE" -type d -exec chmod 0755 {} +
dpkg-deb --root-owner-group --build "$DEB_STAGE" "$DEB_FILE"
rm -rf "$DEB_STAGE"

# ==============================================================================
# 3. AppImage staging (builds .AppImage automatically if appimagetool exists)
# ==============================================================================
"$SCRIPT_DIR/build_appimage.sh"

# ==============================================================================
# 4. SHA-256 Checksums
# ==============================================================================
echo "==> Generating dist/SHA256SUMS.txt"
(
  cd "$DIST_DIR"
  ARTIFACTS=()
  for f in *.deb *.tar.gz *.AppImage; do
    [ -f "$f" ] && ARTIFACTS+=("$f")
  done
  sha256sum "${ARTIFACTS[@]}" > SHA256SUMS.txt
)

echo "==> Release packaging complete:"
ls -lh "$DIST_DIR"
cat "$DIST_DIR/SHA256SUMS.txt"
