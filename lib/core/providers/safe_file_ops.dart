import 'dart:ffi' as ffi;
import 'dart:io';
import 'dart:math';
import 'dart:typed_data';

typedef _ChmodNative = ffi.Int32 Function(ffi.Pointer<ffi.Uint8>, ffi.Uint32);
typedef _ChmodDart = int Function(ffi.Pointer<ffi.Uint8>, int);
typedef _GetpgidNative = ffi.Int32 Function(ffi.Int32);
typedef _GetpgidDart = int Function(int);
typedef _KillNative = ffi.Int32 Function(ffi.Int32, ffi.Int32);
typedef _KillDart = int Function(int, int);
typedef _ErrnoLocationNative = ffi.Pointer<ffi.Int32> Function();
typedef _ErrnoLocationDart = ffi.Pointer<ffi.Int32> Function();

/// Linux `ESRCH` errno value ("No such process").
const int linuxErrnoEsrch = 3;

final Random _secureRandom = Random.secure();
_ChmodDart? _cachedChmod;
bool _chmodLookedUp = false;
_GetpgidDart? _cachedGetpgid;
_KillDart? _cachedKill;
_ErrnoLocationDart? _cachedErrnoLocation;
bool _procGroupLookedUp = false;

void _ensureProcGroupFns() {
  if (_procGroupLookedUp) return;
  _procGroupLookedUp = true;
  if (!Platform.isLinux) return;
  try {
    final lib = ffi.DynamicLibrary.process();
    _cachedGetpgid = lib.lookupFunction<_GetpgidNative, _GetpgidDart>(
      'getpgid',
    );
    _cachedKill = lib.lookupFunction<_KillNative, _KillDart>('kill');
    _cachedErrnoLocation = lib
        .lookupFunction<_ErrnoLocationNative, _ErrnoLocationDart>(
          '__errno_location',
        );
  } catch (_) {
    _cachedGetpgid = null;
    _cachedKill = null;
    _cachedErrnoLocation = null;
  }
}

/// Returns the POSIX process group ID for [pid] (or the current process when
/// [pid] is `0`) on Linux, or `null` when unavailable.
int? getPosixProcessGroupId(int pid) {
  _ensureProcGroupFns();
  final fn = _cachedGetpgid;
  if (fn == null) return null;
  return fn(pid);
}

/// Best-effort Linux process-group `SIGKILL` helper for probes spawned via
/// `setsid`.
///
/// Signals `-childPid` ONLY when:
/// 1. [childPid] is `> 1` and distinct from Pulse X's own process group, AND
/// 2. Either `getpgid(childPid) == childPid` (confirmed active leader of its
///    own process group), OR `getpgid(childPid) == -1` with `errno == ESRCH`
///    AND [leaderExitedWithOpenPipes] is `true` (the `setsid` child already
///    exited while an owned descendant still held stdout/stderr pipes open).
///
/// Any other lookup result (`0`, `< -1`, `childPgid != childPid`, `EPERM`,
/// `EINVAL`, unknown `errno`, or `ESRCH` without confirmed leader exit + open
/// pipes) is treated as ambiguous and refused without sending a group signal.
///
/// Note: numeric PGIDs are a best-effort POSIX boundary rather than a kernel-
/// pinned cgroup or `pidfd` handle; callers should always fall back to direct
/// `Process.kill(ProcessSignal.sigkill)` on the child handle.
bool terminateLinuxProcessGroupIfOwned(
  int childPid, {
  bool leaderExitedWithOpenPipes = false,
  int? Function(int pid)? getpgidOverride,
  int Function()? lastErrnoOverride,
  bool Function(int targetPidOrNegPgid, int signal)? killOverride,
  bool? isLinuxOverride,
}) {
  final isLinux = isLinuxOverride ?? Platform.isLinux;
  if (!isLinux || childPid <= 1) return false;

  const linuxSigkill = 9;
  final int? Function(int pid) lookupPgid;
  final int Function() readErrno;
  final bool Function(int target, int signal) sendKill;

  if (getpgidOverride != null ||
      lastErrnoOverride != null ||
      killOverride != null) {
    if (getpgidOverride == null ||
        lastErrnoOverride == null ||
        killOverride == null) {
      return false;
    }
    lookupPgid = getpgidOverride;
    readErrno = lastErrnoOverride;
    sendKill = killOverride;
  } else {
    _ensureProcGroupFns();
    final getpgid = _cachedGetpgid;
    final killFn = _cachedKill;
    final errnoLoc = _cachedErrnoLocation;
    if (getpgid == null || killFn == null || errnoLoc == null) return false;
    lookupPgid = (int pid) {
      final ptr = errnoLoc();
      if (ptr.address != 0) {
        ptr.value = 0;
      }
      return getpgid(pid);
    };
    readErrno = () {
      final ptr = errnoLoc();
      return ptr.address == 0 ? 0 : ptr.value;
    };
    sendKill = (int target, int sig) => killFn(target, sig) == 0;
  }

  final ourPgid = lookupPgid(0);
  if (ourPgid == null || ourPgid <= 0 || childPid == ourPgid) return false;

  final childPgid = lookupPgid(childPid);
  if (childPgid == null) return false;

  if (childPgid == childPid) {
    return sendKill(-childPid, linuxSigkill);
  }

  if (childPgid > 0) {
    // Child is alive in another process group (e.g. before setsid() completed).
    return false;
  }

  if (childPgid == -1) {
    final err = readErrno();
    if (err == linuxErrnoEsrch && leaderExitedWithOpenPipes) {
      return sendKill(-childPid, linuxSigkill);
    }
    return false;
  }

  // Unexpected return value (0 or < -1): refuse to signal.
  return false;
}

