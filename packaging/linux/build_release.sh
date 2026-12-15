#!/usr/bin/env bash
set -euo pipefail

# Deterministic Linux x86-64 release packager for Pulse X.
# Produces (inside DIST_DIR without deleting unrelated files):
#   - <DIST_DIR>/pulse-x_<version>_amd64.deb
#   - <DIST_DIR>/pulse-x-<version>-linux-x86_64.tar.gz
#   - <DIST_DIR>/PulseX.AppDir/ (or Pulse_X-<version>-x86_64.AppImage when appimagetool is installed)
#   - <DIST_DIR>/SHA256SUMS.txt
#
# Normalizes archive ownership (0:0 numeric-only, never leaking builder account),
# permissions, sorting, and timestamps via SOURCE_DATE_EPOCH.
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

# Deterministic timestamp for reproducible tar, gzip, and dpkg-deb artifacts.
SOURCE_DATE_EPOCH="${SOURCE_DATE_EPOCH:-$(git log -1 --format=%ct 2>/dev/null || echo 1765584000)}"
export SOURCE_DATE_EPOCH
export LC_ALL=C
umask 022

# Debian prerelease version ordering: 1.0.0-beta.1 -> 1.0.0~beta.1-1
DEB_VERSION="${RAW_VERSION/-/\~}-1"
ARCH="amd64"
BUNDLE_DIR="${BUNDLE_DIR:-$REPO_ROOT/build/linux/x64/release/bundle}"
DIST_DIR="${DIST_DIR:-$REPO_ROOT/dist}"
PKG_DIR="$REPO_ROOT/packaging/linux"
LICENSE_FILE="${PULSEX_LICENSE_FILE:-$REPO_ROOT/LICENSE}"
DEB_MAINTAINER="${PULSEX_DEB_MAINTAINER:-Tommy Chapman (Cyb3rCricket) <cyb3rcricket@proton.me>}"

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

# Release identity guard (PX-DOC-001): independently validate copyright holder in
# LICENSE (including rejecting holderless Copyright lines) and Debian Maintainer
# so neither placeholder can slip through, and propagate the same authoritative
# LICENSE_FILE to .tar.gz, .deb, and AppDir/AppImage.
validate_release_identity() {
  local failed=0
  local copyright_lines=""
  local line stripped

  if [ ! -f "$LICENSE_FILE" ] || [ ! -r "$LICENSE_FILE" ]; then
    echo "ERROR: Release identity check failed: LICENSE file unreadable at $LICENSE_FILE" >&2
    failed=1
  else
    copyright_lines="$(grep -Ei '^[[:space:]]*Copyright\b' "$LICENSE_FILE" || true)"
    if [ -z "$copyright_lines" ]; then
      echo "ERROR: Release identity check failed: LICENSE contains no Copyright line." >&2
      failed=1
    elif grep -Eqi 'example\.invalid|\[copyright[[:space:]]+holder|placeholder' "$LICENSE_FILE"; then
      echo "ERROR: Release identity check failed: LICENSE still contains placeholder text." >&2
      failed=1
    else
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
    fi
  fi

  if [ -z "$DEB_MAINTAINER" ]; then
    echo "ERROR: Release identity check failed: PULSEX_DEB_MAINTAINER is empty." >&2
    failed=1
  elif printf '%s' "$DEB_MAINTAINER" | grep -Eqi '\[|\]|example\.(invalid|com|org)|noreply@|placeholder|confirm|\btbd\b|\btodo\b'; then
    echo "ERROR: Release identity check failed: Maintainer still contains an unconfirmed placeholder ($DEB_MAINTAINER)." >&2
    failed=1
  elif ! printf '%s' "$DEB_MAINTAINER" | grep -Eq '^[^<>]+ <[^[:space:]<>@]+@[^[:space:]<>@]+\.[^[:space:]<>@]+>$'; then
    echo "ERROR: Release identity check failed: Maintainer must use 'Name <email@domain>' format ($DEB_MAINTAINER)." >&2
    failed=1
  fi

  if [ "$failed" != "0" ]; then
    exit 1
  fi
}

validate_dist_dir "$DIST_DIR" "$BUNDLE_DIR"

if [ ! -f "$LICENSE_FILE" ] || [ ! -r "$LICENSE_FILE" ]; then
  echo "ERROR: LICENSE file unreadable at $LICENSE_FILE" >&2
  exit 1
fi

if [ "${REQUIRE_RELEASE_IDENTITY:-0}" = "1" ]; then
  validate_release_identity
fi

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
if command -v appstreamcli >/dev/null 2>&1; then
  appstreamcli validate --no-net "$PKG_DIR/io.pulsex.PulseX.metainfo.xml"
fi

