# Development status

Last updated: 2026-12-15

**Version:** `1.0.0-beta.1` (M7 Linux Release Preparation — pre-release remediation implemented locally; **release publication remains blocked pending owner review and release testing**)\
**Current milestone:** M7 / `1.0.0-beta.1` — open pending release testing. Do not commit, push, publish, or start M8/M9 without approval.

## Completed (M7 remediation)

- [x] Confirmed release identity in `LICENSE`, `README.md` and `packaging/linux/build_release.sh`. Updated `test/packaging/linux_packaging_test.dart` to use explicit invalid fixtures. Packaging tests passed (3/3), and isolated packaging verified the Debian contact, matching license files and checksums.

- [x] **Local-only transport & pre-query filtering:** `IoLocalHttpClient` now forces direct connections (`findProxy = DIRECT`), restricts hosts to numeric loopback (`127.0.0.0/8`, `::1`), blocks redirects, and enforces a single monotonic request deadline with socket abortion. Ollama refusal uses non-executing file discovery instead of spawning `ollama --version`. Tailscale passes `--peers=false` and bounds retained strings. Storage queries pass `df -l` plus pre-query FUSE exclusions (`-x`) and redact raw stderr.
- [x] **Authoritative preferences, safe persistence & autostart:** `PulseXApp` awaits persisted settings before starting polling; `FileSettingsStore.load()` rejects non-regular settings paths (FIFOs/named pipes, directories, symlinks, sockets) before opening, bounds reads (`256 KiB` / `1 s`), preserves genuine absent first-run defaults (`ENOENT`), and fails closed (`false`) with `recoveredFromCorruption: true` on non-regular, oversized, unreadable, corrupted, or malformed integration preference fields/schema; mid-poll disabling cancels follow-up steps and ignores late completions. `FileSettingsStore` and `SettingsController` serialize/coalesce concurrent saves, use unique exclusive temporary files (`File.create(exclusive: true)`) with `0600` file permissions and `0700` ONLY on newly created Pulse X directories (never chmodding pre-existing caller-owned directories or symlink targets, checking POSIX `chmod` results), and revert to last durable state on write errors. `LinuxXdgAutostartAdapter` enforces `X-PulseX-Managed=true` ownership, absolute config roots, Freedesktop `%`/quote escaping, and open-time reconciliation in Preferences.
- [x] **Bounded subprocesses & collector lifecycle:** `IoCommandRunner` uses asynchronous executable lookup (`FileSystemEntity.type`/`FileStat.stat`), arms a single overall monotonic deadline before lookup and `Process.start` (immediately killing and reaping late-started processes), enforces `1 MiB` per-stream byte caps, trusted system-directory lookup for core utilities, minimal environments, and best-effort Linux `setsid` process-group isolation using libc `getpgid`/`__errno_location`/`kill` (signaling `-childPid` only on confirmed active leadership or `errno == ESRCH` after confirmed child exit with open pipes, refusing ambiguous lookup errors with direct-PID `SIGKILL` fallback). `SamplingCoordinator` ages hung collectors into `MetricStatus.stale` / `isStale`, bounds `refreshAll`, and resets swap baselines alongside CPU/network/disk on resume/drift/gaps.
- [x] **Telemetry accuracy, UI accessibility & native channel:** Fixed time-windowed history trimming and graph scaling, individual GPU utilization status formatting, PCI-slot GPU identity/cache invalidation/multi-sensor hwmon/unclassified memory labels, explicit unavailable Ollama inventory state, conservative Tailscale `Self.Online` and Hermes non-zero/activating classification, default-route/active-delta network selection, CPU topology/ACPI/multi-socket provenance, honest status/footer wording, available RAM & storage display without silent mount substitution, accessible `SemanticsAction.tap` on custom window controls, overflow-free `640×520` / `520×195` layouts up to `2.0×` text scale, truthful window memory/close persistence, live Preferences refresh, and GDK-backend detection + bounded geometry validation in `linux/runner/my_application.cc`.
- [x] **Non-destructive deterministic packaging, repeatable packaging tests, AppStream & CI:** Packaging scripts build in private `mktemp -d` staging roots, validate `DIST_DIR` (rejecting symlinks, relative paths, `/`, `$HOME`, `$REPO_ROOT`, and `BUNDLE_DIR` overlap), preserve unrelated files in `DIST_DIR`, and protect non-managed `PulseX.AppDir` directories; `REQUIRE_RELEASE_IDENTITY=1` independently validates `LICENSE` copyright holder (rejecting placeholders and holderless `Copyright` lines) and `Maintainer`, propagating the single authoritative `LICENSE_FILE` across `.tar.gz`, `.deb`, and `PulseX.AppDir`; normalized `.tar.gz` (`0:0` numeric-only ownership) and `.deb` (`libc6 >= 2.34`, reproducible hashes across umasks/dirs/clocks); `install-user.sh`/`uninstall-user.sh` preflight ancestor directory types and target files before mutation, roll back cleanly on mid-copy failures for fresh installs and upgrades, record/verify managed icon SHA-256 hashes, and preserve foreign/locally modified icons and other installs; repeatable Linux packaging tests live in `test/packaging/linux_packaging_test.dart`; fixed AppStream validation, added `AppDir/usr/bin/pulse-x`, removed unused Material Icons font (`uses-material-design: false`), pinned GitHub Actions to verified full commit SHAs + Flutter `3.50.3` + `--enforce-lockfile`, and reconciled engineering/performance/security docs.

