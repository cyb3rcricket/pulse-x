# Development status

Last updated: 2026-12-12

**Version:** `1.0.0-beta.1` (M7 Linux Release Preparation — ready for M7 acceptance gate)  
**Current milestone:** M7 / `1.0.0-beta.1` — complete (awaiting M7 gate review; **do not publish, push, or start M8/M9 without approval**)  
**Repository state:** Reproducible Linux x86-64 beta release artifacts (`.deb`, portable `.tar.gz`, staged `PulseX.AppDir`, `SHA256SUMS.txt`), original Reactor Green vector/raster icons, validated Freedesktop desktop launcher & AppStream metadata, Live/Economy refresh presets, public `README.md` with sanitized screenshots, `LICENSE` (draft MIT pending owner copyright confirmation), `THIRD-PARTY-NOTICES.md`, `CONTRIBUTING.md`, `SECURITY.md`, release notes, testing checklist, and GitHub Actions Linux CI workflow.

## Completed

- [x] M1–M6 approved (foundation, Reactor Green UI, hardware telemetry, Neural Subsystem, compact mode/preferences/window adapter, reliability/performance/accessibility)
- [x] Updated version to `1.0.0-beta.1` across `pubspec.yaml` (`1.0.0-beta.1+1`), `lib/core/app_info.dart`, UI footers, About screen, `.deb` metadata (`1.0.0~beta.1-1`), `CHANGELOG.md`, and release notes; removed unused `cupertino_icons` dependency
- [x] Added **Live (`1s / 2s`)** and **Economy (`3s / 5s`)** refresh presets in `Preferences -> Monitoring` (using existing `AppSettings` fields, covered by automated tests)
- [x] Created original Reactor Green application icon (`packaging/linux/icons/scalable/pulse-x.svg` + hicolor PNGs `16×16` through `512×512`), updated GTK `APPLICATION_ID` to `io.pulsex.PulseX`, set window icon name `pulse-x`, and validated `packaging/linux/io.pulsex.PulseX.desktop` (`desktop-file-validate`: 0 warnings) + `io.pulsex.PulseX.metainfo.xml`
- [x] Built reproducible Linux x86-64 release scripts (`packaging/linux/build_release.sh`, `packaging/linux/build_appimage.sh`) producing `dist/pulse-x_1.0.0-beta.1_amd64.deb` (`7.7 MiB`), `dist/pulse-x-1.0.0-beta.1-linux-x86_64.tar.gz` (`9.4 MiB`), staged `dist/PulseX.AppDir` (builds `.AppImage` when `appimagetool` is available), and `dist/SHA256SUMS.txt`
- [x] Validated package integrity (`dpkg-deb --info`/`--contents`, `sha256sum -c`), isolated extraction into a space-containing path, user-level `install-user.sh` & `uninstall-user.sh`, pre-existing settings preservation, autostart non-mutation, 3s smoke launches of both portable and `AppDir` binaries, and post-packaging Live & Economy benchmarks
- [x] Authored public documentation and release engineering files: `README.md` (with privacy-sanitized `docs/screenshots/pulse-x-full.png` and `docs/screenshots/pulse-x-compact.png`), `LICENSE` (MIT placeholder awaiting owner confirmation), `THIRD-PARTY-NOTICES.md`, `CONTRIBUTING.md`, `SECURITY.md`, `docs/RELEASE-NOTES-1.0.0-beta.1.md`, `docs/RELEASE-CHECKLIST.md`, `docs/PLATFORM-SUPPORT.md`, and `.github/workflows/linux-ci.yml`
- [x] Audited tracked source, packaging, and docs for accidental secrets, personal hostnames, or home paths (clean; `linux/flutter/ephemeral` and `/dist/` gitignored)

## Next actions

- [ ] **Owner confirmation needed before publication:** Confirm copyright holder name for `LICENSE` and `Maintainer` contact for `packaging/linux/build_release.sh` (`DEBIAN/control`)
- [ ] User review of Milestone 7 artifacts, public `README.md`, and `docs/RELEASE-CHECKLIST.md`
- [ ] Optional manual user checks before public release (clean-VM `.deb` install/upgrade/remove, desktop menu launch, live Wayland window interactions, live loaded Ollama/Hermes, 8-hour soak)
- [ ] Only upon explicit user approval: publish GitHub release / proceed to M8 (Windows) or M9 (macOS)

## Blockers / uncertainty

- `LICENSE` copyright holder and `.deb` `Maintainer` field contain explicit placeholders awaiting project owner confirmation.
- `appimagetool` is not installed on this host, so `dist/PulseX.AppDir` is staged and `AppRun`-verified while the `.AppImage` file itself was not generated locally.
- Clean-VM `.deb` installation, physical NVIDIA/Intel GPU hardware, live loaded Ollama model, active Hermes gateway, physical suspend/resume, interactive Wayland pointer/minimize checks, login-session autostart, and 8-hour soak remain explicitly documented manual checks in `docs/RELEASE-CHECKLIST.md`.

## Latest verification

2026-12-12 on Zorin OS 18.2 (`7.0.0-44-generic`, `x86_64`, GNOME Shell 46.0 Wayland), Flutter `3.50.3` / Dart `3.14.3`:
- `dart format --output=none --set-exit-if-changed lib test`: pass (0 changes)
- `flutter analyze`: pass (`No issues found!`)
- `flutter test`: pass (**40/40** tests passed)
- `desktop-file-validate packaging/linux/io.pulsex.PulseX.desktop`: pass (0 warnings/hints)
- `./packaging/linux/build_release.sh`: pass (`dist/pulse-x_1.0.0-beta.1_amd64.deb`, `dist/pulse-x-1.0.0-beta.1-linux-x86_64.tar.gz`, `dist/PulseX.AppDir`, `dist/SHA256SUMS.txt` verified `OK`)
- Isolated space-path `.tar.gz` install/launch/uninstall + settings preservation + `AppDir` `AppRun` smoke launch + post-packaging Live (`5.98%` 1-core / `0.498%` machine) & Economy (`4.68%` 1-core / `0.390%` machine) benchmarks: pass

## Handoff

- Date and milestone: 2026-12-12 — M7 / `1.0.0-beta.1` complete (stopped at M7 acceptance gate)
- Changed/added files: `pubspec.yaml`, `pubspec.lock`, `.gitignore`, `LICENSE`, `THIRD-PARTY-NOTICES.md`, `README.md`, `CONTRIBUTING.md`, `SECURITY.md`, `CHANGELOG.md`, `lib/core/app_info.dart`, `lib/ui/screens/preferences_screen.dart`, `linux/CMakeLists.txt`, `linux/runner/my_application.cc`, `test/core/reliability_and_m6_test.dart`, `packaging/linux/{build_release.sh,build_appimage.sh,io.pulsex.PulseX.desktop,io.pulsex.PulseX.metainfo.xml}`, `packaging/linux/icons/{scalable/pulse-x.svg,hicolor/*/apps/pulse-x.png}`, `docs/screenshots/{pulse-x-full.png,pulse-x-compact.png}`, `docs/{RELEASE-NOTES-1.0.0-beta.1.md,RELEASE-CHECKLIST.md,PLATFORM-SUPPORT.md,PERFORMANCE.md,TESTING.md,KNOWN-ISSUES.md,DEVELOPMENT-STATUS.md}`, `.github/workflows/linux-ci.yml`.
- Next concrete task: Confirm copyright holder / maintainer metadata and approve M7 acceptance gate.
