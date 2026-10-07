# DFOI-50 drug dictionary — implementation and manual rollout

Date: 6 October 2026 (Asia/Bangkok).

## Checkout and integration

- Working folder: `C:\Users\LEGION\Downloads\drfamilyoi-mobile`.
- Branch: `feature/dfoi-50-drug-dictionary-search`, based on latest mobile `dev`,
  `2e26825`. This clone names the mobile remote `origin`, rather than `mobile`.
- Backend `dev` was fetched and fast-forward checked at `2f30633`; no backend
  implementation changes are required.
- The original dirty DFOI-39 checkout, environment files and unrelated lockfile
  modification remain intact. Dependency resolution's lockfile changes in this
  worktree were discarded; no dependency was added to the Flutter application.
- S36/S37 use real search and ID-based detail loading. P35/P23 share the same
  screen, controller and direct Supabase repository. User screens live under
  `lib/screens/drug_dictionary`; pharmacist entry screens under
  `lib/pharmacist/screens/drug_lookup.dart`. Existing exports preserve imports.
- Search RPC: `search_drug_dictionary(p_query, p_limit, p_offset)`. At least two
  characters, 300 ms debounce, 20-row pages, lazy scrolling and a load-more
  button. Raw row offsets advance independently of ID deduplication. Outdated
  requests cannot replace newer results.
- Detail RPC: `get_drug_dictionary_entry(p_id uuid)`, added to migration **047**.
  It selects by DAV UUID and returns ingredient-monograph fallback. After 048,
  search returns metadata only; opening details fetches clinical content fresh.
  Neither RPC changes `find_drugs` or calls AI/backend services.
- Product text wins per section. Generic text is labeled with its ingredient
  and monograph provenance. Missing clinical sections show exactly:
  `Chưa có dữ liệu cho mục này. Vui lòng xem tờ hướng dẫn sử dụng hoặc hỏi bác sĩ/dược sĩ.`
  Unknown product metadata/routes show `Chưa xác định`. No blank section is
  interpreted as absence of contraindications or interactions.

## Manual Supabase rollout — required, not executed by Codex

Prerequisites: existing migrations 025/026/041 and their authenticated read
permissions/functions (`f_unaccent`, `ingredient_parts`, `match_monographs`).

1. Open Supabase SQL Editor. Paste and run the **entire** file
   `C:\Users\LEGION\Downloads\drfamilyoi-mobile\migrations\047_drug_dictionary.sql`.
2. In Table Editor, select **public.thuocbietduoc_import**, then **Import data
   from CSV**. Select
   `C:\Users\LEGION\Downloads\thuocbietduoc_supabase_import.csv`.
3. Run the **entire same migration 047 file again**. It safely merges matching
   records and clears staging. Keep migration number 047.
4. Uncomment and run the read-only queries at the bottom of that file. Also run
   the queries below. The app RPCs require an authenticated user; the SQL Editor
   can verify SQL/data but does not prove authenticated RLS behavior.
5. Run the entire `migrations/048_drug_dictionary_search_performance.sql` in
   SQL Editor, then its read-only timing queries. Reapply 048 after every future
   rerun of 047, which restores the earlier search definition.

DAV remains authoritative. Only one source registration to one DAV registration
can merge. Source/DAV duplicates, blank registrations and unmatched scraped
products are skipped. No new commercial product or monograph is inserted.
Only blank fields are filled; populated values are preserved exactly, including
existing whitespace. Unknown administration routes remain unknown.

```sql
select count(*) as dav_products from public.commercial_drugs;
select count(*) as staging_should_be_zero from public.thuocbietduoc_import;
select * from public.search_drug_dictionary('Panadol', 20, 0);
select * from public.search_drug_dictionary('Paracetamol', 20, 0);
select * from public.search_drug_dictionary('Paracetamol', 20, 20);

-- Exact registration must be first (when multiple results are returned).
select result.*
from (select so_dang_ky from public.commercial_drugs
      where coalesce(is_active, true) and length(btrim(so_dang_ky)) >= 2
      order by id limit 1) sample
cross join lateral public.search_drug_dictionary(sample.so_dang_ky, 20, 0) result;

-- The two pages must have no repeated product ID: expect zero rows.
with pages as (
  select id from public.search_drug_dictionary('Paracetamol', 20, 0)
  union all
  select id from public.search_drug_dictionary('Paracetamol', 20, 20)
)
select id, count(*) from pages group by id having count(*) > 1;

select public.get_drug_dictionary_entry(id)
from public.commercial_drugs where coalesce(is_active, true) order by id limit 1;
```

After rollout, verify in an authenticated app: name/ingredient/registration
search; exact registration ranking; multiple pages; the selected UUID's detail;
offline error/retry; withdrawn/expired labels; missing clinical sections. Live
Supabase acceptance remains pending this manual rollout.

## Full detail crawl and safe resume

The crawl was started in the background with the existing 0.5–1 second delay,
retry/backoff, checkpoints every 25 records and resumable files. No limits or
access controls were bypassed. Logs and state live outside the Git repository:

