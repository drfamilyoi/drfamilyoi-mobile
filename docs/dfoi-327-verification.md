# DFOI-327 local verification — 30 October 2026

Implementation branch: `feature/dfoi-327-render-font-fixtures`, based on mobile
`dev` / `origin/dev` `78c6994`. The verification below was completed locally
before publication. No deployment or Jira change was performed.

## Scope

- Added four actual Source Serif 4 static weight fixtures, their upstream OFL
  licence and [provenance/hash details](../test/fonts/README.md).
- Seven affected files use shared suite setup to load existing Flutter aliases
  and actual Google Fonts requests before any widget test starts. Temporary
  Google Fonts settings/manifest and the test asset handler are restored;
  successful font registrations remain cached for the test process. Runtime
  fetching is disabled throughout these suites and restored afterwards.
- Removed build-local font reads, the duplicated Google Fonts mocks, and the
  DFOI-300 missing-font skip. No font assertions were weakened. The obsolete
  DFOI-300 booking scenarios were subsequently corrected with Huy’s authorization
  as described below.
- Moved DFOI-297/298/299 debug screenshots from `docs/` to ignored `build/`.
  Added explicit output-directory creation to adjacent standalone render writers.
  Existing curated PNGs are retained unchanged. All screenshot writers in `test/`
  were searched; none still write generated images into tracked docs folders.
- Kept existing icon loading; loaded the already-used Phosphor Bold exit icon in
  the chat render too, after visual inspection exposed its missing test loader.
- No production Dart, application assets, dependency declarations, backend or
  admin frontend source changed. No live service operations were executed.

## Repository and Jira checkpoint

Fetched **origin** in all three repositories (the legacy mobile `accidental`
remote was not used). Mobile `78c6994`, backend `bfc13ff`, frontend `1ca48ad` were
all zero ahead/behind `origin/dev`. Backend's untracked consultation Python cache
was preserved; frontend was clean.

Read the current DFOI-327 description and its one comment through Jira. Fields
remain Trần Minh Huy / In Review / Medium / DFOI Sprint 6 (143). The reporter's
historical five-pass result is separate from the actual runs below.

## Environment and dependency resolution

Flutter **3.47.4 stable**, framework `9584c6713b`, engine `06a2e2a110`;
Dart **3.13.3**. Font generation only used Python 3.13 / fontTools 4.68.0;
Python is not needed for Flutter test execution.

Normal `flutter pub get` succeeded in the main checkout. Its six pre-existing
local dependency changes remained in place. Pub changed only the SDK footer
additionally; that footer was restored, and the entire original local lockfile
SHA-256 was verified:
`32c45a4b89566cf26b6e838c30547fa667e6e6c1c85df0fec163ab97bb0643d1`.
The unrelated `env.json.example` hash likewise remains
`d1a222e0b88e17d7eb737a3b9b068ae4e56dc390ce724f1f6879d636752597a5`.
No stash was popped or reapplied.

A disposable detached worktree at
`C:/Users/LEGION/Downloads/drfamilyoi-dfoi-327-validation` started from the
committed baseline with no `build/`, then received only the fix (as an
uncommitted patch, respecting the no-commit instruction). The committed lock
**cannot be enforced with this installed SDK**: `flutter pub get
--enforce-lockfile` failed because Flutter SDK packages require different
versions. Normal resolution succeeded, changing:

| Package | Committed baseline | Validation resolution |
| --- | --- | --- |
| matcher | 0.12.19 | 0.12.20 |
| meta | 1.17.0 | 1.19.0 |
| test | 1.30.0 | 1.31.1 |
| test_api | 0.7.10 | 0.7.12 |
| test_core | 0.6.16 | 0.6.18 |
| vector_math | 2.2.0 | 2.4.4 |

The main checkout uses its pre-existing local vector_math 2.4.3; the other five
resolved versions above match. SDK minimums resolve to Dart 3.12 / Flutter 3.44.
All test commands below use `--no-pub` after dependency installation to keep this
distinction explicit. The validation lockfile was restored to HEAD after testing;
its ignored package configuration still records the versions actually tested.
Testing with the exact committed dependency resolution on its compatible SDK
remains pending. No dependency change is part of this fix.

## Actual checks

