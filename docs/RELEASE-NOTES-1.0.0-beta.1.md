# Pulse X v1.0.0-beta.1 — Draft Release Notes

**Release type:** Initial Public Linux x86-64 Beta  
**Release date** — Pending beta approval.
**Target platforms** — Tested locally on Zorin OS 18.2 (x86-64). Clean installation testing is pending for Zorin OS 18.2 and Ubuntu 24.04 and 22.04 derivatives.

> **Draft notice** — The release identity is confirmed. Publication remains pending the [M7 release checklist](RELEASE-CHECKLIST.md).

---

## Highlights

- **Original Reactor Green Visual Identity:** Sculpted gunmetal outer chassis with brushed metallic texture, chamfered bevels, original illuminated reactor-core emblem, slanted segmented utilization meters, dark-grid rolling telemetry graphs, and glowing status jewels — with zero proprietary Xbox or Microsoft assets.
- **Real Local Linux Hardware Telemetry:**
  - CPU utilization (`/proc/stat`), temperature (`hwmon`), and live clock frequency (`cpufreq`).
  - Physical RAM (`MemTotal - MemAvailable`), swap usage, and live swap activity (`/proc/vmstat`).
  - Multi-GPU discovery (`/sys/class/drm/card*`, `amdgpu`, `lspci`, `nvidia-smi` fallback) with discrete-first selection and explicit `Dedicated VRAM` vs. `Shared / UMA` labeling.
  - Local storage volumes (EFI boot partitions hidden by default with `EFI: OFF/ON` toggle) and whole-disk R/W throughput (`/proc/diskstats`) with live activity LED.
  - Monotonic network RX/TX throughput (`/proc/net/dev`) with live equalizers and interface switching.
- **Full & Compact Windowshade Modes:** Switch between the full dashboard and horizontal compact strip seamlessly while sharing a single `SamplingCoordinator` (no duplicate polls, no lost graph history).
- **Optional Read-Only Neural Subsystem:** Local Ollama runtime & loaded-model residency/VRAM monitoring (loopback-only, never triggers inference), Hermes Agent gateway status (using lightweight `systemctl --user is-active` fast path when installed under systemd), and privacy-safe Tailscale connection status (IPs/accounts/peers hidden).
- **Preferences, Refresh Presets & Desktop Integration:** 5-category Reactor Green Preferences with **Live (`1s / 2s`)** and **Economy (`3s / 5s`)** refresh presets, schema-versioned persistent settings, integrated custom window controls with native titlebar fallback, truthful GNOME Wayland capability reporting, and opt-in XDG autostart (OFF by default).

## Release Artifacts (Linux x86-64)

- `pulse-x_1.0.0-beta.1_amd64.deb` — Debian/Ubuntu/Zorin OS package (`/opt/pulse-x`, `/usr/bin/pulse-x`, Freedesktop launcher, AppStream metadata, hicolor + SVG icons).
- `pulse-x-1.0.0-beta.1-linux-x86_64.tar.gz` — Self-contained portable archive with space-safe launcher (`./pulse-x`) and optional `./install-user.sh` / `./uninstall-user.sh` helpers.
- `SHA256SUMS.txt` — SHA-256 verification checksums for all artifacts.
- *(Note: AppImage staging is provided via `packaging/linux/build_appimage.sh`; `.AppImage` binary requires `appimagetool`.)*

## Measured Performance Summary

Measured on the Linux release executable (Zorin OS 18.2, GNOME 46 Wayland, 6C/12T AMD Ryzen 5 5600G):
- **Full Live (`1s / 2s / 10s / 10s`):** `5.96%` of 1 logical core (`0.496%` machine-wide), `198.5 MiB` RSS (`111.4 MiB` PSS, `94.4 MiB` Private).
- **Compact Live (`1s / 2s / 10s / 10s`):** `5.05%` of 1 logical core (`0.421%` machine-wide), `191.2 MiB` RSS (`105.5 MiB` PSS, `89.7 MiB` Private).
- **Full Economy (`3s / 5s / 30s / 30s`):** `2.99%` of 1 logical core (`0.249%` machine-wide), `203.0 MiB` RSS (`113.3 MiB` PSS, `98.5 MiB` Private).
- **5-minute stability soak:** `199.2 → 199.2 MiB` RSS (`0.0 MiB` growth), `24 → 24` FDs, `40–42` threads.

## Known Limitations (Beta)

- Aspirational single-core idle CPU targets (`<= 1%` full / `<= 0.5%` compact) are not met at 1 Hz due to Flutter GTK/Impeller/Mesa frame rendering overhead; use the **Economy** preset for lower idle CPU.
- GNOME Wayland restricts absolute window placement, always-on-top, window transparency, and native system tray icons (honestly disabled in Preferences).
- Physical **NVIDIA** and **Intel** GPU hardware, live loaded **Ollama** models, active running **Hermes** gateway, physical suspend/resume, multi-monitor, clean-VM `.deb` install, and an extended **8-hour** soak test remain open pre-publication checks in the [M7 checklist](RELEASE-CHECKLIST.md).
- Linux `x86_64` only for `1.0.0-beta.1`; Windows and macOS are planned for future milestones.
