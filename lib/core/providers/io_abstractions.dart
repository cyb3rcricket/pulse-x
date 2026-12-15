import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'safe_file_ops.dart';

/// Clock abstraction separating wall-clock timestamps from monotonic elapsed
/// duration so rate calculations and tests stay deterministic.
abstract interface class Clock {
  DateTime now();
  Duration monotonicElapsed();
}

/// Production system clock backed by [DateTime.now] and a [Stopwatch].
class SystemClock implements Clock {
  SystemClock() : _stopwatch = Stopwatch()..start();

  final Stopwatch _stopwatch;

  @override
  DateTime now() => DateTime.now();

  @override
  Duration monotonicElapsed() => _stopwatch.elapsed;
}

/// Asynchronous read-only file reader seam for deterministic tests.
abstract interface class FileReader {
  Future<String?> readAsStringIfExists(String path);
  Future<List<String>> listDirectory(String path);
  Future<String?> resolveSymbolicLink(String path);
}

class IoFileReader implements FileReader {
  const IoFileReader();

  @override
  Future<String?> readAsStringIfExists(String path) async {
    final file = File(path);
    if (!await file.exists()) {
      return null;
    }
    try {
      return await file.readAsString();
    } on FileSystemException {
      return null;
    }
  }

  @override
  Future<List<String>> listDirectory(String path) async {
    final dir = Directory(path);
    if (!await dir.exists()) {
      return const <String>[];
    }
    try {
      final entries = <String>[];
      await for (final entity in dir.list(followLinks: false)) {
        entries.add(entity.path);
      }
      entries.sort();
      return entries;
    } on FileSystemException {
      return const <String>[];
    }
  }

  @override
  Future<String?> resolveSymbolicLink(String path) async {
    try {
      return await File(path).resolveSymbolicLinks();
    } on FileSystemException {
      try {
        return await Directory(path).resolveSymbolicLinks();
      } on FileSystemException {
        return null;
      }
    }
  }
}

/// Bounded command execution output.
class CommandResult {
  const CommandResult({
    required this.exitCode,
    required this.stdout,
    required this.stderr,
    this.timedOut = false,
    this.executableNotFound = false,
    this.permissionDenied = false,
    this.outputLimitExceeded = false,
  });

  final int exitCode;
  final String stdout;
  final String stderr;
  final bool timedOut;
  final bool executableNotFound;
  final bool permissionDenied;
  final bool outputLimitExceeded;

  bool get isSuccess =>
      !timedOut &&
      !executableNotFound &&
      !permissionDenied &&
      !outputLimitExceeded &&
      exitCode == 0;
}

/// Safe subprocess execution seam: passes executable + argument array only
/// (never shell string interpolation) and enforces a timeout.
abstract interface class CommandRunner {
  Future<CommandResult> run(
    String executable,
    List<String> arguments, {
    Duration timeout = const Duration(seconds: 3),
  });

  /// Non-executing check that resolves [executable] to an absolute,
  /// executable regular file path if available, or returns null.
  Future<String?> findExecutable(String executable);
}

/// Injectable subprocess launcher seam (defaults to [Process.start]).
typedef ProcessStarter = Future<Process> Function(
  String executable,
  List<String> arguments, {
  Map<String, String>? environment,
  bool includeParentEnvironment,
  bool runInShell,
});

class IoCommandRunner implements CommandRunner {
  const IoCommandRunner({
    this.environmentOverride,
    this.maxStdoutBytes = defaultMaxOutputBytes,
    this.maxStderrBytes = defaultMaxOutputBytes,
    this.processStarter,
    this.useProcessGroupIsolation = true,
  });

  static const int defaultMaxOutputBytes = 1024 * 1024; // 1 MiB per stream
  static const Set<String> _coreSystemTools = <String>{
    'df',
    'lspci',
    'systemctl',
    'nvidia-smi',
  };
  static const List<String> _trustedSystemDirs = <String>[
    '/usr/bin',
    '/bin',
    '/usr/local/bin',
    '/usr/sbin',
    '/sbin',
  ];

  final Map<String, String>? environmentOverride;
  final int maxStdoutBytes;
  final int maxStderrBytes;
  final ProcessStarter? processStarter;
  final bool useProcessGroupIsolation;

