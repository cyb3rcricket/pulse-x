# Pulse X v1.0.0-beta.1 — Installation & Release Testing Checklist

This checklist covers the Linux beta. Complete the required M7 checks before publication or record explicit owner approval for any deferral. General availability requires a separate review.

## Automated & Local Host Checks (Completed in M6–M7)

- [x] `dart format --output=none --set-exit-if-changed lib test` (0 formatting diffs)
- [x] `flutter analyze` (0 warnings/errors)
- [x] `flutter test --no-pub --coverage` (**87/87** unit, parser, real-socket loopback/proxy/deadline, real-subprocess output/delayed-EOF/PATH, concurrent settings/symlink/autostart, staleness/swap-resume, accessibility semantics-action, minimum-size 1x–2x layout, telemetry accuracy and Linux packaging tests pass)
- [x] Clean isolated `flutter build linux --release --no-pub` succeeds (`x86_64`, 0 bundled third-party fonts)
- [x] Version `1.0.0-beta.1` consistent across `pubspec.yaml`, `AppInfo`, UI footers, About tab, `.deb` metadata (`1.0.0~beta.1-1`), `CHANGELOG.md`, and release notes
- [x] `desktop-file-validate packaging/linux/io.pulsex.PulseX.desktop` and `appstreamcli validate --no-net packaging/linux/io.pulsex.PulseX.metainfo.xml` pass
- [x] Original Reactor Green vector (`pulse-x.svg`) and raster icons (`16`–`512 px`) generated and bundled
- [x] Deterministic `.deb` (derived `libc6 >= 2.34` floor, `dpkg-deb --root-owner-group`) and `.tar.gz` (0:0 numeric-only tar ownership, zero builder account disclosure) produce identical SHA-256 hashes across repeated isolated builds
- [x] Portable `install-user.sh` & `uninstall-user.sh` tested in isolated `XDG_DATA_HOME`/`XDG_CONFIG_HOME` with special-character paths, newline rejection, foreign-entry/symlink protection, multi-install ownership preservation, and settings preservation
- [x] `SHA256SUMS.txt` verified via `sha256sum -c`
- [x] Isolated runtime boundary checks on release binary: cold-start saved opt-outs make 0 service/CLI calls; `HTTP_PROXY`/`OLLAMA_HOST` traps receive 0 hits; `clang++ --analyze` reports 0 diagnostics
- [x] 5-minute automated release soak test (flat endpoints over 5m; 8-hour soak remains manual below)

## Required before beta publication and M7 close

- [x] Confirmed copyright holder and Debian maintainer. Verified the defaults in an isolated package build.
- [ ] Verify the Linux GitHub Actions run for the reviewed commit and record the result.
- [ ] Finalize the draft release notes with the actual publication date after verification.
- [ ] Rebuild final artifacts in a fresh output directory with `REQUIRE_RELEASE_IDENTITY=1` and verify checksums.
- [x] Sanitized screenshot verified in public branch history. Old copies may remain accessible by direct commit ID or in existing clones.
- [x] Owner confirmed GitHub private vulnerability reporting is enabled on 2026-12-15. See [SECURITY.md](../SECURITY.md).
- [ ] **Clean-environment `.deb` install/upgrade/remove:** Install `pulse-x_1.0.0-beta.1_amd64.deb` on a clean VM for each claimed Linux base (Zorin OS 18.2, Ubuntu 24.04 and Ubuntu 22.04 on amd64) via `sudo apt install ./pulse-x_1.0.0-beta.1_amd64.deb`, verify application menu icon & launch without a terminal, verify upgrade preserves `~/.config/pulse_x/settings.json`, and verify `sudo apt remove pulse-x` leaves user preferences intact
- [ ] **Native Wayland window interactions:** Manually test drag-to-move, edge/corner resize, minimize/unminimize, maximize/restore, custom vs. native titlebar toggle, repeated Full↔Compact mode switching, close/reopen, and multi-monitor behavior on GNOME 46 Wayland
- [ ] **Actual minimized-window CPU measurement:** Minimize the live release window on GNOME Wayland and confirm steady-state CPU drops to near-zero while timers are paused
- [ ] **Opt-in login-session autostart:** Enable Launch at Login in Preferences, log out and back in to a graphical desktop session, confirm Pulse X launches with user-local service binaries (`~/.local/bin`) discoverable, then disable Launch at Login and verify removal
- [ ] **Live loaded Ollama model monitoring:** Load an Ollama model locally and confirm `/api/ps` residency, quantization, parameter size, context length, expiration, and memory/VRAM allocation meters display accurately
- [ ] **Active Hermes gateway monitoring:** Start `hermes-gateway.service` and verify Pulse X transitions cleanly from `STOPPED` to `RUNNING` via `systemctl --user is-active`
- [ ] **Physical NVIDIA & Intel GPU testing:** Run Pulse X on physical NVIDIA (`nvidia-smi`) and Intel (`i915`/`xe`) Linux hardware and compare readouts against vendor tools
- [ ] **Physical suspend & resume:** Suspend and resume the host while Pulse X is open; verify CPU, network, and disk rates reset cleanly without artificial spikes
- [ ] **Accessibility desktop check:** Verify full keyboard-only traversal (`Tab`, `Enter`, `Space`) and Orca screen reader announcements on live desktop
- [ ] **Extended 8-hour stability soak:** Run the 8-hour read-only soak command documented in `docs/PERFORMANCE.md` and confirm flat RSS/PSS/FD/thread counts

## Optional distribution format

- [ ] **Optional AppImage build:** Run `packaging/linux/build_appimage.sh` with `appimagetool` on a Linux x86-64 host and smoke-test the resulting `.AppImage`