## Release preparation

- [ ] Rebuild final distribution artifacts with `REQUIRE_RELEASE_IDENTITY=1`.
- [x] Replaced `1.png` in the only commit on public and local `main`. Verified no other changes were pushed. GitHub can still resolve the previous commit by direct ID.
- [x] Owner confirmed GitHub private vulnerability reporting is enabled. Updated `SECURITY.md` and the release checklist.
- [ ] **Manual release gate verification:** Run clean-VM `.deb` install, menu launch, upgrade, and removal on each claimed Linux base (and remaining manual hardware/compositor/soak checks in `docs/RELEASE-CHECKLIST.md`).

## Blockers / uncertainty

- Existing `dist/` artifacts predate the identity update. Withhold them and rebuild in a fresh directory before release.
- Clean-VM `.deb` installation/upgrade/removal, physical NVIDIA/Intel GPU hardware, live loaded Ollama model, active Hermes gateway, physical suspend/resume, interactive Wayland/Orca checks, login-session autostart, 8-hour soak, and `.AppImage` generation (`appimagetool` absent) remain untested locally.

## Latest verification

2026-12-15 on Zorin OS 18.2 (`7.0.0-44-generic`, `x86_64`, GNOME Shell 46.0 Wayland), Flutter `3.50.3` / Dart `3.14.3`:
- `flutter pub get --offline --enforce-lockfile`: pass
- `dart format --output=none --set-exit-if-changed lib test`: pass (61 files, 0 changes)
- `flutter analyze --no-pub`: pass (`No issues found!`)
- `clang++ --analyze` on all 3 Linux `.cc` units (`my_application.cc`, `main.cc`, `generated_plugin_registrant.cc`): pass (0 diagnostics)
- `flutter test --no-pub --coverage`: pass (**87/87** tests passed, including repeatable `test/packaging/linux_packaging_test.dart`; LCOV `5,237/6,281` = **83.38%**)
- Clean isolated `flutter build linux --release --no-pub`: pass (0 bundled font files)
- `bash -n packaging/linux/build_release.sh`, `bash -n packaging/linux/build_appimage.sh`, `desktop-file-validate`, `appstreamcli validate --no-net`: pass
- Isolated double deterministic packaging (`umask 002` vs `077`, `SOURCE_DATE_EPOCH=1797374310`, confirmed repository `LICENSE` + `REQUIRE_RELEASE_IDENTITY=1`): pass (`diff -u` empty, byte-for-byte identical `LICENSE` across `.tar.gz`, `.deb`, and `PulseX.AppDir`, 58 tar members `0:0` numeric-only, sentinel protection)

## Handoff

- 2026-12-15 · M7 · Only the screenshot rewrite was pushed. Remediation changes remain local.
- Pre-commit review passed locally. The release checklist and draft release notes distinguish local tests from clean VM evidence. Private audit notes are excluded via `.gitignore`. After approval, commit the reviewed files, verify CI and rebuild packages with `REQUIRE_RELEASE_IDENTITY=1` for clean VM testing.
