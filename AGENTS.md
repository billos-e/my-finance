# My Finance

My Finance is a fork of [Cashew](https://github.com/jameskokoska/Cashew), a Flutter budgeting app with an Android build and a PWA built from the same code (`budget/`). The first project reworks budget planning so the global amount and category allocations can be set per period. The scoping note is `docs/cashew-budgetisation.md` (French); domain terms are in `GLOSSARY.md`.

Keep My Finance changes modular so upstream Cashew changes can still be merged. Never push, open PRs or file issues on `jameskokoska/Cashew`; the `upstream` remote is fetch-only.

Run `flutter test` in `budget/` (Flutter 3.19.6). Tests needing the database use `test/helpers/in_memory_database.dart`. CI runs `flutter analyze`, failing on errors only, and the tests.

## Agent skills

### Issue tracker

GitHub Issues on `billos-e/my-finance`, managed with `gh`. See `docs/agents/issue-tracker.md`.

### Triage labels

The five default labels: `needs-triage`, `needs-info`, `ready-for-agent`, `ready-for-human`, `wontfix`. See `docs/agents/triage-labels.md`.

### Domain docs

Single-context: `GLOSSARY.md` and `docs/adr/` at the repo root. See `docs/agents/domain.md`.
