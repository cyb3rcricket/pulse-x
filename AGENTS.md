# Pulse X — agent instructions

Pulse X is a standalone Flutter/Dart desktop resource monitor with an original early-2000s Xbox-inspired interface. Linux first; Windows and macOS later. It is not a GNOME extension, browser dashboard, or system-management agent.

## Start here

- Read `docs/DEVELOPMENT-STATUS.md` and the current milestone in `docs/ROADMAP.md`.
- Read only the relevant sections of `docs/PROJECT.md`, `docs/FEATURES.md`, `docs/ARCHITECTURE.md`, and `docs/DESIGN-SYSTEM.md` for the task. Consult `docs/DECISIONS.md` before changing a settled decision.
- Inspect the actual repository and installed tools; documentation is not evidence that code or dependencies exist.
- The product requirements live in FEATURES; architecture in ARCHITECTURE; visual rules in DESIGN-SYSTEM. Keep those sources consistent. Do not repeat whole specifications in task logs.

## Engineering rules

- Flutter and Dart first. Keep UI and shared domain logic independent of platform telemetry and window APIs. Add Rust, FFI, plugins or native code only for a demonstrated need; record the rationale.
- Use real measurements in production. Use explicit unavailable, unsupported, stale and error states. Synthetic data belongs only in labeled previews/tests.
- Use read-only local monitoring. No analytics, external network requests, privileged operations, service changes or collection of secrets. Local Ollama queries are allowed. Never install system packages, change OS settings, or enable autostart without approval.
- Prefer small, bounded asynchronous sampling loops; avoid blocking the UI, overlapping polls, unbounded history and repeated subprocess failures. Dispose all resources.
- Preserve Reactor Green: sculpted metallic chassis, recessed dark displays, lime-green instrument lighting and original graphics. Do not replace it with a generic Material dashboard.
- Do not copy proprietary Xbox logos, fonts, skin assets, wallpapers or sounds. Verify licenses of third-party assets and dependencies.
- Do not assume Wayland allows absolute window positioning, transparency, or always-on-top. Provide usable normal-window fallbacks; no compositor bypasses.

## Workflow

1. Check the current milestone and repository state. Use a single agent by default; split work only when beneficial.
2. Implement the smallest complete milestone increment; avoid unrelated refactors and scope expansion.
3. Run relevant formatting, analysis, tests and Linux smoke checks; report commands and actual results. Mark anything not run as untested.
4. Update only affected documents. Always leave a short status handoff after meaningful work, with next action, blockers, evidence and changed files.
5. Do not advance past a milestone with unmet acceptance criteria unless the user explicitly agrees to defer them. Do not mark a task complete merely because code was generated.

## Safety and approvals

Keep all changes within the workspace and user-level application data unless explicitly approved. Ask before installing elevated packages, altering login startup, drivers, services, or desktop configuration, or making consequential scope/architecture changes. Never commit credentials, personal machine identifiers, raw command outputs containing private details, or generated build caches.

## Documentation maintenance

- `DEVELOPMENT-STATUS.md`: concise handoff; replace stale status.
- `DECISIONS.md`: append consequential decisions, superseding rather than silently rewriting earlier ones.
- `TESTING.md`, `PERFORMANCE.md`, `PLATFORM-SUPPORT.md`: actual evidence and limitations.
- `KNOWN-ISSUES.md`: unresolved defects, risks and workarounds.
- `CHANGELOG.md`: notable user-facing changes; Git holds detailed implementation history.
