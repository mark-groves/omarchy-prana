# omarchy-prana

[![CI](https://github.com/mark-groves/omarchy-prana/actions/workflows/ci.yml/badge.svg)](https://github.com/mark-groves/omarchy-prana/actions/workflows/ci.yml)

Omarchy shell multi-kind plugin (`markgroves.prana`, `service` + `bar-widget`) for [prana](https://github.com/mark-groves/prana) — cross-OEM Linux hardware telemetry, live `prana-daemon` streaming & sparklines, scenes, timed leases, display & audio quick controls, active dGPU wake-lock monitoring, and actionable causal diagnostics.

## Bar Icon States, Metric Pill & Interactions

| Condition | Icon | Highlight |
|---|---|---|
| Diagnostic failure (`fail > 0`), `prana` CLI error, dGPU `active` on battery, or CPU package `≥ 95 °C` | `󰀨` (alert) or `󰢮` (GPU) | Urgent |
| Diagnostic warning (`warn > 0`), `thermald` clamp, PPD drift, underpowered USB-PD, or `Fast` rapid charge | `󰌢` (laptop) or `󰢮` (GPU) | Warning |
| Discrete GPU `active` on AC power (healthy) | `󰢮` (GPU) | Normal |
| Discrete GPU suspended (`D3cold`) or absent, no warnings/failures | `󰌢` (laptop) | Normal |

An optional compact **live bar metric pill** can sit beside the bar icon (`showBarMetric`: `off` / `temp` / `watts` / `lease`).

| Action | Behavior |
|---|---|
| **Left-click** | Toggle the keyboard-navigable telemetry & controls panel |
| **Middle-click** | Cycle the live bar metric pill (`Off` → `Temperature` → `Power` → `Lease` → `Off`) with OSD feedback |
| **Right-click** | Cycle unified power preset (`Quiet` → `Balanced` → `Perf`) with OSD feedback when writable, or refresh immediately when read-only |
| **Hover** | Show sanitized one-line summary tooltip (profile, dGPU state, battery, warn/fail counts) |

### Keyboard Navigation

| Key | Behavior |
|---|---|
| `j` / `k` or `↑` / `↓` | Move focus across panel rows and sections |
| `h` / `l` or `←` / `→` | Step/adjust the focused control (scene, TTL bucket, preset, toggle, keyboard light, charge threshold, display mode, Bluetooth codec, speaker mode, diagnostic card, or footer tool) |
| `Enter` / `Space` | Activate focused button/control or expand/collapse focused diagnostic card |
| `Shift+Enter` / `f` | Apply the Tier-1 Safe Fix on an expanded diagnostic row (when available) |
| `1`–`4` | Quick-apply scene `1`–`4` (or power preset when no scenes are configured) |
| `r` | Refresh hardware telemetry immediately |
| `Tab` / `Shift+Tab` | Switch between Omarchy shell panels |
| `Esc` | Close the panel (or cancel an open confirmation dialog) |

## Panel Sections

- **Hardware Telemetry & 3-Tier Alerts:** Battery capacity meter (with charge-stop marker), AC/Battery state, discharge wattage or health %, charge type, CPU package temperature meter (`°C` + effective PL1 W), fan RPM meter, ACPI `platform_profile` + CPU EPP summary, `prana doctor` health counts, and alert pills (`dGPU active on battery`, `Underpowered USB-PD`, `thermald clamp`, `PPD drift`, `Rapid Charge`). Absent subsystems (battery, dGPU, fans) hide cleanly on desktop and iGPU-only systems.
- **Live Trends & Active Leases (`prana-daemon`):** Connects natively over `Quickshell.Io.Socket` to the `prana-daemon` Unix socket (`$XDG_RUNTIME_DIR/prana.sock`, `$XDG_STATE_HOME/prana/prana.sock`, `~/.local/state/prana/prana.sock`) for live sample streaming, interactive 4-series sparklines (`Watts` / `Temp` / `Fans` / `dGPU`), active timed leases with live monotonic countdown + **Extend (+15m)** / **Commit** / **Revert** actions, and daemon **Policy Reload**.
- **Scenes (`prana profile`):** One-click scene chips from `prana profile list --json` (`travel`, `docked`, `studio`, `gaming`, plus user scenes from `profiles.json`), automatically passing `--ttl-ms` for sysfs-only custom scenes when a lease duration is selected.
- **Controls (opt-in cross-OEM sysfs) & Lease TTL Selector:** Duration picker (`Perm` / `15m` / `30m` / `1h` when daemon is connected), unified power presets (`Quiet` / `Balanced` / `Perf`), gated hardware toggles (`Conservation`, `Camera`, `Fn-Lock`, `USB Power`), keyboard backlight (segmented or stepped slider), and generic battery charge start/stop threshold sliders. Controls stay cleanly read-only until you install `prana`'s minimal udev rules (`prana ctl udev-rules` — see [prana's udev guide](https://github.com/mark-groves/prana/blob/main/docs/udev-rules.md)).
- **Display (`prana display`):** Compact primary output card showing resolution, refresh rate (`Hz`), VRR status & range tooltip, HDR badge, `dGPU wired` warning badge (listing dGPU-wired ports), and a Hyprland **AC Mode** / **Battery Mode** switcher (`prana display ac-switch`).
- **Audio (`prana audio`):**
  - Prominent **Muffled Headset Rescue Banner** (`Fix Muffled Headset → A2DP`) when a connected Bluetooth headset is stuck in HFP/mSBC.
  - PipeWire **audio-health warning strip** for Dummy Output, xruns/glitches, and clock rate/quantum telemetry.
  - **Bluetooth A2DP codec picker** (`LDAC`, `aptX HD`, `aptX`, `AAC`, `SBC-XQ`, `LC3`, `SBC`) ranked best-first.
  - **Dynamic speaker tuning presets** (`Music`, `Dynamic`, `Off`, and allowlisted user presets from `prana audio list --json`), guarded by a **PipeWire restart confirmation dialog** whenever switching requires restarting PipeWire.
- **Discrete GPU:** PCI runtime PM badge (`suspended (D3cold)` / `active` / `active on battery`), lazily hydrated active wake-lock client PIDs, and an observability-gap note when root-owned PIDs cannot be read without elevation.
- **Actionable Diagnostics (`prana explain` + `prana fix`):** Expandable causal chains showing confidence `%`, summary, evidence bullets, observability notes, one-click **Tier-1 `autonomous_safe` Safe Fix** (`prana fix --apply-safe --id <id> -y --json`), and strictly non-clickable **Tier-2 `human_gated` (`Requires root`)** and `Inspect` badges (never executed from the panel).
- **Tools Footer:**
  - **Cockpit:** Launches live `prana watch [--daemon]` in Omarchy's floating TUI (`omarchy-launch-tui`).
  - **Bundle:** Captures a redacted incident bundle (`prana bundle --out ~/prana-bundle-<timestamp> --json`) with a sanitized desktop notification and saved path caption.
  - **Passport:** Copies the redacted Markdown hardware passport (`prana passport --markdown`) directly to the clipboard via `wl-copy`.
  - **Quick Terminal Tools:** One-click terminal launchers (`omarchy-cmd-run`) for **Firmware** (`prana fw check`), **Security** (`prana security`), **History** (`prana history`), and **Setup** (`prana setup`).

## Prerequisites

- [Omarchy](https://omarchy.org) shell (`omarchy-shell`, Qt 6.12+)
- [`prana`](https://github.com/mark-groves/prana) CLI `>= 0.3.0` recommended (gracefully degrades on `v0.2.0` and legacy `v1`) on your `PATH` or configured via the `binary` setting
- Optional: `prana-daemon` running for zero-polling Unix socket events, sparkline trends, timed leases, and policy status
- Optional: `wl-copy` (`wl-clipboard`) for one-click **Passport** clipboard copy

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

Configure settings with `omarchy bar set markgroves.prana <key> <value>` (stored in `~/.config/omarchy/shell.json`):

| Setting | Type | Default | Range / Options | Description |
|---|---|---|---|---|
| `showBarMetric` | `enum` | `"off"` | `"off"`, `"temp"`, `"watts"`, `"lease"` | Live compact telemetry pill beside the bar icon |
| `useDaemon` | `boolean` | `true` | `true` / `false` | Connect to `prana-daemon` Unix socket for live events, sparklines, and timed leases |
| `refreshSeconds` | `integer` | `0` | `0..300` (step `10`, clamped to `10..300` when non-zero) | Optional background CLI polling interval when `prana-daemon` is unavailable (`0` disables idle polling; paused while session is locked) |
| `defaultLeaseMinutes` | `integer` | `30` | `5..240` (step `5`) | Default duration (minutes) for temporary timed leases |
| `binary` | `string` | `""` | Command name or absolute path | Optional path to the `prana` executable (empty uses `prana` from `PATH`; avoid unexpanded `~` in `shell.json`) |

Examples:

```sh
# Show live CPU temperature next to the bar icon
omarchy bar set markgroves.prana showBarMetric temp

# Poll every 30s when prana-daemon is not running
omarchy bar set markgroves.prana refreshSeconds 30

# Point to a specific prana binary
omarchy bar set markgroves.prana binary "$HOME/.local/bin/prana"
```

## Graceful Degradation Across `prana` Versions

- **`prana v0.3.0+`:** Full capabilities — `prana-daemon` socket streaming, scenes (`profile`) & timed leases, `explain` causal chains & Tier-1 Safe Fix (`fix --apply-safe`), PipeWire audio health / Bluetooth codec rescue / custom presets, display Hz/VRR/HDR & AC/Battery switching, Markdown passport, and Security/History/Setup launchers.
- **`prana v0.2.0`:** Automatically detected via `prana --version` and exit-2 subcommand checks. Atomic `status --json` (with automatic v1 4-probe fallback), hardware controls (`ctl`), `audio status`/`audio set` (`music`/`dynamic`), `explain`, `bundle`, `fw check`, and `watch` (without `--daemon`) continue working seamlessly, while v0.3.0-only capabilities (`prana-daemon`, scenes/`profile`, timed leases, `fix --apply-safe`, `audio health`/`bt`/`list`/`off`/custom presets, `display`, `passport`, `security`, `history`, `setup`) are cleanly hidden or disabled with a *"Requires Prana 0.3.0 or newer"* tooltip.
- **Legacy `prana v1` (pre-`status --json`):** Automatically falls back to the 4 read-only JSON probes (`doctor`, `ctl status`, `audio status`, `gpu clients`).
- **Without `prana-daemon`:** Operates over direct CLI probes (refreshing every 5s only while the panel is open, or on your optional `refreshSeconds` interval) without surfacing daemon errors.

## Troubleshooting

- **"Could not run prana CLI":** Ensure `prana` is executable and on the `PATH` seen by `omarchy-shell`, or configure an explicit absolute path via `omarchy bar set markgroves.prana binary /path/to/prana`.
- **Controls are dimmed / read-only:** The plugin never runs `sudo` or `pkexec`. Install the minimal udev rules printed by `prana ctl udev-rules` (documented in [prana `docs/udev-rules.md`](https://github.com/mark-groves/prana/blob/main/docs/udev-rules.md)) and verify writability with `prana ctl status`.
- **No live sparklines or timed leases:** Ensure `prana-daemon` is running and `useDaemon` is `true` (default). The service automatically probes `$XDG_RUNTIME_DIR/prana.sock`, `$XDG_STATE_HOME/prana/prana.sock`, and `~/.local/state/prana/prana.sock` with bounded backoff.
- **Changes not reflected after editing:** Saving any file under the plugin folder triggers an automatic reload; run `omarchy-shell shell reloadPlugins` to force a reload if needed.

## Architecture & Layout

```text
.
├── manifest.json                     # Multi-kind Omarchy plugin manifest (kinds: ["service", "bar-widget"])
├── Service.qml                       # Singleton service: daemon Socket client, CLI queues, coalesced mutations, ShellIpc
├── Panel.qml                         # BarIconButton + lazy KeyboardPanel, ConfirmDialog, keyboard cursor navigation
├── PlainText.qml                     # Shared Text wrapper forcing Text.PlainText on all plugin-owned text
├── Model.js                          # Pure-JS parsers, validators, sanitizers, allowlisted argv/RPC builders, previews
├── components/
│   ├── ActionFooter.qml              # Cockpit, Bundle, Passport, and Firmware/Security/History/Setup launchers
│   ├── AudioSection.qml              # Bluetooth HFP rescue banner, PipeWire health strip, BT codec & speaker pickers
│   ├── ControlSwitchRow.qml          # Keyboard-navigable, udev-gated toggle row with pending indicator
│   ├── DiagnosticsSection.qml        # Expandable explain causal chains, Tier-1 Safe Fix, read-only Tier-2 badges
│   ├── DisplaySection.qml            # Display Hz/VRR/HDR status card, dGPU-wired badge, AC/Battery switcher
│   ├── LeaseStrip.qml                # Active timed leases with Extend / Commit / Revert & Policy Reload
│   ├── SegmentedRow.qml              # Reusable keyboard-navigable segmented pill selector
│   ├── SparklineChart.qml            # Interactive 4-series daemon ring-buffer Canvas sparkline
│   └── TelemetryMeter.qml            # Smooth animated progress meter with threshold markers
├── i18n/
│   └── en.json                       # Flat Omarchy Translations catalog (live language switching & RTL support)
└── tests/
    ├── model.test.mjs                # Headless unit, schema, allowlist & UI-safety tests for Model.js
    ├── plugin.test.mjs               # Manifest, symlink, Qt 6.12, Tier-1/2 safety, i18n & QML static checks
    └── headless-layout.sh            # Local headless Quickshell layout & visual regression harness
```

**Data flow:** `Service.qml` runs as a single shared instance across all monitors (`kinds: ["service", "bar-widget"]`), eliminating duplicate timers, sockets, and subprocesses. When `prana-daemon` is reachable, a native `Quickshell.Io.Socket` subscribes to NDJSON telemetry/lease events while short-lived RPC calls fetch ring history, leases, and policy state. On panel open, `Service.qml` refreshes `prana status --json` and lazily hydrates `explain`, `audio health/bt/list`, `display status`, and `profile list` via bounded, watchdog-guarded `Quickshell.Io.Process` queues (zero shell execution). All write actions flow through a coalesced mutation queue with strict `Model.js` allowlists and optimistic UI feedback. `Service.qml` owns the sole `ShellIpc` (`target: "markgroves.prana"`) exposing `refresh()`, `state()`, `open()`, `close()`, and `toggle()`.

## Development & Tests

```sh
# Syntax check and full headless Node test suite (same checks as CI)
node --check Model.js
node --test tests/*.test.mjs

# Validate plugin manifest and folder structure with Omarchy
omarchy plugin validate .

# Run local headless Quickshell layout & visual regression checks across preview states
./tests/headless-layout.sh

# Preview-only run (skip live v0.3.0 / v0.2.0 checks) or pass explicit checkout / binaries
./tests/headless-layout.sh --skip-live
OMARCHY_PATH=/path/to/omarchy ./tests/headless-layout.sh \
  --v3-bin /path/to/prana-0.3 \
  --v2-bin /path/to/prana-0.2

# Render individual bar/panel preview states without touching your running bar
omarchy agent look plugin . --set previewState=healthy
omarchy agent look plugin . --set previewState=dgpu-battery
omarchy agent look plugin . --set previewState=alert
omarchy agent look plugin . --set previewState=daemon-rich
omarchy agent look plugin . --set previewState=triage-rich
omarchy agent look plugin . --set previewState=desktop-igpu
```

`tests/headless-layout.sh` options and environment variables:
- `OMARCHY_PATH`: path to an Omarchy checkout containing `shell/Ui` and `shell/Commons` (auto-discovered from `~/.local/share/omarchy`, `~/omarchy`, `/usr/share/omarchy`, or the `omarchy` CLI on `PATH` when unset).
- `--v3-bin PATH` (or `PRANA_V3_BIN`) / `--v2-bin PATH` (or `PRANA_V2_BIN`): override the `prana >= 0.3.0` and `prana 0.2.x` binaries for live smoke checks (defaults to probing `prana` on `PATH` and skipping versions not present).
- `--skip-live`: run only the deterministic preview layout and RTL checks without invoking live `prana` binaries.

## Security

This plugin runs inside the unsandboxed `omarchy-shell` process and treats all CLI, daemon socket, and sysfs output as untrusted: zero network calls, zero shell interpolation (`sh -c` / `bar.run` forbidden), strict allowlisted argv & NDJSON RPC builders, Tier-1-only Safe Fix enforcement (Tier-2 `human_gated` items are never executed), bounded JSON/collection sizes, `Text.PlainText` everywhere, and `Model.sanitizePlainText(...)` on every tooltip, OSD, and `Util.notify` sink. See [SECURITY.md](SECURITY.md) for the full threat model and vulnerability reporting instructions.

## Contributing & License

Contributions are welcome — see [CONTRIBUTING.md](CONTRIBUTING.md) for local checks and pull request guidelines.

[MIT](LICENSE) — Copyright (c) 2026 Mark Groves.
