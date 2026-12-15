# Pulse X

Developed by Tommy Chapman (Cyb3rCricket).

**System Control Module** · Standalone local-only Linux desktop resource monitor (`v1.0.0-beta.1`)

Pulse X is a native Flutter/Dart desktop system monitor inspired by early-2000s techno-industrial software skins, sculpted metallic instrumentation, and lime-green phosphor displays. Its default visual identity, **Reactor Green**, pairs original custom-rendered gauges and rolling telemetry graphs with real, read-only local Linux hardware and AI service monitoring.

> **Disclaimer:** Pulse X is an independent open-source project inspired by early-2000s techno-industrial interface design. It is **not** affiliated with, endorsed by, or derived from Microsoft or Xbox, and contains no proprietary logos, fonts, skins, or assets.

---

## Screenshots

### Full Dashboard Mode
![Pulse X Full Mode](docs/screenshots/pulse-x-full.png)

### Compact Windowshade Mode
![Pulse X Compact Mode](docs/screenshots/pulse-x-compact.png)

*(Captured on Zorin OS 18.2 Linux x86-64 with live local telemetry; hostname sanitized for public documentation.)*

---

## Key Features

- **Real Hardware Telemetry (Linux):**
  - **CPU:** Aggregate utilization (`/proc/stat`, guest excluded, `iowait` counted as idle), temperature (`/sys/class/hwmon`, e.g., `k10temp`, `coretemp`), and live average clock frequency (`cpufreq` / `/proc/cpuinfo` fallback).
  - **Memory & Swap:** Used RAM (`MemTotal - MemAvailable`), available RAM, total RAM, swap capacity (`SwapTotal` / `SwapFree`), and live swap-in/swap-out activity (`/proc/vmstat`, `pg/s`).
  - **Multi-GPU Support:** Discovers all DRM devices (`/sys/class/drm/card*`) keyed by PCI slot plus optional `nvidia-smi` fallback; discrete-first selection with an interactive GPU switcher and explicit `Dedicated VRAM`, `Shared / UMA`, or `GPU Memory (unclassified)` labeling.
  - **Storage & Disk I/O:** Local physical filesystems (`df -l -B1 -P -T` with pre-query remote and FUSE exclusions, displaying used, total, and available capacity excluding reserved blocks, and hiding EFI boot partitions by default with an optional `EFI: OFF/ON` toggle) plus whole-disk read/write throughput (`/proc/diskstats`) and a live activity LED.
  - **Network Activity:** Monotonic RX/TX throughput (`/proc/net/dev`), excluding loopback/VPN/virtual interfaces by default, with default-route / active-delta auto-selection, live equalizer meters, and an interface switcher.
- **Full & Compact Windowshade Modes:** Switch seamlessly between the full two-column dashboard and the horizontal compact strip without restarting telemetry collectors, duplicating polls, or discarding graph history.
- **Optional Local Neural Subsystem (Read-Only):**
  - **Ollama** (`http://127.0.0.1:11434`): Runtime availability, installed vs. currently resident (loaded) models, quantization, parameter size, context length, expiration, and reported memory/VRAM allocation. Never issues inference requests and explicitly distinguishes model residency from active generation.
  - **Hermes Agent** (optional local CLI / systemd user service): Distinguishes not installed, installed/inactive, gateway running, gateway stopped, and unknown/unavailable without reading private conversations or credentials.
  - **Tailscale** (optional local CLI): Connection state and daemon availability with IP addresses, account identifiers, and peer details hidden by default.
- **Desktop Integration & Preferences:**
  - 5-category Reactor Green Preferences (`Appearance`, `Monitoring`, `Integrations`, `Desktop`, `About`) with **Live** (`1s / 2s`) and **Economy** (`3s / 5s`) refresh presets.
  - Schema-versioned local JSON settings (`~/.config/pulse_x/settings.json`) with validation, corruption recovery, and reset-to-defaults.
  - Integrated Reactor Green custom window chrome with native titlebar fallback and honest GNOME Wayland capability reporting.
  - Opt-in user-level XDG autostart (always **OFF** by default).

---

## Supported Linux Environments

| Environment | Architecture | Status |
|---|---|---|
| **Zorin OS 18.2** (Ubuntu 24.04 `noble` base, GNOME 46 Wayland) | `x86_64` (`amd64`) | Local build and runtime verified. Clean VM installation pending. |
| **Ubuntu 24.04 LTS / 22.04 LTS** derivatives | `x86_64` (`amd64`) | **Current local build declares `libc6 (>= 2.34)` and `libgtk-3-0t64 \| libgtk-3-0`; clean-VM install pending** |
| Other Linux distributions / ARM64 | — | **Untested (do not assume support without testing)** |
| Windows / macOS | — | **Planned for future milestones (M8 / M9); not supported in `1.0.0-beta.1`** |

---

## Installation (Linux x86-64)

End users do **not** need Flutter or Dart installed. Standard desktop libraries (`libgtk-3`, `libglib2.0`, `libepoxy0`, Wayland client/EGL, Cairo, Pango, Fontconfig, `libstdc++6`, `libc6`) are used from the host OS.