```powershell
flutter test --no-pub test/dfoi_297_test.dart test/dfoi_298_test.dart test/dfoi_299_render_test.dart test/customer_hub_unread_test.dart test/customer_pharmacist_profile_test.dart test/booking_loading_test.dart test/dfoi_300_test.dart --reporter expanded
flutter test --no-pub --reporter expanded
flutter test --no-pub test/dfoi_300_test.dart --plain-name 'render S51/S55/S35 at 360x640 and 1.3 text scale' --reporter expanded
flutter analyze --no-pub test/support/render_fonts.dart test/dfoi_297_test.dart test/dfoi_298_test.dart test/dfoi_299_render_test.dart test/customer_hub_unread_test.dart test/customer_pharmacist_profile_test.dart test/booking_loading_test.dart test/dfoi_300_test.dart test/consultation_attention_test.dart
git diff --check
```

| Check | Main checkout | Disposable worktree |
| --- | --- | --- |
| Seven scoped files | 109 pass / 0 fail / 0 skip | 109 pass / 0 fail / 0 skip |
| Full suite | 995 pass / 0 fail / 2 skip | 995 pass / 0 fail / 2 skip |
| DFOI-300 render explicitly selected | 1 pass / 0 fail / 0 skip | — |
| Scoped analysis | No issues | Same implementation sources |
| Whitespace diff | Pass | Pass |

The two existing full-suite skips are opt-in live chat/queue tests; they were not
enabled. The final main and disposable-worktree scoped/full runs include the Bold icon
loader and the corrected DFOI-300 scenarios. Font data and rendering during scoped tests came from the fixture asset
responses before Google Fonts' device-cache fallback; runtime fetching was off.
No build-local Source Serif font input was copied into the disposable worktree.

Status comparison found no generated changes outside ignored output: the
validation source files matched the copied fix, tracked docs PNGs were untouched,
and only the disclosed dependency-lock churn occurred during installation.
After restoring its lock, validation has only the expected uncommitted fix.
Main checkout retains exactly its original unrelated environment/lock edits plus
the implementation. Backend/frontend were not modified by testing.

## DFOI-300 outdated render scenarios corrected

The first implementation run exposed a stale Retry-button expectation, previously
hidden by the missing-font skip. With Huy’s subsequent authorization to fix it,
only `test/dfoi_300_test.dart` changed in this follow-up:

- Its fake repository can explicitly fail slot loading. The error render now
  creates a real connection-failure state before looking for Retry.
- The test clears that failure, taps Retry, asserts the error is gone and slot
  choices are restored, and captures the recovered form.
- The fake includes the current consultation fee (60,000 VND).
- The retired subscription-expiry warning scenario is replaced with the current
  required-topic validation after selecting a slot. It asserts the visible error,
  no subscription-eligibility reads, and no legacy booking-create calls.
- S51/S55/S35 rendering and all existing layout-exception assertions remain active;
  the previously unreached rating/history/validation screenshots now execute.

The explicitly selected render passes. Both final full suites pass all 995
executed tests; only the two existing opt-in live tests remain skipped. No
production `lib/`, platform, application-asset, backend, or frontend code changed.
No payment, API, database or live-service operation was executed. Earlier failing
logs are retained as historical debugging evidence, superseded by the fixed runs.

The local implementation and automated checks are ready for review. Exact
committed-lock verification with a compatible Flutter SDK remains pending as
recorded above. This report does not claim deployment or a Jira status change.

## Visual inspection

Opened generated PNGs for normal-size hub, enlarged request-sheet keyboard,
pending cancel dialog, chat keyboard/long URL, unread 99+ badge, pharmacist
profile, booking skeleton and connection-error states. The inspected text and
controls fit their intended scrollable layouts without new overflow; badge
dimensions remain asserted. After loading Phosphor Bold, the chat exit icon
renders correctly. No production layout change was needed. These are widget
renders, not native-device acceptance. After correcting DFOI-300, also opened
its actual connection-error, required-topic validation, and scrolled rating PNGs;
controls and messages render without overflow. Existing scroll behavior and text
wrapping were preserved.

Local raw logs/status snapshots are retained outside Git at
`C:/Users/LEGION/Downloads/DrFamilyOi-DFOI-327-Handoff/`:
`scoped-main-fixed.log`, `full-main-fixed.log`, `scoped-clean-fixed.log`,
`full-clean-fixed.log`, `dfoi-300-fixed.log`, `analysis-fixed.log`,
`main-pub-get.log`, `clean-locked-pub-get.log`, `clean-pub-get.log`, and
`*-status-after-tests.txt`. Earlier failed development attempts are not current
acceptance results; the named fixed runs supersede them.
