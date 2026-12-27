# Contributing

## Prerequisites

- Node.js `>= 22` (for `node --test` and `node --check`)
- `jq`
- Omarchy shell (`omarchy plugin validate` and `omarchy agent look plugin`) for local manifest and visual checks

## Local Verification

Run the same checks enforced by CI before opening a pull request:

```sh
node --check Model.js
node --test tests/*.test.mjs
```

When developing on an Omarchy desktop, also validate the plugin folder and inspect each visual bar state:

```sh
omarchy plugin validate .
omarchy agent look plugin . --set previewState=healthy
omarchy agent look plugin . --set previewState=dgpu-battery
omarchy agent look plugin . --set previewState=alert
```

## Plugin & UI Safety Guidelines

Plugins run inside `omarchy-shell` without a sandbox. Follow these invariants on every change:

- **Keep logic pure in `Model.js`:** Put JSON parsing, bounds checks, icon/urgency state selection, and CLI argv builders in `Model.js` with no Qt/QML dependencies so `tests/model.test.mjs` can exercise them headlessly.
- **No AutoText sinks:** Use `PlainText` (never raw `Text`) in `BarWidget.qml`. Route every dynamic value passed to an Omarchy-owned tooltip (`tooltipText`) through `Model.sanitizePlainText(...)`.
- **No shell execution:** Invoke `prana` only through `Quickshell.Io.Process` argv arrays validated against strict allowlists in `Model.js`. Never use `bar.run(...)` or `sh -c`.
- **Keep translations live:** Add user-visible strings to `i18n/en.json` as complete sentences with `%1` placeholders (or CLDR plural objects via `strings.tn`) and evaluate `strings.t(...)` inside reactive QML bindings.
- **Zero symlinks:** Omarchy's plugin validator rejects any symlink inside the repository.

## Adding Translations

Ship additional languages as flat JSON files beside `i18n/en.json` named by Omarchy locale code (e.g. `i18n/da.json`, `i18n/pt-BR.json`). Missing keys automatically fall back to the base language and then `en.json`. Run `node --test tests/plugin.test.mjs` to verify key names and plural object shapes match `en.json`.

## Pull Request Workflow

1. Branch from `main`.
2. Make signed commits with clear conventional prefixes (`feat:`, `fix:`, `docs:`, `test:`, `chore:`).
3. Open a pull request against `main`, resolve review threads, and ensure **Plugin Tests** passes before merging.
