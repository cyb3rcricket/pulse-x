# Third-Party Licenses & Notices

Pulse X itself is original software prepared under the MIT License (see `LICENSE`).
All Reactor Green visual assets (`ReactorEmblem`, `pulse-x.svg`, hicolor PNG icons,
custom gauges, chassis geometry, and UI chrome) are original creations for Pulse X and
do not include proprietary Xbox, Microsoft, or third-party skin artwork.

Pulse X binary distributions bundle and dynamically link third-party open-source
components listed below.

## 1. Direct Dart & Flutter Runtime Dependencies

Verified from `pubspec.yaml`, `pubspec.lock`, and installed package licenses:

| Component | Version (tested) | License | Role |
|---|---|---|---|
| **Flutter SDK & Linux Engine** (`libflutter_linux_gtk.so`, Impeller, Skia, ICU) | `3.50.3` | BSD-3-Clause (plus component licenses in `data/flutter_assets/NOTICES.Z`) | Desktop UI runtime, rendering engine, and text layout |
| **Dart SDK & AOT Runtime** | `3.14.3` | BSD-3-Clause | Language runtime and standard library (`dart:io`, `dart:async`, `dart:convert`) |
| **`material_ui`** (The Flutter Authors) | `1.13.0` (`^1.1.0`) | BSD-3-Clause | Core widget primitives used under the custom Reactor Green theme |

Development-only dependencies (not bundled in release executables):
- `flutter_test` (Flutter SDK, BSD-3-Clause)
- `flutter_lints` (`6.0.0`, BSD-3-Clause)

## 2. Bundled Flutter Engine & Transitive Notices (`NOTICES.Z`)

Every Pulse X Linux release artifact bundles Flutter's generated compressed notice
archive at `data/flutter_assets/NOTICES.Z` (inside `/opt/pulse-x/data/flutter_assets/`
for `.deb` installations or `bin/data/flutter_assets/` for portable `.tar.gz` bundles).
That archive contains full upstream license texts for the Flutter engine and its
embedded C/C++ libraries (including Skia, Impeller, ICU, HarfBuzz, BoringSSL,
Abseil, ANGLE, libpng, zlib, and transitive Dart packages).

To inspect the full bundled notice file locally:

```sh
zcat /opt/pulse-x/data/flutter_assets/NOTICES.Z | less
```

## 3. Dynamically Linked Host Operating System Libraries (Not Bundled)

Pulse X links dynamically against standard desktop libraries provided by the host
Linux distribution (e.g., Zorin OS / Ubuntu):

- **GTK 3 & GDK 3** (`libgtk-3.so.0`, `libgdk-3.so.0`) — LGPL-2.1+
- **GLib / GIO / GObject** (`libglib-2.0.so.0`, `libgio-2.0.so.0`, `libgobject-2.0.so.0`) — LGPL-2.1+
- **Cairo** (`libcairo.so.2`, `libcairo-gobject.so.2`) — LGPL-2.1 / MPL-1.1
- **Pango** (`libpango-1.0.so.0`, `libpangocairo-1.0.so.0`) — LGPL-2.0+
- **ATK** (`libatk-1.0.so.0`) — LGPL-2.0+
- **libepoxy** (`libepoxy.so.0`) — MIT
- **Wayland client/EGL** (`libwayland-client.so.0`, `libwayland-egl.so.1`) — MIT
- **Fontconfig** (`libfontconfig.so.1`) — MIT-style
- **GNU C / C++ runtime** (`libc.so.6`, `libstdc++.so.6`, `libgcc_s.so.1`) — LGPL-2.1+ / GPL-3.0 with GCC Runtime Library Exception

## 4. Fonts

Pulse X does not bundle or redistribute third-party or commercial font files
(`uses-material-design: false` in `pubspec.yaml`). All UI glyphs and application
icons are original vector artwork, and text renders at runtime on Linux using
the host operating system's installed sans-serif and monospace fonts resolved
through Fontconfig.

## 5. Optional Local Integrations (Not Bundled)

Pulse X optionally executes read-only local status CLI tools when present and
enabled on the user's machine (`df`, `lspci`, `nvidia-smi`, `systemctl`,
`hermes`, `tailscale`), and queries local loopback HTTP metadata for `ollama`
(using a non-executing path presence check if the local daemon is not listening).
None of these tools are bundled or redistributed, and Pulse X never starts,
stops, installs, or modifies system services.
