-- 003_health_profile_one_per_user.sql — one health record per user.
--
-- The edit screen saves with upsert(onConflict: 'user_id'). Without a unique
-- index on that column there is nothing to conflict on, so every save would
-- insert another row and the profile would quietly grow duplicates.
--
-- health_profiles was empty when this ran, so it validates instantly. If rows
-- ever exist first, dedupe before running or the index creation fails.
create unique index if not exists health_profiles_user_id_key
  on public.health_profiles (user_id);
