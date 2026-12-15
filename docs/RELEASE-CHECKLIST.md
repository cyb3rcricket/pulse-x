# Pulse X v1.0.0-beta.1 — Installation & Release Testing Checklist

Use this checklist to distinguish what has already been verified automatically vs. what requires manual verification on target user hardware before promoting `1.0.0-beta.1` to `1.0.0` GA.

## Automated & Local Host Checks (Completed in M6–M7)

- [x] `dart format --output=none --set-exit-if-changed lib test` (0 formatting diffs)
- [x] `flutter analyze` (0 warnings/errors)
- [x] `flutter test` (all unit, parser, service, settings, reliability, accessibility, and widget tests pass)
- [x] `flutter build linux --release` succeeds (`x86_64`)
- [x] Version `1.0.0-beta.1` consistent across `pubspec.yaml`, `AppInfo`, UI footers, About tab, `.deb` metadata (`1.0.0~beta.1-1`), `CHANGELOG.md`, and release notes
- [x] `desktop-file-validate packaging/linux/io.pulsex.PulseX.desktop` passes with 0 errors/hints
- [x] Original Reactor Green vector (`pulse-x.svg`) and raster icons (`16`–`512 px`) generated and bundled
- [x] `.deb` package built via `dpkg-deb --root-owner-group` and inspected (`dpkg-deb -I` / `dpkg-deb -c`)
- [x] Portable `.tar.gz` archive built, extracted to a directory path containing spaces, and smoke-tested
- [x] Isolated user-level `install-user.sh` & `uninstall-user.sh` tested against a temporary `XDG_DATA_HOME` and `XDG_CONFIG_HOME` (verifying preferences preservation and zero autostart modification)
- [x] `SHA256SUMS.txt` verified via `sha256sum -c`
- [x] Security/privacy audit: loopback-only HTTP, `runInShell: false`, no secrets/personal hostnames in tracked files or public screenshots
- [x] 5-minute automated release soak test (0 MiB net RSS growth, 0 leaked FDs/threads)

## Outstanding Manual Verification (Before 1.0.0 GA)

- [ ] **Copyright & Maintainer confirmation:** Confirm final copyright holder name in `LICENSE` and maintainer contact in `packaging/linux/build_release.sh` (`DEBIAN/control`) before public distribution
- [ ] **Clean-environment `.deb` install/upgrade/remove:** Install `pulse-x_1.0.0-beta.1_amd64.deb` on a clean Zorin OS 18 / Ubuntu 24.04 machine or VM via `sudo apt install ./pulse-x_1.0.0-beta.1_amd64.deb`, verify application menu icon & launch without a terminal, verify upgrade preserves `~/.config/pulse_x/settings.json`, and verify `sudo apt remove pulse-x` leaves user preferences intact
- [ ] **Native Wayland window interactions:** Manually test drag-to-move, edge/corner resize, minimize/unminimize, maximize/restore, custom vs. native titlebar toggle, repeated Full↔Compact mode switching, close/reopen, and multi-monitor behavior on GNOME 46 Wayland
- [ ] **Actual minimized-window CPU measurement:** Minimize the live release window on GNOME Wayland and confirm steady-state CPU drops to near-zero while timers are paused
- [ ] **Opt-in login-session autostart:** Enable Launch at Login in Preferences, log out and back in to a graphical desktop session, confirm Pulse X launches with user-local service binaries (`~/.local/bin`) discoverable, then disable Launch at Login and verify removal
- [ ] **Live loaded Ollama model monitoring:** Load an Ollama model locally and confirm `/api/ps` residency, quantization, parameter size, context length, expiration, and memory/VRAM allocation meters display accurately
- [ ] **Active Hermes gateway monitoring:** Start `hermes-gateway.service` and verify Pulse X transitions cleanly from `STOPPED` to `RUNNING` via `systemctl --user is-active`
- [ ] **Physical NVIDIA & Intel GPU testing:** Run Pulse X on physical NVIDIA (`nvidia-smi`) and Intel (`i915`/`xe`) Linux hardware and compare readouts against vendor tools
- [ ] **Physical suspend & resume:** Suspend and resume the host while Pulse X is open; verify CPU, network, and disk rates reset cleanly without artificial spikes
- [ ] **Accessibility desktop check:** Verify full keyboard-only traversal (`Tab`, `Enter`, `Space`) and Orca screen reader announcements on live desktop
- [ ] **Extended 8-hour stability soak:** Run the 8-hour read-only soak command documented in `docs/PERFORMANCE.md` and confirm flat RSS/PSS/FD/thread counts
- [ ] **Optional AppImage build:** Run `packaging/linux/build_appimage.sh` with `appimagetool` on a Linux x86-64 host and smoke-test the resulting `.AppImage`