### Option A: Debian Package (`.deb`) — Recommended for Zorin OS & Ubuntu

1. Verify the checksum against `SHA256SUMS.txt`:
   ```sh
   sha256sum -c SHA256SUMS.txt --ignore-missing
   ```
2. Install using `apt` (resolves host runtime libraries automatically):
   ```sh
   sudo apt install ./pulse-x_1.0.0-beta.1_amd64.deb
   ```
3. Launch **Pulse X** from your desktop application menu, or run `pulse-x` from a terminal.

The package is designed to preserve `~/.config/pulse_x/settings.json` and autostart preferences during upgrades. Clean VM upgrade testing is pending.

### Option B: Portable Archive (`.tar.gz`) — No Root Required

1. Extract anywhere (paths containing spaces are supported):
   ```sh
   tar -xzf pulse-x-1.0.0-beta.1-linux-x86_64.tar.gz
   cd pulse-x-1.0.0-beta.1-linux-x86_64
   ```
2. Run directly:
   ```sh
   ./pulse-x
   ```
3. *(Optional)* Register a user-level application menu entry and icons in `~/.local/share/`:
   ```sh
   ./install-user.sh
   ```

### Option C: AppDir Staging (AppImage Not Yet Shipped)

An AppDir staging script (`packaging/linux/build_appimage.sh`) is included and stages a validated `PulseX.AppDir` containing `usr/bin/pulse-x` and `AppRun`. Staged AppDir output alone is **not** a `.AppImage` release; building a `.AppImage` requires `appimagetool` on the build host.

---

## Uninstallation

- **Debian package:**
  ```sh
  sudo apt remove pulse-x
  ```
- **Portable archive (user menu entry):**
  ```sh
  ./uninstall-user.sh
  ```
  Then delete the extracted `pulse-x-1.0.0-beta.1-linux-x86_64/` directory.
- **User configuration & optional autostart (manual cleanup if desired):**
  Uninstalling never deletes your personal configuration automatically. To remove saved settings or an opt-in autostart entry:
  ```sh
  rm -rf "${XDG_CONFIG_HOME:-$HOME/.config}/pulse_x"
  rm -f "${XDG_CONFIG_HOME:-$HOME/.config}/autostart/pulse-x.desktop"
  ```

---

## Configuration & Refresh Presets

Open **PREFS** in the top header bar to configure:

- **Appearance:** Startup mode, interface scale (`0.85x–1.50x`), glow intensity, rolling graphs, animation/reduced-motion toggle, custom vs. native titlebar, and compact-mode visible tiles.
- **Monitoring:** Quick **Live (`1s / 2s`)** and **Economy (`3s / 5s`)** presets, per-collector intervals, rolling history window, preferred GPU, preferred network interface, storage volume selection, and EFI partition visibility.
- **Integrations:** Independently enable/disable Ollama, Hermes Agent, and Tailscale monitoring (disabled integrations stop polling immediately) and toggle extended model details.
- **Desktop:** Window size persistence, opt-in launch-at-login (`~/.config/autostart/pulse-x.desktop`), and explicit GNOME Wayland capability disclosures.

Settings are stored at `${XDG_CONFIG_HOME:-$HOME/.config}/pulse_x/settings.json` (or `$PULSE_X_CONFIG_DIR/settings.json` when overridden for isolated testing).

---

## Privacy & Security Principles

- **100% Local & Read-Only:** No analytics, no crash telemetry, no update pings, and no external network connections.
- **Direct Numeric Loopback AI Queries:** Ollama requests are restricted to numeric loopback (`127.0.0.0/8`, `::1`), force direct connections (ignoring proxy environment variables), disable redirects, enforce a single monotonic `2s` deadline, cap responses at `512 KiB`, and use read-only `GET` endpoints only. Refusal checks do not execute the `ollama` CLI.
- **No Privilege Escalation:** Never uses `sudo` or `pkexec`, never installs system packages, never starts/stops/reconfigures services, and never downloads AI models.
- **Privacy by Default:** Tailscale queries pass `--peers=false` (`tailscale status --json --peers=false`) to suppress peer inventory at the CLI boundary and discard any IP addresses, account identifiers, or hostnames from the transient JSON response; Hermes checks never read private conversations or credentials; saved integration opt-outs are loaded before polling starts.
- **Safe Bounded Subprocesses:** All read-only CLI probes execute via a single runner with `runInShell: false`, trusted system-directory lookup for core utilities, `1 MiB` per-stream output caps, and a single overall deadline covering process exit and pipe EOF with `SIGKILL` cleanup.

See [SECURITY.md](SECURITY.md) for reporting guidelines.

---

## Measured Performance (Linux Release Build)

Pulse X is a GPU-rendered Flutter desktop application and does **not** claim negligible or zero resource usage. Measured on Zorin OS 18.2 (`x86_64`, GNOME 46 Wayland, 6-core / 12-thread AMD Ryzen 5 5600G, dual AMD GPUs) against the Linux release binary:

| Mode & Intervals (`core / gpu / storage / service`) | Total CPU avg (1-core) | Total CPU avg (12-thread machine) | RSS | PSS | Private |
|---|---|---|---|---|---|
| **Full — Live preset** (`1s / 2s / 10s / 10s`, M6 all services) | `5.96%` (peak `12.69%`) | `0.496%` | `198.5 MiB` | `111.4 MiB` | `94.4 MiB` |
| **Compact — Live preset** (`1s / 2s / 10s / 10s`, M6 all services) | `5.05%` (peak `11.68%`) | `0.421%` | `191.2 MiB` | `105.5 MiB` | `89.7 MiB` |
| **Full — Economy preset** (`3s / 5s / 30s / 30s`, M6) | `2.99%` (peak `12.71%`) | `0.249%` | `203.0 MiB` | `113.3 MiB` | `98.5 MiB` |
| **Post-remediation Full Live** (`1s / 2s / 10s`, services off, 12s) | `8.25%` (`8.17%` self) | `0.687%` | `205.8 MiB` | `111.8 MiB` | `101.1 MiB` |
| **Post-remediation Full Economy** (`3s / 5s / 30s`, services off, 12s) | `3.17%` (`3.17%` self) | `0.264%` | `204.9 MiB` | `110.8 MiB` | `100.1 MiB` |
| **5-minute Full Live soak** (`300s` after warmup, M6) | `6.91%` (`5.62%` self) | `0.576%` | `199.2 → 199.2 MiB` | `111.4 MiB` | `94.8 MiB` |

- **Honest trade-off disclosure:** The original aspirational single-core idle CPU budgets (`<= 1.0%` full / `<= 0.5%` compact) were **not** achieved at 1 Hz, and packaged RSS endpoints reach `~205–208 MiB` (~85–95 MiB shared GTK/Mesa/Flutter libraries; PSS `105–119 MiB`, Private `90–103 MiB`). Profiling shows telemetry collection uses `< 0.3%` of one core while Flutter GTK / Impeller OpenGLES / Mesa 1 Hz frame submission accounts for the remainder. Switch to the **Economy (`3s / 5s`)** preset in Preferences to reduce steady-state CPU by roughly 22%–62%.
- **Soak caveat:** Observed 5-minute endpoints were flat (`199.2 → 199.2 MiB` RSS, `24 → 24` FDs), which is directional only and does not replace an extended 8-hour soak. Startup timing (`~0.053s`) is a process-ready proxy, not an instrumented rendered first-frame callback.
- Full methodology, pre/post optimization deltas, and 8-hour soak instructions are in [docs/PERFORMANCE.md](docs/PERFORMANCE.md).

---

## Known Limitations & Hardware Notes

- **GNOME Wayland restrictions:** Absolute window positioning, always-on-top pinning, window transparency, and native system tray icons are restricted by GNOME Wayland without compositor extensions. Pulse X detects these honestly and disables unsupported controls in Preferences.
- **GPU coverage:** Dual AMD GPUs (`amdgpu` sysfs/hwmon + `lspci`) are verified on real hardware. NVIDIA (`nvidia-smi`) and Intel DRM paths are implemented and unit-tested, but **physical NVIDIA and Intel GPU hardware testing remains outstanding**.
- **Optional services:** Live idle Ollama, stopped Hermes systemd service, and connected Tailscale were verified read-only on the host; **live loaded Ollama model residency and active running Hermes gateway** were verified via automated fixtures and remain manual verification items.
- **Extended soak & interactive compositor tests:** A 5-minute automated release soak passed with zero memory/FD/thread growth; an 8-hour soak, live minimized-window CPU measurement, physical suspend/resume, multi-monitor, and clean-VM `.deb` install remain tracked in [docs/TESTING.md](docs/TESTING.md) and [docs/RELEASE-CHECKLIST.md](docs/RELEASE-CHECKLIST.md).

---

## Building from Source

Requirements: Flutter stable SDK (`3.50.3+` / Dart `3.14.3+`) and Linux GTK3 desktop build dependencies (`clang`, `cmake`, `ninja-build`, `pkg-config`, `libgtk-3-dev`).

```sh
flutter pub get --enforce-lockfile
dart format --output=none --set-exit-if-changed lib test
flutter analyze --no-pub
flutter test --no-pub
flutter build linux --release --no-pub
```

To build the `.deb` package, portable `.tar.gz` bundle, staged `AppDir` (or `.AppImage` if `appimagetool` is installed), and `SHA256SUMS.txt`:

```sh
./packaging/linux/build_release.sh
```

---

## Contributing & License

- Contributions, bug reports, and hardware telemetry testing (especially NVIDIA/Intel GPUs and non-GNOME compositors) are welcome — see [CONTRIBUTING.md](CONTRIBUTING.md).
- Source code and original Reactor Green visual assets are prepared under the **MIT License** — see [LICENSE](LICENSE) and [THIRD-PARTY-NOTICES.md](THIRD-PARTY-NOTICES.md).
