# Pulse X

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
  - **Memory & Swap:** Used RAM (`MemTotal - MemAvailable`), total RAM, swap capacity (`SwapTotal` / `SwapFree`), and live swap-in/swap-out activity (`/proc/vmstat`, `pg/s`).
  - **Multi-GPU Support:** Discovers all DRM devices (`/sys/class/drm/card*`) plus optional `nvidia-smi` fallback; discrete-first selection with an interactive GPU switcher and explicit `Dedicated VRAM` vs. `Shared / UMA` labeling.
  - **Storage & Disk I/O:** Local physical filesystems (`df -B1 -P -T`, excluding pseudo/snap/remote mounts and hiding EFI boot partitions by default with an optional `EFI: OFF/ON` toggle) plus whole-disk read/write throughput (`/proc/diskstats`) and a live activity LED.
  - **Network Activity:** Monotonic RX/TX throughput (`/proc/net/dev`), excluding loopback/VPN/virtual interfaces by default, with live equalizer meters and an interface switcher.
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
| **Zorin OS 18.2** (Ubuntu 24.04 `noble` base, GNOME 46 Wayland) | `x86_64` (`amd64`) | **Verified (primary beta target)** |
| **Ubuntu 24.04 LTS / 22.04 LTS** derivatives | `x86_64` (`amd64`) | **Compatible packaging (`libgtk-3-0t64 \| libgtk-3-0`); clean-VM install pending** |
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

Upgrading an existing `.deb` installation preserves user preferences in `~/.config/pulse_x/settings.json` and never alters autostart configuration.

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

### Option C: AppImage (Build-Ready)

An AppDir staging script (`packaging/linux/build_appimage.sh`) is included. If `appimagetool` is available, `packaging/linux/build_release.sh` produces `Pulse_X-1.0.0-beta.1-x86_64.AppImage` automatically.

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
- **Loopback-Only AI Queries:** Ollama requests are restricted to loopback (`127.0.0.1` / `localhost` / `::1`) with redirects disabled, `2s` timeouts, `512 KiB` response caps, and read-only `GET` endpoints only.
- **No Privilege Escalation:** Never uses `sudo` or `pkexec`, never installs system packages, never starts/stops/reconfigures services, and never downloads AI models.
- **No Secret Scraping:** Never reads API keys, credentials, environment secrets, private Hermes conversations, or Tailscale peer IPs/account identifiers.
- **Safe Subprocesses:** All read-only CLI probes execute via a single runner with `runInShell: false`, bounded output caps, and explicit timeouts with `SIGKILL` cleanup.

See [SECURITY.md](SECURITY.md) for reporting guidelines.

---

## Measured Performance (Linux Release Build)

Pulse X is a GPU-rendered Flutter desktop application and does **not** claim negligible or zero resource usage. Measured on Zorin OS 18.2 (`x86_64`, GNOME 46 Wayland, 6-core / 12-thread AMD Ryzen 5 5600G, dual AMD GPUs) against the Linux release binary:

| Mode & Intervals (`core / gpu / storage / service`) | Total CPU avg (1-core) | Total CPU avg (12-thread machine) | RSS | PSS | Private |
|---|---|---|---|---|---|
| **Full — Live preset** (`1s / 2s / 10s / 10s`, all services) | `5.96%` (peak `12.69%`) | `0.496%` | `198.5 MiB` | `111.4 MiB` | `94.4 MiB` |
| **Compact — Live preset** (`1s / 2s / 10s / 10s`, all services) | `5.05%` (peak `11.68%`) | `0.421%` | `191.2 MiB` | `105.5 MiB` | `89.7 MiB` |
| **Full — Economy preset** (`3s / 5s / 30s / 30s`) | `2.99%` (peak `12.71%`) | `0.249%` | `203.0 MiB` | `113.3 MiB` | `98.5 MiB` |
| **5-minute Full Live soak** (`300s` after warmup) | `6.91%` (`5.62%` self) | `0.576%` | `199.2 → 199.2 MiB` | `111.4 MiB` | `94.8 MiB` |

- **Honest trade-off disclosure:** The original aspirational single-core idle CPU budgets (`<= 1.0%` full / `<= 0.5%` compact) were **not** achieved at 1 Hz. Profiling shows telemetry collection uses `< 0.3%` of one core while Flutter GTK / Impeller OpenGLES / Mesa 1 Hz frame submission accounts for the remainder. Switch to the **Economy (`3s / 5s`)** preset in Preferences to roughly halve CPU usage.
- **Memory note:** RSS includes ~85–90 MiB of shared host GTK/Mesa/Flutter libraries; PSS (`105–118 MiB`) and Private memory (`90–101 MiB`) reflect Pulse X's actual footprint.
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
flutter pub get
dart format --output=none --set-exit-if-changed lib test
flutter analyze
flutter test
flutter build linux --release
```

To build the `.deb` package, portable `.tar.gz` bundle, staged `AppDir` (or `.AppImage` if `appimagetool` is installed), and `SHA256SUMS.txt`:

```sh
./packaging/linux/build_release.sh
```

---

## Contributing & License

- Contributions, bug reports, and hardware telemetry testing (especially NVIDIA/Intel GPUs and non-GNOME compositors) are welcome — see [CONTRIBUTING.md](CONTRIBUTING.md).
- Source code and original Reactor Green visual assets are prepared under the **MIT License** — see [LICENSE](LICENSE) (pending final copyright holder confirmation before public release) and [THIRD-PARTY-NOTICES.md](THIRD-PARTY-NOTICES.md).