  static Future<bool> _isExecutableRegularFile(String path) async {
    try {
      final type = await FileSystemEntity.type(path, followLinks: true);
      if (type != FileSystemEntityType.file) return false;
      final stat = await FileStat.stat(path);
      // Require at least one execute bit (owner/group/other: 0111 = 0x49).
      return (stat.mode & 0x49) != 0;
    } on FileSystemException {
      return false;
    }
  }

  static Future<String?> _findLinuxSetsid() async {
    if (!Platform.isLinux) return null;
    for (final candidate in const <String>['/usr/bin/setsid', '/bin/setsid']) {
      if (await _isExecutableRegularFile(candidate)) {
        return candidate;
      }
    }
    return null;
  }

  /// Resolves [executable] to a validated absolute path without executing it,
  /// using asynchronous filesystem checks so the UI isolate is never blocked.
  ///
  /// Core system utilities (`df`, `lspci`, `systemctl`, `nvidia-smi`) resolve
  /// only from trusted system directories so user-writable `PATH` entries
  /// cannot shadow them. Optional local CLIs (`ollama`, `hermes`, `tailscale`)
  /// search trusted system directories, user-local `~/.local/bin` / `~/bin`,
  /// and absolute entries from `PATH` (ignoring relative entries like `.`).
  static Future<String?> resolveExecutablePath(
    String executable, {
    Map<String, String>? environment,
  }) async {
    if (executable.isEmpty) return null;
    if (executable.contains('/') || executable.contains('\\')) {
      final isAbsolute =
          executable.startsWith('/') ||
          (Platform.isWindows && RegExp(r'^[A-Za-z]:\\').hasMatch(executable));
      if (!isAbsolute) return null;
      return (await _isExecutableRegularFile(executable)) ? executable : null;
    }

    final env = environment ?? Platform.environment;
    final searchDirs = <String>[];
    final seen = <String>{};

    void addDir(String rawDir) {
      final dir = rawDir.trim();
      if (dir.isEmpty) return;
      // Reject relative PATH segments (e.g. '.', './bin', 'bin').
      if (!dir.startsWith('/')) return;
      final normalized = dir.endsWith('/') && dir.length > 1
          ? dir.substring(0, dir.length - 1)
          : dir;
      if (seen.add(normalized)) {
        searchDirs.add(normalized);
      }
    }

    if (_coreSystemTools.contains(executable)) {
      for (final dir in _trustedSystemDirs) {
        addDir(dir);
      }
    } else {
      final pathEntries = (env['PATH'] ?? '').split(
        Platform.isWindows ? ';' : ':',
      );
      for (final dir in pathEntries) {
        addDir(dir);
      }
      final home = env['HOME'];
      if (home != null && home.startsWith('/')) {
        addDir('$home/.local/bin');
        addDir('$home/bin');
      }
      for (final dir in _trustedSystemDirs) {
        addDir(dir);
      }
    }

    for (final dir in searchDirs) {
      final candidate = '$dir/$executable';
      if (await _isExecutableRegularFile(candidate)) {
        return candidate;
      }
    }
    return null;
  }

  /// Backward-compatible helper returning resolved path or original name.
  static Future<String> resolveExecutable(String executable) async {
    return (await resolveExecutablePath(executable)) ?? executable;
  }

  @override
  Future<String?> findExecutable(String executable) {
    return resolveExecutablePath(executable, environment: environmentOverride);
  }

  static Map<String, String> _minimalEnvironment(
    String executable,
    Map<String, String>? override,
  ) {
    final source = override ?? Platform.environment;
    const allowedKeys = <String>[
      'HOME',
      'USER',
      'LOGNAME',
      'XDG_RUNTIME_DIR',
      'XDG_CONFIG_HOME',
      'XDG_DATA_HOME',
      'DBUS_SESSION_BUS_ADDRESS',
      'LANG',
      'LC_ALL',
      'LC_CTYPE',
      'TERM',
      'HERMES_HOME',
    ];
    final env = <String, String>{
      'PATH': _trustedSystemDirs.join(':'),
      'LC_ALL': 'C',
    };
    for (final key in allowedKeys) {
      final val = source[key];
      if (val != null && val.isNotEmpty) {
        env[key] = val;
      }
    }
    // Preserve caller PATH entries (absolute only) for optional CLIs whose
    // wrapper scripts may invoke sibling interpreters, while keeping LC_ALL=C
    // for core system tools.
    if (!_coreSystemTools.contains(executable)) {
      final callerPath = (source['PATH'] ?? '')
          .split(':')
          .map((d) => d.trim())
          .where((d) => d.startsWith('/'))
          .toList();
      final merged = <String>{...callerPath, ..._trustedSystemDirs}.toList();
      env['PATH'] = merged.join(':');
      if (source['LC_ALL'] == null) {
        env.remove('LC_ALL');
      }
    }
    return env;
  }

