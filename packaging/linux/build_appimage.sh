#!/usr/bin/env bash
set -euo pipefail

# Stages a Freedesktop-compliant Linux AppDir for Pulse X and builds an
# x86-64 AppImage ONLY when `appimagetool` is installed (or specified via
# APPIMAGETOOL). Staging an AppDir alone is not an AppImage release.
# Does NOT download third-party binaries automatically and NEVER wipes
# unrelated files or non-managed directories in DIST_DIR.

SCRIPT_DIR="$(CDPATH= cd -- "$(dirname -- "$0")" && pwd)"
REPO_ROOT="$(CDPATH= cd -- "$SCRIPT_DIR/../.." && pwd)"
cd "$REPO_ROOT"

RAW_VERSION="$(awk '/^version:/ {print $2; exit}' pubspec.yaml | cut -d+ -f1)"
if [ -z "$RAW_VERSION" ]; then
  echo "ERROR: Could not extract version from pubspec.yaml" >&2
  exit 1
fi

BUNDLE_DIR="${BUNDLE_DIR:-$REPO_ROOT/build/linux/x64/release/bundle}"
PKG_DIR="$REPO_ROOT/packaging/linux"
DIST_DIR="${DIST_DIR:-$REPO_ROOT/dist}"
LICENSE_FILE="${PULSEX_LICENSE_FILE:-$REPO_ROOT/LICENSE}"
SOURCE_DATE_EPOCH="${SOURCE_DATE_EPOCH:-$(git log -1 --format=%ct 2>/dev/null || echo 1765584000)}"
export SOURCE_DATE_EPOCH
export LC_ALL=C
umask 022

canonicalize_path() {
  if command -v realpath >/dev/null 2>&1; then
    realpath -m -- "$1"
  elif command -v readlink >/dev/null 2>&1; then
    readlink -m -- "$1"
  else
    printf '%s\n' "$1"
  fi
}

