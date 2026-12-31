<!--
PR title: Conventional Commits, imperative, < 60 chars.
Examples: feat(widget): show thermal headroom, fix(i18n): sanitize tooltip text, refactor(model): simplify polling guard
Rule: Never write a file-by-file diff recap. Reviewers can read the diff;
use this description for intent, concrete wins, tradeoffs, and proof.
-->

## Problem / Why

<!-- What was broken, slow, risky, or missing before? Link related issues if any. -->

## Value & Key Changes

<!-- Group by outcome/win (before -> after impact), not by file or symbol. -->

## Tradeoffs & Alternatives Considered

<!-- Why this approach over alternatives? Any known limits, breaking changes, or intentional follow-ups? Omit if trivial. -->

## Verification

<!-- Exact commands run and observed results/numbers. State anything skipped or not testable locally ("tests pass" alone is not enough). -->

## Visuals

<!-- Before/after screenshots or a short recording if UI or visual output changed. Otherwise one line: `No visible change: <reason>`. -->

## Checklist

- [ ] `node --check Model.js` passes
- [ ] `node --test tests/*.test.mjs` passes
- [ ] `omarchy plugin validate .` passes
- [ ] Visual states checked with `omarchy agent look plugin .` (if UI changed)
- [ ] All new UI strings added to `i18n/en.json` and rendered via `PlainText` (tooltips sanitized via `Model.sanitizePlainText`)
- [ ] No shell interpolation (`bar.run` / `sh -c`) and no symlinks added
