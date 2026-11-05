-- Huy-manual. Read-only checks; no backfill or fixtures.
begin read only;
select u.id, u.rating_avg cached_average, u.rating_count cached_count,
       coalesce(r.average,0) canonical_average, coalesce(r.n,0) canonical_count
from public.users u left join (
  select pharmacist_id,round(avg(rating)::numeric,2) average,count(*) n
  from public.consultation_sessions where rating between 1 and 5 group by pharmacist_id
) r on r.pharmacist_id=u.id
where u.role='PHARMACIST' and
  -- users.rating_avg is numeric(2,1); compare its storage precision to avoid false positives.
  (coalesce(u.rating_avg,0) is distinct from round(coalesce(r.average,0),1)
   or coalesce(u.rating_count,0) is distinct from coalesce(r.n,0));
-- Expected zero discrepancies; investigate, do not automatically backfill.
select n.nspname,p.proname,p.prosecdef,p.proconfig,p.proacl
from pg_proc p join pg_namespace n on n.oid=p.pronamespace
where n.nspname='public' and p.proname in
 ('pharmacist_reviews','pharmacist_reviews_filtered','pharmacist_review_history');
-- Exactly one signature per name; no PUBLIC/anon/authenticated execution.
select count(*) invalid_ratings from public.consultation_sessions
where rating is not null and rating not between 1 and 5;
commit;

-- After substituting dedicated synthetic fixture UUIDs, run manually as privileged SQL:
-- begin read only;
-- select public.pharmacist_reviews_filtered('<synthetic-pharmacist>',20,0,1,2);
-- select public.pharmacist_reviews_filtered('<synthetic-pharmacist>',20,20,1,2);
-- select public.pharmacist_reviews('<synthetic-pharmacist>',20,0);
-- select public.pharmacist_review_history('<synthetic-pharmacist>','<older-rated-session>',0);
-- commit;
-- Compare all summaries; assert filteredCount, hasMore, disjoint session ids and deterministic timestamps.
-- Repeat each exact-star filter and ≤2. Use >20 matching rows to actually exercise page 2.
-- Wrong role/owner/unrated/active session must fail. Repeat chat nextAfter to exhaustion.
-- Through authenticated HTTP, assert 401 without JWT and 403 for a different actor.
