## Summary

Describe what changed and why.

## Checklist

- [ ] `node --check Model.js` passes
- [ ] `node --test tests/*.test.mjs` passes
- [ ] `omarchy plugin validate .` passes
- [ ] Visual states checked with `omarchy agent look plugin .` (if UI changed)
- [ ] All new UI strings added to `i18n/en.json` and rendered via `PlainText` (tooltips sanitized via `Model.sanitizePlainText`)
- [ ] No shell interpolation (`bar.run` / `sh -c`) and no symlinks added
