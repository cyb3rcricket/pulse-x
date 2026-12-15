# Changelog

Record notable user-facing changes here. Use an Unreleased section and dated version headings after actual releases. Planning entries are not releases.

## Unreleased

### Beta Release Candidate — `1.0.0-beta.1` (2026-12-12, Milestone 7)

- **Linux x86-64 Release Packaging:**
  - Added reproducible packager (`packaging/linux/build_release.sh` & `packaging/linux/build_appimage.sh`) generating `pulse-x_1.0.0-beta.1_amd64.deb`, portable `pulse-x-1.0.0-beta.1-linux-x86_64.tar.gz`, staged Freedesktop `PulseX.AppDir` (builds `.AppImage` when `appimagetool` is installed), and `SHA256SUMS.txt`.
  - Targeted Zorin OS 18 / Ubuntu 24.04 & 22.04 `amd64` with explicit runtime dependency metadata (`libgtk-3-0t64 | libgtk-3-0`, `libglib2.0-0t64 | libglib2.0-0`, `libepoxy0`, Wayland, Cairo, Pango, Fontconfig) and zero Flutter/Dart host SDK requirement for end users.
  - Added space-safe portable launcher (`pulse-x`) plus optional user-level `install-user.sh` / `uninstall-user.sh` helpers that preserve `~/.config/pulse_x/settings.json` and leave autostart untouched.
- **Branding & Desktop Integration:**
  - Created original Reactor Green vector (`pulse-x.svg`) and raster hicolor icons (`16×16` through `512×512`) derived directly from `ReactorEmblem`.
  - Updated GTK `APPLICATION_ID` to `io.pulsex.PulseX`, set window icon name `pulse-x`, and added validated `io.pulsex.PulseX.desktop` + AppStream `io.pulsex.PulseX.metainfo.xml`.
- **Version, Refresh Presets & Hygiene:**
  - Synchronized version `1.0.0-beta.1` across `pubspec.yaml`, `AppInfo`, UI footers, About tab, `.deb` metadata (`1.0.0~beta.1-1`), release notes, and changelog; removed unused `cupertino_icons` dependency.
  - Added **Live (`1s / 2s`)** and **Economy (`3s / 5s`)** refresh presets in `Preferences -> Monitoring`.
- **Public Documentation, Licensing & CI:**
  - Added public `README.md` with sanitized Full & Compact screenshots, `LICENSE` (proposed MIT, awaiting owner copyright confirmation), `THIRD-PARTY-NOTICES.md`, `CONTRIBUTING.md`, `SECURITY.md`, `docs/RELEASE-NOTES-1.0.0-beta.1.md`, `docs/RELEASE-CHECKLIST.md`, and `.github/workflows/linux-ci.yml`.

### Planning

- Defined Pulse X as a standalone Flutter/Dart desktop application, replacing the earlier GNOME-extension concept.
- Selected Linux-first development with future Windows and macOS adapters.
- Established the Reactor Green design direction, initial features, milestone gates and engineering constraints.
- Prepared initial project documentation.

### Implementation

- **M6 / 0.6 Reliability, Performance, Accessibility & Final Polish (2026-12-12):**
  - Eliminated steady-state Python `hermes` CLI spawns via 60s descriptor caching and native `systemctl --user is-active hermes-gateway.service` probing, cutting default Full total CPU by 75.4% (`24.23% → 5.96%` of 1 core; `0.496%` machine-wide) and peak CPU by 93.7%, and Compact total CPU by 72.0% (`18.04% → 5.05%`).
  - Optimized rendering and sampling with microtask-coalesced snapshot publishing, `RepaintBoundary` isolation on static decorative layers, removal of per-segment/per-path/per-stripe `MaskFilter.blur` passes, quantized meter repaint checks, and executable path caching in `IoCommandRunner`.
  - Hardened GTK3 window lifecycle (`destroy` null safety, `GDK_WINDOW_STATE_ICONIFIED` minimized timer pause/resume), added suspend/resume wall-vs-monotonic clock-drift baseline resets, added Freedesktop `Exec=` path escaping and obsolete-target verification in `LinuxXdgAutostartAdapter`, added `PULSE_X_CONFIG_DIR` support for isolated testing, and synchronized version `0.6.0-dev` across `pubspec.yaml` and `AppInfo`.
  - Improved accessibility and visual polish: visible lime-green keyboard focus rings, clean non-duplicated screen reader semantics on custom controls/graphs/panels/storage rows, reduced-motion propagation (`MediaQuery.disableAnimations`), and widened VRAM readout layout to prevent truncation.
  - Completed before/after Linux release benchmarks, a 5-minute automated release soak test (0 MiB net RSS growth, 0 leaked FDs/threads), security/privacy audit, and 40/40 automated tests (`docs/PERFORMANCE.md`, `docs/TESTING.md`).

