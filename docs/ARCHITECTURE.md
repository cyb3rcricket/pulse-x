# Architecture

## Decision

Standalone Flutter desktop application with a shared Dart core and platform-specific monitoring providers. No GNOME extension required. Linux implementation first. Prefer Dart I/O; consider Dart FFI, native plugins or a Rust backend only where measured needs justify them.

## Logical data flow

```mermaid
flowchart TD
  A[Flutter full and compact views] --> B[View state / controllers]
  B --> C[Sampling coordinator and bounded history]
  C --> D[TelemetryProvider interfaces]
  D --> E[Linux provider]
  D -. future .-> F[Windows provider]
  D -. future .-> G[macOS provider]
  C --> H[Optional service adapters]
  B --> I[Settings and window capability adapter]
```

Collectors return immutable normalized observations; the coordinator publishes snapshots. UI reads snapshots and never directly invokes `/proc`, shell commands, platform channels or HTTP. A single sampling coordinator serves both modes so switching views does not duplicate polling.

## Proposed project layout

```text
lib/
  main.dart
  app/                 # bootstrap, routing, lifecycle
  core/
    models/            # typed metrics, status, units
    sampling/          # scheduling, rate calculations, history
    providers/         # interfaces and capabilities
    settings/          # preferences, validation, migration
  platforms/
    linux/             # collectors and OS adapters
    windows/           # future
    macos/             # future
  integrations/        # local service adapters
  ui/
    theme/             # Reactor Green tokens
    components/        # gauges, chassis, LEDs, graphs
    screens/           # full dashboard, compact mode, settings
  windowing/           # platform capability wrapper
assets/                # original graphics and license notices
test/                 # mirror core/platform/UI layers
integration_test/     # smoke and lifecycle tests
```

The layout is a proposal, not generated source. Use conventional Flutter desktop runner directories and adjust with rationale.

## Provider contract

Use typed interfaces for CPU, memory, GPU, storage, network, system information and optional services (split by responsibility, not one giant class). Expose capability detection and async sample methods, plus disposal where needed. A platform factory selects implementations at startup. Unimplemented platforms return unsupported explicitly, never Linux fallback data.

> **Portability note (`M8`/`M9`):** Before beginning Windows or macOS ports, update `ServiceProviderFactory` (`lib/core/providers/service_provider_factory.dart`) to dispatch optional service adapters by OS/capability at the composition root (matching `TelemetryProviderFactory`) so non-Linux platforms do not inherit Linux `systemctl` or POSIX path assumptions.

Each measurement should include a typed value or null, unit, source/capability, observation time, status, and optional diagnostic reason. Suggested status vocabulary: valid, warmingUp, unsupported, unavailable, stale, error. Keep last known value only with a visible stale indication and age. Service state is distinct (running/available, stopped, disconnected, unknown, unavailable); do not infer one from another.

Normalize percentages to 0–100, rates to bytes/second, capacity to bytes, temperatures to Celsius, frequencies to Hz, uptime to duration. Convert to human-readable units at presentation; use monotonic elapsed time for deltas and wall time only for display. Store per-interface/per-device counter history keyed by stable identifiers; reset baselines after hotplug or counter reset.

## Sampling and state

- Use a single scheduler or coordinated per-family schedules with in-flight guards and cancellation/lifecycle checks. Default intervals are in FEATURES.md.
- Use asynchronous file I/O, bounded subprocess output and timeouts. Prefer direct file reads to shell pipelines. Pass executable arguments as arrays, not interpolated shell strings.
- Move expensive parsing or computation off the UI isolate only when profiling justifies it. Do not create a new isolate per sample.
- Keep graph history bounded by time/sample count. Represent invalid samples as gaps; never coerce them to zero.
- Publish immutable snapshots via ValueNotifier or similarly small state primitive. Rebuild only affected components; repaint custom gauges only when data or styling changes.
- Pause/reduce unnecessary rendering and sampling when minimized; resume without bogus rate spikes. Dispose timers, streams, HTTP clients, subprocesses and controllers on shutdown.

## Platform and window boundaries

The window adapter exposes available capabilities (normal window, resize, custom chrome, pinning, placement, autostart). On GNOME Wayland, normal window behavior is mandatory and custom positioning is best effort. If native decoration is necessary, keep it. Never switch display protocols or use compositor hacks. Use OS-native login mechanisms only through opt-in settings and explicit approval during development.

## Persistence and privacy

Preferences are local, schema-versioned and validated. Save skin, mode, sampling and selected device IDs; only save window position where supported. Corrupt settings fall back safely. Do not persist raw metric history, process lists, IP addresses, tokens or service configuration secrets by default. Logs are rate-limited and redact identifiers. No externally transmitted data.

## Testing seam

Inject fake clock, file/command/HTTP readers and fake providers for deterministic tests; production provider selection must never silently choose fixtures. Test parser logic without depending on host hardware. See TESTING.md for gates.