validate_dist_dir() {
  local raw="$1"
  local bundle_raw="$2"
  local nl cr canon_dist canon_bundle canon_repo canon_home

  nl="$(printf '\n_')"
  nl="${nl%_}"
  cr="$(printf '\r')"

  if [ -z "$raw" ]; then
    echo "ERROR: DIST_DIR must not be empty." >&2
    exit 1
  fi
  case "$raw" in
    *"$nl"*|*"$cr"*)
      echo "ERROR: DIST_DIR must not contain newline or carriage-return characters." >&2
      exit 1
      ;;
  esac
  case "$raw" in
    /*) ;;
    *)
      echo "ERROR: DIST_DIR must be an absolute path (got: $raw)." >&2
      exit 1
      ;;
  esac
  case "/$raw/" in
    *"/../"*|*"/./"*)
      echo "ERROR: DIST_DIR must not contain relative '.' or '..' segments (got: $raw)." >&2
      exit 1
      ;;
  esac
  if [ -L "$raw" ]; then
    echo "ERROR: Refusing to use symbolic link as DIST_DIR: $raw" >&2
    exit 1
  fi
  if [ -e "$raw" ] && [ ! -d "$raw" ]; then
    echo "ERROR: DIST_DIR exists and is not a directory: $raw" >&2
    exit 1
  fi

  canon_dist="$(canonicalize_path "$raw")"
  canon_bundle="$(canonicalize_path "$bundle_raw")"
  canon_repo="$(canonicalize_path "$REPO_ROOT")"
  canon_home=""
  if [ -n "${HOME:-}" ]; then
    canon_home="$(canonicalize_path "$HOME")"
  fi

  if [ "$canon_dist" = "/" ] || \
     [ "$canon_dist" = "$canon_repo" ] || \
     { [ -n "$canon_home" ] && [ "$canon_dist" = "$canon_home" ]; }; then
    echo "ERROR: Refusing unsafe DIST_DIR target: $canon_dist" >&2
    exit 1
  fi

  if [ "$canon_dist" = "$canon_bundle" ] || \
     [[ "$canon_dist" == "$canon_bundle/"* ]] || \
     [[ "$canon_bundle" == "$canon_dist/"* ]]; then
    echo "ERROR: DIST_DIR ($canon_dist) must not overlap BUNDLE_DIR ($canon_bundle)." >&2
    exit 1
  fi
}

validate_license_identity() {
  local failed=0
  local copyright_lines=""
  local line stripped

  if [ ! -f "$LICENSE_FILE" ] || [ ! -r "$LICENSE_FILE" ]; then
    echo "ERROR: Release identity check failed: LICENSE file unreadable at $LICENSE_FILE" >&2
    return 1
  fi

  copyright_lines="$(grep -Ei '^[[:space:]]*Copyright\b' "$LICENSE_FILE" || true)"
  if [ -z "$copyright_lines" ]; then
    echo "ERROR: Release identity check failed: LICENSE contains no Copyright line." >&2
    return 1
  fi

  if grep -Eqi 'example\.invalid|\[copyright[[:space:]]+holder|placeholder' "$LICENSE_FILE"; then
    echo "ERROR: Release identity check failed: LICENSE still contains placeholder text." >&2
    return 1
  fi

  while IFS= read -r line; do
    [ -z "$line" ] && continue
    if printf '%s\n' "$line" | grep -Eqi '\[|\]|copyright[[:space:]]+holder|confirm|placeholder|\btbd\b|\btodo\b|example\.(invalid|com|org)|noreply@|your[[:space:]]+name|owner[[:space:]]+name|author[[:space:]]+name'; then
      echo "ERROR: Release identity check failed: LICENSE copyright holder still contains an unconfirmed placeholder." >&2
      failed=1
      continue
    fi
    stripped="$(printf '%s' "$line" | awk '{
      s = $0
      sub(/^[[:space:]]*[Cc][Oo][Pp][Yy][Rr][Ii][Gg][Hh][Tt][[:space:]]*/, "", s)
      sub(/^(\([Cc]\)|\302\251)[[:space:]]*/, "", s)
      while (s ~ /^([0-9]{4})([[:space:]]*([-,]|\342\200\223|\342\200\224)[[:space:]]*([0-9]{4}|[Pp][Rr][Ee][Ss][Ee][Nn][Tt]))?[[:space:]]*/) {
        sub(/^([0-9]{4})([[:space:]]*([-,]|\342\200\223|\342\200\224)[[:space:]]*([0-9]{4}|[Pp][Rr][Ee][Ss][Ee][Nn][Tt]))?[[:space:]]*/, "", s)
      }
      gsub(/^[,.:;[:space:]\-]+|[,.:;[:space:]\-]+$/, "", s)
      print s
    }')"
    if ! printf '%s' "$stripped" | grep -Eq '[[:alpha:]].*[[:alpha:]]'; then
      echo "ERROR: Release identity check failed: LICENSE Copyright line is missing a copyright holder name ($line)." >&2
      failed=1
    fi
  done <<EOF
$copyright_lines
EOF

  return "$failed"
}

validate_dist_dir "$DIST_DIR" "$BUNDLE_DIR"

if [ ! -f "$LICENSE_FILE" ] || [ ! -r "$LICENSE_FILE" ]; then
  echo "ERROR: LICENSE file unreadable at $LICENSE_FILE" >&2
  exit 1
fi

if [ "${REQUIRE_RELEASE_IDENTITY:-0}" = "1" ]; then
  if ! validate_license_identity; then
    exit 1
  fi
fi

if [ ! -x "$BUNDLE_DIR/pulse_x" ]; then
  echo "ERROR: Build Linux release bundle first (flutter build linux --release)." >&2
  exit 1
fi

