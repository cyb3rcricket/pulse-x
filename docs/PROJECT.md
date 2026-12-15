# Product specification

## Identity

- Name: Pulse X
- Subtitle: System Control Module
- Repository: `pulse-x`
- Default skin: Reactor Green
- Intended license: MIT (not yet applied)
- Initial platform: Zorin OS / Linux desktop
- Future platforms: Windows and macOS

## Vision

Create a useful everyday system monitor that feels like an original piece of futuristic computer instrumentation from 2001–2004. The historical reference is the original Xbox dashboard and desktop/media-player skins, not a reproduction of Microsoft intellectual property. The product is a real standalone desktop app; it does not simulate telemetry or require embedding into GNOME.

## User needs

See resource pressure at a glance while coding, working and running local AI. Open the expanded dashboard for deeper inspection or switch to a small, unobtrusive compact mode. Understand whether a metric is unavailable rather than being misled by a zero or stale reading. Keep the application local, lightweight, configurable and portable.

## Scope

Linux v1.0: CPU, RAM, swap, storage, network, system identity/uptime, available GPU and temperature metrics, short rolling graphs, optional local AI/service status, full and compact views, preferences and documented installation. Exact functional requirements are in FEATURES.md.

Future: Windows/macOS providers, additional skins, process explorer, long-term analytics, advanced hardware diagnostics and richer AI inspection. Read-only throughout unless the project scope is explicitly changed later.

## Non-goals

- A GNOME Shell extension, wallpaper widget, browser UI, web server or general-purpose widget framework.
- Guaranteed always-on-top or exact screen coordinates on every compositor.
- Benchmarking workloads, overclocking, process termination, fan control, driver changes, service administration or remote access.
- A local AI chat client or model manager; monitoring only.
- Mandatory cloud account, analytics, network scanning or persistent hardware history in v1.
- Supporting all operating systems and GPUs in the initial release.

## Success criteria for Linux v1.0

1. A native Flutter Linux build launches and exits cleanly; full and compact layouts work on the target session.
2. Core telemetry is accurate against independent OS tools within documented sampling and unit differences; unsupported readings are labeled.
3. Reactor Green is recognizably early-2000s industrial design, with original assets and readable, accessible controls.
4. Local AI status is read-only and truthful even when models or services are missing.
5. User settings persist and a normal-window fallback works when compositor features are unavailable.
6. Idle/loaded resource overhead is measured, not assumed; no unbounded growth or overlapping sampling.
7. Automated tests and actual manual tests are documented with limitations; installation/removal is reversible.
8. UI/domain code is independent of Linux collectors so future platform providers can be added without rewriting the dashboard.

## Priority rule

Accuracy and stability first; visual craftsmanship second but not optional for release; performance and privacy throughout. Defer nonessential features rather than compromise the core experience.
