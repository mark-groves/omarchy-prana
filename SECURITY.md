# Security Policy

## Reporting a Vulnerability

Please report security issues privately using GitHub Security Advisories for `mark-groves/omarchy-prana`:
https://github.com/mark-groves/omarchy-prana/security/advisories/new

Do not open public issues for suspected vulnerabilities involving command execution, QML markup injection, or privilege boundaries.

## Security Boundaries

Omarchy shell plugins execute inside the long-lived, unsandboxed `omarchy-shell` process. `omarchy-prana` enforces the following boundaries:

- **No network access:** The plugin never opens sockets or makes HTTP/HTTPS requests.
- **No shell interpolation:** Subprocesses are invoked exclusively through `Quickshell.Io.Process` argv arrays (never `bar.run`, `sh -c`, or string-concatenated commands).
- **Strict binary & argument allowlists:** Custom `binary` settings reject whitespace, shell metacharacters, leading `-`, and `..` traversal. All `prana ctl` mutations are constructed by allowlisted builders (`ALLOWED_PROFILES`, `ALLOWED_TOGGLES`, and bounded keyboard backlight levels).
- **Untrusted CLI/sysfs output:** JSON payloads are size-capped (`MAX_JSON_BYTES`), lists are bounded (`MAX_CLIENTS`, `MAX_FINDINGS`, `MAX_CHOICES`, `MAX_KNOBS`), all plugin-owned text renders via `PlainText` (`textFormat: Text.PlainText`), and dynamic strings sent to Omarchy-owned tooltip components are neutralized with `Model.sanitizePlainText(...)`.
- **Read-only by default:** The widget runs unprivileged and never invokes `sudo` or `pkexec`. Hardware control buttons unlock only when `prana ctl status --json` reports the underlying sysfs knob as writable via the user's opt-in udev rules.
- **No symlinks:** The repository ships zero symlinks, enforced in both `tests/plugin.test.mjs` and CI.
