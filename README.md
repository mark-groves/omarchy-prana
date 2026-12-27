# omarchy-prana

[![CI](https://github.com/mark-groves/omarchy-prana/actions/workflows/ci.yml/badge.svg)](https://github.com/mark-groves/omarchy-prana/actions/workflows/ci.yml)

Omarchy shell bar widget (`markgroves.prana`) for [prana](https://github.com/mark-groves/prana) — live hardware status, active NVIDIA dGPU wake-lock clients, diagnostic warnings, and opt-in sysfs controls for the **Lenovo Yoga Pro 9 16IMH9** (`83DN`).

## Features

- **At-a-glance bar icon:** Shows a laptop icon (`󰌢`) when idle, a GPU card icon (`󰢮`) when the NVIDIA dGPU is active, and an alert icon (`󰀨`) on diagnostic failure. Highlights in the theme's urgent color on failure or when the dGPU stays active on battery.
- **Click popup:** Displays battery/power, fan RPMs, power profile + CPU EPP, active processes keeping the NVIDIA GPU awake, and any non-OK `prana doctor` warnings.
- **Opt-in click controls:** Automatically unlocks toggles for power profile (`low-power` / `balanced` / `performance`), battery conservation, camera, Fn-lock, USB charging, and keyboard backlight when `prana`'s optional udev rules are installed; stays cleanly read-only otherwise.
- **Zero idle overhead:** Refreshes on startup, when opened, and on right-click (no background polling unless you opt in with `refreshSeconds`).

## Install

Requires the [`prana`](https://github.com/mark-groves/prana) CLI on your `PATH` (e.g., `~/.local/bin/prana`).

```sh
omarchy plugin add https://github.com/mark-groves/omarchy-prana --enable
omarchy bar put markgroves.prana --before omarchy.power
```

Or link a local checkout during development:

```sh
ln -sfn "$PWD" ~/.config/omarchy/plugins/markgroves.prana
omarchy plugin validate "$PWD"
omarchy bar put markgroves.prana --before omarchy.power
```

### Optional settings

```sh
# Enable periodic background refresh in seconds (default 0 = refresh on popup open / right-click)
omarchy bar set markgroves.prana refreshSeconds 30

# Use a custom path to the prana binary (default: "prana" from PATH)
omarchy bar set markgroves.prana binary ~/.local/bin/prana
```

## Development & Tests

```sh
node --test tests/model.test.mjs
omarchy plugin validate .
omarchy agent look plugin .
omarchy agent look plugin . --set previewState=dgpu-battery
omarchy agent look plugin . --set previewState=alert
```

## License

[MIT](LICENSE) — Copyright (c) 2026 Mark Groves.