# Derive minimum required GLIBC version from shipped ELFs (PX-PKG-005).
derive_min_glibc() {
  local max_ver=""
  if command -v readelf >/dev/null 2>&1; then
    max_ver="$(
      {
        readelf -V "$BUNDLE_DIR/pulse_x" 2>/dev/null || true
        for so in "$BUNDLE_DIR"/lib/*.so; do
          [ -f "$so" ] && readelf -V "$so" 2>/dev/null || true
        done
      } | grep -oE 'GLIBC_[0-9]+\.[0-9]+(\.[0-9]+)?' \
        | sed 's/^GLIBC_//' \
        | sort -V \
        | tail -n 1
    )"
  fi
  if [ -z "$max_ver" ]; then
    max_ver="2.34"
  fi
  printf '%s' "$max_ver"
}

MIN_GLIBC="$(derive_min_glibc)"

TAR_NAME="pulse-x-${RAW_VERSION}-linux-x86_64"
TAR_OUT="$DIST_DIR/${TAR_NAME}.tar.gz"
DEB_NAME="pulse-x_${RAW_VERSION}_${ARCH}.deb"
DEB_OUT="$DIST_DIR/${DEB_NAME}"
SUMS_OUT="$DIST_DIR/SHA256SUMS.txt"
APPIMAGE_NAME="Pulse_X-${RAW_VERSION}-x86_64.AppImage"
APPIMAGE_OUT="$DIST_DIR/${APPIMAGE_NAME}"
APPDIR_OUT="$DIST_DIR/PulseX.AppDir"

# Preflight all known publish targets before building or mutating DIST_DIR.
preflight_regular_target() {
  local target="$1"
  if [ -L "$target" ]; then
    echo "ERROR: Refusing to overwrite symbolic link at $target" >&2
    exit 1
  fi
  if [ -e "$target" ] && [ ! -f "$target" ]; then
    echo "ERROR: Refusing to overwrite non-regular file at $target" >&2
    exit 1
  fi
}

preflight_regular_target "$TAR_OUT"
preflight_regular_target "$DEB_OUT"
preflight_regular_target "$SUMS_OUT"

APPIMAGETOOL_BIN="${APPIMAGETOOL:-$(command -v appimagetool || true)}"
WILL_BUILD_APPIMAGE=0
if [ -n "$APPIMAGETOOL_BIN" ] && [ -x "$APPIMAGETOOL_BIN" ]; then
  WILL_BUILD_APPIMAGE=1
  preflight_regular_target "$APPIMAGE_OUT"
else
  if [ -L "$APPDIR_OUT" ]; then
    echo "ERROR: Refusing to overwrite symbolic link at $APPDIR_OUT" >&2
    exit 1
  fi
  if [ -e "$APPDIR_OUT" ] && [ ! -d "$APPDIR_OUT" ]; then
    echo "ERROR: Refusing to overwrite non-directory at $APPDIR_OUT" >&2
    exit 1
  fi
  if [ -d "$APPDIR_OUT" ]; then
    if [ ! -f "$APPDIR_OUT/.pulsex-managed-appdir" ] || \
       [ -L "$APPDIR_OUT/.pulsex-managed-appdir" ] || \
       ! grep -qx 'X-PulseX-Managed=true' "$APPDIR_OUT/.pulsex-managed-appdir"; then
      echo "ERROR: Refusing to overwrite existing non-managed directory at $APPDIR_OUT" >&2
      exit 1
    fi
  fi
fi

# Build all artifacts inside a private temporary staging root (never rm -rf DIST_DIR).
STAGE_ROOT="$(mktemp -d "${TMPDIR:-/tmp}/pulsex-release-stage.XXXXXX")"
TMP_PUBLISH_FILE=""
cleanup() {
  rm -rf "$STAGE_ROOT"
  if [ -n "$TMP_PUBLISH_FILE" ] && [ -e "$TMP_PUBLISH_FILE" ]; then
    rm -f "$TMP_PUBLISH_FILE"
  fi
}
trap cleanup EXIT

publish_regular_file() {
  local src="$1"
  local dst="$2"
  local mode="${3:-0644}"
  preflight_regular_target "$dst"
  TMP_PUBLISH_FILE="$(mktemp "$DIST_DIR/.pulsex-pub.XXXXXX")"
  cp "$src" "$TMP_PUBLISH_FILE"
  chmod "$mode" "$TMP_PUBLISH_FILE"
  mv -f "$TMP_PUBLISH_FILE" "$dst"
  TMP_PUBLISH_FILE=""
}

# ==============================================================================
# 1. Portable .tar.gz bundle (normalized ownership, modes, ordering, mtimes)
# ==============================================================================
TAR_STAGE="$STAGE_ROOT/$TAR_NAME"
mkdir -p "$TAR_STAGE/bin" \
         "$TAR_STAGE/share/applications" \
         "$TAR_STAGE/share/metainfo" \
         "$TAR_STAGE/share/icons/hicolor/scalable/apps"

cp -a "$BUNDLE_DIR/." "$TAR_STAGE/bin/"
cp -a "$PKG_DIR/icons/hicolor/." "$TAR_STAGE/share/icons/hicolor/"
cp "$PKG_DIR/icons/scalable/pulse-x.svg" "$TAR_STAGE/share/icons/hicolor/scalable/apps/pulse-x.svg"
cp "$PKG_DIR/io.pulsex.PulseX.desktop" "$TAR_STAGE/share/applications/io.pulsex.PulseX.desktop"
cp "$PKG_DIR/io.pulsex.PulseX.metainfo.xml" "$TAR_STAGE/share/metainfo/io.pulsex.PulseX.metainfo.xml"
cp "$LICENSE_FILE" "$TAR_STAGE/LICENSE"
cp "$REPO_ROOT/THIRD-PARTY-NOTICES.md" "$REPO_ROOT/README.md" "$TAR_STAGE/"

# Space-safe portable launcher
cat <<'EOF' > "$TAR_STAGE/pulse-x"
#!/bin/sh
set -eu
SCRIPT_DIR="$(CDPATH= cd -- "$(dirname -- "$0")" && pwd)"
exec "$SCRIPT_DIR/bin/pulse_x" "$@"
EOF

# User-level menu registration helper (preflights ALL target paths before
# creating or modifying any file; refuses symlinks, foreign icons/entries,
# and locally modified icons; records managed icon SHA-256 hashes).
cat <<'EOF' > "$TAR_STAGE/install-user.sh"
#!/bin/sh
set -eu
SCRIPT_DIR="$(CDPATH= cd -- "$(dirname -- "$0")" && pwd)"
DATA_HOME="${XDG_DATA_HOME:-$HOME/.local/share}"
APP_DIR="$DATA_HOME/applications"
ICON_DIR="$DATA_HOME/icons/hicolor"
DESKTOP_TARGET="$APP_DIR/io.pulsex.PulseX.desktop"

# Reject unrepresentable control characters (newlines / CR) before changing anything.
NL="$(printf '\n_')"
NL="${NL%_}"
CR="$(printf '\r')"
case "$SCRIPT_DIR" in
  *"$NL"*|*"$CR"*)
    echo "ERROR: Installation directory path contains newline or carriage-return characters, which cannot be safely represented in a desktop entry." >&2
    exit 1
    ;;
esac

file_sha256() {
  if command -v sha256sum >/dev/null 2>&1; then
    sha256sum "$1" | awk '{print $1}'
  elif command -v openssl >/dev/null 2>&1; then
    openssl dgst -sha256 "$1" | awk '{print $NF}'
  else
    echo "ERROR: Neither sha256sum nor openssl is available to verify icon integrity." >&2
    exit 1
  fi
}

recorded_icon_hash() {
  key="$1"
  awk -F= -v k="X-PulseX-Icon-SHA256-$key" '$1 == k { print $2; exit }' "$DESKTOP_TARGET"
}

# Build icon manifest list using constant relative paths ("key|src_rel|dst_rel_dir|dst_name")
# so special characters (including '|') in SCRIPT_DIR or XDG_DATA_HOME cannot break parsing.
ICON_SPECS=""
add_icon_spec() {
  key="$1"
  src_rel="$2"
  dst_rel_dir="$3"
  dst_name="$4"
  if [ ! -f "$SCRIPT_DIR/$src_rel" ] || [ ! -r "$SCRIPT_DIR/$src_rel" ]; then
    echo "ERROR: Required icon source missing or unreadable: $SCRIPT_DIR/$src_rel" >&2
    exit 1
  fi
  if [ -z "$ICON_SPECS" ]; then
    ICON_SPECS="$key|$src_rel|$dst_rel_dir|$dst_name"
  else
    ICON_SPECS="$ICON_SPECS
$key|$src_rel|$dst_rel_dir|$dst_name"
  fi
}

add_icon_spec "scalable" \
  "share/icons/hicolor/scalable/apps/pulse-x.svg" \
  "scalable/apps" \
  "pulse-x.svg"
for sz in 16x16 32x32 48x48 64x64 128x128 256x256 512x512; do
  if [ -f "$SCRIPT_DIR/share/icons/hicolor/$sz/apps/pulse-x.png" ]; then
    add_icon_spec "$sz" \
      "share/icons/hicolor/$sz/apps/pulse-x.png" \
      "$sz/apps" \
      "pulse-x.png"
  fi
done

# ------------------------------------------------------------------------------
# Preflight phase: verify EVERY ancestor directory type and EVERY target file
# BEFORE creating or modifying any file in XDG_DATA_HOME.
# ------------------------------------------------------------------------------
preflight_dir_component() {
  dir_path="$1"
  allow_symlink_to_dir="$2"
  if [ -L "$dir_path" ]; then
    if [ "$allow_symlink_to_dir" != "1" ]; then
      echo "ERROR: Refusing to traverse symbolic link directory at $dir_path" >&2
      exit 1
    fi
    if [ ! -d "$dir_path" ]; then
      echo "ERROR: Expected directory at $dir_path, found non-directory symbolic link." >&2
      exit 1
    fi
  elif [ -e "$dir_path" ] && [ ! -d "$dir_path" ]; then
    echo "ERROR: Expected directory at $dir_path, found non-directory." >&2
    exit 1
  fi
}

preflight_ancestor_writable() {
  probe="$1"
  while [ ! -e "$probe" ] && [ ! -L "$probe" ]; do
    parent="$(dirname -- "$probe")"
    if [ "$parent" = "$probe" ]; then
      break
    fi
    probe="$parent"
  done
  if [ -d "$probe" ] && [ ! -w "$probe" ]; then
    echo "ERROR: Directory is not writable: $probe" >&2
    exit 1
  fi
}

preflight_dir_component "$DATA_HOME" 1
preflight_dir_component "$APP_DIR" 1
preflight_ancestor_writable "$APP_DIR"
preflight_dir_component "$DATA_HOME/icons" 1
preflight_dir_component "$ICON_DIR" 1

if [ -L "$DESKTOP_TARGET" ]; then
  echo "ERROR: Refusing to overwrite symbolic link at $DESKTOP_TARGET" >&2
  exit 1
fi
if [ -e "$DESKTOP_TARGET" ] && [ ! -f "$DESKTOP_TARGET" ]; then
  echo "ERROR: Refusing to overwrite non-regular file at $DESKTOP_TARGET" >&2
  exit 1
fi

HAS_MANAGED_DESKTOP=0
if [ -f "$DESKTOP_TARGET" ]; then
  if ! grep -qx 'X-PulseX-Managed=true' "$DESKTOP_TARGET"; then
    echo "ERROR: Refusing to overwrite existing non-managed desktop entry at $DESKTOP_TARGET" >&2
    exit 1
  fi
  HAS_MANAGED_DESKTOP=1
fi

ICON_HASH_LINES=""
OLD_IFS="$IFS"
IFS='
'
for spec in $ICON_SPECS; do
  IFS="$OLD_IFS"
  key="$(printf '%s' "$spec" | cut -d'|' -f1)"
  src="$SCRIPT_DIR/$(printf '%s' "$spec" | cut -d'|' -f2)"
  dst_rel_dir="$(printf '%s' "$spec" | cut -d'|' -f3)"
  dst_dir="$ICON_DIR/$dst_rel_dir"
  dst_name="$(printf '%s' "$spec" | cut -d'|' -f4)"
  dst="$dst_dir/$dst_name"

  # Preflight every subdirectory component under hicolor (e.g. 256x256 and 256x256/apps).
  sub_parent="$(dirname -- "$dst_rel_dir")"
  if [ "$sub_parent" != "." ] && [ -n "$sub_parent" ]; then
    preflight_dir_component "$ICON_DIR/$sub_parent" 0
  fi
  preflight_dir_component "$dst_dir" 0
  preflight_ancestor_writable "$dst_dir"

  if [ -L "$dst" ]; then
    echo "ERROR: Refusing to overwrite symbolic link at $dst" >&2
    exit 1
  fi
  if [ -e "$dst" ] && [ ! -f "$dst" ]; then
    echo "ERROR: Refusing to overwrite non-regular file at $dst" >&2
    exit 1
  fi

  src_hash="$(file_sha256 "$src")"

  if [ -f "$dst" ]; then
    if [ "$HAS_MANAGED_DESKTOP" != "1" ]; then
      echo "ERROR: Refusing to overwrite pre-existing unmanaged icon at $dst (no Pulse X-managed desktop entry present)." >&2
      exit 1
    fi
    cur_hash="$(file_sha256 "$dst")"
    rec_hash="$(recorded_icon_hash "$key")"
    if [ -n "$rec_hash" ]; then
      if [ "$cur_hash" != "$rec_hash" ]; then
        echo "ERROR: Refusing to overwrite locally modified or foreign icon at $dst." >&2
        exit 1
      fi
    else
      if [ "$cur_hash" != "$src_hash" ]; then
        echo "ERROR: Refusing to overwrite unrecognized icon at $dst." >&2
        exit 1
      fi
    fi
  fi

  if [ -z "$ICON_HASH_LINES" ]; then
    ICON_HASH_LINES="X-PulseX-Icon-SHA256-$key=$src_hash"
  else
    ICON_HASH_LINES="$ICON_HASH_LINES
X-PulseX-Icon-SHA256-$key=$src_hash"
  fi
  IFS='
'
done
IFS="$OLD_IFS"

# Stage and validate the desktop entry in a private temporary directory BEFORE
# creating any directories or files inside XDG_DATA_HOME.
WORK_TMP="$(mktemp -d "${TMPDIR:-/tmp}/pulsex-install.XXXXXX")"
BACKUP_DIR="$WORK_TMP/backups"
mkdir -p "$BACKUP_DIR"
STAGED_TARGET_TMP=""
COMMIT_SUCCEEDED=0
RB_COUNT=0

record_rmdir() {
  RB_COUNT=$((RB_COUNT + 1))
  printf 'RMDIR' > "$BACKUP_DIR/op.$RB_COUNT"
  printf '%s' "$1" > "$BACKUP_DIR/dst.$RB_COUNT"
}

record_file_change() {
  target="$1"
  RB_COUNT=$((RB_COUNT + 1))
  if [ -f "$target" ]; then
    cp -p "$target" "$BACKUP_DIR/bak.$RB_COUNT"
    printf 'RESTORE' > "$BACKUP_DIR/op.$RB_COUNT"
  else
    printf 'DELETE' > "$BACKUP_DIR/op.$RB_COUNT"
  fi
  printf '%s' "$target" > "$BACKUP_DIR/dst.$RB_COUNT"
}

ensure_dir_tracked() {
  target_dir="$1"
  if [ -d "$target_dir" ]; then
    return 0
  fi
  # Walk up to find missing components and create top-down while recording each
  # newly created directory for reverse-order rollback.
  missing_count=0
  cur="$target_dir"
  while [ ! -d "$cur" ]; do
    missing_count=$((missing_count + 1))
    printf '%s' "$cur" > "$BACKUP_DIR/mk.$missing_count"
    parent="$(dirname -- "$cur")"
    if [ "$parent" = "$cur" ]; then
      break
    fi
    cur="$parent"
  done
  idx="$missing_count"
  while [ "$idx" -ge 1 ]; do
    to_make="$(cat "$BACKUP_DIR/mk.$idx")"
    if [ ! -d "$to_make" ]; then
      mkdir "$to_make"
      record_rmdir "$to_make"
    fi
    idx=$((idx - 1))
  done
}

rollback_changes() {
  i="$RB_COUNT"
  while [ "$i" -ge 1 ]; do
    op="$(cat "$BACKUP_DIR/op.$i" 2>/dev/null || true)"
    dst="$(cat "$BACKUP_DIR/dst.$i" 2>/dev/null || true)"
    if [ "$op" = "RESTORE" ] && [ -f "$BACKUP_DIR/bak.$i" ] && [ -n "$dst" ]; then
      dst_dir="$(dirname -- "$dst")"
      if [ -d "$dst_dir" ]; then
        rb_tmp="$(mktemp "$dst_dir/.pulse-x-rb.XXXXXX" 2>/dev/null || true)"
        if [ -n "$rb_tmp" ]; then
          if cat "$BACKUP_DIR/bak.$i" > "$rb_tmp" 2>/dev/null && chmod 0644 "$rb_tmp" 2>/dev/null; then
            mv -f "$rb_tmp" "$dst" 2>/dev/null || rm -f "$rb_tmp"
          else
            rm -f "$rb_tmp"
          fi
        fi
      fi
    elif [ "$op" = "DELETE" ] && [ -n "$dst" ]; then
      rm -f "$dst" 2>/dev/null || true
    elif [ "$op" = "RMDIR" ] && [ -n "$dst" ]; then
      rmdir "$dst" 2>/dev/null || true
    fi
    i=$((i - 1))
  done
}

cleanup_tmp() {
  if [ -n "$STAGED_TARGET_TMP" ] && [ -e "$STAGED_TARGET_TMP" ]; then
    rm -f "$STAGED_TARGET_TMP" 2>/dev/null || true
  fi
  if [ "$COMMIT_SUCCEEDED" != "1" ] && [ "$RB_COUNT" -gt 0 ]; then
    rollback_changes
  fi
  rm -rf "$WORK_TMP"
}
trap cleanup_tmp EXIT INT TERM

STAGED_DESKTOP="$WORK_TMP/io.pulsex.PulseX.desktop"
PULSEX_RAW_EXEC="$SCRIPT_DIR/pulse-x"
PULSEX_INSTALL_ROOT="$SCRIPT_DIR"
PULSEX_ICON_HASH_LINES="$ICON_HASH_LINES"
export PULSEX_RAW_EXEC PULSEX_INSTALL_ROOT PULSEX_ICON_HASH_LINES

awk '
BEGIN {
  raw = ENVIRON["PULSEX_RAW_EXEC"]
  root = ENVIRON["PULSEX_INSTALL_ROOT"]
  hashes = ENVIRON["PULSEX_ICON_HASH_LINES"]
  out = ""
  n = length(raw)
  for (i = 1; i <= n; i++) {
    c = substr(raw, i, 1)
    if (c == "%") {
      out = out "%%"
    } else if (c == "\\") {
      out = out "\\\\"
    } else if (c == "\"") {
      out = out "\\\""
    } else if (c == "$") {
      out = out "\\$"
    } else if (c == "`") {
      out = out "\\`"
    } else {
      out = out c
    }
  }
  exec_line = "Exec=\"" out "\""
}
/^Exec=/ { print exec_line; next }
/^X-PulseX-Managed=/ { next }
/^X-PulseX-Install-Root=/ { next }
/^X-PulseX-Icon-SHA256-/ { next }
{ print }
END {
  print "X-PulseX-Managed=true"
  print "X-PulseX-Install-Root=" root
  if (length(hashes) > 0) {
    print hashes
  }
}
' "$SCRIPT_DIR/share/applications/io.pulsex.PulseX.desktop" > "$STAGED_DESKTOP"

if command -v desktop-file-validate >/dev/null 2>&1; then
  desktop-file-validate "$STAGED_DESKTOP"
fi

# ------------------------------------------------------------------------------
# Commit phase: all preflight checks passed. Track every mutation so any mid-run
# error rolls back completely (deleting new files/dirs or restoring prior owned
# files) without leaving partial unmanaged artifacts.
# ------------------------------------------------------------------------------
ensure_dir_tracked "$APP_DIR"

OLD_IFS="$IFS"
IFS='
'
for spec in $ICON_SPECS; do
  IFS="$OLD_IFS"
  src="$SCRIPT_DIR/$(printf '%s' "$spec" | cut -d'|' -f2)"
  dst_dir="$ICON_DIR/$(printf '%s' "$spec" | cut -d'|' -f3)"
  dst_name="$(printf '%s' "$spec" | cut -d'|' -f4)"
  dst="$dst_dir/$dst_name"
  ensure_dir_tracked "$dst_dir"
  STAGED_TARGET_TMP="$(mktemp "$dst_dir/.pulse-x.XXXXXX.tmp")"
  cp "$src" "$STAGED_TARGET_TMP"
  chmod 0644 "$STAGED_TARGET_TMP"
  record_file_change "$dst"
  mv -f "$STAGED_TARGET_TMP" "$dst"
  STAGED_TARGET_TMP=""
  IFS='
'
done
IFS="$OLD_IFS"

STAGED_TARGET_TMP="$(mktemp "$APP_DIR/.io.pulsex.PulseX.XXXXXX.desktop")"
cp "$STAGED_DESKTOP" "$STAGED_TARGET_TMP"
chmod 0644 "$STAGED_TARGET_TMP"
record_file_change "$DESKTOP_TARGET"
mv -f "$STAGED_TARGET_TMP" "$DESKTOP_TARGET"
STAGED_TARGET_TMP=""
COMMIT_SUCCEEDED=1

if command -v update-desktop-database >/dev/null 2>&1; then
  update-desktop-database -q "$APP_DIR" || true
fi
if command -v gtk-update-icon-cache >/dev/null 2>&1; then
  gtk-update-icon-cache -q -t -f "$ICON_DIR" || true
fi

echo "Installed Pulse X desktop menu entry at: $DESKTOP_TARGET"
echo "User preferences and autostart settings were not modified."
EOF

# User-level menu uninstaller (removes ONLY entries owned by THIS install root
# and icons whose SHA-256 still matches Pulse X-managed hashes; preserves
# ~/.config/pulse_x/settings.json and any foreign or locally modified icons).
cat <<'EOF' > "$TAR_STAGE/uninstall-user.sh"
#!/bin/sh
set -eu
SCRIPT_DIR="$(CDPATH= cd -- "$(dirname -- "$0")" && pwd)"
DATA_HOME="${XDG_DATA_HOME:-$HOME/.local/share}"
APP_DIR="$DATA_HOME/applications"
ICON_DIR="$DATA_HOME/icons/hicolor"
DESKTOP_TARGET="$APP_DIR/io.pulsex.PulseX.desktop"

file_sha256() {
  if command -v sha256sum >/dev/null 2>&1; then
    sha256sum "$1" | awk '{print $1}'
  elif command -v openssl >/dev/null 2>&1; then
    openssl dgst -sha256 "$1" | awk '{print $NF}'
  else
    echo "ERROR: Neither sha256sum nor openssl is available to verify icon integrity." >&2
    exit 1
  fi
}

recorded_icon_hash() {
  key="$1"
  awk -F= -v k="X-PulseX-Icon-SHA256-$key" '$1 == k { print $2; exit }' "$DESKTOP_TARGET"
}

if [ -L "$DESKTOP_TARGET" ]; then
  echo "Refusing to remove symbolic link at $DESKTOP_TARGET." >&2
  exit 1
fi

if [ ! -f "$DESKTOP_TARGET" ]; then
  echo "No Pulse X user desktop entry found at $DESKTOP_TARGET."
  exit 0
fi

if ! grep -qx 'X-PulseX-Managed=true' "$DESKTOP_TARGET"; then
  echo "Desktop entry at $DESKTOP_TARGET is not managed by Pulse X; leaving it untouched." >&2
  exit 1
fi

OWNER_ROOT="$(awk -F= '/^X-PulseX-Install-Root=/ { sub(/^X-PulseX-Install-Root=/, ""); print; exit }' "$DESKTOP_TARGET")"
if [ -n "$OWNER_ROOT" ] && [ "$OWNER_ROOT" != "$SCRIPT_DIR" ]; then
  echo "Active menu registration is owned by a different Pulse X installation ($OWNER_ROOT); leaving it untouched."
  exit 0
fi

remove_verified_icon() {
  key="$1"
  dst="$2"
  shipped_src="$3"
  if [ -L "$dst" ]; then
    echo "Preserving symbolic link at $dst." >&2
    return 0
  fi
  if [ ! -f "$dst" ]; then
    return 0
  fi
  cur_hash="$(file_sha256 "$dst")"
  rec_hash="$(recorded_icon_hash "$key")"
  if [ -n "$rec_hash" ]; then
    if [ "$cur_hash" = "$rec_hash" ]; then
      rm -f "$dst"
    else
      echo "Preserving locally modified or unmanaged icon at $dst."
    fi
  elif [ -f "$shipped_src" ]; then
    src_hash="$(file_sha256 "$shipped_src")"
    if [ "$cur_hash" = "$src_hash" ]; then
      rm -f "$dst"
    else
      echo "Preserving unrecognized icon at $dst."
    fi
  else
    echo "Preserving unverified icon at $dst."
  fi
}

remove_verified_icon "scalable" \
  "$ICON_DIR/scalable/apps/pulse-x.svg" \
  "$SCRIPT_DIR/share/icons/hicolor/scalable/apps/pulse-x.svg"
for sz in 16x16 32x32 48x48 64x64 128x128 256x256 512x512; do
  remove_verified_icon "$sz" \
    "$ICON_DIR/$sz/apps/pulse-x.png" \
    "$SCRIPT_DIR/share/icons/hicolor/$sz/apps/pulse-x.png"
done

rm -f "$DESKTOP_TARGET"

if command -v update-desktop-database >/dev/null 2>&1; then
  update-desktop-database -q "$APP_DIR" || true
fi
if command -v gtk-update-icon-cache >/dev/null 2>&1; then
  gtk-update-icon-cache -q -t -f "$ICON_DIR" || true
fi
echo "Removed Pulse X user desktop launcher for $SCRIPT_DIR."
echo "Preferences in \${XDG_CONFIG_HOME:-\$HOME/.config}/pulse_x were preserved."
EOF

# Normalize all modes and mtimes before archiving (PX-PKG-001 & PX-PKG-002).
find "$TAR_STAGE" -type d -exec chmod 0755 {} +
find "$TAR_STAGE" -type f -exec chmod 0644 {} +
chmod 0755 "$TAR_STAGE/pulse-x" \
           "$TAR_STAGE/install-user.sh" \
           "$TAR_STAGE/uninstall-user.sh" \
           "$TAR_STAGE/bin/pulse_x"
find "$TAR_STAGE" -exec touch -h -d "@${SOURCE_DATE_EPOCH}" {} +

STAGE_TAR="$STAGE_ROOT/${TAR_NAME}.tar.gz"
echo "==> Creating deterministic portable archive: ${TAR_NAME}.tar.gz"
tar -C "$STAGE_ROOT" \
  --sort=name \
  --mtime="@${SOURCE_DATE_EPOCH}" \
  --owner=0 --group=0 --numeric-owner \
  --format=gnu \
  -cf - "$TAR_NAME" | gzip -n -9 > "$STAGE_TAR"

# ==============================================================================
# 2. Debian (.deb) package (Linux x86-64; GLIBC >= derived floor)
# ==============================================================================
DEB_STAGE="$STAGE_ROOT/deb_stage"
STAGE_DEB="$STAGE_ROOT/${DEB_NAME}"

mkdir -p "$DEB_STAGE/DEBIAN" \
         "$DEB_STAGE/opt/pulse-x" \
         "$DEB_STAGE/usr/bin" \
         "$DEB_STAGE/usr/share/applications" \
         "$DEB_STAGE/usr/share/metainfo" \
         "$DEB_STAGE/usr/share/icons/hicolor/scalable/apps" \
         "$DEB_STAGE/usr/share/doc/pulse-x"

cp -a "$BUNDLE_DIR/." "$DEB_STAGE/opt/pulse-x/"
cp "$LICENSE_FILE" "$DEB_STAGE/opt/pulse-x/LICENSE"
cp "$REPO_ROOT/THIRD-PARTY-NOTICES.md" "$DEB_STAGE/opt/pulse-x/"
cp -a "$PKG_DIR/icons/hicolor/." "$DEB_STAGE/usr/share/icons/hicolor/"
cp "$PKG_DIR/icons/scalable/pulse-x.svg" "$DEB_STAGE/usr/share/icons/hicolor/scalable/apps/pulse-x.svg"
cp "$PKG_DIR/io.pulsex.PulseX.desktop" "$DEB_STAGE/usr/share/applications/io.pulsex.PulseX.desktop"
cp "$PKG_DIR/io.pulsex.PulseX.metainfo.xml" "$DEB_STAGE/usr/share/metainfo/io.pulsex.PulseX.metainfo.xml"

cat <<'EOF' > "$DEB_STAGE/usr/bin/pulse-x"
#!/bin/sh
set -eu
exec "/opt/pulse-x/pulse_x" "$@"
EOF

{
  echo "Pulse X — System Control Module"
  echo "================================"
  echo
  cat "$LICENSE_FILE"
  echo
  echo "Third-Party Notices Summary:"
  echo "See /opt/pulse-x/THIRD-PARTY-NOTICES.md and /opt/pulse-x/data/flutter_assets/NOTICES.Z"
} > "$DEB_STAGE/usr/share/doc/pulse-x/copyright"

# Deterministic logical KiB size independent of build filesystem block size.
INSTALLED_SIZE_KIB="$(find "$DEB_STAGE/opt" "$DEB_STAGE/usr" -type f -printf '%s\n' | awk '{sum+=$1} END {print int((sum+1023)/1024)}')"

cat <<EOF > "$DEB_STAGE/DEBIAN/control"
Package: pulse-x
Version: ${DEB_VERSION}
Section: utils
Priority: optional
Architecture: ${ARCH}
Installed-Size: ${INSTALLED_SIZE_KIB}
Depends: libgtk-3-0t64 (>= 3.21.5) | libgtk-3-0 (>= 3.21.5), libglib2.0-0t64 (>= 2.56) | libglib2.0-0 (>= 2.56), libgdk-pixbuf-2.0-0 | libgdk-pixbuf2.0-0, libatk1.0-0t64 | libatk1.0-0, libepoxy0, libwayland-client0, libwayland-egl1, libfontconfig1, libcairo2, libpango-1.0-0, libharfbuzz0b, zlib1g, libstdc++6 (>= 5), libc6 (>= ${MIN_GLIBC})
Recommends: pciutils
Maintainer: ${DEB_MAINTAINER}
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

echo "==> Building deterministic Debian package: ${DEB_NAME} (glibc >= ${MIN_GLIBC})"
find "$DEB_STAGE" -type d -exec chmod 0755 {} +
find "$DEB_STAGE" -type f -exec chmod 0644 {} +
chmod 0755 "$DEB_STAGE/opt/pulse-x/pulse_x" \
           "$DEB_STAGE/usr/bin/pulse-x" \
           "$DEB_STAGE/DEBIAN/postinst" \
           "$DEB_STAGE/DEBIAN/postrm"
find "$DEB_STAGE" -exec touch -h -d "@${SOURCE_DATE_EPOCH}" {} +
dpkg-deb --root-owner-group --build "$DEB_STAGE" "$STAGE_DEB"

# Publish staged outputs into DIST_DIR without removing unrelated files.
mkdir -p "$DIST_DIR"
publish_regular_file "$STAGE_TAR" "$TAR_OUT" 0644
publish_regular_file "$STAGE_DEB" "$DEB_OUT" 0644

# ==============================================================================
# 3. AppDir staging (builds .AppImage ONLY when appimagetool is installed)
# ==============================================================================
BUNDLE_DIR="$BUNDLE_DIR" \
  DIST_DIR="$DIST_DIR" \
  PULSEX_LICENSE_FILE="$LICENSE_FILE" \
  REQUIRE_RELEASE_IDENTITY="${REQUIRE_RELEASE_IDENTITY:-0}" \
  SOURCE_DATE_EPOCH="$SOURCE_DATE_EPOCH" \
  "$SCRIPT_DIR/build_appimage.sh"

# ==============================================================================
# 4. SHA-256 Checksums (strictly over artifacts built during this invocation)
# ==============================================================================
echo "==> Generating SHA256SUMS.txt"
STAGE_SUMS="$STAGE_ROOT/SHA256SUMS.txt"
(
  cd "$DIST_DIR"
  BUILT_ARTIFACTS=("$DEB_NAME" "${TAR_NAME}.tar.gz")
  if [ "$WILL_BUILD_APPIMAGE" = "1" ] && [ -f "$APPIMAGE_NAME" ]; then
    BUILT_ARTIFACTS+=("$APPIMAGE_NAME")
  fi
  sha256sum "${BUILT_ARTIFACTS[@]}" > "$STAGE_SUMS"
)
publish_regular_file "$STAGE_SUMS" "$SUMS_OUT" 0644

echo "==> Release packaging complete:"
ls -lh "$DIST_DIR"
cat "$SUMS_OUT"
