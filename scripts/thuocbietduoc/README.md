# ThuocBietDuoc public medicine scraper

These scripts read only publicly accessible pages from
`https://thuocbietduoc.com.vn/`. They do not bypass authentication, CAPTCHAs,
rate limits, or other access controls. On 6 October 2026, the site's
`robots.txt` returned `User-agent: *` with an empty `Disallow` rule.

## Requirements

- Python 3.11 or newer
- Install dependencies:

```powershell
python -m pip install -r requirements.txt
```

## 1. Scrape the medicine list

Test the first three pages:

```powershell
python scrape_list.py --max-pages 3 --checkpoint-every 1
```

Scrape the full detected list:

```powershell
python scrape_list.py
```

Output: `thuocbietduoc_medicines.csv` using UTF-8-SIG. The script detects the
medicine count, page size, and page count from the live HTML. It deduplicates by
canonical detail URL and saves a checkpoint every 25 completed pages.

Resume uses `thuocbietduoc_list_state.json`. Completed pages are skipped. The
CSV and state are written atomically; if interruption happens between those two
writes, rerunning a page is safe because detail URLs are deduplicated.

## 2. Scrape medicine details

Test three medicines:

```powershell
python scrape_details.py --max-items 3 --checkpoint-every 1
```

Scrape all URLs already present in the list CSV:

```powershell
python scrape_details.py
```

Output: `thuocbietduoc_medicine_details.csv` using UTF-8-SIG. Resume state is in
`thuocbietduoc_details_state.json`; completed URLs are skipped. Missing sections
are saved as empty values, never converted to claims such as "no interactions".
Individual broken pages are recorded in the state and retried on the next run.
The run stops after 10 unresolved URLs by default so a broad site failure cannot
hammer the server indefinitely.

Both scripts wait approximately 0.5–1 second between requests, use one request
at a time, honor HTTP errors, and retry temporary failures with exponential
backoff. Stop with Ctrl+C at any time; the current checkpoint is saved first.

## 3. Prepare data for Supabase (manual database step)

After the detail scraper finishes, create a deduplicated staging CSV:

```powershell
python prepare_supabase_import.py
```

This creates `thuocbietduoc_supabase_import.csv`. Exact duplicate source URLs are
combined by filling missing fields. Different medicines are never combined just
because they share a registration number. The SQL merge automatically imports
only one-to-one registration matches and skips source or DAV registrations that
are duplicated, leaving them for manual review.

Codex does **not** run the SQL migration. Apply it manually:

1. Run `migrations/053_drug_dictionary.sql` once in Supabase SQL Editor.
2. Import `thuocbietduoc_supabase_import.csv` into `thuocbietduoc_import` using
   Supabase Table Editor.
3. Run `migrations/053_drug_dictionary.sql` again. The second run safely merges
   the staged rows, clears staging, infers routes, and refreshes the search RPC.
4. Apply `migrations/054_drug_dictionary_search_performance.sql` after 053 to
   retain the optimized search. Any later enrichment run of 053 must also be
   followed by 054, because 053 reinstalls the original search function.
5. Apply `migrations/055_drug_dictionary_packaging.sql` after 054 to expose DAV
   packaging on search cards and details. Repeat 055 after future 053 reruns.
6. Apply `migrations/056_drug_dictionary_hide_inactive_registrations.sql` after
   055 to hide withdrawn/expired registrations before counting/pagination.
   Repeat 054 -> 055 -> 056 after any future 053 enrichment rerun.

The merge matches records by normalized registration number only when both sides
contain exactly one product for that number. It fills blank DAV and detail values
only and does not overwrite existing non-empty content. The route query only
infers unambiguous routes and leaves uncertain forms blank.

## Import safety

Match existing DAV records only by one-to-one normalized registration number.
Skip duplicate or ambiguous keys; never automatically insert scraped-only products.
For clinical
sections, fill currently empty database fields by default; do not silently
overwrite existing non-empty monograph content. Keep `medicine_url` as the data
source for every imported row.

The app must display this for an absent clinical section:

> Chưa có dữ liệu cho mục này. Vui lòng xem tờ hướng dẫn sử dụng hoặc hỏi bác
> sĩ/dược sĩ.

Never render a blank field as “không có chống chỉ định” or “không có tương tác”.

`finish_detail_import.py` adds a completion gate before preparation. It rejects
partial crawls, substituted/duplicate URLs, unnamed medicines, and unresolved
failures. It only prepares a local CSV; it never writes to Supabase. See
`docs/dfoi-50-drug-dictionary.md` for absolute-path commands and manual SQL QA.
