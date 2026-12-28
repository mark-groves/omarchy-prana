# omarchy-prana

[![CI](https://github.com/mark-groves/omarchy-prana/actions/workflows/ci.yml/badge.svg)](https://github.com/mark-groves/omarchy-prana/actions/workflows/ci.yml)

Omarchy shell bar widget (`markgroves.prana`) for [prana](https://github.com/mark-groves/prana) — live hardware telemetry, active NVIDIA dGPU wake-lock clients, diagnostic warnings, and opt-in sysfs controls for the **Lenovo Yoga Pro 9 16IMH9** (`83DN`).

## Bar Icon States & Interactions

| Condition | Icon | Highlight |
|---|---|---|
| Diagnostic failure (`fail > 0`) or `prana` CLI error | `󰀨` (alert) | Urgent |
| Discrete GPU `active` while discharging on battery | `󰢮` (GPU) | Urgent |
| Discrete GPU `active` on AC power | `󰢮` (GPU) | Normal |
| Discrete GPU suspended (`D3cold`) and no failures | `󰌢` (laptop) | Normal |

| Action | Behavior |
|---|---|
| **Left-click** | Toggle the telemetry & controls popup card (auto-refreshes every 5s while open) |
| **Right-click** | Refresh immediately without opening the popup |
| **Hover** | Show sanitized one-line summary tooltip (profile, dGPU state, battery, warn/fail counts) |

## Popup Card

- **Hardware:** Model/BIOS header, battery charge + AC/Battery state + discharge watts (or battery health % on AC), battery `charge_type` (highlighting `Fast` rapid charge), CPU package temperature (`°C`) + effective PL1 wattage, dual fan RPMs, active ACPI `platform_profile` + CPU EPP summary, `prana doctor` health counts, and warning badges for active `thermald` clamping and `power-profiles-daemon` drift.
- **Controls (opt-in):** Unified power presets (**Quiet** / **Balanced** / **Perf**, updating both `platform_profile` and CPU EPP via `prana ctl preset`), battery conservation mode, camera killswitch, Fn-Lock, always-on USB power, and keyboard backlight brightness. Controls stay cleanly read-only until you install `prana`'s minimal udev rules (`prana ctl udev-rules` — see [prana's udev guide](https://github.com/mark-groves/prana/blob/main/docs/udev-rules.md)).
- **Speakers:** One-click Lenovo Dolby PipeWire tuning toggle (**Music** / **Dynamic**) powered by `prana audio status` / `prana audio set` (shown automatically when Dolby profiles are installed).
- **Discrete GPU:** Current PCI runtime PM state (`suspended (D3cold)` / `active` / `active on battery`) and up to 6 processes currently holding NVIDIA/dGPU device nodes (with overflow count).
- **Diagnostics:** Non-OK (`warn` / `fail`) findings from `prana doctor` (shown only when present).

## Prerequisites

- [Omarchy](https://omarchy.org) shell (`omarchy-shell`)
- [`prana`](https://github.com/mark-groves/prana) CLI installed on your `PATH` (for example `~/.local/bin/prana`) or configured via the `binary` setting

## Install

```sh
omarchy plugin add https://github.com/mark-groves/omarchy-prana --enable
omarchy bar put markgroves.prana --before omarchy.power
```

For local development, symlink your checkout instead:

```sh
ln -sfn "$PWD" ~/.config/omarchy/plugins/markgroves.prana
omarchy plugin validate "$PWD"
omarchy bar put markgroves.prana --before omarchy.power
```

To remove the widget from the bar or disable the plugin:

```sh
omarchy bar remove markgroves.prana
omarchy plugin disable markgroves.prana
```

## Settings

Configure per-widget settings with `omarchy bar set markgroves.prana <key> <value>` (stored in `~/.config/omarchy/shell.json`):

| Setting | Default | Description |
|---|---|---|
| `refreshSeconds` | `0` | Optional background polling interval in seconds (`0` disables background timers; non-zero values are clamped to `10..3600`). Paused automatically while the session is locked. |
| `binary` | `"prana"` | Custom command name or absolute path to the `prana` binary. Unquoted `~` expands in your shell, but write an absolute path if editing `shell.json` directly (`Quickshell.Io.Process` does not invoke a shell). |

Examples:

```sh
# Poll every 30 seconds in the background (default 0 = zero idle polling)
omarchy bar set markgroves.prana refreshSeconds 30

# Point to a specific prana binary
omarchy bar set markgroves.prana binary "$HOME/.local/bin/prana"
```

## Troubleshooting

- **"Could not run prana CLI":** Ensure `prana` is executable and on the `PATH` seen by `omarchy-shell`, or configure an explicit absolute path via `omarchy bar set markgroves.prana binary /path/to/prana`.
- **Controls are dimmed / read-only:** The widget never runs `sudo` or `pkexec`. To toggle hardware knobs from the bar, install the minimal udev rules printed by `prana ctl udev-rules` (documented in [prana `docs/udev-rules.md`](https://github.com/mark-groves/prana/blob/main/docs/udev-rules.md)) and verify writability with `prana ctl status`.
- **Changes not reflected after editing:** Saving any file under the plugin folder triggers an automatic reload; run `omarchy-shell shell reloadPlugins` to force a reload if needed.

## Architecture & Layout

```text
.
├── manifest.json         # Omarchy plugin manifest (id: markgroves.prana, kind: bar-widget)
├── BarWidget.qml         # Bar button, PopupCard UI, timers, and Quickshell.Io.Process runners
├── PlainText.qml         # Shared Text wrapper forcing Text.PlainText on all plugin-owned text
├── Model.js              # Pure-JS JSON parsers, sanitizers, allowlists, and preview snapshots
├── i18n/
│   └── en.json           # Flat Omarchy Translations catalog (live language switching)
└── tests/
    ├── model.test.mjs    # Headless unit & UI-safety tests for Model.js
    └── plugin.test.mjs   # Manifest contract, symlink, i18n coverage, and QML safety checks
```

**Data flow:** `BarWidget.qml` spawns **one atomic `prana status --json` (`schema_version: 2`) probe** via `Quickshell.Io.Process` using direct argv arrays (no shell), automatically falling back to the legacy 4 read-only probes (`prana doctor --json`, `prana ctl status --json`, `prana audio status --json`, `prana gpu clients --json`) if an older `prana` binary exits `2`. Active dGPU client PID rows are fetched on demand when the popup is open and `dgpu_client_count > 0`. Pure functions in `Model.js` validate, bound, and sanitize the JSON before updating reactive QML properties. Control clicks dispatch a single serialized `controlProc` built from strict allowlists (`ALLOWED_PRESETS`, `ALLOWED_PROFILES`, `ALLOWED_TOGGLES`, `ALLOWED_AUDIO_MODES`, bounded `kbd` level), parse structured stdout JSON errors (`error.code` / `error.message`), and broadcast a refresh across all monitor bar instances on completion. A minimal `ShellIpc` handler (`target: "markgroves.prana"`) exposes `refresh()` and sanitized read-only `state()` JSON.

## Development & Tests

```sh
# Syntax check and full headless test suite (same checks as CI)
node --check Model.js
node --test tests/*.test.mjs

# Validate plugin manifest and folder structure with Omarchy
omarchy plugin validate .

# Render bar icon states without touching your running bar
omarchy agent look plugin . --set previewState=healthy
omarchy agent look plugin . --set previewState=dgpu-battery
omarchy agent look plugin . --set previewState=alert
```

## Security

This plugin runs inside the unsandboxed `omarchy-shell` process and treats all CLI/sysfs output as untrusted: zero network calls, zero shell interpolation, strict argument allowlists, bounded JSON/collection sizes, `Text.PlainText` everywhere, and markup neutralization on shared Omarchy tooltip sinks. See [SECURITY.md](SECURITY.md) for the full threat model and vulnerability reporting instructions.

## Contributing & License

Contributions are welcome — see [CONTRIBUTING.md](CONTRIBUTING.md) for local checks and pull request guidelines.

[MIT](LICENSE) — Copyright (c) 2026 Mark Groves.
