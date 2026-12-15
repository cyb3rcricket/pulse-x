# Testing and verification

Status: Milestone 7 verified on Zorin OS 18.2 (`linux-x64`, GNOME 46.0 Wayland) on 2026-12-12 (`v1.0.0-beta.1`). M1–M7 automated tests (**40/40 passed**, including Live/Economy refresh presets and `1.0.0-beta.1` version sync), static analysis (`0 issues`), Linux release build, `.deb` & portable `.tar.gz` packaging, `SHA256SUMS.txt` verification, isolated space-path user install/uninstall/preferences-preservation tests, staged `AppDir` launch test, post-packaging representative benchmarks, and privacy-sanitized public screenshots all passed. Outstanding manual checks remain tracked below and in `docs/RELEASE-CHECKLIST.md`.

## Routine checks

```sh
dart format --output=none --set-exit-if-changed lib test
flutter analyze
flutter test
flutter run -d linux
flutter build linux --release
```

## Automated test plan

| ID | Area | Expected coverage | Status |
|---|---|---|---|
| T01 | CPU | Known `/proc/stat` deltas, guest exclusion, zero/negative delta, iowait convention, initial and reset samples | Pass (2026-12-12) |
| T02 | Memory | MemAvailable, swap disabled, units, malformed/missing fields | Pass (2026-12-12) |
| T03 | Storage | Capacity semantics, zero denominator, duplicate mounts, removable mount disappearing | Pass (2026-12-12) |
| T04 | Network/disk | Monotonic elapsed time, counter rollover/reset, device changes, first sample | Pass (2026-12-12) |
| T05 | GPU/sensors | Unsupported/multiple devices, malformed outputs, timeout and unavailable values | Pass (2026-12-12) |
| T06 | Service adapters | Ollama empty/multiple models, invalid payload, timeout; Hermes cached descriptor + `systemctl` fast path + unknown vs stopped; Tailscale privacy allowlist | Pass (2026-12-12) |
| T07 | Scheduler | In-flight guard, microtask-coalesced publishing, independent failures/hangs, backoff, minimized pause/resume, suspend/resume clock-drift reset, cancellation, dispose | Pass (2026-12-12) |
| T08 | Models/history | Bounds, normalized units, gaps, stale age and explicit status | Pass (2026-12-12) |
| T09 | Settings & autostart | Defaults, persistence, invalid/corrupt settings, migration, reset, XDG autostart path escaping (spaces) & obsolete binary detection | Pass (2026-12-12) |
| T10 | UI & accessibility | Fixture states, Full↔Compact↔Preferences history preservation, 1.0x–1.5x text scale, narrow viewports, long model names, custom window control semantics, reduced-motion propagation | Pass (2026-12-12) |
| T11 | Platform factory & metadata | Correct provider dispatch, unsupported future platforms, no fixture fallback in production, `AppInfo.version` synchronized with `pubspec.yaml` | Pass (2026-12-12) |

## Manual integration matrix & outstanding manual checks

| Check | Method / expected outcome | Status |
|---|---|---|
| Linux launch / exit | Run real release binary, confirm clean SIGTERM exit and zero FD/child leaks | Pass (2026-12-12, verified across benchmark runs + 5-minute soak) |
| CPU and RAM accuracy | Compare aligned intervals to `top` / `free -b` / `swapon --show --bytes` | Pass (2026-12-12, exact total RAM/swap byte match vs `free -b`; `used = MemTotal - MemAvailable`; `/proc/vmstat` swap I/O `pg/s` separate from swap occupancy) |
| Storage | Compare selected mounts to `df -B1 -P -T`; EFI excluded by default with toggle | Pass (2026-12-12, matched `df` bytes on `/`, `/boot/efi`, secondary local mount) |
| GPU | Compare available fields to supported vendor tools; mark absent hardware untested | Partial — Pass on host dual AMD GPUs (`amdgpu` sysfs/hwmon + `lspci`, matched `sensors`); **physical NVIDIA and Intel GPUs untested (absent on host)** |
| Network and disk rates | Compare counters over aligned intervals; exclude loopback/VPN/partitions | Pass (2026-12-12, `wlp12s0` RX/TX and whole-disk `sda`/`sdb` R/W verified live) |
| Local AI & Tailscale | Verify read-only status without mutating services or loading models | Partial — Pass for live idle Ollama (`0.40.22`, 0 loaded / 1 installed), stopped Hermes (`v1.0.2`, `systemd`), connected Tailscale (`1.106.4`, IPs hidden); **live loaded Ollama model residency and active running Hermes gateway remain manual checks** (fixture-tested only) |
| Failure paths | Missing sensor, disconnected selected storage, service timeout, malformed data, suspend drift | Pass via automated fixture/unit tests (2026-12-12); **physical hardware disconnect and real OS suspend/resume remain manual checks** |
| Wayland window behavior | Normal, drag-to-move, edge resize, minimized pause/resume, maximize/restore, native fallback, multi-monitor | Partial — GTK3 `pulse_x/window` channel + `window-state-event` (`GDK_WINDOW_STATE_ICONIFIED`) + safe `destroy` cleanup compiled & smoke-tested; **interactive pointer drag/resize/minimize/reopen and multi-monitor behavior remain manual checks** |
| Scaling/accessibility | 100–150% text scale, narrow layouts, focus rings, screen reader semantics, reduced motion | Pass in automated widget/semantics tests (2026-12-12); **live Orca screen reader and desktop keyboard traversal remain manual checks** |
| Persistence & autostart | Settings persistence, corruption recovery, reset, XDG autostart path escaping & obsolete target detection | Pass in automated isolated tests (2026-12-12); **actual desktop login-session autostart remains a manual check** (real `~/.config/autostart` intentionally untouched) |
| Performance & soak | Release benchmarks (Full, Compact, Services Disabled, Relaxed Intervals) + 5-minute automated soak | Pass (2026-12-12, see `docs/PERFORMANCE.md`); **live minimized CPU measurement, Preferences-open benchmark, active AI workload benchmark, and extended 8-hour soak test remain manual checks** |
| Security & privacy audit | Static codebase grep & review for external URLs, `runInShell`, privileges, timeouts, bounded reads, loopback enforcement | Pass (2026-12-12: single `Process.start(..., runInShell: false)` with timeout+SIGKILL+byte caps; single `IoLocalHttpClient` loopback-only with no redirects + 512 KiB cap; zero `sudo`/`pkexec`/external URLs) |
| Packaging | Clean user-level install, launch and uninstall on supported target | Partial (2026-12-12: `.deb` built & metadata/contents verified; `.tar.gz` space-path extract, isolated `install-user.sh`/`uninstall-user.sh`, settings preservation, desktop validation, binary smoke launch, `AppDir` `AppRun` launch, and `SHA256SUMS.txt` verified; **clean-VM `.deb` `apt install`/`upgrade`/`remove` and desktop menu launch remain manual checks**) |