- `C:\Users\LEGION\Downloads\thuocbietduoc_details_stdout.log`
- `C:\Users\LEGION\Downloads\thuocbietduoc_details_stderr.log`
- `C:\Users\LEGION\Downloads\thuocbietduoc_details_state.json`
- `C:\Users\LEGION\Downloads\thuocbietduoc_details_pid.txt`
- Completion logs: `thuocbietduoc_finish_stdout.log` / `thuocbietduoc_finish_stderr.log`
  under the same Downloads folder.

Keep the computer awake. Do not start a second scraper while the existing one
is running. If it stops, inspect the failure; do not bypass a CAPTCHA,
authentication, anti-bot response or rate limit. Resume only after resolving
the cause:

```powershell
cd C:\Users\LEGION\Downloads\drfamilyoi-mobile\scripts\thuocbietduoc
& C:\Users\LEGION\Downloads\thuocbietduoc-detail-venv\Scripts\python.exe scrape_details.py `
  --input C:\Users\LEGION\Downloads\thuocbietduoc_medicines.csv `
  --output C:\Users\LEGION\Downloads\thuocbietduoc_medicine_details.csv `
  --state C:\Users\LEGION\Downloads\thuocbietduoc_details_state.json
```

An existing local completion watcher waits for the original scraper process to
exit, then runs the completion gate. It replaces the prepared import CSV only
after all 49,729 source URLs are saved with no unresolved failures. A partial
CSV must not be imported, since doing so could hide duplicate registrations
present elsewhere in the full source. If the watcher has already exited after
an incomplete run, run the gate after successful resume:

```powershell
& C:\Users\LEGION\Downloads\thuocbietduoc-detail-venv\Scripts\python.exe finish_detail_import.py `
  --source C:\Users\LEGION\Downloads\thuocbietduoc_medicines.csv `
  --input C:\Users\LEGION\Downloads\thuocbietduoc_medicine_details.csv `
  --state C:\Users\LEGION\Downloads\thuocbietduoc_details_state.json `
  --output C:\Users\LEGION\Downloads\thuocbietduoc_supabase_import.csv
