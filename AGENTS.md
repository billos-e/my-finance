# My Finance

My Finance is a fork of [Cashew](https://github.com/jameskokoska/Cashew), a Flutter budgeting app with an Android build and a PWA built from the same code (`budget/`). The first project reworks budget planning so the global amount and category allocations can be set per period. The scoping note is `docs/cashew-budgetisation.md` (French); domain terms are in `GLOSSARY.md`.

Keep My Finance changes modular so upstream Cashew changes can still be merged. Never push, open PRs or file issues on `jameskokoska/Cashew`; the `upstream` remote is fetch-only.

Run `flutter test` in `budget/`; database tests use `test/helpers/in_memory_database.dart`. CI is `.github/workflows/ci.yml`.

Firebase config files stay out of git; building the APK or PWA needs them. See `docs/firebase-config.md`.

Translations come from `budget/assets/translations/translations.csv`: edit it, then run `python3 generate-translations.py` in that folder to rewrite `generated/*.json`. Its `--download` flag replaces the CSV with Cashew's spreadsheet and drops My Finance's edits. Strings that My Finance adds live in Dart next to their widget.

Cashew's store, rating and help-site features are hidden by the switches in `budget/lib/struct/myFinanceIdentity.dart`; the code stays for upstream merges.

## Agent skills

### Issue tracker

GitHub Issues on `billos-e/my-finance`, managed with `gh`. See `docs/agents/issue-tracker.md`.

### Triage labels

The five default labels: `needs-triage`, `needs-info`, `ready-for-agent`, `ready-for-human`, `wontfix`. See `docs/agents/triage-labels.md`.

### Domain docs

Single-context: `GLOSSARY.md` and `docs/adr/` at the repo root. See `docs/agents/domain.md`.
