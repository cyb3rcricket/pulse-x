import 'dart:async';
import 'dart:convert';
import 'dart:io';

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
  });

  final int exitCode;
  final String stdout;
  final String stderr;
  final bool timedOut;
  final bool executableNotFound;
  final bool permissionDenied;

  bool get isSuccess =>
      !timedOut && !executableNotFound && !permissionDenied && exitCode == 0;
}

/// Safe subprocess execution seam: passes executable + argument array only
/// (never shell string interpolation) and enforces a timeout.
abstract interface class CommandRunner {
  Future<CommandResult> run(
    String executable,
    List<String> arguments, {
    Duration timeout = const Duration(seconds: 3),
  });
}

class IoCommandRunner implements CommandRunner {
  const IoCommandRunner();

  static final Map<String, String> _resolvedCache = <String, String>{};

  /// Resolves [executable] against `PATH` and standard user-local directories
  /// (`~/.local/bin`, `/usr/local/bin`, `/usr/bin`, `/bin`) so optional local
  /// service CLIs (e.g. `hermes`, `ollama`, `tailscale`) remain discoverable
  /// when launched from a graphical desktop session or XDG autostart.
  static Future<String> resolveExecutable(String executable) async {
    if (executable.contains('/') || executable.contains('\\')) {
      return executable;
    }

    final cached = _resolvedCache[executable];
    if (cached != null) {
      return cached;
    }

    final env = Platform.environment;
    final pathDirs = (env['PATH'] ?? '')
        .split(Platform.isWindows ? ';' : ':')
        .where((d) => d.trim().isNotEmpty)
        .toList();

    final home = env['HOME'];
    final fallbackDirs = <String>[
      if (home != null && home.isNotEmpty) '$home/.local/bin',
      if (home != null && home.isNotEmpty) '$home/bin',
      '/usr/local/bin',
      '/usr/bin',
      '/bin',
    ];

    final searchDirs = <String>{...pathDirs, ...fallbackDirs};
    for (final dir in searchDirs) {
      final candidate = '$dir/$executable';
      try {
        final file = File(candidate);
        if (await file.exists()) {
          _resolvedCache[executable] = candidate;
          return candidate;
        }
      } on FileSystemException {
        // Skip unreadable directory.
      }
    }
    return executable;
  }

  @override
  Future<CommandResult> run(
    String executable,
    List<String> arguments, {
    Duration timeout = const Duration(seconds: 3),
  }) async {
    Process? process;
    try {
      final resolved = await resolveExecutable(executable);
      process = await Process.start(resolved, arguments, runInShell: false);
      final stdoutFuture = process.stdout
          .transform(const Utf8Decoder(allowMalformed: true))
          .join();
      final stderrFuture = process.stderr
          .transform(const Utf8Decoder(allowMalformed: true))
          .join();

      final exitCode = await process.exitCode.timeout(timeout);
      final stdoutText = await stdoutFuture;
      final stderrText = await stderrFuture;
      return CommandResult(
        exitCode: exitCode,
        stdout: stdoutText,
        stderr: stderrText,
      );
    } on TimeoutException {
      process?.kill(ProcessSignal.sigkill);
      return const CommandResult(
        exitCode: -1,
        stdout: '',
        stderr: 'Command timed out',
        timedOut: true,
      );
    } on ProcessException catch (error) {
      _resolvedCache.remove(executable);
      final msg = error.message.toLowerCase();
      final notFound =
          error.errorCode == 2 ||
          msg.contains('no such file') ||
          msg.contains('not found');
      final denied = error.errorCode == 13 || msg.contains('permission denied');
      return CommandResult(
        exitCode: -1,
        stdout: '',
        stderr: error.message,
        executableNotFound: notFound,
        permissionDenied: denied,
      );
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
/// Refuses non-loopback hosts, disables automatic redirects, enforces byte
/// limits and timeouts, and closes sockets cleanly on [close].
class IoLocalHttpClient implements LocalHttpClient {
  IoLocalHttpClient() : _client = HttpClient();

  final HttpClient _client;
  bool _closed = false;

  static bool isLoopbackHost(String host) {
    final normalized = host.trim().toLowerCase();
    return normalized == '127.0.0.1' ||
        normalized == 'localhost' ||
        normalized == '::1';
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
        !isLoopbackHost(uri.host)) {
      return const LocalHttpResponse(
        statusCode: null,
        body: '',
        errorMessage: 'Refused non-loopback request',
      );
    }

    try {
      final request = await _client.getUrl(uri).timeout(timeout);
      request.followRedirects = false;
      request.maxRedirects = 0;
      request.headers.set(HttpHeaders.acceptHeader, 'application/json');

      final response = await request.close().timeout(timeout);
      final bytes = <int>[];
      var exceeded = false;

      await for (final chunk in response.timeout(timeout)) {
        if (bytes.length + chunk.length > maxBytes) {
          final remaining = maxBytes - bytes.length;
          if (remaining > 0) {
            bytes.addAll(chunk.sublist(0, remaining));
          }
          exceeded = true;
          break;
        }
        bytes.addAll(chunk);
      }

      if (exceeded) {
        return LocalHttpResponse(
          statusCode: response.statusCode,
          body: '',
          errorMessage: 'Response exceeded $maxBytes bytes limit',
        );
      }

      return LocalHttpResponse(
        statusCode: response.statusCode,
        body: utf8.decode(bytes, allowMalformed: true),
      );
    } on TimeoutException {
      return const LocalHttpResponse(
        statusCode: null,
        body: '',
        timedOut: true,
        errorMessage: 'Local API request timed out',
      );
    } on SocketException catch (error) {
      final osCode = error.osError?.errorCode;
      final refused =
          osCode == 111 ||
          osCode == 61 ||
          error.message.toLowerCase().contains('connection refused');
      return LocalHttpResponse(
        statusCode: null,
        body: '',
        connectionRefused: refused,
        errorMessage: refused ? 'Local service not listening' : error.message,
      );
    } on HttpException catch (error) {
      return LocalHttpResponse(
        statusCode: null,
        body: '',
        errorMessage: error.message,
      );
    }
  }

  @override
  void close() {
    if (_closed) return;
    _closed = true;
    _client.close(force: true);
  }
}