```

The gate calls the existing `prepare_supabase_import.py` on success. Then repeat
manual steps **2, 3, 4 and 5** above. The chat completion follow-up is currently
paused; explicitly resume it before relying on future notifications. No
database write is automated.

## Verification

- 44 distinct tests passed across dictionary repository/controller/widget tests and
  existing pharmacist routes/screens, user routes and medication-check tests.
- Scoped Flutter analysis of all changed Dart files/tests: **no issues**.
- Full analysis: **27 existing issues**, reproduced on clean `origin/dev`.
- Broader AI regression test: the same **two existing voice-widget failures**
  reproduce on clean `origin/dev`; dictionary work does not modify AI files.
- Three Python tests passed for the full-crawl completion gate.
- PostgreSQL syntax parsed locally: 21 statements and both SQL function bodies;
  this was syntax validation only, with no SQL execution.
- No hosted SQL was executed. Crawl completion, manual migration/import and
  authenticated live-data acceptance are still pending.


## Latest hosted rollout check — 6 October 2026

Read-only server checks: DAV 55,005; staging 49,729; monographs 1,194;
product-specific details 0; known routes 45,391; known forms 48,758.
Panadol search returned 37 total; Paracetamol 2,554. Two 20-row pages had no
repeated UUID and sampled exact registration ranked first. These server-role
checks do not establish authenticated client RLS/device behavior.

The detail RPC is still unavailable and staging remains populated. Replace the
SQL Editor query with the current entire worktree migration 047 and run it
after import. No SQL/mutation was executed by Codex. Zero product details is
expected for the list-only CSV; clinical product sections await the full crawl.

The crawl has stopped: checkpoint 3,425/49,729 URLs, zero recorded failures;
stdout reached 3,446 and stderr is empty. No crawler/watcher process remains.
The termination cause is unknown. Use the resume command above; no automatic
restart was performed. The completion follow-up is currently PAUSED; do not
rely on it for future notifications until explicitly resumed.


## Migration numbering correction — 6 October 2026

At the user's explicit request, the updated migration was renamed from 046 to
047_drug_dictionary.sql. Earlier 046 has already been applied; run the entire
047 after the existing CSV import. No repeat CSV import is needed while the
49,729 staging rows remain present. The original dirty checkout's 046 asset is
untouched. No SQL logic changed and no database writes were performed.


The user-pasted original 046 is preserved verbatim in
`migrations/046_drug_dictionary.sql` alongside the updated 047 for historical
tracking. The current rollout continues to use 047; neither file was executed
by Codex.


UI cleanup: the dictionary header no longer displays UC-47. The medical
note is available through the header information button rather than inline
grey text. Scoped analysis and all six dictionary widget tests pass.


## Current single-folder checkout — 6 October 2026

Use only `C:\Users\LEGION\Downloads\drfamilyoi-mobile`, now on
`feature/dfoi-50-drug-dictionary-search`. The separate DFOI-50 worktree was deleted
after all 23 task files were copied and hash-verified. The branch was first
fast-forwarded to the existing DFOI-39 commit so dashboard work remains present.
The main folder's existing environment files, CLAUDE.md and unrelated lockfile
modification are unchanged. Task edits remain uncommitted. Earlier separate
worktree details describe history only.

Dictionary/dashboard tests in this folder: 29 passed. Scoped dictionary
analysis: no issues. Build from this folder with:

```powershell
flutter run --dart-define-from-file=env.json
```

## Current performance and rollout status — 6 October 2026

The latest read-only hosted check found an available detail RPC (HTTP 200) and
zero staging rows, consistent with completion of the 047 merge. Earlier rollout
checks above are historical. No CSV reimport is needed for performance work.
Migration 048 is prepared but has not been applied to hosted Supabase by Codex.

Search now uses a 300 ms debounce, immediate keyboard submission, bounded
30-page/60-second caching and duplicate in-flight request suppression. The new
SQL uses indexed candidates and excludes clinical enrichment from search cards.
Two-letter input uses prefixes; longer input retains substring/typo matching.
See `dfoi-50-search-performance.md` for research, measurements and manual steps.
33 dictionary/dashboard tests passed, scoped analysis is clean, and local SQL
checks passed against all 55,005 DAV products. Hosted/device speed remains to
be measured after the user applies 048. Historical 046/047 are unchanged.

## Connection error handling — 6 October 2026

Dictionary search, loading more results and opening details show separate friendly
Vietnamese messages for Internet/Wi-Fi/mobile-data failure, service failure and
interrupted/slow responses, each with a retry action. Existing results remain
visible if loading the next page fails, and retry uses the same page offset.
All RPCs have a 20-second deadline; failures are not cached and raw exceptions
are never displayed. Error text is announced as an accessibility live region.
These messages appear when a request fails; this is not an app-wide Wi-Fi status
monitor, and cached pages remain usable without making a network request.
Verification: 23 dictionary tests passed, including request timeout, mid-request
detail disconnection, pagination loss/recovery and service failure; scoped
Flutter analysis found no issues. No migration is needed for these UI changes.

## Packaging display — 6 October 2026

Search cards and details now display “Quy cách đóng gói” from the existing DAV
commercial_drugs.dong_goi field; blank/missing values show “Chưa xác định”.
New manual migration 049 adds a packaging search wrapper around the unchanged
indexed search, joining only the returned page by UUID, and extends the JSON
response of the same detail RPC. Existing search signatures remain compatible.
The app falls back to the original search only when the new RPC is missing
(PGRST202), so lookup remains available before the manual migration is applied.

After 048, manually run the entire migrations/049_drug_dictionary_packaging.sql
in Supabase SQL Editor, then rebuild the app. No CSV reimport needed. After
future detail-enrichment reruns of 047, apply 048 then 049 again. No migration
or data write has been executed on hosted Supabase by Codex.

Red labels are DAV registration-status flags, not request errors: withdrawn
registration and expired registration. They do not represent a particular
medicine package's expiry date, nor establish a withdrawal reason. Do not infer
product quality or current legal distribution status from these two flags alone.
Source distinguishing registration withdrawal from package shelf life:
https://dav.gov.vn/upload_images/files/01_QD_QLD%202024_signed.pdf.

## Hide withdrawn/expired registrations — 6 October 2026

The user explicitly chose hiding medicines marked withdrawn or expired from
results, rather than suppressing their warning text. New manual migration 050
filters true DAV withdrawn/expired flags before ranking, count and pagination.
NULL status flags are not interpreted as withdrawn/expired. No DAV record is
deleted or changed, and detail access/status warnings remain available.
The packaging wrapper automatically uses the filtered indexed search.

Manually run migrations/050_drug_dictionary_hide_inactive_registrations.sql after
048/049, then rebuild the app. The client also suppresses known flagged records
from an older RPC response until rollout, but correct filtered counts and full
page coverage require 050; do not rely on pre-rollout client filtering for counts.
After future enrichment reruns of 047, reapply 048 -> 049 -> 050. No hosted
migration was run by Codex. This follow-up remains local/unpushed.

## DFOI-50 branch scope cleanup — 6 October 2026

At the user's request, removed the DFOI-39 dashboard additions from this local
DFOI-50 checkout: six dashboard source files, dashboard test, migration 037 and
its SQL verification document. Restored Home-tab wiring, README and the committed
CLAUDE migration-037 row to current origin/dev. The user-added CLAUDE row and
unrelated pubspec.lock modification remain uncommitted; environment hashes are
unchanged. Earlier single-folder consolidation entries describe history only.

The Home tab now uses dev's S14 screen. Dictionary screens/repository, packaging,
visibility filters and migrations 046–050 remain intact. A normal cleanup commit
cancels dashboard changes in the merge diff; earlier dashboard commit history is
retained, and its original branch is untouched. This cleanup is local for the
user to push; no database changes, remote push or dev merge were performed.
29 dictionary/pharmacist tests passed; scoped analysis found no issues.