APPDIR="$DIST_DIR/PulseX.AppDir"
OUT_APPIMAGE="$DIST_DIR/Pulse_X-${RAW_VERSION}-x86_64.AppImage"
APPIMAGETOOL_BIN="${APPIMAGETOOL:-$(command -v appimagetool || true)}"
WILL_BUILD_APPIMAGE=0
if [ -n "$APPIMAGETOOL_BIN" ] && [ -x "$APPIMAGETOOL_BIN" ]; then
  WILL_BUILD_APPIMAGE=1
fi

# Preflight target paths before staging or creating anything in DIST_DIR.
if [ "$WILL_BUILD_APPIMAGE" = "1" ]; then
  if [ -L "$OUT_APPIMAGE" ] || [ -d "$OUT_APPIMAGE" ]; then
    echo "ERROR: Refusing to overwrite symbolic link or directory at $OUT_APPIMAGE" >&2
    exit 1
  fi
else
  if [ -L "$APPDIR" ]; then
    echo "ERROR: Refusing to overwrite symbolic link at $APPDIR" >&2
    exit 1
  fi
  if [ -e "$APPDIR" ] && [ ! -d "$APPDIR" ]; then
    echo "ERROR: Refusing to overwrite non-directory at $APPDIR" >&2
    exit 1
  fi
  if [ -d "$APPDIR" ]; then
    if [ ! -f "$APPDIR/.pulsex-managed-appdir" ] || \
       [ -L "$APPDIR/.pulsex-managed-appdir" ] || \
       ! grep -qx 'X-PulseX-Managed=true' "$APPDIR/.pulsex-managed-appdir"; then
      echo "ERROR: Refusing to overwrite existing non-managed directory at $APPDIR" >&2
      exit 1
    fi
  fi
fi

STAGE_ROOT="$(mktemp -d "${TMPDIR:-/tmp}/pulsex-appdir-stage.XXXXXX")"
TMP_PUBLISH_DIR=""
TMP_PUBLISH_FILE=""
cleanup() {
  rm -rf "$STAGE_ROOT"
  if [ -n "$TMP_PUBLISH_DIR" ] && [ -e "$TMP_PUBLISH_DIR" ]; then
    rm -rf "$TMP_PUBLISH_DIR"
  fi
  if [ -n "$TMP_PUBLISH_FILE" ] && [ -e "$TMP_PUBLISH_FILE" ]; then
    rm -f "$TMP_PUBLISH_FILE"
  fi
}
trap cleanup EXIT

STAGE_APPDIR="$STAGE_ROOT/PulseX.AppDir"
mkdir -p "$STAGE_APPDIR/usr/bin" \
         "$STAGE_APPDIR/usr/lib/pulse-x" \
         "$STAGE_APPDIR/usr/share/applications" \
         "$STAGE_APPDIR/usr/share/metainfo" \
         "$STAGE_APPDIR/usr/share/icons/hicolor/scalable/apps"

cp -a "$BUNDLE_DIR/." "$STAGE_APPDIR/usr/lib/pulse-x/"
cp "$LICENSE_FILE" "$STAGE_APPDIR/usr/lib/pulse-x/LICENSE"
cp "$REPO_ROOT/THIRD-PARTY-NOTICES.md" "$STAGE_APPDIR/usr/lib/pulse-x/"
cp -a "$PKG_DIR/icons/hicolor/." "$STAGE_APPDIR/usr/share/icons/hicolor/"
cp "$PKG_DIR/icons/scalable/pulse-x.svg" "$STAGE_APPDIR/usr/share/icons/hicolor/scalable/apps/pulse-x.svg"
cp "$PKG_DIR/icons/hicolor/256x256/apps/pulse-x.png" "$STAGE_APPDIR/pulse-x.png"
ln -sf pulse-x.png "$STAGE_APPDIR/.DirIcon"

cat <<'EOF' > "$STAGE_APPDIR/.pulsex-managed-appdir"
X-PulseX-Managed=true
AppId=io.pulsex.PulseX
EOF

