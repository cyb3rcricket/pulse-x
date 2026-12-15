# Performance budgets and measurement

Last updated: 2026-12-14 (`v1.0.0-beta.1`, Milestone 7 post-remediation verification)

Pulse X monitors resources; it should not become a substantial workload itself. All measurements below were collected against the actual **Linux release executable** (`build/linux/x64/release/bundle/pulse_x`) — never Flutter debug mode.

## Measurement conventions & host environment

- **Host environment (sanitized):** Zorin OS 18.2 (Ubuntu `noble` base), Linux kernel `7.0.0-44-generic` (`x86_64`), GNOME Shell 46.0 on Wayland, 6-core / 12-thread AMD Ryzen 5 5600G, ~30.69 GiB RAM, dual AMD GPUs (`drm:card1` discrete Radeon RX 5500 `3.98 GiB` VRAM + `drm:card2` integrated Cezanne Vega `512 MiB` UMA), local Ollama `0.40.22` (idle, 0 loaded / 1 installed), Hermes Agent `v1.0.2` (stopped systemd user service), Tailscale `1.106.4` (connected).
- **Toolchain:** Flutter `3.50.3` / Dart `3.14.3`, `flutter build linux --release` (Impeller OpenGL ES).
- **CPU percentage conventions:**
  - **`1-core %`**: `(delta_cpu_seconds / wall_seconds) * 100`, where `100%` equals one fully saturated logical CPU core (`SC_CLK_TCK` ticks from `/proc/<pid>/stat`).
  - **`Self CPU`**: `utime + stime` of the `pulse_x` process (UI, raster, GL/Mesa, and Dart worker threads).
  - **`Total CPU`**: `utime + stime + cutime + cstime` (includes reaped child subprocesses such as `df`, `systemctl`, `hermes`, `tailscale`, `lspci`).
  - **`Machine %`**: `Total CPU (1-core %) / 12` logical threads on this host.
- **Memory conventions:** Read from `/proc/<pid>/smaps_rollup` in MiB (`1 MiB = 1024 KiB`).
  - **`RSS`**: Resident Set Size (includes ~85–90 MiB of shared GTK3/Mesa/Flutter/system libraries).
  - **`PSS`**: Proportional Set Size (divides shared mappings across sharing processes).
  - **`Private`**: `Private_Clean + Private_Dirty` (memory uniquely attributed to `pulse_x`).
- **Config isolation:** Benchmarks use `PULSE_X_CONFIG_DIR` pointing to a temporary directory so user settings (`~/.config/pulse_x/settings.json`) and `~/.config/autostart` are never modified while preserving real `$XDG_CONFIG_HOME` for user-level systemd service detection.
- **Startup time (process-ready proxy):** Elapsed wall time from process spawn until Flutter engine worker threads are active (`threads >= 4` and `RSS > 25 MiB`). This is a process-readiness proxy and does **not** directly instrument a rendered first frame callback.
- **GPU delta:** Difference between average `/sys/class/drm/card1/device/gpu_busy_percent` during measurement and a 3-sample pre-launch baseline (indicative only; shared with the GNOME Wayland desktop compositor).

## Pre-optimization baseline vs. post-optimization results

Each scenario ran after a 5-second warm-up for a 20-second measurement window under normal desktop activity (no artificial workloads, no AI models loaded).