## Evidence log

| Date / commit | Test ID | Platform | Result | Evidence / limitation |
|---|---|---|---|---|
| 2026-12-12 (no git) | M1–M4 Verification | Zorin OS 18.2 (`linux-x64`) | pass | M1 (17 tests), M2 (Reactor Green UI vs `1.png`), M3 (23 tests + live HW vs `free`/`df`/`sensors`/`swapon`), M4 (29 tests + live read-only Ollama/Hermes/Tailscale) all approved |
| 2026-12-12 (no git) | M5 Verification | Zorin OS 18.2 (`linux-x64`) | pass | 35/35 tests, `flutter analyze` (0 issues), Linux release build, 3s Wayland smoke launch, Full/Compact/Preferences screenshots verified vs `1.png` & `2.png` |
| 2026-12-12 (no git) | M6 Format, Analyze & Tests | Zorin OS 18.2 (`linux-x64`) | pass | `dart format --output=none --set-exit-if-changed lib test` (0 changed), `flutter analyze` (0 issues), `flutter test` (**40/40 passed**, including M6 reliability, coalesced ticks, suspend-drift reset, `systemctl` fast path, autostart escaping/obsolete target, `AppInfo.version` sync, and window semantics/minimize pause) |
| 2026-12-12 (no git) | M6 Benchmarks & 5m Soak | Zorin OS 18.2 (GNOME 46.0 Wayland) | pass | Release binary `build/linux/x64/release/bundle/pulse_x`: Full default total CPU `24.23% → 5.96%` 1-core (`-75.4%`, peak `-93.7%`, `0.496%` machine-wide), Compact `18.04% → 5.05%` (`-72.0%`), Relaxed `2.99%` (`0.249%` machine-wide); 5-minute soak held `199.2 → 199.2 MiB` RSS (`111.4 MiB` PSS, `94.8 MiB` Private), `24 → 24` FDs, `40–42` threads, clean SIGTERM exit |
| 2026-12-12 (no git) | M6 Final Visual Polish | Zorin OS 18.2 (`linux-x64`) | pass | Captured final `m6_full_screenshot.png`, `m6_compact_screenshot.png`, and `m6_preferences_screenshot.png`; confirmed `VRAM 1.62 GiB / 3.98 GiB` no longer truncates, `PULSE X v0.6.0-dev` matches `pubspec.yaml`, and no blur-removal visual regressions vs `1.png` & `2.png` |
| 2026-12-12 (no git) | M6 Security & Privacy Audit | Zorin OS 18.2 (`linux-x64`) | pass | Verified read-only local monitoring only; no shell invocation, no external endpoints, no secret reads, no privileged commands, atomic config writes |
| 2026-12-12 (no git) | M7 Packaging & Release Checks (`1.0.0-beta.1`) | Zorin OS 18.2 (`linux-x64`) | pass | `dart format` (0 changed), `flutter analyze` (0 issues), `flutter test` (40/40 pass), `desktop-file-validate` (0 warnings), built `dist/pulse-x_1.0.0-beta.1_amd64.deb` & `dist/pulse-x-1.0.0-beta.1-linux-x86_64.tar.gz` + `SHA256SUMS.txt` (`OK`), verified isolated space-path install/launch/uninstall + settings preservation + `AppDir` `AppRun` + post-packaging Live/Economy benchmarks; clean-VM `.deb` install & AppImage (`appimagetool` absent) remain manual |

Allowed results: pass, fail, blocked, not run, not applicable. Record hardware-specific limitations separately from fallback behavior. Avoid exposing host identifiers, IPs or secrets in evidence.
