# Architecture decision records

These records capture initial project direction, not implemented behavior. Date: 2026-12-12. Mark later changes as superseding the relevant ADR, with rationale and consequences.

| ID | Status | Decision | Rationale and consequences |
|---|---|---|---|
| ADR-001 | Accepted | Standalone app, not GNOME Shell extension | User wants future ports. True wallpaper-layer placement is no longer required; ordinary windows are acceptable. |
| ADR-002 | Selected | Flutter + Dart | Shared custom-rendered UI and consistent aesthetics. Qt/Python and Tauri were considered; telemetry still needs native adapters. |
| ADR-003 | Accepted | Linux first, Windows/macOS later | Available Zorin target. Native builds and runtime tests required on each OS. |
| ADR-004 | Accepted | Reactor Green as the sole v1 skin | Focus on authentic early-2000s industrial styling and original assets. Extra skins deferred. |
| ADR-005 | Selected | Typed platform telemetry providers | OS-specific collection separated from shared UI; prevents platform assumptions leaking into widgets. |
| ADR-006 | Selected | Dart-first monitoring | Simpler toolchain; use async I/O and supported read-only OS interfaces. |
| ADR-007 | Deferred | Rust/shared native backend | Revisit only if measured performance, platform support or dependency trade-offs justify it. |
| ADR-008 | Selected | Local-only, read-only app | No cloud backend, analytics, secret collection or system administration. Local Ollama API allowed. |
| ADR-009 | Selected | Full and compact view, shared sampler | Winamp-style experience without duplicate polling; compact mode is an ordinary app window. |
| ADR-010 | Selected | Capability-based windowing | Wayland limits positioning/stacking; normal window is mandatory fallback. No display-server changes or compositor bypass. |
| ADR-011 | Proposed | MIT license | Intended open-source licensing; correct copyright holder and third-party notices to be settled before distribution. |
| ADR-012 | Selected | Bounded in-memory history | Avoid disk writes and privacy burden; persistent historical analytics deferred. |
| ADR-013 | Accepted | Native GTK3 `FlMethodChannel` window adapter + pure-Dart JSON settings & XDG autostart (no `window_manager` / `shared_preferences` plugins) | Avoids third-party C++ plugin breakage on Flutter 3.50/Linux, exposes truthful GNOME Wayland vs X11 capabilities behind `WindowAdapter`, and keeps settings/autostart atomic, schema-versioned, and zero-dependency; Windows/macOS runners implement the same `pulse_x/window` channel in M8–M9. |
| ADR-014 | Accepted | Direct POSIX `chmod` via `dart:ffi` (`DynamicLibrary.process()`) for `0700`/`0600` config/autostart file modes, plus `uses-material-design: false` | Dart's `dart:io` provides atomic `File.create(exclusive: true)` (`O_CREAT\|O_EXCL`) but no built-in `chmod`. Looking up standard POSIX `chmod` via `dart:ffi` adds zero third-party packages, zero build changes, and zero subprocesses while enforcing owner-only permissions on Linux/macOS. Disabling `uses-material-design` eliminates an unused 1 KB `MaterialIcons-Regular.otf` subset (CC-BY-4.0 in SDK vs Apache-2.0 notices) because all Pulse X UI glyphs are original `CustomPainter` vector graphics. |
| ADR-015 | Accepted | Linux `setsid` session/process-group isolation plus direct libc `getpgid`/`__errno_location`/`kill` via `dart:ffi` for best-effort bounded subprocess descendant cleanup | On Linux, killing only a direct child PID can leave background descendants alive holding stdout/stderr pipes open after a timeout or byte-cap abort. Launching probes under `/usr/bin/setsid --` (when present) places each probe in its own session/process group (`pgid == childPid`), and looking up libc `getpgid`, `__errno_location`, and `kill` via `dart:ffi` lets `IoCommandRunner` signal `-childPid` with `SIGKILL` only when `childPid > 1`, `childPid != ourPgid`, and either `getpgid(childPid) == childPid` or `getpgid(childPid) == -1` with `errno == ESRCH` after confirmed child exit with open pipes — refusing ambiguous lookup errors (`EPERM`/`EINVAL`/`0`) with zero third-party dependencies and direct-PID `SIGKILL` fallback. Trade-off: numeric PGIDs remain a best-effort POSIX boundary rather than kernel-pinned cgroup/`pidfd` handles, and descendants that explicitly start a new session via `setsid()` escape the parent group. |

## New decision template

### ADR-NNN — Title

- Date:
- Status: proposed / accepted / superseded / deferred
- Context and problem:
- Considered options:
- Decision and rationale:
- Consequences/trade-offs:
- Evidence or links:
- Supersedes (if applicable):

Record consequential technical changes here rather than every small implementation choice. Obtain user approval for major changes in scope, architecture or system configuration.
