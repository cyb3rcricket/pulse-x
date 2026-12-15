# Technology stack

## Selected foundation

| Layer | Technology | Rationale / status |
|---|---|---|
| Desktop UI | Flutter stable SDK (`3.50.3`, `material_ui ^1.1.0`) | Shared desktop UI and custom drawing; verified on Zorin OS 18.2 Linux desktop |
| Language | Dart (`3.14.3`) | Shared domain logic, async I/O and platform abstraction |
| Graphics | CustomPainter, Canvas, gradients, paths | Gauges, chassis, segmented meters and history graphs |
| Assets | Original SVG and/or raster assets | Static decorative geometry; validate renderer support |
| State | ValueNotifier/ChangeNotifier or simple streams | Small dependency footprint; revisit only if needed |
| Linux telemetry | dart:io, `/proc`, `/sys`, supported OS APIs | Read-only, local, no elevated privileges |
| Local services | Dart HTTP and safe subprocess interfaces | Ollama API; detected Hermes and Tailscale status |
| Test | flutter_test, integration_test, Dart test seams | Deterministic calculations and UI smoke tests |

## Candidate dependencies (not yet approved or installed)

| Package/approach | Use | Validation needed |
|---|---|---|
| `window_manager` | Window sizing, decoration, pinning | Evaluated in M5 and **not adopted** (ADR-013); replaced by minimal native GTK3 `FlMethodChannel` (`pulse_x/window`) behind `WindowAdapter` for exact GNOME Wayland capability reporting and zero plugin bloat |
| `shared_preferences` | Non-sensitive settings | Evaluated in M5 and **not adopted** (ADR-013); replaced by pure-Dart schema-versioned `FileSettingsStore` using XDG/OS standard config directories with atomic writes and corruption recovery |
| `flutter_svg` | Rendering original static SVGs | Verify gradients, asset compatibility and rendering overhead |
| `http` or dart:io HttpClient | Local Ollama requests | Timeouts, client cleanup and local-only scope |
| `dart:ffi` | Native APIs where direct Dart I/O is insufficient | Safe ownership, ABI, platform test coverage |
| Rust `sysinfo` | Possible shared collector backend | Defer; only adopt with evidence of portability/performance benefit |

Do not install every candidate automatically. Prefer built-in facilities when sufficient. Inspect current package documentation, support matrix, maintenance, licensing and transitive dependencies; pin compatible constraints and commit the application lockfile. Record actual chosen versions here after selection.

## Build and tooling

Use `flutter doctor -v`, `flutter --version`, `dart format`, `flutter analyze`, `flutter test` and native release builds. CI may later use GitHub Actions with appropriate Linux, Windows and macOS runners. Flutter's shared source does not imply a single cross-platform binary or identical hardware APIs.

## Explicitly excluded for v1

GNOME Shell/GJS, Electron, Tauri/WebView, embedded browsers, server backend, required Rust runtime, custom kernel modules, elevated system service and proprietary Xbox assets. Qt/QML remains an alternative considered and not selected.

See REFERENCES.md for documentation entry points. No package versions or benchmarks are asserted until the host and project are inspected.