_ChmodDart? _lookupPosixChmod() {
  if (_chmodLookedUp) return _cachedChmod;
  _chmodLookedUp = true;
  if (!Platform.isLinux && !Platform.isMacOS) return null;
  try {
    _cachedChmod = ffi.DynamicLibrary.process()
        .lookupFunction<_ChmodNative, _ChmodDart>('chmod');
  } catch (_) {
    _cachedChmod = null;
  }
  return _cachedChmod;
}

/// Applies POSIX mode bits (e.g. `0x1C0` for `0700`, `0x180` for `0600`)
/// directly via libc `chmod` without spawning a subprocess.
bool setPosixFileMode(String path, int mode) {
  final fn = _lookupPosixChmod();
  if (fn == null) return false;
  final encoded = _encodeUtf8NullTerminated(path);
  final malloc = _lookupPosixMalloc();
  final free = _lookupPosixFree();
  if (malloc == null || free == null) return false;
  final ptr = malloc(encoded.length);
  if (ptr.address == 0) return false;
  try {
    ptr.asTypedList(encoded.length).setAll(0, encoded);
    return fn(ptr, mode) == 0;
  } finally {
    free(ptr);
  }
}

typedef _MallocNative = ffi.Pointer<ffi.Uint8> Function(ffi.IntPtr);
typedef _MallocDart = ffi.Pointer<ffi.Uint8> Function(int);
typedef _FreeNative = ffi.Void Function(ffi.Pointer<ffi.Uint8>);
typedef _FreeDart = void Function(ffi.Pointer<ffi.Uint8>);

_MallocDart? _cachedMalloc;
_FreeDart? _cachedFree;
bool _allocLookedUp = false;

void _ensureAllocators() {
  if (_allocLookedUp) return;
  _allocLookedUp = true;
  if (!Platform.isLinux && !Platform.isMacOS) return;
  try {
    final lib = ffi.DynamicLibrary.process();
    _cachedMalloc = lib.lookupFunction<_MallocNative, _MallocDart>('malloc');
    _cachedFree = lib.lookupFunction<_FreeNative, _FreeDart>('free');
  } catch (_) {
    _cachedMalloc = null;
    _cachedFree = null;
  }
}

_MallocDart? _lookupPosixMalloc() {
  _ensureAllocators();
  return _cachedMalloc;
}

_FreeDart? _lookupPosixFree() {
  _ensureAllocators();
  return _cachedFree;
}

Uint8List _encodeUtf8NullTerminated(String input) {
  final bytes = <int>[];
  for (final rune in input.runes) {
    if (rune <= 0x7F) {
      bytes.add(rune);
    } else if (rune <= 0x7FF) {
      bytes.add(0xC0 | (rune >> 6));
      bytes.add(0x80 | (rune & 0x3F));
    } else if (rune <= 0xFFFF) {
      bytes.add(0xE0 | (rune >> 12));
      bytes.add(0x80 | ((rune >> 6) & 0x3F));
      bytes.add(0x80 | (rune & 0x3F));
    } else {
      bytes.add(0xF0 | (rune >> 18));
      bytes.add(0x80 | ((rune >> 12) & 0x3F));
      bytes.add(0x80 | ((rune >> 6) & 0x3F));
      bytes.add(0x80 | (rune & 0x3F));
    }
  }
  bytes.add(0);
  return Uint8List.fromList(bytes);
}

