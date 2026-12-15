# Roadmap and milestone gates

Versions below are planning labels, not published releases. Complete a gate before moving to the next milestone or obtain explicit approval to defer an item. Keep each change small and verified.

| Milestone | Target | Scope | Exit evidence |
|---|---|---|---|
| M1 | 0.1 | Environment discovery; Flutter scaffold; provider interfaces; real CPU, RAM, storage, uptime; minimal functional window | `flutter doctor` findings, runnable Linux app, parser/rate tests, comparison with OS tools, clean exit; no fake production values |
| M2 | 0.2 | Reactor Green chassis, original emblem, custom gauges, rolling history, responsive system dashboard | Actual screenshots, widget tests, keyboard/scale checks, bounded history and no unnecessary repaint loop |
| M3 | 0.3 | GPU and sensors, swap, network, disk activity and hardware detail | Capability matrix, comparisons to available native tools, hotplug/reset/error tests, no privileged commands |
| M4 | 0.4 | Optional Ollama/Hermes/Tailscale adapters and AI detail | Real status where installed, stopped/missing/malformed/timeout tests, no secrets/network transmission, loaded vs generating distinguished |
| M5 | 0.5 | Compact mode, preferences, window adapter, opt-in startup | Persistence and reset, mode switching, compositor feature checks with normal-window fallback, no unauthorized startup edits |
| M6 | 0.6 | Reliability, performance and accessibility | Recorded baseline/load/soak results, graceful collector failures, no leaks/overlaps, regression tests and known limitations |
| M7 | 1.0 | Linux release packaging, documentation and license | Verified clean install/run/remove, release build, actual license and notices, test report, versioned changelog, outstanding limitations disclosed |
| M8 | 1.1 | Windows telemetry provider and runner | Native Windows build/test, accurate telemetry and window capability checks, distribution instructions |
| M9 | 1.2 | macOS telemetry provider and runner | Native macOS build/test, Apple Silicon/Intel scope declared, permission and packaging checks |
| Later | 2.x | Additional skins, advanced read-only process and historical tools | New scope and acceptance criteria agreed separately |

## Current milestone: M1

1. Inspect existing files and tools; do not overwrite user documentation when scaffolding.
2. Verify Flutter/Dart SDK and Linux desktop build dependencies. Record missing requirements; request approval before system package installation.
3. Initialize a Flutter project with Linux runner and maintainable package name `pulse_x` (display name Pulse X). Preserve other platform support in the architecture; generate their runners when useful, not as proof of support.
4. Create typed measurement/status models, Linux provider interfaces, fake readers/clock for testing and the first real collectors.
5. Display true CPU/RAM/storage/uptime in a small functional app, using safe normal window behavior on GNOME Wayland.
6. Run format, static analysis, unit/widget tests and manual Linux verification; document actual results.
7. Update DEVELOPMENT-STATUS and affected evidence documents; stop at M1 gate for review.

## Scope control

Do not start advanced styling, AI adapters, Windows/macOS implementation, new dependencies or future skins merely because a milestone is interesting. Record blockers and alternatives; prefer a working vertical slice. Single-agent implementation is the default, with parallel agents only if work can be cleanly separated and integrated.
