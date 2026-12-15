# Development environment

## Confirmed target session

User-provided terminal results, 2026-12-12:

```text
XDG_SESSION_TYPE=wayland
XDG_CURRENT_DESKTOP=zorin:GNOME
GNOME Shell 46.0
```

Zorin OS is the initial development target. Exact OS release, CPU architecture, SDK versions, memory/GPU and sensor capabilities have not been verified in this project. Local AI services are expected to be relevant; their current installation/status must be detected. Do not assume a particular RAM size or GPU from visual concepts. Hostname, network addresses and other machine identifiers are intentionally omitted from committed documentation.

## M1 discovery checklist

Run read-only checks locally, selecting those applicable. Do not install packages automatically or capture raw sensitive configuration.

```sh
cat /etc/os-release
uname -m
uname -r
printf '%s\n' "$XDG_SESSION_TYPE" "$XDG_CURRENT_DESKTOP"
gnome-shell --version
command -v flutter dart git cmake ninja clang pkg-config
flutter --version
flutter doctor -v
lscpu
free -h
lsblk -o NAME,SIZE,TYPE,FSTYPE,MOUNTPOINTS
lspci -nnk
```

If tools are absent, mark missing and continue where possible. For GPU, inspect available read-only DRM/hwmon interfaces and vendor query tools (`nvidia-smi` when present); record capability, not serials. Discover filesystem and network interface capabilities without storing addresses, SSIDs, serials or user-specific paths in public files. Check display scaling and usable window behavior interactively. Verify Ollama using its local API; inspect only documented safe Hermes and Tailscale status interfaces, not credentials or full config.

## Inventory to update after discovery

Verified read-only on 2026-12-12:

| Item | Current evidence |
|---|---|
| Zorin release / kernel / architecture | Zorin OS 18.2 (Ubuntu `noble` base) / Linux `7.0.0-44-generic` / `x86_64` |
| GNOME / session | GNOME Shell 46.0 / `wayland` (`zorin:GNOME`), confirmed |
| Flutter / Dart versions | Flutter `3.50.3` (`stable`, user-level install at `~/development/flutter`), Dart `3.14.3`, DevTools `2.61.0` (added to `~/.bashrc` and `~/.profile`) |
| Linux build dependencies | Verified via `flutter doctor -v` (`[✓] Linux toolchain`): `clang` 18.1.3, `cmake` 3.28.3, `ninja` 1.11.1, `pkg-config` 1.8.1, GTK 3 dev headers, OpenGL 4.6 / GLES 3.2 (Mesa 25.2.8, `radeonsi` on Navi 14), plus `git`, `curl`, `unzip`, `xz`, `gcc`, `g++`, `libstdc++-13-dev`. Android and Chrome toolchains intentionally absent (not required for Linux desktop). |
| CPU and RAM capabilities | 6-core / 12-thread x86_64 CPU (AMD Ryzen 5 5600G); ~30 GiB RAM, 2.0 GiB swap |
| GPU and available driver telemetry | Dual AMD GPUs (`amdgpu` driver: discrete Navi 14 + integrated Cezanne); `/sys/class/drm` (`card1`, `card2`) and `/sys/class/hwmon` (`hwmon0`–`hwmon4`) present; `nvidia-smi` and `rocm-smi` absent |
| Storage / network / temperature interfaces | Two local disks (root `ext4`, EFI `vfat`, secondary `ntfs` mount); `/sys/class/hwmon`, `/sys/class/thermal`, and `sensors` present |
| Ollama / Hermes / Tailscale status capability | Verified read-only (2026-12-12): Ollama `0.40.22` local loopback API (`/api/version`, `/api/ps`, `/api/tags`, `details.context_length` exposed); Hermes Agent `v1.0.2` (`hermes gateway service-status --json` + `hermes gateway status`, systemd backend); Tailscale `1.106.4` (`tailscale status --json`, `BackendState` + `Self.Online` verified, private fields redacted) |
| Window transparency/pinning/position behavior | Verified on GNOME 46 Wayland (2026-12-12): resize, frameless custom chrome (`gtk_window_set_decorated(FALSE)` + `xdg_toplevel` drag/resize/min/max/close), and native titlebar fallback supported; absolute window positioning, always-on-top, compositor transparency, and native system tray restricted/unsupported on GNOME 46 Wayland and reported honestly in Preferences |
| Build, test and packaging tools | `flutter` (`linux-x64` device detected by `flutter devices`), `dart`, `apt-get`, `dpkg`, `flatpak`, `snap` available |

Record redacted summaries and actual command outcomes. Keep any detailed private diagnostics in a local ignored file if needed. Ask before privileged installs, login changes or system modifications. Consult current official Flutter Linux desktop setup documentation instead of assuming a package list is valid for the detected Zorin version.
