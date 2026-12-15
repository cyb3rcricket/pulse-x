# Security Policy

## Scope & Design Guarantees

Pulse X is engineered as an unprivileged, local-only, read-only desktop monitor:

- **No network egress:** Pulse X does not send analytics, telemetry, crash reports, or update checks to external servers.
- **Loopback-only HTTP:** Optional Ollama monitoring (`IoLocalHttpClient`) enforces loopback hosts only (`127.0.0.1`, `localhost`, `::1`), disables HTTP redirects (`followRedirects = false`), caps response sizes at `512 KiB`, enforces `2s` timeouts, and uses read-only `GET` requests.
- **Safe subprocess execution:** All optional CLI probes (`df`, `lspci`, `nvidia-smi`, `systemctl`, `hermes`, `tailscale`) execute through a single runner (`IoCommandRunner`) with `runInShell: false`, bounded stdout/stderr buffers, and explicit timeouts that terminate stuck children via `SIGKILL`.
- **No privileged operations:** Pulse X never invokes `sudo` or `pkexec`, never modifies system packages or services, and never touches `~/.config/autostart` unless the user explicitly enables Launch at Login in Preferences.
- **Privacy by default:** Tailscale IP addresses, account identifiers, and peer details are excluded at parse time; Hermes status checks never read private conversations, credentials, or unrelated configuration files; settings persistence stores UI/polling preferences only.

## Supported Versions

| Version | Security Support |
|---|---|
| `1.0.0-beta.1` (Linux x86-64) | Current beta release |

## Reporting a Vulnerability

If you discover a security or privacy issue (for example, shell injection, unintended network egress, secret leakage, unsafe desktop/autostart file handling, or denial-of-service via malformed `/proc`/`/sys`/API input):

1. **Do not** post exploitable details or private host data in public issues.
2. Report the issue privately via the repository's GitHub Security Advisories ("Report a vulnerability") once the public repository is live, or contact the project maintainer directly.
3. Include reproduction steps, Pulse X version (`1.0.0-beta.1`), Linux distribution/kernel, and sanitized sample input if applicable.
