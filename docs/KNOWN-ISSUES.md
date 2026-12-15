# Known issues, risks and limitations

Status: Updated for Milestone 7 post-remediation (2026-12-14, `v1.0.0-beta.1`). Entries below track known platform constraints, documented engineering trade-offs, and pre-release items.

| ID | Type | Item | Mitigation / next action | State |
|---|---|---|---|---|
| R01 | Environment | Flutter SDK and Linux desktop dependencies unverified | Verified on 2026-12-12 via `flutter doctor -v` (Flutter 3.50.3, Dart 3.14.3, Linux toolchain OK) | Closed / M1 |
| R02 | Platform | GNOME Wayland restricts exact positioning, pinning, transparency and native system tray | Implemented truthful capability detection via `WindowAdapter` + `pulse_x/window` GTK3 channel; custom chrome (`gtk_window_set_decorated` + `xdg_toplevel` drag/resize) and native titlebar fallback work; unsupported features disabled/explained in Preferences | Mitigated / M5 |
| R03 | Hardware | GPU utilization, VRAM, temperature and frequency support vary by driver | Dual AMD GPUs (`amdgpu` sysfs/hwmon + `lspci`) verified on host; NVIDIA (`nvidia-smi`) & Intel sysfs paths parser/unit-tested; physical NVIDIA/Intel GPUs remain untested | Mitigated / M3–M6 |
| R04 | Telemetry | Counter resets, suspend and removable storage can create invalid rates | Monotonic elapsed time, suspend/resume wall-vs-monotonic drift detection (`SamplingCoordinator._checkSuspendResume`), baseline resets, and removable-mount unit tests implemented; live physical suspend/resume remains manual | Mitigated / M6 |
| R05 | Integration | Hermes status interfaces may vary by installation | Verified documented read-only `hermes gateway service-status --json` + `hermes gateway status` on `v1.0.2`; falls back explicitly to `unknown`/`unavailable` on unrecognized output | Mitigated / M4 |
| R06 | Integration | Loaded Ollama model does not imply current generation | Report loaded only; memory figures as reported allocation | Known constraint / M4 |
| R07 | Performance | Flutter Linux desktop 1 Hz rendering + Impeller/Mesa overhead exceeds aspirational 1% single-core idle CPU target, and packaged RSS endpoints reach ~205–208 MiB | Eliminated steady-state Python `hermes` CLI spawns via cached descriptor + native `systemctl --user is-active`, added microtask-coalesced snapshot publishing, `RepaintBoundary` & `shouldRepaint` guards, and minimized-window timer pause; post-remediation release benchmarks measured Full Live (services off) at `8.25%` 1-core (`0.687%` machine, `205.8 MiB` RSS / `111.8 MiB` PSS) and Economy (`3s/5s/30s`) at `3.17%` 1-core (`0.264%` machine, `204.9 MiB` RSS / `110.8 MiB` PSS). Startup (`~0.053s`) is a process-ready proxy, not a rendered first-frame timer. See `docs/PERFORMANCE.md` | Mitigated / M6–M7 (documented trade-off) |
| R08 | Portability | Flutter UI portability does not port hardware APIs automatically; `ServiceProviderFactory` also currently constructs Linux-oriented service adapters unconditionally (`PX-ARC-001`) | Select service adapters by OS/capability in `ServiceProviderFactory` before starting M8 (Windows) / M9 (macOS) ports; maintain typed providers, native tests, and explicit support matrix | Open / M8–M9 |
| R09 | Design | Some SVG effects may render differently in selected renderer | Original `CustomPainter` + vector/bevel primitives verified across M2–M6 screenshots with zero external SVG blur drift | Closed / M6 |
| R10 | Distribution | Deterministic zero-leak `.deb` (`libc6 >= 2.34`) and `.tar.gz` packagers, validated AppStream XML, safe menu helpers, and staged `AppDir` (with `usr/bin/pulse-x`; not an `.AppImage` without `appimagetool`) verified in isolated staging | **Release blockers remaining:** Clean-VM `.deb` install/upgrade/remove evidence on each claimed base | Open / M7 (awaiting VM evidence) |
| R11 | Visual polish | Post-M2 aesthetic refinements: integrated custom chrome, deeper chassis bevels, subtle brushed metal texture, larger primary readouts, non-truncating VRAM line, and final Full/Compact comparison against `1.png` and `2.png` completed in M5–M6; vertical micro-mode deferred as post-v1 enhancement | M6 visual polish verified via final screenshots; vertical micro-mode tracked for post-v1 | Mitigated / M6 (micro-mode post-v1) |

## Defect entry template

- ID / title / severity:
- Platform, version and commit:
- Expected versus observed behavior:
- Reproduction and sanitized evidence:
- Workaround:
- Status / target milestone:

Close entries only with verification evidence. Keep resolved issues in Git history or link the relevant change. Disclose remaining user-visible limitations in README/release notes.