# Provide a matching relative launcher at usr/bin/pulse-x so Exec=pulse-x and
# <binary>pulse-x</binary> resolve inside the AppDir without host PATH entries.
cat <<'EOF' > "$STAGE_APPDIR/usr/bin/pulse-x"
#!/bin/sh
set -eu
HERE="$(CDPATH= cd -- "$(dirname -- "$0")" && pwd)"
exec "$HERE/../lib/pulse-x/pulse_x" "$@"
EOF

sed 's|^Exec=.*|Exec=pulse-x|' "$PKG_DIR/io.pulsex.PulseX.desktop" > "$STAGE_APPDIR/io.pulsex.PulseX.desktop"
cp "$STAGE_APPDIR/io.pulsex.PulseX.desktop" "$STAGE_APPDIR/usr/share/applications/io.pulsex.PulseX.desktop"
cp "$PKG_DIR/io.pulsex.PulseX.metainfo.xml" "$STAGE_APPDIR/usr/share/metainfo/io.pulsex.PulseX.metainfo.xml"

cat <<'EOF' > "$STAGE_APPDIR/AppRun"
#!/bin/sh
set -eu
HERE="$(CDPATH= cd -- "$(dirname -- "$0")" && pwd)"
PATH="$HERE/usr/bin:${PATH:-/usr/bin:/bin}"
export PATH
exec "$HERE/usr/bin/pulse-x" "$@"
EOF

find "$STAGE_APPDIR" -type d -exec chmod 0755 {} +
find "$STAGE_APPDIR" -type f -exec chmod 0644 {} +
chmod 0755 "$STAGE_APPDIR/AppRun" "$STAGE_APPDIR/usr/bin/pulse-x" "$STAGE_APPDIR/usr/lib/pulse-x/pulse_x"
find "$STAGE_APPDIR" -exec touch -h -d "@${SOURCE_DATE_EPOCH}" {} +

mkdir -p "$DIST_DIR"

if [ "$WILL_BUILD_APPIMAGE" = "1" ]; then
  STAGE_APPIMAGE="$STAGE_ROOT/Pulse_X-${RAW_VERSION}-x86_64.AppImage"
  echo "==> Building AppImage: $(basename "$OUT_APPIMAGE")"
  ARCH=x86_64 "$APPIMAGETOOL_BIN" "$STAGE_APPDIR" "$STAGE_APPIMAGE"
  TMP_PUBLISH_FILE="$(mktemp "$DIST_DIR/.pulsex-appimage.XXXXXX")"
  cp "$STAGE_APPIMAGE" "$TMP_PUBLISH_FILE"
  chmod 0755 "$TMP_PUBLISH_FILE"
  mv -f "$TMP_PUBLISH_FILE" "$OUT_APPIMAGE"
  TMP_PUBLISH_FILE=""
else
  TMP_PUBLISH_DIR="$(mktemp -d "$DIST_DIR/.PulseX.AppDir.XXXXXX")"
  cp -a "$STAGE_APPDIR/." "$TMP_PUBLISH_DIR/"
  touch -h -d "@${SOURCE_DATE_EPOCH}" "$TMP_PUBLISH_DIR"
  if [ -d "$APPDIR" ]; then
    OLD_BACKUP="$(mktemp -d "$DIST_DIR/.PulseX.AppDir.old.XXXXXX")"
    rmdir "$OLD_BACKUP"
    mv "$APPDIR" "$OLD_BACKUP"
    mv "$TMP_PUBLISH_DIR" "$APPDIR"
    TMP_PUBLISH_DIR=""
    rm -rf "$OLD_BACKUP"
  else
    mv "$TMP_PUBLISH_DIR" "$APPDIR"
    TMP_PUBLISH_DIR=""
  fi
  echo "INFO: appimagetool not found in PATH; staged AppDir only at $APPDIR (no .AppImage produced)."
  echo "      To package the AppImage, install appimagetool and run:"
  echo "      ARCH=x86_64 appimagetool $APPDIR $OUT_APPIMAGE"
fi
