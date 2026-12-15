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
