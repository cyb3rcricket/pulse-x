# Platform support matrix

Last updated: 2026-12-14 (`v1.0.0-beta.1`, Milestone 7 post-remediation)

This matrix distinguishes verified runtime behavior, compatible packaging, and planned future milestones. Flutter desktop availability is not proof that hardware telemetry works on a given platform.

| Capability | Linux (`x86_64`, Zorin OS 18.2 / GNOME 46 Wayland) | Windows (`M8`) | macOS (`M9`) |
|---|---|---|---|
| Native Flutter release binary | **Verified** (`build/linux/x64/release/bundle/pulse_x`, deterministic `.deb` & `.tar.gz`, staged `AppDir` — not an `.AppImage` without `appimagetool`) | Planned | Planned |
| CPU, RAM, swap, uptime | **Verified** (`/proc/stat` aggregate, `/proc/meminfo` with Used/Available/Total, `/proc/vmstat` with resume reset, `/proc/uptime`, `hwmon`, `cpufreq`; per-core CPU breakdown deferred post-beta) | Planned (Win32 / PDH) | Planned (Mach / `sysctl`) |
| Storage & disk I/O | **Verified** (`df -l -B1 -P -T` with pre-query remote/FUSE exclusions, Available/Used/Total readout, EFI toggle, `/proc/diskstats` whole-disk R/W) | Planned | Planned |
| Network throughput | **Verified** (`/proc/net/dev` monotonic RX/TX, `/proc/net/route` default-route / active-delta selection, loopback/VPN/virtual excluded) | Planned | Planned |
| Multi-GPU telemetry | **Verified on dual AMD GPUs** (`amdgpu` sysfs/hwmon + `lspci`, PCI-slot identity, Dedicated VRAM / Shared UMA / unclassified labels); NVIDIA (`nvidia-smi`) & Intel sysfs paths parser/unit-tested only (no Intel-specific hardware fixture beyond generic DRM/temp-only tests); **physical NVIDIA/Intel GPUs untested** | Planned | Planned |
| Local AI & Tailscale (read-only) | **Verified read-only** for direct numeric loopback Ollama (`127.0.0.1`/`::1`, proxy bypassed, non-executing CLI check), Hermes (`v1.0.2`, `systemd` fast path), Tailscale (`tailscale status --json --peers=false`, IPs/peers hidden); **live loaded Ollama model & active Hermes gateway fixture-tested only** | Planned | Planned |
| Full & Compact modes | **Verified** (shared `SamplingCoordinator`, time-windowed history preserved across mode switches, overflow-free at `640×520` / `520×195` up to `2.0×` text scale) | Planned | Planned |
| Custom window chrome | **Implemented** (`pulse_x/window` GTK3 channel with GDK backend detection, bounded geometry validation, and native fallback); **interactive Wayland pointer drag/resize/minimize manual check pending** | Planned | Planned |
| Always-on-top / exact placement / transparency / system tray | **Unsupported on GNOME 46 Wayland without extensions** — truthfully detected via GDK backend and disabled in Preferences (window position restoration also marked unimplemented on X11) | Planned | Planned |
| Autostart | **Implemented opt-in XDG** (`~/.config/autostart/pulse-x.desktop`, OFF by default, `X-PulseX-Managed=true` ownership check, exclusive temp files, Freedesktop `%`/quote escaping, open-time reconciliation); **actual login-session launch manual check pending** | Planned | Planned |
| Distribution | **Built & verified in isolated staging** (deterministic `.deb` with derived `libc6 (>= 2.34)` floor, zero-builder-leak `.tar.gz`, `SHA256SUMS.txt`, validated AppStream XML, staged `AppDir` with `usr/bin/pulse-x`); **clean-VM `.deb` install/upgrade/remove, and `.AppImage` build remain pending** | Planned | Planned |

## Porting rules

- Implement new providers behind existing typed interfaces (`lib/core/providers/*`, `lib/windowing/*`). No Linux paths or OS-specific branches in shared widgets.
- Keep GPU and temperature support separate from basic CPU/RAM support. Never require all metrics on all machines.
- Determine supported architecture and OS-version ranges from actual SDK, dependencies, and testing. Do not claim compatibility with untested Linux distributions or Windows/macOS versions.
- Build and verify each native target on an appropriate host/CI runner. A successful build is not a runtime telemetry test.

## Evidence log

| Platform | Version / architecture | Build | Runtime | Date | Notes |
|---|---|---|---|---|---|
| Zorin OS 18.2 (Ubuntu 24.04 `noble` base) | Kernel `7.0.0-44-generic`, `x86_64`, GNOME 46.0 Wayland | **Pass** (`flutter build linux --release`, `.deb`, `.tar.gz`) | **Verified** (benchmarks, 5m soak, live HW & idle services) | 2026-12-12 | Primary beta verification host; dual AMD GPUs |
| Ubuntu 24.04 / 22.04 derivatives | `x86_64` (`amd64`) | Packaging declares `libc6 (>= 2.34)` and `libgtk-3-0t64 \| libgtk-3-0` | **Untested on clean VM** (minimum verified distro not yet established) | 2026-12-14 | Clean-environment `.deb` install/upgrade/remove required before claiming base compatibility (`docs/RELEASE-CHECKLIST.md`) |
| Windows | TBD | Not run | Not run | — | Future Milestone 8 |
| macOS | TBD | Not run | Not run | — | Future Milestone 9 |
