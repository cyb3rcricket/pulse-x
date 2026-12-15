# Contributing to Pulse X

Thank you for your interest in Pulse X! Pulse X is a local-only, read-only desktop system monitor built with Flutter and Dart using the original **Reactor Green** visual identity.

## Core Project Principles

Before opening an issue or pull request, please keep these boundaries in mind:

1. **Flutter & Dart first:** Keep UI and shared domain logic independent of platform telemetry and window APIs. Do not add Rust, FFI, plugins, or native code without demonstrated evidence.
2. **Real measurements only:** Never fabricate production telemetry. Missing, unsupported, stale, warming-up, and error states must remain explicit (`MetricStatus` / `ServiceState`). Synthetic fixtures belong only in tests.
3. **Read-only local monitoring:** Never add analytics, external network calls, privileged commands (`sudo`/`pkexec`), service start/stop mutations, model downloads, or credential/secret reads.
4. **Preserve Reactor Green:** Keep the sculpted metallic chassis, recessed dark displays, lime-green instrument lighting, and original graphics. Do not copy proprietary Xbox/Microsoft logos, fonts, skins, or sounds.
5. **Respect Wayland & desktop security:** Never add compositor bypasses or require GNOME Shell extensions; provide normal-window fallbacks and truthful capability reporting.

## Development Setup (Linux)

1. Install the official Flutter stable SDK (`3.50.3+` / Dart `3.14.3+`) and Linux desktop toolchain (`clang`, `cmake`, `ninja-build`, `pkg-config`, `libgtk-3-dev`).
2. Verify your environment:
   ```sh
   flutter doctor -v
   ```
3. Run quality checks before submitting changes:
   ```sh
   flutter pub get
   dart format --output=none --set-exit-if-changed lib test
   flutter analyze
   flutter test
   flutter build linux --release
   ```

## Areas Where Testing & PRs Are Especially Helpful

- Physical **NVIDIA** (`nvidia-smi`) and **Intel** (`i915` / `xe` sysfs + hwmon) GPU telemetry verification on Linux.
- Testing under additional Linux distributions and desktop environments (KDE Plasma Wayland, X11 sessions, Sway/Hyprland, multi-monitor HiDPI setups).
- Accessibility improvements (keyboard traversal, Orca screen reader feedback, high-contrast/text-scale edge cases).
- Future milestone preparation: Windows (`M8`) and macOS (`M9`) telemetry/window adapters behind the existing provider interfaces (please open a discussion before starting large platform ports).

## Privacy in Bug Reports & PRs

Never attach logs, screenshots, or test fixtures containing real IP addresses, Tailscale account identifiers, API keys, private file paths, serial numbers, or personal hostnames.
