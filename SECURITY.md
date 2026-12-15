# Security Policy

## Scope & Design Guarantees

Pulse X is engineered as an unprivileged, local-only, read-only desktop monitor:

- **No network egress:** Pulse X does not send analytics, telemetry, crash reports, or update checks to external servers.
- **Direct numeric loopback HTTP only:** Optional Ollama monitoring (`IoLocalHttpClient`) forces direct connections (`findProxy = DIRECT`, ignoring proxy environment variables), restricts targets to numeric loopback addresses (`127.0.0.0/8`, `::1`; refusing named hosts and external addresses), disables HTTP redirects (`followRedirects = false`), enforces a single monotonic `2s` deadline across connect/headers/body, caps response sizes at `512 KiB`, and uses read-only `GET` endpoints only. On connection refusal, CLI presence is checked via non-executing file lookup rather than spawning `ollama --version`.
- **Safe bounded subprocess execution:** Optional CLI probes (`df`, `lspci`, `nvidia-smi`, `systemctl`, `hermes`, `tailscale`) execute through a single runner (`IoCommandRunner`) with `runInShell: false`, asynchronous trusted system-directory resolution for core tools, executable permission verification, minimal sanitized environments, `1 MiB` per-stream byte caps, and a single overall monotonic deadline armed before executable lookup and `Process.start` (terminating and reaping late-started processes if `Process.start` resolves after timeout). On Linux, when `/usr/bin/setsid` (or `/bin/setsid`) is available, child probes run in a dedicated session/process group so timed-out or over-limit probes perform best-effort descendant cleanup via `SIGKILL` to `-childPid` only when `childPid > 1`, `childPid != ourPgid`, and either `getpgid(childPid) == childPid` (confirmed active group leader) or `getpgid(childPid) == -1` with explicit `errno == ESRCH` after `IoCommandRunner` confirmed the child exited while stdout/stderr pipes remained open. Ambiguous lookup errors (`EPERM`, `EINVAL`, `0`, unknown `errno`, or `ESRCH` without confirmed exit + open pipes) are refused and fall back to direct `Process.kill(SIGKILL)`. *Scope & limitations:* numeric PGIDs are a best-effort POSIX boundary rather than kernel-pinned cgroup v2 or `pidfd` handles (not universal ownership proof); if `setsid` is unavailable (or on non-Linux hosts), cleanup signals only the direct child PID; without cgroup supervision, a descendant that explicitly starts a new session via `setsid()` escapes its parent process group.
- **Local-only storage queries:** Storage capacity checks pass `-l` (`--local`) and FUSE filesystem exclusions (`-x`) to `df` before querying so remote mounts are not accessed, and sanitize error diagnostics so mount paths are never leaked to the UI.
- **No privileged operations:** Pulse X never invokes `sudo` or `pkexec`, never installs system packages, never starts/stops/reconfigures services, and never touches `~/.config/autostart` unless the user explicitly enables Launch at Login in Preferences.
- **Privacy by default:** Tailscale queries pass `--peers=false` (`tailscale status --json --peers=false`) to suppress peer inventory collection at the CLI boundary and discard any IP addresses, account identifiers, or hostnames from the transient JSON payload; Hermes status checks never read private conversations, credentials, or unrelated configuration files; settings are saved atomically with exclusive temporary files (`0600` on newly created files, `0700` only on newly created Pulse X directories without altering pre-existing caller-owned directories or symlink targets), and saved integration opt-outs are loaded before any probe starts using a non-blocking, bounded (`256 KiB` / `1 s`) read that rejects non-regular files (FIFOs/named pipes, directories, symlinks, sockets) before opening and fails closed (`false`) if an existing settings file is non-regular, oversized, unreadable, corrupted, or contains malformed integration fields or schema metadata.

## Supported Versions

| Version | Security Support |
|---|---|
| `1.0.0-beta.1` (Linux x86-64) | Current pre-release beta (pending final release gate) |

## Reporting a Vulnerability

If you discover a security or privacy issue (for example, shell injection, unintended network egress, proxy bypass, secret leakage, unsafe desktop/autostart file handling, or denial-of-service via malformed `/proc`/`/sys`/API input):

1. **Do not** post exploitable details or private host data in public issues.
2. [Report the vulnerability privately through GitHub](https://github.com/Cyb3rCricket/pulse-x/security/advisories/new).
3. Include reproduction steps, Pulse X version (`1.0.0-beta.1`), Linux distribution/kernel, and sanitized sample input if applicable.
