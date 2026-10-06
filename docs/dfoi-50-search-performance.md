# DFOI-50 search performance research and implementation

Date: 6 October 2026. Active repository: `C:\Users\LEGION\Downloads\drfamilyoi-mobile`,
branch `feature/dfoi-50-drug-dictionary-search`.

## Findings and sources

Read-only hosted measurements reproduced the complaint. Warm requests for
Panadol, Paracetamol, `pa` and `amox` took approximately 2.7–3.1 seconds;
an exact registration took 1.7 seconds. The first measured Panadol request was
5.75 seconds. These include HTTP/network time and were made using the server
role; they are not signed-in phone measurements or SQL-only timings. Search
payloads were approximately 28–42 KB for 20 products. Raw samples are in
`dfoi-50-search-baseline.json`.

The old function repeatedly normalizes the catalogue and filters using
`strpos(...)` and `similarity(...) >= threshold`, instead of index-supported
operators. It also performs expensive ingredient-monograph matching for each
returned product, although the search list only displays product metadata.
The registration predicate wraps its field in `coalesce`, unlike the existing
index expression. The UI adds a fixed 400 ms debounce, and repeated searches
have no page cache.

The selected approach follows these primary sources:

- [PostgreSQL pg_trgm](https://www.postgresql.org/docs/current/pgtrgm.html):
  GIN/GiST support similarity operators and LIKE/ILIKE predicates. Substring
  patterns without extractable trigrams can fall back to full index scans.
  Hence indexed prefixes for two letters, and substring/typo search from three.
- [PostgreSQL expression indexes](https://www.postgresql.org/docs/current/indexes-expressional.html):
  index the normalized expressions used in filtering. Matching expressions
  avoids recalculating every product just to locate candidates.
- [PostgreSQL operator classes](https://www.postgresql.org/docs/current/indexes-opclass.html):
  `text_pattern_ops` supports prefix pattern matching in non-C locales.
- [PostgreSQL PL/pgSQL planning](https://www.postgresql.org/docs/current/plpgsql-implementation.html):
  dynamic EXECUTE replans statements. Bound user parameters allow a custom
  plan with the actual prefix rather than a generic plan lacking prefix bounds.
- [Supabase query optimization](https://supabase.com/docs/guides/database/query-optimization):
  measure execution plans and index selection. Hosted `EXPLAIN (ANALYZE, BUFFERS)`
  checks are included for the manual rollout.
- [PGlite extensions](https://pglite.dev/extensions/): local PostgreSQL with
  pg_trgm/unaccent lets us execute the migration and validate index plans without
  changing hosted Supabase.

PostgreSQL indexing is sufficient to test first at 55,005 products. An external
search service would add catalogue synchronization and another dependency.
Full-text token search alone would change substring/typo behavior. Neither is
needed for this first measured fix.

## Implemented changes

- New manual migration **048** retains the existing RPC name, arguments,
  pagination, return columns and authenticated permissions.
- Index-supported candidate selection, matching normalized registration index
  expressions, and two partial B-tree prefix indexes.
- One candidate UUID per product even when name, ingredient and registration
  all match. Ranking/tie-breaking and exact total counts are retained.
- Three-or-more-character queries retain name/ingredient substring and typo
  behavior. Two characters intentionally suggest product/ingredient **prefixes**
  instead of running broad substring/fuzzy scans. Type a third character for
  broader matching. Wildcard characters are treated literally.
- Search returns metadata and empty clinical fields using the existing return
  shape. Clinical content is fetched only through the unchanged ID-based
  `get_drug_dictionary_entry` when a product opens. Do not treat search rows as
  full detail records. Product-first/monograph fallback is unchanged on details.
- Debounce reduced from 400 to **300 ms**. Keyboard Search bypasses the timer.
- Repository caches at most **30 pages for 60 seconds**, with LRU eviction and
  one shared request per identical in-flight page. Cache keys include query,
  page size and offset. Failures are not cached. Cache is local to a repository
  instance, stores product metadata in memory only, and never caches details.

No DAV rows, clinical text, import matching rules, `find_drugs`, or backend/AI
behavior changed. No migration was executed on hosted Supabase.

## Local measurements and verification

Executed original and optimized functions in an isolated in-memory PostgreSQL
engine (PGlite 0.5.8) against read-only copies of **55,005 DAV products** and
**1,194 monographs**. This is the same data for both implementations, without
HTTP/device/network overhead. It is not a hosted Supabase SLA or an absolute
prediction of phone performance.

| Query | Original local query | Optimized local query, 3 runs |
|---|---:|---:|
| Panadol | 1,273 ms | 45 / 40 / 40 ms |
| Paracetamol | 1,230 ms | 76 / 72 / 73 ms |
| pa | 1,202 ms | 33 / 31 / 31 ms |
| amox | 1,300 ms | 40 / 41 / 40 ms |
| Exact registration | 834 ms | 3 / 2 / 2 ms |
| panadl (typo) | 1,208 ms | 15 / 15 / 15 ms |

For the sampled queries with at least three characters, the first-page UUIDs,
ranking and total counts matched the old function exactly. Two-letter behavior
was intentionally changed as described above. PostgreSQL plans confirmed the
prefix and trigram indexes were selected. Raw results/plans:
`dfoi-50-search-local-benchmark.json`.

SQL checks passed for repeat application, ranking, counts, pagination without
duplicates, accents, literal wildcard input, active/withdrawn/expired flags,
authenticated execution, revoked anonymous execution and retained detail
monographs. The reusable local harness is
`scripts/drugs/test_dictionary_search.mjs`; it never connects to hosted data.

33 Flutter tests passed across dictionary and dashboard tests, including cache
keys/expiry/eviction, concurrent request deduplication, uncached failures and
immediate keyboard submission. Scoped analysis found no issues.

## Manual rollout and remaining proof

Latest read-only hosted check on 6 October 2026: the detail RPC responded with
HTTP 200 and staging contained zero rows. The 047 prerequisite is now in place;
apply only 048 for this performance rollout. No hosted migration was run by Codex.

1. Ensure **047** has been applied so the detail RPC exists.
2. In Supabase SQL Editor, paste and run the entire
   `migrations/048_drug_dictionary_search_performance.sql`.
   No CSV reimport is needed. Historical 046/047 files remain intact.
3. Run the read-only timing/plan queries at the bottom of 048.
4. Restart/rebuild the app from the main folder. Repeat the same searches on a
   signed-in phone and measure cold versus repeat visits, 2-letter input,
   pagination and opening a product. Measure network/region latency as well as
   database time before considering further infrastructure changes.

If future detail enrichment reruns **047**, reapply **048 afterward**, since
047 contains the earlier search definition. The preparation instructions and
paused completion follow-up have been updated with that order.

Provisional target: SQL under 100 ms for common warm queries and perceived
first results within roughly 500 ms on a good connection. These are targets;
hosted/device results remain unverified until the manual migration is applied.
"Google fast" cannot be promised from local SQL measurements alone.

## 048 permission correction — 6 October 2026

The user reported SQLSTATE 42501 while creating the function with
`SET pg_trgm.similarity_threshold`. Removed that function setting from 048.
The function loads the extension via a read-only similarity call, reads the
ambient threshold without changing it, and applies explicit dictionary cutoffs.
The default 0.3 uses indexed candidate lookup; an unusually stricter threshold
uses a correctness-preserving similarity fallback. A lower threshold is filtered
to the same dictionary cutoffs. No permission escalation or global setting change.
PostgreSQL has documented the same error when extension settings are not loaded:
[upstream report](https://www.postgresql.org/message-id/153121314370.1402.3836688647018870326@wrigleys.postgresql.org).
That is a possible cause here, not a verified diagnosis of the hosted session.

Local validation now applies 048 twice as a non-superuser migration owner and
checks matching parity at ambient thresholds 0.1 and 0.8. All SQL checks passed
against 55,005 DAV records; the latest raw benchmark JSON was refreshed (earlier
measurements in this document are historical). Default-threshold Panadol was
48–56 ms, exact registration 2 ms in this run. No hosted SQL was executed.
Replace the SQL Editor text with the corrected entire 048 and run it again;
no CSV import or 046/047 rerun is required for this fix.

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