| Scenario (intervals: core / GPU / storage / service) | Phase | Startup | Self CPU avg / peak (1-core) | Total CPU avg / peak (1-core) | Total CPU avg (12-thread machine) | RSS end (peak) | PSS end | Private end | Threads max | FDs start→end (max) | Children max |
|---|---|---|---|---|---|---|---|---|---|---|---|
| **Full default, all services** (`1s / 2s / 10s / 10s`) | Pre-M6 (M5 binary) | `0.053s` | `10.52% / 36.00%` | `24.23% / 201.65%` | `2.019%` | `208.4 (211.8) MiB` | `120.5 MiB` | `103.9 MiB` | `43` | `24→24 (29)` | `1` |
| **Full default, all services** (`1s / 2s / 10s / 10s`) | **Post-M6** | **`0.052s`** | **`5.71% / 10.74%`** | **`5.96% / 12.69%`** | **`0.496%`** | **`198.5 (203.7) MiB`** | **`111.4 MiB`** | **`94.4 MiB`** | **`42`** | **`24→24 (28)`** | **`0`** |
| **Full, services disabled** (`1s / 2s / 10s / off`) | Pre-M6 (M5 binary) | `0.053s` | `5.01% / 10.61%` | `5.11% / 10.61%` | `0.426%` | `211.5 (211.5) MiB` | `123.7 MiB` | `107.1 MiB` | `43` | `24→22 (24)` | `0` |
| **Full, services disabled** (`1s / 2s / 10s / off`) | **Post-M6** | **`0.053s`** | **`6.19% / 10.69%`** | **`6.24% / 10.69%`** | **`0.520%`** | **`204.6 (211.3) MiB`** | **`117.7 MiB`** | **`100.7 MiB`** | **`44`** | **`24→22 (24)`** | **`0`** |
| **Compact default, all services** (`1s / 2s / 10s / 10s`) | Pre-M6 (M5 binary) | `0.053s` | `3.70% / 8.79%` | `18.04% / 205.11%` | `1.503%` | `204.5 (206.4) MiB` | `116.0 MiB` | `100.0 MiB` | `43` | `24→24 (29)` | `1` |
| **Compact default, all services** (`1s / 2s / 10s / 10s`) | **Post-M6** | **`0.053s`** | **`4.76% / 8.76%`** | **`5.05% / 11.68%`** | **`0.421%`** | **`191.2 (196.7) MiB`** | **`105.5 MiB`** | **`89.7 MiB`** | **`43`** | **`24→24 (27)`** | **`0`** |
| **Full relaxed intervals** (`3s / 5s / 30s / 30s`) | Pre-M6 (M5 binary) | `0.052s` | `3.03% / 7.82%` | `3.03% / 7.82%` | `0.253%` | `209.8 (210.5) MiB` | `122.1 MiB` | `105.4 MiB` | `42` | `24→22 (27)` | `0` |
| **Full relaxed intervals** (`3s / 5s / 30s / 30s`) | **Post-M6** | **`0.053s`** | **`2.99% / 12.71%`** | **`2.99% / 12.71%`** | **`0.249%`** | **`203.0 (204.4) MiB`** | **`113.3 MiB`** | **`98.5 MiB`** | **`41`** | **`24→22 (24)`** | **`0`** |
| **Packaged `.tar.gz` Full Live** (`1s / 2s / 10s / 10s`, 15s, space path) | **M7 (`1.0.0-beta.1`)** | **`0.053s`** | **`5.65% / 10.56%`** | **`5.98% / 10.56%`** | **`0.498%`** | **`205.1 (205.1) MiB`** | **`117.2 MiB`** | **`100.5 MiB`** | **`44`** | **`24→24 (27)`** | **`0`** |
| **Packaged `.tar.gz` Full Economy** (`3s / 5s / 30s / 30s`, 15s, space path) | **M7 (`1.0.0-beta.1`)** | **`0.054s`** | **`4.68% / 29.27%`** | **`4.68% / 29.27%`** | **`0.390%`** | **`207.3 (208.6) MiB`** | **`119.3 MiB`** | **`102.7 MiB`** | **`43`** | **`24→23 (25)`** | **`0`** |
| **Post-remediation Full Live** (`1s / 2s / 10s`, services off, 12s after 4s warm-up) | **M7 remediation (2026-12-14)** | — | **`8.17%`** | **`8.25%`** (`0.08%` child) | **`0.687%`** | **`205.8 MiB`** | **`111.8 MiB`** | **`101.1 MiB`** | **`41`** | **`22`** | **`0`** |
| **Post-remediation Full Economy** (`3s / 5s / 30s`, services off, 12s after 4s warm-up) | **M7 remediation (2026-12-14)** | — | **`3.17%`** | **`3.17%`** (`0.00%` child) | **`0.264%`** | **`204.9 MiB`** | **`110.8 MiB`** | **`100.1 MiB`** | **`43`** | **`22`** | **`0`** |

*Note: 12–20s benchmark windows are directional spot measurements and do not span the 60s Hermes descriptor refresh cycle (which is captured in the 5-minute soak below).*

### Key measured improvements

