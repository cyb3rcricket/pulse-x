import 'package:pulse_x/core/providers/io_abstractions.dart';

class FakeClock implements Clock {
  FakeClock(this.currentNow, [this.elapsed = Duration.zero]);

  DateTime currentNow;
  Duration elapsed;

  void advance(Duration delta) {
    currentNow = currentNow.add(delta);
    elapsed += delta;
  }

  @override
  DateTime now() => currentNow;

  @override
  Duration monotonicElapsed() => elapsed;
}

class FakeFileReader implements FileReader {
  FakeFileReader([
    Map<String, String>? initialFiles,
    Map<String, List<String>>? initialDirs,
    Map<String, String>? initialSymlinks,
  ]) : files = Map<String, String>.from(
         initialFiles ?? const <String, String>{},
       ),
       directories = Map<String, List<String>>.from(
         initialDirs ?? const <String, List<String>>{},
       ),
       symlinks = Map<String, String>.from(
         initialSymlinks ?? const <String, String>{},
       );

  final Map<String, String> files;
  final Map<String, List<String>> directories;
  final Map<String, String> symlinks;

  @override
  Future<String?> readAsStringIfExists(String path) async => files[path];

  @override
  Future<List<String>> listDirectory(String path) async =>
      directories[path] ?? const <String>[];

  @override
  Future<String?> resolveSymbolicLink(String path) async => symlinks[path];
}

class FakeCommandRunner implements CommandRunner {
  FakeCommandRunner(this.handler, {this.executableFinder});

  Future<CommandResult> Function(String executable, List<String> arguments)
  handler;
  Future<String?> Function(String executable)? executableFinder;

  @override
  Future<CommandResult> run(
    String executable,
    List<String> arguments, {
    Duration timeout = const Duration(seconds: 3),
  }) {
    return handler(executable, arguments);
  }

  @override
  Future<String?> findExecutable(String executable) async {
    if (executableFinder != null) {
      return executableFinder!(executable);
    }
    return '/usr/bin/$executable';
  }
}

class FakeLocalHttpClient implements LocalHttpClient {
  FakeLocalHttpClient(this.handler);

  Future<LocalHttpResponse> Function(Uri uri) handler;
  bool closed = false;

  @override
  Future<LocalHttpResponse> getLoopback(
    Uri uri, {
    Duration timeout = const Duration(seconds: 2),
    int maxBytes = 512 * 1024,
  }) {
    return handler(uri);
  }

  @override
  void close() => closed = true;
}