  static void _terminateAndReap(
    Process proc, {
    required bool inOwnSession,
    bool leaderExitedWithOpenPipes = false,
  }) {
    if (inOwnSession) {
      try {
        terminateLinuxProcessGroupIfOwned(
          proc.pid,
          leaderExitedWithOpenPipes: leaderExitedWithOpenPipes,
        );
      } catch (_) {}
    }
    try {
      proc.kill(ProcessSignal.sigkill);
    } catch (_) {}
    unawaited(proc.exitCode.then<void>((_) {}, onError: (_) {}));
  }

  @override
  Future<CommandResult> run(
    String executable,
    List<String> arguments, {
    Duration timeout = const Duration(seconds: 3),
  }) async {
    final resultCompleter = Completer<CommandResult>();
    final stopwatch = Stopwatch()..start();

    Process? process;
    StreamSubscription<List<int>>? stdoutSub;
    StreamSubscription<List<int>>? stderrSub;
    Timer? deadlineTimer;
    var timedOut = false;
    var usedSetsid = false;
    var leaderExited = false;
    var stdoutClosed = false;
    var stderrClosed = false;

    void completeOnce(CommandResult result) {
      deadlineTimer?.cancel();
      if (!resultCompleter.isCompleted) {
        resultCompleter.complete(result);
      }
    }

    // Arm the single overall monotonic deadline BEFORE executable resolution
    // and Process.start so stalled lookups or spawns stay strictly bounded.
    void triggerTimeout() {
      if (timedOut) return;
      timedOut = true;
      final active = process;
      if (active != null) {
        _terminateAndReap(
          active,
          inOwnSession: usedSetsid,
          leaderExitedWithOpenPipes:
              leaderExited && (!stdoutClosed || !stderrClosed),
        );
      }
      unawaited(stdoutSub?.cancel());
      unawaited(stderrSub?.cancel());
      completeOnce(
        const CommandResult(
          exitCode: -1,
          stdout: '',
          stderr: 'Command timed out',
          timedOut: true,
        ),
      );
    }

    if (timeout <= Duration.zero) {
      triggerTimeout();
      return resultCompleter.future;
    }
    deadlineTimer = Timer(timeout, triggerTimeout);

    unawaited(() async {
      try {
        final resolved = await resolveExecutablePath(
          executable,
          environment: environmentOverride,
        );
        if (timedOut || resultCompleter.isCompleted) return;

        if (resolved == null) {
          // Distinguish permission denied when an absolute path exists but lacks +x.
          if (executable.startsWith('/')) {
            try {
              final type = await FileSystemEntity.type(
                executable,
                followLinks: true,
              );
              if (timedOut || resultCompleter.isCompleted) return;
              if (type == FileSystemEntityType.file) {
                completeOnce(
                  const CommandResult(
                    exitCode: -1,
                    stdout: '',
                    stderr: 'Permission denied',
                    permissionDenied: true,
                  ),
                );
                return;
              }
            } on FileSystemException {
              // Fall through to notFound.
            }
          }
          completeOnce(
            const CommandResult(
              exitCode: -1,
              stdout: '',
              stderr: 'Executable not found',
              executableNotFound: true,
            ),
          );
          return;
        }

        if (timedOut || stopwatch.elapsed >= timeout) {
          triggerTimeout();
          return;
        }

        final env = _minimalEnvironment(executable, environmentOverride);
        var launchExecutable = resolved;
        var launchArguments = arguments;

        if (Platform.isLinux &&
            useProcessGroupIsolation &&
            processStarter == null) {
          final setsidPath = await _findLinuxSetsid();
          if (timedOut || resultCompleter.isCompleted) return;
          if (setsidPath != null) {
            usedSetsid = true;
            launchExecutable = setsidPath;
            launchArguments = <String>['--', resolved, ...arguments];
          }
        }

        final starter = processStarter ?? Process.start;
        final started = await starter(
          launchExecutable,
          launchArguments,
          runInShell: false,
          includeParentEnvironment: false,
          environment: env,
        );

        // If the overall deadline fired while Process.start was pending,
        // immediately terminate and reap the late-started process.
        if (timedOut || resultCompleter.isCompleted) {
          try {
            unawaited(started.stdin.close());
          } catch (_) {}
          _terminateAndReap(started, inOwnSession: usedSetsid);
          return;
        }

        process = started;
        try {
          unawaited(started.stdin.close());
        } catch (_) {}

        final stdoutBytes = <int>[];
        final stderrBytes = <int>[];
        var stdoutTruncated = false;
        var stderrTruncated = false;

        final stdoutDone = Completer<void>();
        final stderrDone = Completer<void>();
        final exitDone = Completer<int>();

        void abortOnOutputLimit() {
          _terminateAndReap(
            started,
            inOwnSession: usedSetsid,
            leaderExitedWithOpenPipes:
                leaderExited && (!stdoutClosed || !stderrClosed),
          );
          unawaited(stdoutSub?.cancel());
          unawaited(stderrSub?.cancel());
          if (!stdoutDone.isCompleted) stdoutDone.complete();
          if (!stderrDone.isCompleted) stderrDone.complete();
          if (!exitDone.isCompleted) exitDone.complete(-1);
          completeOnce(
            const CommandResult(
              exitCode: -1,
              stdout: '',
              stderr: 'Command output exceeded byte limit',
              outputLimitExceeded: true,
            ),
          );
        }

        stdoutSub = started.stdout.listen(
          (chunk) {
            if (timedOut || stdoutTruncated || resultCompleter.isCompleted) {
              return;
            }
            if (stdoutBytes.length + chunk.length > maxStdoutBytes) {
              final space = maxStdoutBytes - stdoutBytes.length;
              if (space > 0) {
                stdoutBytes.addAll(chunk.sublist(0, space));
              }
              stdoutTruncated = true;
              abortOnOutputLimit();
              return;
            }
            stdoutBytes.addAll(chunk);
          },
          onError: (_) {
            stdoutClosed = true;
            if (!stdoutDone.isCompleted) stdoutDone.complete();
          },
          onDone: () {
            stdoutClosed = true;
            if (!stdoutDone.isCompleted) stdoutDone.complete();
          },
          cancelOnError: true,
        );

        stderrSub = started.stderr.listen(
          (chunk) {
            if (timedOut || stderrTruncated || resultCompleter.isCompleted) {
              return;
            }
            if (stderrBytes.length + chunk.length > maxStderrBytes) {
              final space = maxStderrBytes - stderrBytes.length;
              if (space > 0) {
                stderrBytes.addAll(chunk.sublist(0, space));
              }
              stderrTruncated = true;
              abortOnOutputLimit();
              return;
            }
            stderrBytes.addAll(chunk);
          },
          onError: (_) {
            stderrClosed = true;
            if (!stderrDone.isCompleted) stderrDone.complete();
          },
          onDone: () {
            stderrClosed = true;
            if (!stderrDone.isCompleted) stderrDone.complete();
          },
          cancelOnError: true,
        );

        unawaited(
          started.exitCode.then(
            (code) {
              leaderExited = true;
              if (!exitDone.isCompleted) exitDone.complete(code);
            },
            onError: (_) {
              leaderExited = true;
              if (!exitDone.isCompleted) exitDone.complete(-1);
            },
          ),
        );

        final exitCode = await exitDone.future;
        await Future.wait<void>(<Future<void>>[
          stdoutDone.future,
          stderrDone.future,
        ]);

        if (timedOut || stdoutTruncated || stderrTruncated) return;

        completeOnce(
          CommandResult(
            exitCode: exitCode,
            stdout: utf8.decode(stdoutBytes, allowMalformed: true),
            stderr: utf8.decode(stderrBytes, allowMalformed: true),
          ),
        );
      } on ProcessException catch (error) {
        if (timedOut || resultCompleter.isCompleted) return;
        final msg = error.message.toLowerCase();
        final notFound =
            error.errorCode == 2 ||
            msg.contains('no such file') ||
            msg.contains('not found');
        final denied =
            error.errorCode == 13 || msg.contains('permission denied');
        completeOnce(
          CommandResult(
            exitCode: -1,
            stdout: '',
            stderr: error.message,
            executableNotFound: notFound,
            permissionDenied: denied,
          ),
        );
      } catch (error) {
        if (timedOut || resultCompleter.isCompleted) return;
        completeOnce(
          CommandResult(exitCode: -1, stdout: '', stderr: error.toString()),
        );
      }
    }());

    try {
      return await resultCompleter.future;
    } finally {
      deadlineTimer.cancel();
      unawaited(stdoutSub?.cancel());
      unawaited(stderrSub?.cancel());
    }
  }
}