1. **Full default total CPU reduced by 75.4% (`24.23% → 5.96%` of 1 core; peak `-93.7%` from `201.65% → 12.69%`)** and **Compact default total CPU reduced by 72.0% (`18.04% → 5.05%` of 1 core; peak `-94.3%`)**.
   - **Root cause identified by profiling:** Pre-M6 `LocalHermesProvider` spawned two Python 3.14 CLI invocations (`hermes gateway service-status --json` + `hermes gateway status`, ~0.8s CPU each) every 10 seconds. Caching the descriptor (60s TTL) and probing steady-state status via native `systemctl --user is-active hermes-gateway.service` (~2 ms C binary) when systemd backend is confirmed cut steady-state optional-integration overhead from **~19% of 1 core down to ~0.0–0.25% of 1 core** (within noise of services-disabled runs).
2. **Coalesced UI snapshot publishing & rendering optimizations:**
   - Replaced 4–6 separate per-tick `ValueNotifier` publishes with non-blocking microtask-coalesced `_stage()` / `_flushPending()` in `SamplingCoordinator` (preserving strict collector failure/hang isolation).
   - Added `RepaintBoundary` isolation on static chassis/emblem/wordmark/bezel/stripe layers, replaced expensive per-segment/per-path/per-stripe `MaskFilter.blur` passes with crisp translucent vector strokes, and tightened `_SlantedSegmentedMeterPainter.shouldRepaint` to compare quantized lit segment count (`_litCount`) rather than raw floating-point percentages.
   - Cached resolved executable paths in `IoCommandRunner` (invalidated on `ProcessException`).
   - Wired native GTK `window-state-event` (`GDK_WINDOW_STATE_ICONIFIED`) + Flutter `WidgetsBindingObserver` (`AppLifecycleState.hidden`/`paused`) to `SamplingCoordinator.setPausedForMinimized(true)` so timers pause cleanly when minimized and delta baselines reset on resume.

## Automated stability soak test (5-minute release run)

Executed on `2026-12-12` against the final M6 release binary (`build/linux/x64/release/bundle/pulse_x`) in Full Default mode with all local services enabled (`1s / 2s / 10s / 10s`), after a 10-second warm-up, for **300 seconds (5 minutes)**. (An extended 8-hour soak has **not** been run yet; see instructions below.)

| Checkpoint | Self CPU avg (1-core) | Total CPU avg (1-core) | RSS | PSS | Private | Threads | Open FDs |
|---|---|---|---|---|---|---|---|
| Minute 1 | `6.29%` | `7.86%` | `201.3 MiB` | `113.5 MiB` | `96.9 MiB` | `41` | `24` |
| Minute 2 | `5.62%` | `7.17%` | `208.4 MiB` | `120.7 MiB` | `104.0 MiB` | `42` | `24` |
| Minute 3 | `5.60%` | `5.85%` | `200.1 MiB` | `112.3 MiB` | `95.7 MiB` | `40` | `24` |
| Minute 4 | `5.29%` | `6.83%` | `207.9 MiB` | `120.2 MiB` | `103.5 MiB` | `41` | `24` |
| Minute 5 | `5.30%` | `6.85%` | `199.2 MiB` | `111.4 MiB` | `94.8 MiB` | `41` | `24` |
| **5-min aggregate** | **`5.62%` (peak `29.25%`)** | **`6.91%` (`0.576%` machine)** | **`199.2 → 199.2 MiB` (peak `211.9`)** | **`111.4 MiB`** | **`94.8 MiB`** | **`42` max** | **`24 → 24` (peak `42`)** |

**Soak observations (5 minutes — directional only; does not establish long-duration zero-leak proof):**
- **Observed endpoints:** RSS started at `199.2 MiB` and ended at `199.2 MiB` (PSS `111.4 MiB`, Private `94.8 MiB`, normal periodic Dart GC sawtooth between `199–208 MiB`, peak `211.9 MiB`). A flat 5-minute endpoint is encouraging but does not replace an 8-hour soak.
- **Stable FDs and threads over 5m:** FDs remained at `24 → 24`; threads remained bounded at `40–42`; transient children maxed at `1` (reaped immediately).
- **60s periodic refresh:** Total CPU averaged `6.91%` vs `5.62%` self CPU (`~1.29%` child overhead over 5 minutes, reflecting the 60s `hermes gateway service-status --json` TTL refresh + `df` + `tailscale`).

## Assessment against provisional performance budgets