- **M5 / 0.5 Desktop Experience, Compact Mode & Preferences (2026-12-12):**
  - Added horizontal Compact Windowshade Mode (`2.png`) sharing the single `SamplingCoordinator` with full mode (preserving rolling history and avoiding duplicate polling) with configurable visible modules.
  - Added platform-independent `WindowAdapter` and minimal native Linux GTK3 `FlMethodChannel` (`pulse_x/window`, ADR-013) supporting integrated Reactor Green custom window controls (minimize, maximize/restore, close, drag-to-move, edge resize, mode switch), native decoration fallback, and truthful GNOME 46 Wayland capability reporting.
  - Added 5-category Reactor Green Preferences (`Appearance`, `Monitoring`, `Integrations`, `Desktop`, `About`) backed by single authoritative `AppInfo` and schema-versioned local `FileSettingsStore` with validation, corruption recovery, reset, and immediate polling stop for disabled services.
  - Added opt-in Linux XDG autostart (`LinuxXdgAutostartAdapter`, off by default) and graphical-session executable lookup (`~/.local/bin`, `/usr/local/bin`) in `IoCommandRunner`.
  - Applied R11 visual refinements (brushed metal texture, deeper chassis bevels, integrated metallic chrome, larger primary readouts).

- **M4 / 0.4 Neural Subsystem (2026-12-12):**
  - Added read-only local Ollama adapter (`http://127.0.0.1:11434/api/{version,ps,tags}`) reporting runtime availability, installed vs. currently resident (loaded) models, quantization, parameter size, context length, expiration, and reported memory/VRAM allocations without inferring active generation or issuing inference requests.
  - Added read-only Hermes Agent adapter (`hermes gateway service-status --json` + `hermes gateway status`) distinguishing not installed, installed/inactive, gateway running, gateway stopped, and unknown/unavailable without reading private config or credentials.
  - Added privacy-safe Tailscale adapter (`tailscale status --json`) distinguishing daemon availability vs. connection state while excluding IPs, account identifiers, and peer details by default.
  - Added independent 10s service polling, per-service in-flight guards, exponential backoff for unavailable services, hardware-telemetry failure isolation, and the reusable Reactor Green `NeuralSubsystemPanel` with compact memory/VRAM meters and an expandable `DETAILS` view.

- **M3 / 0.3 Hardware Telemetry (2026-12-12):**
  - Added multi-GPU Linux discovery and telemetry (`/sys/class/drm/card*`, `amdgpu` sysfs/hwmon, `lspci` model names, `nvidia-smi` fallback) with discrete-first selection, interactive GPU switcher, and explicit `Dedicated VRAM` vs `Shared / UMA` labeling.
  - Added Linux CPU temperature (`/sys/class/hwmon` with sensor labeling) and average clock frequency (`scaling_cur_freq` / `/proc/cpuinfo` fallback).
  - Added monotonic network RX/TX throughput (`/proc/net/dev`, excluding loopback/VPN/virtual interfaces by default) with live equalizer bars and interface switcher.
  - Added physical disk I/O throughput (`/proc/diskstats` whole block devices only) with a live activity LED, and excluded EFI boot partitions from default storage display with an optional `EFI: OFF/ON` toggle.
  - Verified swap capacity against `free -b` and `swapon --show --bytes` and added `/proc/vmstat` swap-in/swap-out activity (`pg/s`).

- **M2 / 0.2 Reactor Green Visual Identity (2026-12-12):**
  - Implemented centralized Reactor Green theme tokens and reusable custom-painted UI components (`ReactorChassis`, `ReactorEmblem`, `ReactorWordmark`, `ReactorModulePanel`, `SlantedSegmentedMeter`, `TelemetryHistoryGraph`, `ReactorLed`, `ReactorStorageRow`) modeled after `1.png` and structured for future compact mode (`2.png`).
  - Replaced the minimal M1 foundation screen with the responsive two-column Reactor Green full dashboard displaying live Linux CPU, memory/swap, storage, and uptime telemetry alongside honest deferred M3/M4 module states.
  - Verified visual fidelity via live-telemetry screenshot comparison against `1.png`, 17 passing automated tests (including narrow viewport and 1.5x text scale), zero analyzer issues, and Linux release build.

- **M1 / 0.1 Foundation (2026-12-12):**
  - Initialized `pulse_x` Flutter Linux desktop application preserving existing project documentation.
  - Added typed measurement/status models, bounded in-memory history, platform provider interfaces, `TelemetryProviderFactory` (with explicit `unsupported` fallback for unimplemented platforms), and `SamplingCoordinator`.
  - Implemented read-only Linux collectors for CPU (`/proc/stat`, `/proc/cpuinfo`), memory/swap (`/proc/meminfo`), local storage mounts (`df -B1 -P -T`), and system identity/uptime (`/etc/os-release`, `/proc/uptime`).
  - Built minimal functional M1 foundation dashboard window (`Pulse X`) and verified with 17 automated unit/widget tests plus Linux release build and live telemetry comparison.