/// Bounded read-only HTTP GET response for local loopback service probes.
class LocalHttpResponse {
  const LocalHttpResponse({
    required this.statusCode,
    required this.body,
    this.timedOut = false,
    this.connectionRefused = false,
    this.errorMessage,
  });

  final int? statusCode;
  final String body;
  final bool timedOut;
  final bool connectionRefused;
  final String? errorMessage;

  bool get isOk =>
      !timedOut &&
      !connectionRefused &&
      errorMessage == null &&
      statusCode != null &&
      statusCode! >= 200 &&
      statusCode! < 300;
}

/// Read-only loopback HTTP GET seam (no redirects, bounded payload, short timeout).
abstract interface class LocalHttpClient {
  Future<LocalHttpResponse> getLoopback(
    Uri uri, {
    Duration timeout = const Duration(seconds: 2),
    int maxBytes = 512 * 1024,
  });

  void close();
}

/// Production loopback-only [LocalHttpClient] backed by `dart:io` [HttpClient].
///
/// Forces direct connections (ignoring proxy environment variables), restricts
/// targets to numeric loopback addresses (`127.0.0.0/8`, `::1`), disables
/// redirects, enforces a single monotonic request deadline and response byte
/// limit, and closes sockets cleanly on [close].
class IoLocalHttpClient implements LocalHttpClient {
  IoLocalHttpClient() : _client = HttpClient() {
    _client.findProxy = (_) => 'DIRECT';
  }