| Budget target | Measured (M6–M7 & post-remediation) | Status & engineering trade-off |
|---|---|---|
| Startup `<= 2.0s` | **`0.052–0.054s`** (process-ready proxy only; first-frame render callback not yet instrumented) | **Proxy met; rendered first-frame timing remains unmeasured** |
| Full-mode RSS `<= 200 MiB` | **`198.5–208.6 MiB` RSS** (`110.8–119.3 MiB` PSS / `94.4–102.7 MiB` Private) | **Near/slightly above 200 MiB RSS across packaged runs** (~85–95 MiB of RSS is shared GTK/Mesa/Flutter runtime libraries; PSS and Private remain well below 150 MiB) |
| No unbounded memory, FD, thread, or subprocess growth | `199.2 → 199.2 MiB` RSS, `24 → 24` FDs, `40–42` threads over 5m soak | **5m endpoints stable; 8h user soak still required** |
| Full idle CPU `<= 1.0%` of 1 core | `5.71–8.25%` of 1 core (`0.496–0.687%` machine-wide) at 1 Hz; `2.99–4.68%` of 1 core (`0.249–0.390%` machine-wide) at Economy `3s/5s/30s` | **Above 1-core aspirational target; documented trade-off.** Per-thread `/proc/<pid>/task/*/stat` profiling shows ~90% of CPU is Flutter GTK + Impeller OpenGLES + Mesa driver frame submission at 1 Hz rather than telemetry parsing (<0.3% of 1 core). Switching to the **Economy (`3s / 5s`)** preset reduces steady-state CPU by roughly 22%–62% depending on desktop load. |
| Compact idle CPU `<= 0.5%` of 1 core | `4.76–5.05%` of 1 core (`0.421%` machine-wide) at 1 Hz | **Above 1-core aspirational target; same Flutter 1 Hz raster floor** (~20% lower than Full mode, 10 MiB lower RSS/PSS). |
| Minimized CPU `<= 0.25%` of 1 core | Timer pause wired (`GDK_WINDOW_STATE_ICONIFIED` + `AppLifecycleState.hidden`) and unit-tested | **Automated unit-verified; live GNOME Wayland minimized measurement pending manual check** (Wayland does not allow synthetic client-driven unminimize/minimize instrumentation reliably without user interaction). |
| Preferences open / Mode switching / Elevated workload / Active AI workload | Not individually benchmarked on live host in M6 (mode switching history preservation verified in widget tests; active AI workload intentionally not triggered without approval) | **Explicitly untested / outstanding manual checks.** |

## Instructions for extended 8-hour user-operated soak test

The 8-hour soak test has **not** been executed automatically. To run an unattended 8-hour read-only soak test against the release executable without altering your Pulse X settings:

```sh
# 1. Launch Pulse X release binary with an isolated config directory:
TMP_CFG="$(mktemp -d)"
PULSE_X_CONFIG_DIR="$TMP_CFG" ./build/linux/x64/release/bundle/pulse_x &
PX_PID=$!

# 2. Sample CPU, RSS/PSS, threads, and FDs every 5 minutes for 8 hours (96 samples):
echo "timestamp,elapsed_s,cpu_pct_1core,rss_kib,pss_kib,threads,fds" > pulse_x_soak_8h.csv
START=$(date +%s)
for i in $(seq 1 96); do
  sleep 300
  kill -0 "$PX_PID" 2>/dev/null || { echo "Process exited early at sample $i"; break; }
  NOW=$(date +%s)
  CPU=$(ps -p "$PX_PID" -o %cpu= | tr -d ' ')
  RSS=$(awk '/^Rss:/ {print $2}' "/proc/$PX_PID/smaps_rollup")
  PSS=$(awk '/^Pss:/ {print $2}' "/proc/$PX_PID/smaps_rollup")
  THR=$(ls "/proc/$PX_PID/task" | wc -l)
  FDS=$(ls "/proc/$PX_PID/fd" | wc -l)
  echo "$(date -Iseconds),$((NOW-START)),$CPU,$RSS,$PSS,$THR,$FDS" >> pulse_x_soak_8h.csv
done

# 3. Stop cleanly and remove temporary config:
kill -TERM "$PX_PID" && wait "$PX_PID"
rm -rf "$TMP_CFG"
```

Review `pulse_x_soak_8h.csv` for flat RSS/PSS after the first 10 minutes, stable FD count (~22–28), stable thread count (~40–45), and clean exit.