String _randomHexToken([int byteLength = 16]) {
  final buf = StringBuffer();
  for (var i = 0; i < byteLength; i++) {
    buf.write(_secureRandom.nextInt(256).toRadixString(16).padLeft(2, '0'));
  }
  return buf.toString();
}

/// Validates that [path] is an absolute filesystem path (rejects relative
/// directories and NUL characters).
bool isValidAbsolutePath(String? path) {
  if (path == null) return false;
  final trimmed = path.trim();
  if (trimmed.isEmpty || trimmed.contains('\u0000')) return false;
  if (Platform.isWindows) {
    return RegExp(r'^[A-Za-z]:[\\/]').hasMatch(trimmed);
  }
  return trimmed.startsWith('/');
}

/// Atomically writes [content] to [targetPath] using a unique, exclusively
/// created sibling temporary file (`O_CREAT | O_EXCL`, never following
/// symlinks), restrictive owner-only permissions (`0700` ONLY on directories
/// newly created by Pulse X, never mutating pre-existing caller-owned
/// directories or symlink targets; `0600` on newly created files on POSIX),
/// flush, and atomic rename.
Future<void> writeTextFileAtomicallyExclusive({
  required String targetPath,
  required String content,
  bool restrictDirPermissions = false,
  bool restrictFilePermissions = true,
  bool Function(String path, int mode)? posixChmodOverride,
}) async {
  if (!isValidAbsolutePath(targetPath)) {
    throw FileSystemException(
      'Refusing to write to non-absolute path',
      targetPath,
    );
  }

  final chmodFn = posixChmodOverride ?? setPosixFileMode;
  final isPosix = Platform.isLinux || Platform.isMacOS;

  final targetFile = File(targetPath);
  final parentDir = targetFile.parent;

  // Inspect parent existence and symlink status BEFORE creating so pre-existing
  // caller-owned directories and symlink targets are never chmodded.
  final preParentType = await FileSystemEntity.type(
    parentDir.path,
    followLinks: false,
  );
  var createdParentDir = false;
  if (preParentType == FileSystemEntityType.link) {
    final resolvedType = await FileSystemEntity.type(
      parentDir.path,
      followLinks: true,
    );
    if (resolvedType != FileSystemEntityType.directory) {
      throw FileSystemException(
        'Parent symbolic link does not resolve to a directory',
        parentDir.path,
      );
    }
  } else if (preParentType == FileSystemEntityType.notFound) {
    await parentDir.create(recursive: true);
    createdParentDir = true;
  } else if (preParentType != FileSystemEntityType.directory) {
    throw FileSystemException('Parent path is not a directory', parentDir.path);
  }

  if (restrictDirPermissions && createdParentDir && isPosix) {
    final postParentType = await FileSystemEntity.type(
      parentDir.path,
      followLinks: false,
    );
    if (postParentType == FileSystemEntityType.directory) {
      if (!chmodFn(parentDir.path, 0x1C0)) {
        throw FileSystemException(
          'Failed to apply restrictive permissions (0700) to newly created directory',
          parentDir.path,
        );
      }
    }
  }

  // Reject a symlink or non-regular file at the destination path itself so we
  // never silently clobber an unexpected link setup.
  final existingType = await FileSystemEntity.type(
    targetPath,
    followLinks: false,
  );
  if (existingType == FileSystemEntityType.link) {
    throw FileSystemException(
      'Refusing to overwrite symbolic link',
      targetPath,
    );
  }
  if (existingType != FileSystemEntityType.notFound &&
      existingType != FileSystemEntityType.file) {
    throw FileSystemException(
      'Refusing to overwrite non-regular file',
      targetPath,
    );
  }

  File? tempFile;
  for (var attempt = 0; attempt < 5; attempt++) {
    final token = _randomHexToken(12);
    final candidatePath = '${parentDir.path}/.pulsex.$pid.$token.tmp';
    final candidate = File(candidatePath);
    try {
      await candidate.create(exclusive: true);
      tempFile = candidate;
      break;
    } on FileSystemException {
      if (attempt == 4) rethrow;
    }
  }

  final file = tempFile!;
  try {
    if (restrictFilePermissions && isPosix) {
      if (!chmodFn(file.path, 0x180)) {
        throw FileSystemException(
          'Failed to apply restrictive permissions (0600) to temporary file',
          file.path,
        );
      }
    }
    await file.writeAsString(content, flush: true);
    await file.rename(targetPath);
  } catch (_) {
    try {
      if (await file.exists()) {
        await file.delete();
      }
    } catch (_) {}
    rethrow;
  }
}
