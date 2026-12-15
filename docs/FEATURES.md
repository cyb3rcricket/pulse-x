# Functional requirements

Status: living specification (`1.0.0-beta.1` implements P0 and Linux P1 scope except per-core CPU breakdown and position restoration, explicitly noted below). P0 = foundation/release-critical; P1 = Linux release feature, gated by hardware or platform capability; P2 = future. See ROADMAP.md for sequencing.

## Core telemetry

| ID | Priority | Requirement |
|---|---|---|
| CPU-01 | P0 | Overall utilization, segmented/circular gauge and rolling history. Linux: delta of `/proc/stat`; exclude guest fields from sum to avoid double counting. Document idle/iowait convention. First sample and reset are unavailable/warming up. |
| CPU-02 | P1 | CPU model, logical cores, supported frequency and temperatures (per-core load breakdown deferred post-`1.0.0-beta.1`). Label actual reported sensor/frequency meaning; no guessed sensors. |
| RAM-01 | P0 | Total, used, available and percentage; Linux used = total − MemAvailable. Use explicit unit conversion, handle missing fields and inconsistent totals. |
| RAM-02 | P1 | Swap total, used, percentage; no division by zero when swap is disabled. |
| GPU-01 | P1 | Discover GPUs; model, utilization, temperature, VRAM usage/total where supported. NVIDIA via supported `nvidia-smi` query; AMD/Intel via accessible supported driver interfaces. Integrated/shared memory is not dedicated VRAM. Multiple GPUs selectable. |
| GPU-02 | P2 | Power and additional hardware sensors where justified. |
| STOR-01 | P0 | Discover meaningful local mounted filesystems; user-selectable, used/total/free or available and percent with documented filesystem semantics. Show system volume, additional selected volumes; `/mnt/Backups` is a possible local example, not a hardcoded dependency. Exclude duplicate, pseudo and remote filesystems by default; handle unmount safely. |
| STOR-02 | P1 | Read/write throughput from actual counter deltas; distinguish device I/O from filesystem capacity, handle partition/device double counting. Optional activity LED. |
| NET-01 | P1 | Selected interface and real RX/TX bytes/s using deltas / monotonic elapsed seconds. Interface changes, reset and first sample invalidate baseline. Do not sum VPN and underlying link traffic by default. |
| SYS-01 | P0 | OS, kernel, hostname (local UI only), uptime; use monotonic uptime sources where available. |
| PROC-01 | P2 | Read-only process explorer/top processes with CPU/memory semantics and no sensitive command lines by default. |

## Neural subsystem and connectivity (optional)

| ID | Priority | Requirement |
|---|---|---|
| AI-01 | P1 | Ollama local runtime availability and loaded model list via documented local API, including `/api/ps`; distinguish installed from loaded. Display model memory/VRAM fields as reported allocation, not actual instantaneous GPU utilization. Empty list = no loaded models. Do not infer active generation. |
| AI-02 | P1 | Hermes Agent/gateway status through a verified read-only local interface. Distinguish installed from running; unknown if no reliable signal. Never read secrets, message history or authentication configuration. |
| AI-03 | P1 | Tailscale connection status via supported local status command/API. Device/IP hidden by default. Never change VPN state; distinguish disconnected from missing executable and failed query. |

Local services are independently optional. Default Ollama endpoint is loopback only (`http://127.0.0.1:11434`); do not probe networks, follow remote redirects or send model prompts. Use bounded responses and timeouts. Service status lights must correspond to evidence, not decorative fake activity.

## Application and preferences

| ID | Priority | Requirement |
|---|---|---|
| APP-01 | P0 | Standalone resizable Flutter desktop window, normal native-window fallback, full dashboard with CPU/RAM/storage/uptime foundation. |
| APP-02 | P0 | Reactor Green theme, original artwork, custom gauges, history graphs, accessible labels/focus, responsive layout. |
| APP-03 | P1 | Compact windowshade mode shares sampler and state with full view; expand/collapse works without data reset. |
| APP-04 | P1 | Custom chrome, pin/always-on-top, position restore, opacity and transparency only if supported. Explicit unavailable capability; no GNOME/Wayland hacks. Never require these for normal use. |
| APP-05 | P1 | Settings: sampling intervals, graph history, enabled sections, selected GPU/storage/interface, mode, scale, optional effects and reset. Persist validated non-sensitive preferences. |
| APP-06 | P1 | Opt-in autostart where available, off by default; reversible user-level setup. Do not silently configure login startup. |
| APP-07 | P1 | Hardware and AI detail views for actual supported metrics; preferences/about and meaningful error/empty states. |
| APP-08 | P2 | Additional skins, long-duration history, advanced diagnostics; separate design approval. |

## Sampling policy

| Family | Default interval |
|---|---:|
| CPU, RAM, network | 1 s |
| GPU | 2 s |
| Temperature/frequency | 5 s |
| Filesystem capacity | 10 s |
| Disk I/O (when enabled) | 2 s |
| Optional service status | 10 s |
| Static hardware identity | At startup and explicit refresh/hotplug where applicable |

Default graph history 60 seconds, bounded samples; proposed preference limits 15–300 seconds and 1–30 s core sampling, validate in implementation. Slow or failed collectors never block other sections. Rate limit errors and back off unavailable services. Disable polling for disabled sections where no other feature depends on them. Pause or reduce rendering when hidden; do not produce artificial rate spikes on resume.

## Measurement and status rules

Use bytes internally; render IEC units (KiB, MiB, GiB) or clearly labeled decimal SI units, consistently. Celsius by default. Percentages require meaningful denominators. Missing/unsupported/stale/initial data have explicit states, graph gaps and text; zeros are valid only when observed. Do not use absolute sensor values as evidence of system-wide health without appropriate thresholds. Warning thresholds are proposed configurable UX hints, not diagnoses; no automatic remediation.

## Acceptance

Each implemented requirement needs an automated test where practical and a real integration check where hardware/OS behavior matters. Record requirement IDs, results and missing hardware in TESTING.md. A capability-specific item can be unavailable on a given machine while its graceful fallback passes; never claim the underlying feature was tested if it was not.