  final HttpClient _client;
  bool _closed = false;

  static bool isLoopbackHost(String host) {
    final trimmed = host.trim();
    if (trimmed.isEmpty) return false;
    final unbracketed = trimmed.startsWith('[') && trimmed.endsWith(']')
        ? trimmed.substring(1, trimmed.length - 1)
        : trimmed;
    final address = InternetAddress.tryParse(unbracketed);
    return address != null && address.isLoopback;
  }

  @override
  Future<LocalHttpResponse> getLoopback(
    Uri uri, {
    Duration timeout = const Duration(seconds: 2),
    int maxBytes = 512 * 1024,
  }) async {
    if (_closed) {
      return const LocalHttpResponse(
        statusCode: null,
        body: '',
        errorMessage: 'HTTP client closed',
      );
    }
    if ((uri.scheme != 'http' && uri.scheme != 'https') ||
        uri.userInfo.isNotEmpty ||
        !isLoopbackHost(uri.host)) {
      return const LocalHttpResponse(
        statusCode: null,
        body: '',
        errorMessage: 'Refused non-loopback request',
      );
    }

    final stopwatch = Stopwatch()..start();
    HttpClientRequest? request;
    StreamSubscription<List<int>>? subscription;
    Timer? deadlineTimer;
    var timedOut = false;
    final completer = Completer<LocalHttpResponse>();

    void completeOnce(LocalHttpResponse result) {
      deadlineTimer?.cancel();
      if (!completer.isCompleted) {
        completer.complete(result);
      }
    }

    Duration remaining() {
      final left = timeout - stopwatch.elapsed;
      return left.isNegative ? Duration.zero : left;
    }

    deadlineTimer = Timer(timeout, () {
      timedOut = true;
      try {
        request?.abort(
          TimeoutException('Local API request timed out', timeout),
        );
      } catch (_) {}
      unawaited(subscription?.cancel());
      completeOnce(
        const LocalHttpResponse(
          statusCode: null,
          body: '',
          timedOut: true,
          errorMessage: 'Local API request timed out',
        ),
      );
    });

    unawaited(() async {
      try {
        final leftForConnect = remaining();
        if (leftForConnect <= Duration.zero || timedOut || _closed) {
          completeOnce(
            const LocalHttpResponse(
              statusCode: null,
              body: '',
              timedOut: true,
              errorMessage: 'Local API request timed out',
            ),
          );
          return;
        }

        final req = await _client.getUrl(uri).timeout(leftForConnect);
        if (timedOut || _closed) {
          try {
            req.abort();
          } catch (_) {}
          return;
        }
        request = req;
        req.followRedirects = false;
        req.maxRedirects = 0;
        req.persistentConnection = false;
        req.headers.set(HttpHeaders.acceptHeader, 'application/json');

        final leftForResponse = remaining();
        if (leftForResponse <= Duration.zero || timedOut) {
          try {
            req.abort();
          } catch (_) {}
          return;
        }

        final response = await req.close().timeout(leftForResponse);
        if (timedOut || _closed) {
          try {
            req.abort();
          } catch (_) {}
          return;
        }

        if (response.statusCode >= 300 && response.statusCode < 400) {
          try {
            req.abort();
          } catch (_) {}
          completeOnce(
            LocalHttpResponse(
              statusCode: response.statusCode,
              body: '',
              errorMessage: 'Redirect refused (HTTP ${response.statusCode})',
            ),
          );
          return;
        }

        final bytes = <int>[];
        subscription = response.listen(
          (chunk) {
            if (timedOut || completer.isCompleted) return;
            if (bytes.length + chunk.length > maxBytes) {
              unawaited(subscription?.cancel());
              try {
                req.abort();
              } catch (_) {}
              completeOnce(
                LocalHttpResponse(
                  statusCode: response.statusCode,
                  body: '',
                  errorMessage: 'Response exceeded $maxBytes bytes limit',
                ),
              );
              return;
            }
            bytes.addAll(chunk);
          },
          onError: (Object error) {
            if (timedOut) {
              completeOnce(
                const LocalHttpResponse(
                  statusCode: null,
                  body: '',
                  timedOut: true,
                  errorMessage: 'Local API request timed out',
                ),
              );
              return;
            }
            completeOnce(
              LocalHttpResponse(
                statusCode: null,
                body: '',
                errorMessage: error.toString(),
              ),
            );
          },
          onDone: () {
            if (timedOut) return;
            completeOnce(
              LocalHttpResponse(
                statusCode: response.statusCode,
                body: utf8.decode(bytes, allowMalformed: true),
              ),
            );
          },
          cancelOnError: true,
        );
      } on TimeoutException {
        try {
          request?.abort();
        } catch (_) {}
        completeOnce(
          const LocalHttpResponse(
            statusCode: null,
            body: '',
            timedOut: true,
            errorMessage: 'Local API request timed out',
          ),
        );
      } on SocketException catch (error) {
        if (timedOut) return;
        final osCode = error.osError?.errorCode;
        final refused =
            osCode == 111 ||
            osCode == 61 ||
            error.message.toLowerCase().contains('connection refused');
        completeOnce(
          LocalHttpResponse(
            statusCode: null,
            body: '',
            connectionRefused: refused,
            errorMessage: refused
                ? 'Local service not listening'
                : error.message,
          ),
        );
      } on HttpException catch (error) {
        if (timedOut) return;
        completeOnce(
          LocalHttpResponse(
            statusCode: null,
            body: '',
            errorMessage: error.message,
          ),
        );
      } catch (error) {
        if (timedOut) return;
        completeOnce(
          LocalHttpResponse(
            statusCode: null,
            body: '',
            errorMessage: error.toString(),
          ),
        );
      }
    }());

    return completer.future;
  }

  @override
  void close() {
    if (_closed) return;
    _closed = true;
    _client.close(force: true);
  }
}
