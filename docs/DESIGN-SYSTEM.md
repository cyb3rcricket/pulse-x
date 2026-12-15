# Reactor Green design system

## Art direction

An original early-2000s techno-industrial hardware control module: sculpted gunmetal, illuminated lime green, recessed dark display glass, angular bevels and compact instrumentation. References: original Xbox dashboard, 2003 Xbox Windows XP theme, Windows Media Player skins and classic Winamp. Evoke the era without using proprietary artwork or implying endorsement.

Avoid generic Material/SaaS cards, pastel gradients, pill-shaped controls everywhere, giant whitespace, modern glassmorphism and a flat rectangular dashboard. Flutter's Material infrastructure can support accessibility and interaction, but custom visual components must define the look.

## Palette

| Token | Hex | Role |
|---|---|---|
| chassis | `#343A34` | Outer metal |
| metalHighlight | `#8C9688` | Raised bevels |
| metalShadow | `#121812` | Recessed edges |
| display | `#070D04` | Graphs and meters |
| reactor | `#B4FF35` | Primary illumination |
| reactorSecondary | `#86D918` | Secondary illumination |
| inactive | `#25331B` | Unlit segments |
| grid | `#263E17` | Graph grid |
| text | `#C3E6A0` | Primary labels |
| muted | `#849D71` | Secondary labels |
| warning | `#FFB547` | Warning |
| critical | `#FF4545` | Confirmed critical state |

Centralize tokens in a theme object; do not scatter hardcoded colors. Ensure contrast and text labels for every state; adjust muted colors where necessary. Amber/red must not be the only sign of abnormal state.

## Typography and geometry

Use a legally available squared/technical sans-serif for headings and tabular or monospaced numbers for readouts. Use bundled fonts only with redistribution rights and attribution. Suggested logical spacing: 4/8/12/16/24; body labels 12–14 px, main values 24–36 px, scalable. Avoid tiny decorative text for essential information. Use layered 1–2 px highlights/shadows, chamfered edges, compact but keyboard-accessible controls, and deliberate alignment. Dimensions are starting points to validate at 100%, 125%, 150% and 200% scaling.

## Branding

PULSE X wordmark plus SYSTEM CONTROL MODULE subtitle. Original circular green reactor core emblem with pulse waveform; no Xbox sphere/X logo, no extracted skin art. Design static chassis assets with reusable slices/paths so layout can resize without distortion. Use original icons and document asset provenance.

## Components

- Chassis: angular dark metal border, bevel highlights, inset displays; visually reads as a single device rather than detached cards.
- Reactor emblem: decorative status-neutral logo, not a false activity indicator.
- Circular gauge: segmented arc, numeric value and label, visible unavailable state; clamp rendering to range without hiding invalid source data.
- Linear meter: distinct illuminated/unlit segments, percentage label; accessible text equivalent.
- History graph: dark recessed background, subtle grid, fixed 0–100 axis for percentage metrics; adaptive but labeled rate axis; gaps for missing values.
- Service LED: green available/running, amber degraded, red confirmed failure, gray unknown/off/unsupported; always show text. A stopped optional service is not a system failure.
- Buttons: raised/inset metallic states, visible focus/hover/disabled states and tooltips; all displayed controls function.
- Footer: uptime and truthful status summary; avoid “all systems nominal” when core readings are missing.

## Layout targets (logical pixels)

Full mode initial target about 800×580, resizable with responsive wrapping/scrolling; minimum usable size to be validated. Top: branded header, working window controls if custom chrome supported, navigation (System, Hardware, AI Core, Settings). System: CPU/RAM/GPU gauges, recent activity, storage and network, neural status summary, footer. Hardware and AI views show detailed data already supported. Hide or label unsupported panels. Do not build empty navigational stubs just to match a mockup.

Compact mode target about 340×180 or small horizontal windowshade layout. Show CPU/RAM/GPU summary, temperature if available, optional AI status, expand/control affordance. Allow resize and readable fallback; no fixed position requirement. Both modes share the same data state.

## Motion, performance and accessibility

Static glow and gradients preferred. Animation only for brief state transitions or optional power-on effect after profiling. No continuous decorative animation by default; support reduced motion. Use repaint boundaries and efficient CustomPainter invalidation; avoid expensive shaders unless justified. Labels, semantics, focus traversal, contrast and keyboard operation must work regardless of skin. Use native window decorations when custom chrome is unreliable.

## Visual acceptance

Capture actual full/compact screenshots during implementation. Verify readability at different window sizes/scales, accurate labels, no clipping, visible focus, and recognizable sculpted early-2000s identity. Any illustrative screenshot must be labeled as such; do not imply mock values are actual readings. Additional skins are deferred until after v1.

## Authoritative Visual References

Two high-fidelity visual concept images are located in the project root:

- `1.png` — Full application mode.
- `2.png` — Compact application mode.

These images establish the intended visual identity of Pulse X and should be consulted before implementing or modifying the user interface.

### Implementation requirements

- Reproduce the sculpted metallic chassis.
- Preserve the radioactive green illumination.
- Recreate the original reactor-core emblem.
- Use beveled, recessed instrumentation panels.
- Implement segmented utilization meters and live telemetry graphs.
- Maintain consistent visual styling between full and compact modes.
- Recreate decorative elements using original SVG assets, Flutter CustomPainter, gradients, textures, and reusable components.
- Implement text, controls, graphs, and measurements as functional Flutter elements.
- Preserve the early-2000s techno-industrial aesthetic.

Do not simply use the concept images as application backgrounds with interactive elements overlaid.

All measurements, model names, hardware specifications, version numbers, dates, and service statuses depicted in the reference images are illustrative placeholders.

The actual application must display real system telemetry.

Prioritize visual fidelity while maintaining accessibility, responsiveness, performance, and cross-platform compatibility.
