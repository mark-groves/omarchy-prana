<!--
PR title: Conventional Commits format, imperative, < 60 chars.
Examples: feat(widget): show thermal headroom, fix(i18n): sanitize tooltip text, refactor(model): simplify polling guard
One problem per PR. Lead with why the change is needed, not a file-by-file diff recap.
-->

## Why & What Changed

<!-- 1-2 sentences on the problem or motivation, followed by a concise bullet list of behavioral changes. Link related issues if any. -->

## Verification

<!-- Exact commands run and manual checks performed, with what you observed. State anything skipped or not testable locally ("tests pass" alone is not enough). -->

## Visuals

<!-- Before/after screenshots or a short recording if UI or visual output changed. Otherwise one line: `No visible change: <reason>`. -->

## Risks / Notes

<!-- Optional: breaking changes, migration steps, follow-ups, or areas you want reviewers to focus on. Omit if none. -->

## Checklist

- [ ] `node --check Model.js` passes
- [ ] `node --test tests/*.test.mjs` passes
- [ ] `omarchy plugin validate .` passes
- [ ] Visual states checked with `omarchy agent look plugin .` (if UI changed)
- [ ] All new UI strings added to `i18n/en.json` and rendered via `PlainText` (tooltips sanitized via `Model.sanitizePlainText`)
- [ ] No shell interpolation (`bar.run` / `sh -c`) and no symlinks added
