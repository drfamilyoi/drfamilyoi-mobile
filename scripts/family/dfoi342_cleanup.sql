-- HUY-MANUAL ONLY. Review exact IDs below. Stop ALL writers, including jobs.
-- Atomic cleanup + 095. Back up first. No Auth/account/health/subscription deletion.
-- No-op rerun after successful installation; never performs deletion twice.
begin;
do $check$ begin
  if to_regclass('private.family_occupancy') is not null then
    raise exception 'ALREADY_INSTALLED: no cleanup replay; run verification only';
  end if;
end $check$;
-- Lock every public physical table to stabilize protected fingerprints and cascades.
do $lock$ declare t record; begin
  for t in select c.relname from pg_class c join pg_namespace n on n.oid=c.relnamespace
    where n.nspname='public' and c.relkind in ('r','p') order by c.relname loop
    execute format('lock table public.%I in access exclusive mode',t.relname);
  end loop;
end $lock$;
do $cleanup$
declare reviewed jsonb := '{"auth_fingerprint": "acc2498f5257561aba2554633397e67c", "cascade_catalog": [{"child": "family_relationships", "definition": "FOREIGN KEY (group_id) REFERENCES family_groups(id) ON DELETE CASCADE", "parent": "family_groups"}, {"child": "family_invites", "definition": "FOREIGN KEY (group_id) REFERENCES family_groups(id) ON DELETE CASCADE", "parent": "family_groups"}], "family_fingerprint": "3b398b90741923cc3e6792cef4716b65", "impacted_accounts": ["5fc215fa-93d2-4574-bbdd-f6cab4516384"], "keep_groups": ["9034cfb5-2ed3-43e6-bc4e-6f155e559ac1", "c0adc0eb-b093-4618-b779-63c29a72779f", "63ec33c9-7b68-4339-9310-fe770edc284b", "08a11bdd-a44d-44f6-a0db-61ec95bffe01", "10a47b2a-5cdc-46e8-8e07-6576ca7ee496", "052a6dab-91d8-49f2-b8dd-5f768fdcc791"], "keep_relationships": ["94024b29-4b36-46a4-8fed-5308e389b2b1", "57c284a4-47ed-4b69-b3c1-585e9eba37da", "9ee23fda-a5fa-4228-8257-25d9d0834595", "2d9988f4-b4ea-4d09-8d99-b2d03c1ada87"], "occupancy_conflicts": ["5fc215fa-93d2-4574-bbdd-f6cab4516384"], "orphans_or_mismatches": [], "protected_fingerprints": {"account_requests": "<row xmlns:xsi=\"http://www.w3.org/2001/XMLSchema-instance\">\n  <n>1</n>\n  <digest>c5c7274ac2c200c160e96bb53d82bb92</digest>\n</row>\n\n", "ai_chat_messages": "<row xmlns:xsi=\"http://www.w3.org/2001/XMLSchema-instance\">\n  <n>126</n>\n  <digest>378c2697e1eb0e8f46b89724835bbb4b</digest>\n</row>\n\n", "ai_chat_sessions": "<row xmlns:xsi=\"http://www.w3.org/2001/XMLSchema-instance\">\n  <n>20</n>\n  <digest>8609022f1e4d6d36c74e079428b89be7</digest>\n</row>\n\n", "ai_message_feedback": "<row xmlns:xsi=\"http://www.w3.org/2001/XMLSchema-instance\">\n  <n>8</n>\n  <digest>5348cc5aaf719809eff2ed485c0eef88</digest>\n</row>\n\n", "availability_periods": "<row xmlns:xsi=\"http://www.w3.org/2001/XMLSchema-instance\">\n  <n>8</n>\n  <digest>5dda9802b97c61ca8e1219e515aa50b8</digest>\n</row>\n\n", "broadcast_deliveries": "<row xmlns:xsi=\"http://www.w3.org/2001/XMLSchema-instance\">\n  <n>141</n>\n  <digest>55fb0a4094940f8f9e9effe7343037cd</digest>\n</row>\n\n", "broadcasts": "<row xmlns:xsi=\"http://www.w3.org/2001/XMLSchema-instance\">\n  <n>4</n>\n  <digest>fa8304a6f4ad498eb3ad44e804e678c9</digest>\n</row>\n\n", "call_records": "<row xmlns:xsi=\"http://www.w3.org/2001/XMLSchema-instance\">\n  <n>119</n>\n  <digest>a5134b3e0c69ecd734ca9a8104cfa4e2</digest>\n</row>\n\n", "chat_messages": "<row xmlns:xsi=\"http://www.w3.org/2001/XMLSchema-instance\">\n  <n>18</n>\n  <digest>f38b91a0c962b6431d09f1082898bac9</digest>\n</row>\n\n", "clinical_monographs": "<row xmlns:xsi=\"http://www.w3.org/2001/XMLSchema-instance\">\n  <n>1194</n>\n  <digest>56e99e45a7052844effee02f30de8756</digest>\n</row>\n\n", "commercial_drug_details": "<row xmlns:xsi=\"http://www.w3.org/2001/XMLSchema-instance\">\n  <n>0</n>\n  <digest>d41d8cd98f00b204e9800998ecf8427e</digest>\n</row>\n\n", "commercial_drugs": "<row xmlns:xsi=\"http://www.w3.org/2001/XMLSchema-instance\">\n  <n>55005</n>\n  <digest>a599013e37ff25e2eb5f3378973c4803</digest>\n</row>\n\n", "consultation_attachments": "<row xmlns:xsi=\"http://www.w3.org/2001/XMLSchema-instance\">\n  <n>15</n>\n  <digest>447e8f861e78143c76ccbc09a3609061</digest>\n</row>\n\n", "consultation_bookings": "<row xmlns:xsi=\"http://www.w3.org/2001/XMLSchema-instance\">\n  <n>4</n>\n  <digest>9e8a0743f09c8f849a6039f29d343ab5</digest>\n</row>\n\n", "consultation_invoices": "<row xmlns:xsi=\"http://www.w3.org/2001/XMLSchema-instance\">\n  <n>5</n>\n  <digest>0b9929504e7632e5239246e6fbc0b623</digest>\n</row>\n\n", "consultation_notes": "<row xmlns:xsi=\"http://www.w3.org/2001/XMLSchema-instance\">\n  <n>0</n>\n  <digest>d41d8cd98f00b204e9800998ecf8427e</digest>\n</row>\n\n", "consultation_sessions": "<row xmlns:xsi=\"http://www.w3.org/2001/XMLSchema-instance\">\n  <n>28</n>\n  <digest>218c9f782d99f8f239cf74b2278046eb</digest>\n</row>\n\n", "consultation_slot_holds": "<row xmlns:xsi=\"http://www.w3.org/2001/XMLSchema-instance\">\n  <n>1</n>\n  <digest>60c66e0e094b177fd990d6470ec04141</digest>\n</row>\n\n", "daily_tips": "<row xmlns:xsi=\"http://www.w3.org/2001/XMLSchema-instance\">\n  <n>36</n>\n  <digest>8c26e208805917698a6f14c03ebfd893</digest>\n</row>\n\n", "drug_interactions": "<row xmlns:xsi=\"http://www.w3.org/2001/XMLSchema-instance\">\n  <n>63</n>\n  <digest>c3f7fadcdc8de1403a132aed72c5665e</digest>\n</row>\n\n", "emr_access_logs": "<row xmlns:xsi=\"http://www.w3.org/2001/XMLSchema-instance\">\n  <n>14</n>\n  <digest>41f2603f257cd4455ab0229b66808db5</digest>\n</row>\n\n", "food_tags": "<row xmlns:xsi=\"http://www.w3.org/2001/XMLSchema-instance\">\n  <n>16</n>\n  <digest>1542580d7d11f4ac3d480e53b07bf236</digest>\n</row>\n\n", "foods": "<row xmlns:xsi=\"http://www.w3.org/2001/XMLSchema-instance\">\n  <n>859</n>\n  <digest>23bc554e263f84b01775946190fab681</digest>\n</row>\n\n", "health_profiles": "<row xmlns:xsi=\"http://www.w3.org/2001/XMLSchema-instance\">\n  <n>13</n>\n  <digest>377b7a5b5b50cbbd69ed6d779a4ac4f1</digest>\n</row>\n\n", "medication_logs": "<row xmlns:xsi=\"http://www.w3.org/2001/XMLSchema-instance\">\n  <n>1330</n>\n  <digest>df1ed68ca9ab5d84d08d04d142ba035f</digest>\n</row>\n\n", "medication_plans": "<row xmlns:xsi=\"http://www.w3.org/2001/XMLSchema-instance\">\n  <n>31</n>\n  <digest>4e64ed15e6af4f5db26318c355684712</digest>\n</row>\n\n", "medication_schedules": "<row xmlns:xsi=\"http://www.w3.org/2001/XMLSchema-instance\">\n  <n>66</n>\n  <digest>02064c1308612e7b5f269cb74545f208</digest>\n</row>\n\n", "medicine_knowledge_vectors": "<row xmlns:xsi=\"http://www.w3.org/2001/XMLSchema-instance\">\n  <n>0</n>\n  <digest>d41d8cd98f00b204e9800998ecf8427e</digest>\n</row>\n\n", "notification_preferences": "<row xmlns:xsi=\"http://www.w3.org/2001/XMLSchema-instance\">\n  <n>1</n>\n  <digest>4ca3543d6380b1fd15bfe8bcd384af47</digest>\n</row>\n\n", "notifications": "<row xmlns:xsi=\"http://www.w3.org/2001/XMLSchema-instance\">\n  <n>164</n>\n  <digest>d1af8adc47821eac49163f6c889c90db</digest>\n</row>\n\n", "payment_events": "<row xmlns:xsi=\"http://www.w3.org/2001/XMLSchema-instance\">\n  <n>17</n>\n  <digest>5cd693598896b0f2d2561f2a80d9eed9</digest>\n</row>\n\n", "payments": "<row xmlns:xsi=\"http://www.w3.org/2001/XMLSchema-instance\">\n  <n>38</n>\n  <digest>d4af26176278e127c7a2b1907465c0ca</digest>\n</row>\n\n", "payout_accounts": "<row xmlns:xsi=\"http://www.w3.org/2001/XMLSchema-instance\">\n  <n>20</n>\n  <digest>f41d440b02b0a9b90e254c0c48a8ab83</digest>\n</row>\n\n", "pharmacist_applications": "<row xmlns:xsi=\"http://www.w3.org/2001/XMLSchema-instance\">\n  <n>10</n>\n  <digest>bcbc7614ebd71f483a386704598b47da</digest>\n</row>\n\n", "pharmacist_credentials": "<row xmlns:xsi=\"http://www.w3.org/2001/XMLSchema-instance\">\n  <n>12</n>\n  <digest>a4ec7c81f29d0c224fe2730cf9325351</digest>\n</row>\n\n", "pharmacist_earnings": "<row xmlns:xsi=\"http://www.w3.org/2001/XMLSchema-instance\">\n  <n>5</n>\n  <digest>f1b37118d5703c452334903279579c0a</digest>\n</row>\n\n", "pharmacist_fee_change_requests": "<row xmlns:xsi=\"http://www.w3.org/2001/XMLSchema-instance\">\n  <n>2</n>\n  <digest>ef17767648b9c1549e2cef631fcb7998</digest>\n</row>\n\n", "pharmacist_payouts": "<row xmlns:xsi=\"http://www.w3.org/2001/XMLSchema-instance\">\n  <n>1</n>\n  <digest>afca553d73bddada47c886655de64b99</digest>\n</row>\n\n", "pharmacist_profiles": "<row xmlns:xsi=\"http://www.w3.org/2001/XMLSchema-instance\">\n  <n>11</n>\n  <digest>6d2401b81f82e2011ddeecf923d3370f</digest>\n</row>\n\n", "platform_settings": "<row xmlns:xsi=\"http://www.w3.org/2001/XMLSchema-instance\">\n  <n>1</n>\n  <digest>097a31f53685de529aa0e87f10505e70</digest>\n</row>\n\n", "prescriptions": "<row xmlns:xsi=\"http://www.w3.org/2001/XMLSchema-instance\">\n  <n>0</n>\n  <digest>d41d8cd98f00b204e9800998ecf8427e</digest>\n</row>\n\n", "report_assessments": "<row xmlns:xsi=\"http://www.w3.org/2001/XMLSchema-instance\">\n  <n>0</n>\n  <digest>d41d8cd98f00b204e9800998ecf8427e</digest>\n</row>\n\n", "reports": "<row xmlns:xsi=\"http://www.w3.org/2001/XMLSchema-instance\">\n  <n>7</n>\n  <digest>c8c81d446d29439644bb1b31f83c487c</digest>\n</row>\n\n", "subscription_packages": "<row xmlns:xsi=\"http://www.w3.org/2001/XMLSchema-instance\">\n  <n>3</n>\n  <digest>26003432e958de792e48a7b1039bd7b7</digest>\n</row>\n\n", "subscriptions": "<row xmlns:xsi=\"http://www.w3.org/2001/XMLSchema-instance\">\n  <n>9</n>\n  <digest>470644698092b6545baccef604967903</digest>\n</row>\n\n", "temporary_health_reports": "<row xmlns:xsi=\"http://www.w3.org/2001/XMLSchema-instance\">\n  <n>0</n>\n  <digest>d41d8cd98f00b204e9800998ecf8427e</digest>\n</row>\n\n", "thuocbietduoc_import": "<row xmlns:xsi=\"http://www.w3.org/2001/XMLSchema-instance\">\n  <n>0</n>\n  <digest>d41d8cd98f00b204e9800998ecf8427e</digest>\n</row>\n\n", "user_devices": "<row xmlns:xsi=\"http://www.w3.org/2001/XMLSchema-instance\">\n  <n>2</n>\n  <digest>211445eb439341cb0351e6d0463ea5b1</digest>\n</row>\n\n", "users": "<row xmlns:xsi=\"http://www.w3.org/2001/XMLSchema-instance\">\n  <n>50</n>\n  <digest>a6d8ab50299b52d6bdb2a75a8d72632e</digest>\n</row>\n\n", "vital_readings": "<row xmlns:xsi=\"http://www.w3.org/2001/XMLSchema-instance\">\n  <n>16</n>\n  <digest>bb5bd2c84e31661f7bcd8d3233b65310</digest>\n</row>\n\n", "wallets": "<row xmlns:xsi=\"http://www.w3.org/2001/XMLSchema-instance\">\n  <n>6</n>\n  <digest>af5a959cc824aa0955588f9172f491aa</digest>\n</row>\n\n", "withdraw_requests": "<row xmlns:xsi=\"http://www.w3.org/2001/XMLSchema-instance\">\n  <n>0</n>\n  <digest>d41d8cd98f00b204e9800998ecf8427e</digest>\n</row>\n\n"}, "remove_groups": ["ac7130e3-e74f-4c25-87f1-5c2d71b42610"], "remove_invites": ["a25c580d-7f7c-46fb-9f23-75ea235ff879"], "remove_relationships": [], "residual_over_six": [], "trigger_catalog": ["CREATE TRIGGER family_relationships_group BEFORE INSERT ON public.family_relationships FOR EACH ROW EXECUTE FUNCTION private.family_group_fill()", "CREATE TRIGGER guard_family_relationship_update BEFORE UPDATE ON public.family_relationships FOR EACH ROW EXECUTE FUNCTION private.guard_family_relationship_update()", "CREATE TRIGGER family_invites_group BEFORE INSERT ON public.family_invites FOR EACH ROW EXECUTE FUNCTION private.family_group_fill()"], "version": 1}'::jsonb; current_preview jsonb; after_protected jsonb;
begin
  with recursive
events as (
  select row_number() over(order by g.created_at nulls last,g.id,e.kind,e.created_at nulls last,e.id) n,
    g.id group_id,g.host_id,e.id rel_id,e.user_id,e.caregiver_id,e.kind
  from public.family_groups g cross join lateral (
    select 0 kind,g.id id,g.host_id user_id,g.host_id caregiver_id,g.created_at
    union all select 1,r.id,r.patient_id,r.caregiver_id,r.created_at
      from public.family_relationships r where r.group_id=g.id
  ) e
), walk(n,assigned,groups,rels) as (
  select 0::bigint,array[]::uuid[],array[]::uuid[],array[]::uuid[]
  union all
  select e.n,
    case when k.keep then w.assigned||e.user_id else w.assigned end,
    case when k.keep and e.kind=0 then w.groups||e.group_id else w.groups end,
    case when k.keep and e.kind=1 then w.rels||e.rel_id else w.rels end
  from walk w join events e on e.n=w.n+1
  cross join lateral (select e.user_id is not null and not(e.user_id=any(w.assigned))
    and (e.kind=0 or (e.group_id=any(w.groups) and e.caregiver_id=e.host_id)) keep) k
), decision as (select * from walk order by n desc limit 1),
protected as (
  -- Every non-family public physical table, including unknown/new financial tables.
  select c.relname, query_to_xml(format(
    'select count(*) n, md5(coalesce(string_agg(to_jsonb(t)::text,chr(10) order by to_jsonb(t)::text),'''')) digest from public.%I t',c.relname),false,true,'')::text fingerprint
  from pg_class c join pg_namespace n on n.oid=c.relnamespace
  where n.nspname='public' and c.relkind in ('r','p')
    and c.relname not in ('family_groups','family_relationships','family_invites')
), snapshot as (
  select jsonb_build_object(
    'groups',(select coalesce(jsonb_agg(to_jsonb(g) order by id),'[]') from public.family_groups g),
    'relationships',(select coalesce(jsonb_agg(to_jsonb(r) order by id),'[]') from public.family_relationships r),
    'invites',(select coalesce(jsonb_agg(to_jsonb(i) order by id),'[]') from public.family_invites i),
    'fks',(select coalesce(jsonb_agg(jsonb_build_object('child',conrelid::regclass::text,'parent',confrelid::regclass::text,'definition',pg_get_constraintdef(oid)) order by conrelid,conname),'[]')
      from pg_constraint where contype='f' and confrelid in ('public.family_groups'::regclass,'public.family_relationships'::regclass,'public.family_invites'::regclass)),
    'triggers',(select coalesce(jsonb_agg(pg_get_triggerdef(oid) order by tgrelid,tgname),'[]') from pg_trigger
      where not tgisinternal and tgrelid in ('public.family_groups'::regclass,'public.family_relationships'::regclass,'public.family_invites'::regclass))
  ) data
)
select jsonb_build_object(
  'version',1,'family_fingerprint',md5(s.data::text),
  'auth_fingerprint',(select md5(coalesce(string_agg(to_jsonb(u)::text,chr(10) order by id),'')) from auth.users u),
  'protected_fingerprints',(select coalesce(jsonb_object_agg(relname,fingerprint),'{}') from protected),
  'keep_groups',to_jsonb(d.groups),'keep_relationships',to_jsonb(d.rels),
  'remove_groups',(select coalesce(jsonb_agg(id order by id),'[]') from public.family_groups where not(id=any(d.groups))),
  'remove_relationships',(select coalesce(jsonb_agg(id order by id),'[]') from public.family_relationships where not(id=any(d.rels))),
  'remove_invites',(select coalesce(jsonb_agg(i.id order by i.id),'[]') from public.family_invites i
    left join public.family_groups g on g.id=i.group_id
    where g.id is null or not(i.group_id=any(d.groups)) or i.caregiver_id<>g.host_id),
  'impacted_accounts',(select coalesce(jsonb_agg(user_id order by user_id),'[]') from (
    select host_id user_id from public.family_groups where not(id=any(d.groups)) union
    select patient_id from public.family_relationships where not(id=any(d.rels))) x),
  'residual_over_six',(select coalesce(jsonb_agg(jsonb_build_object('group_id',g.id,'people',1+(select count(*) from public.family_relationships r where r.group_id=g.id and r.id=any(d.rels)))),'[]')
    from public.family_groups g where g.id=any(d.groups) and 1+(select count(*) from public.family_relationships r where r.group_id=g.id and r.id=any(d.rels))>6),
  'cascade_catalog',s.data->'fks','trigger_catalog',s.data->'triggers',
  'orphans_or_mismatches',(select coalesce(jsonb_agg(r.id order by r.id),'[]') from public.family_relationships r left join public.family_groups g on g.id=r.group_id
    where g.id is null or r.caregiver_id<>g.host_id or r.patient_id=g.host_id),
  'occupancy_conflicts',(select coalesce(jsonb_agg(user_id order by user_id),'[]') from (
    select user_id from (select host_id user_id from public.family_groups union all select patient_id from public.family_relationships) x group by user_id having count(*)>1) y)
) into current_preview from decision d cross join snapshot s;
  if current_preview is distinct from reviewed then
    raise exception 'PREVIEW_CHANGED: rollback; regenerate and review';
  end if;
  if jsonb_array_length(current_preview->'residual_over_six')<>0 then raise exception 'OVER_SIX_STOP'; end if;
  delete from public.family_invites where id in (select value::uuid from jsonb_array_elements_text(reviewed->'remove_invites'));
  delete from public.family_relationships where id in (select value::uuid from jsonb_array_elements_text(reviewed->'remove_relationships'));
  delete from public.family_groups where id in (select value::uuid from jsonb_array_elements_text(reviewed->'remove_groups'));
  select jsonb_object_agg(c.relname,query_to_xml(format(
    'select count(*) n, md5(coalesce(string_agg(to_jsonb(t)::text,chr(10) order by to_jsonb(t)::text),'''')) digest from public.%I t',c.relname),false,true,'')::text)
    into after_protected from pg_class c join pg_namespace n on n.oid=c.relnamespace
    where n.nspname='public' and c.relkind in ('r','p') and c.relname not in ('family_groups','family_relationships','family_invites');
  if after_protected is distinct from reviewed->'protected_fingerprints' then raise exception 'PROTECTED_DATA_CHANGED'; end if;
  if (select md5(coalesce(string_agg(to_jsonb(u)::text,chr(10) order by id),'')) from auth.users u)
    is distinct from reviewed->>'auth_fingerprint' then raise exception 'AUTH_CHANGED'; end if;
end $cleanup$;

lock table public.family_groups, public.family_relationships, public.family_invites
  in access exclusive mode;

-- Fail closed: this migration never chooses which real membership to delete.
do $$ begin
  if exists (select user_id from (
    select host_id user_id from public.family_groups union all
    select patient_id from public.family_relationships) x group by 1 having count(*) > 1)
    or exists (select 1 from public.family_relationships r left join public.family_groups g
      on g.id=r.group_id where g.id is null or r.caregiver_id<>g.host_id or r.patient_id=g.host_id)
    or exists (select 1 from public.family_groups g where
      1+(select count(*) from public.family_relationships r where r.group_id=g.id)>6)
  then raise exception 'DFOI342_CLEANUP_REQUIRED'; end if;
end $$;

-- Minimal 373 compatibility; all existing/future plans have the approved six seats.
alter table public.subscription_packages add column if not exists max_group_members integer;
update public.subscription_packages set max_group_members=6, group_capacity=6;
alter table public.subscription_packages alter column max_group_members set default 6;
alter table public.subscription_packages alter column max_group_members set not null;
alter table public.subscription_packages drop constraint if exists dfoi342_capacity_six;
alter table public.subscription_packages add constraint dfoi342_capacity_six
  check (max_group_members=6 and group_capacity=6);

-- Internal occupancy index, not an alternative caregiver permission store.
create table if not exists private.family_occupancy (
  user_id uuid primary key references public.users(id) on delete cascade,
  group_id uuid not null references public.family_groups(id) on delete cascade,
  role text not null check (role in ('HOST','MEMBER')),
  relationship_id uuid unique references public.family_relationships(id) on delete cascade,
  check ((role='HOST') = (relationship_id is null))
);
create unique index if not exists family_one_host on private.family_occupancy(group_id) where role='HOST';
alter table private.family_occupancy enable row level security;
revoke all on private.family_occupancy from public, anon, authenticated, service_role;
insert into private.family_occupancy(user_id,group_id,role)
select host_id,id,'HOST' from public.family_groups on conflict do nothing;
insert into private.family_occupancy(user_id,group_id,role,relationship_id)
select patient_id,group_id,'MEMBER',id from public.family_relationships on conflict do nothing;
do $$ begin
  if exists (
    (select host_id,id,'HOST'::text,null::uuid from public.family_groups union all
      select patient_id,group_id,'MEMBER',id from public.family_relationships)
    except select user_id,group_id,role,relationship_id from private.family_occupancy
  ) or exists (
    select user_id,group_id,role,relationship_id from private.family_occupancy except
    (select host_id,id,'HOST'::text,null::uuid from public.family_groups union all
      select patient_id,group_id,'MEMBER',id from public.family_relationships)
  ) then raise exception 'OCCUPANCY_MISMATCH'; end if;
end $$;

-- All family writers acquire one transaction lock BEFORE any row locks. Deliberately
-- coarse for household-scale traffic; covers old clients and service-role DML too.
create or replace function private.family_write_lock() returns trigger
language plpgsql security definer set search_path='' as $$ begin
  if current_setting('transaction_isolation')<>'read committed' then
    raise exception 'FAMILY_REQUIRES_READ_COMMITTED';
  end if;
  perform pg_advisory_xact_lock(342,1);
  return null;
end $$;
do $$ declare t text; begin
  foreach t in array array['family_groups','family_relationships','family_invites'] loop
    execute format('drop trigger if exists a342_write_lock on public.%I',t);
    execute format('create trigger a342_write_lock before insert or update or delete on public.%I for each statement execute function private.family_write_lock()',t);
  end loop;
end $$;

create or replace function public.group_capacity(p_host uuid) returns integer
language sql stable security definer set search_path='' as $$
  select coalesce((select max_group_members from public.subscription_packages
    where code=public.active_package(p_host)),6);
$$;
create or replace function private.group_frozen(p_group uuid) returns boolean
language sql stable security definer set search_path='' as $$ select false $$;
create or replace function private.member_active(p_host uuid,p_member uuid) returns boolean
language sql stable security definer set search_path='' as $$
  select exists(select 1 from public.family_relationships r join public.family_groups g
    on g.id=r.group_id and g.host_id=r.caregiver_id
    where r.caregiver_id=p_host and r.patient_id=p_member);
$$;

create or replace function private.default_group(p_host uuid) returns uuid
language plpgsql security definer set search_path='' as $$
declare v uuid; begin
  perform pg_advisory_xact_lock(342,1);
  if exists(select 1 from private.family_occupancy where user_id=p_host and role<>'HOST')
    then raise exception 'ALREADY_IN_GROUP'; end if;
  select id into v from public.family_groups where host_id=p_host;
  if v is null then
    insert into public.family_groups(host_id,name) values(p_host,'Gia đình của tôi') returning id into v;
  end if;
  return v;
end $$;

create or replace function private.family_identity_guard() returns trigger
language plpgsql security definer set search_path='' as $$ begin
  if tg_table_name='family_groups' then
    if new.id is distinct from old.id or new.host_id is distinct from old.host_id
      or new.created_at is distinct from old.created_at then raise exception 'HOST_TRANSFER_FORBIDDEN'; end if;
  elsif tg_table_name='family_relationships' then
    if new.id is distinct from old.id or new.group_id is distinct from old.group_id
      or new.caregiver_id is distinct from old.caregiver_id or new.patient_id is distinct from old.patient_id
      or new.created_at is distinct from old.created_at then raise exception 'MEMBERSHIP_IDENTITY_IMMUTABLE'; end if;
  else
    if new.id is distinct from old.id or new.group_id is distinct from old.group_id
      or new.caregiver_id is distinct from old.caregiver_id or new.invitee_id is distinct from old.invitee_id
      or new.token is distinct from old.token or new.expires_at is distinct from old.expires_at
      or new.created_at is distinct from old.created_at
      or (old.status<>'pending' and new.status is distinct from old.status)
      then raise exception 'INVITE_IMMUTABLE'; end if;
  end if;
  return new;
end $$;
do $$ declare t text; begin
  foreach t in array array['family_groups','family_relationships','family_invites'] loop
    execute format('drop trigger if exists a342_identity on public.%I',t);
    execute format('create trigger a342_identity before update on public.%I for each row execute function private.family_identity_guard()',t);
  end loop;
end $$;

create or replace function private.family_occupancy_insert() returns trigger
language plpgsql security definer set search_path='' as $$
declare v_user uuid; begin
  if tg_table_name='family_groups' then v_user:=new.host_id;
  else
    v_user:=new.patient_id;
    if not exists(select 1 from public.family_groups where id=new.group_id and host_id=new.caregiver_id)
      then raise exception 'INVALID_GROUP'; end if;
  end if;
  if exists(select 1 from private.family_occupancy where user_id=v_user)
    then raise exception 'ALREADY_IN_GROUP'; end if;
  if tg_table_name='family_relationships' then
    if (select count(*) from private.family_occupancy where group_id=new.group_id)>=public.group_capacity(new.caregiver_id)
      then raise exception 'GROUP_FULL'; end if;
  end if;
  begin
    if tg_table_name='family_groups' then
      insert into private.family_occupancy(user_id,group_id,role) values(v_user,new.id,'HOST');
    else
      insert into private.family_occupancy(user_id,group_id,role,relationship_id)
        values(v_user,new.group_id,'MEMBER',new.id);
    end if;
  exception when unique_violation then raise exception 'ALREADY_IN_GROUP'; end;
  return new;
end $$;
drop trigger if exists z342_occupancy on public.family_groups;
create trigger z342_occupancy after insert on public.family_groups for each row execute function private.family_occupancy_insert();
drop trigger if exists z342_occupancy on public.family_relationships;
create trigger z342_occupancy after insert on public.family_relationships for each row execute function private.family_occupancy_insert();

-- Existing fill trigger runs first, validating host/group for legacy null group IDs.
create or replace function private.family_invite_capacity() returns trigger
language plpgsql security definer set search_path='' as $$ begin
  if not exists(select 1 from public.family_groups where id=new.group_id and host_id=new.caregiver_id)
    then raise exception 'INVALID_GROUP'; end if;
  if (select count(*) from private.family_occupancy where group_id=new.group_id)>=public.group_capacity(new.caregiver_id)
    then raise exception 'GROUP_FULL'; end if;
  if new.expires_at<=clock_timestamp() then raise exception 'INVITE_INVALID'; end if;
  return new;
end $$;
drop trigger if exists z342_invite_capacity on public.family_invites;
create trigger z342_invite_capacity before insert on public.family_invites for each row execute function private.family_invite_capacity();

create or replace function public.create_family_group(p_name text) returns uuid
language plpgsql security definer set search_path='' as $$
declare v uuid; begin
  if auth.uid() is null then raise exception using errcode='42501',message='AUTH_REQUIRED'; end if;
  perform pg_advisory_xact_lock(342,1);
  if exists(select 1 from private.family_occupancy where user_id=auth.uid()) then raise exception 'ALREADY_IN_GROUP'; end if;
  if nullif(btrim(p_name),'') is null or char_length(btrim(p_name))>60 then raise exception 'INVALID_GROUP_NAME'; end if;
  insert into public.family_groups(host_id,name) values(auth.uid(),btrim(p_name)) returning id into v;
  return v;
end $$;

create or replace function public.accept_family_invite(invite_token text,patient_relationship text) returns void
language plpgsql security definer set search_path='' as $$
declare i public.family_invites; begin
  if auth.uid() is null then raise exception using errcode='42501',message='AUTH_REQUIRED'; end if;
  perform pg_advisory_xact_lock(342,1);
  select * into i from public.family_invites where token=invite_token for update;
  if not found or i.status<>'pending' or i.expires_at<=clock_timestamp()
    or (i.invitee_id is not null and i.invitee_id<>auth.uid()) then raise exception 'INVITE_INVALID'; end if;
  -- Validate token/recipient before revealing even the caller's occupancy outcome.
  if exists(select 1 from private.family_occupancy where user_id=auth.uid()) then raise exception 'ALREADY_IN_GROUP'; end if;
  perform 1 from public.family_groups where id=i.group_id and host_id=i.caregiver_id for update;
  if not found then raise exception 'INVITE_INVALID'; end if;
  if (select count(*) from private.family_occupancy where group_id=i.group_id)>=public.group_capacity(i.caregiver_id)
    then raise exception 'GROUP_FULL'; end if;
  if nullif(btrim(patient_relationship),'') is null or char_length(patient_relationship)>100 then raise exception 'INVALID_RELATIONSHIP'; end if;
  insert into public.family_relationships(caregiver_id,patient_id,relationship,can_edit,group_id)
    values(i.caregiver_id,auth.uid(),btrim(patient_relationship),true,i.group_id);
  if i.invitee_id is not null then update public.family_invites set status='accepted' where id=i.id; end if;
end $$;

create or replace function public.invite_family_member_by_email(p_email text,p_group uuid default null) returns uuid
language plpgsql security definer set search_path='' as $$
declare g uuid; u uuid; v uuid; begin
  if auth.uid() is null then raise exception using errcode='42501',message='AUTH_REQUIRED'; end if;
  perform pg_advisory_xact_lock(342,1);
  g:=coalesce(p_group,private.default_group(auth.uid()));
  if not exists(select 1 from public.family_groups where id=g and host_id=auth.uid()) then raise exception using errcode='42501',message='INVALID_GROUP'; end if;
  if (select count(*) from private.family_occupancy where group_id=g)>=public.group_capacity(auth.uid()) then raise exception 'GROUP_FULL'; end if;
  select id into u from public.users where lower(email)=lower(btrim(p_email)) and deleted_at is null;
  if u is null then raise exception 'Không tìm thấy tài khoản DrFamilyOi nào với email này.'; end if;
  -- No private group metadata is returned for occupied recipients.
  if exists(select 1 from private.family_occupancy where user_id=u) then raise exception 'ALREADY_IN_GROUP'; end if;
  select id into v from public.family_invites where group_id=g and invitee_id=u and status='pending' and expires_at>clock_timestamp() order by created_at,id limit 1;
  if v is not null then return v; end if;
  insert into public.family_invites(caregiver_id,invitee_id,token,expires_at,group_id)
    values(auth.uid(),u,'DFOI-'||upper(replace(gen_random_uuid()::text,'-','')),clock_timestamp()+interval '7 days',g) returning id into v;
  return v;
end $$;

-- Exact-group API; the old zero-argument helper is disabled, including old clients.
create or replace function public.disband_family_group() returns void
language plpgsql security definer set search_path='' as $$ begin raise exception 'GROUP_ID_REQUIRED'; end $$;
revoke all on function public.disband_family_group() from public,anon,authenticated,service_role;
create or replace function public.disband_family_group(p_group uuid) returns void
language plpgsql security definer set search_path='' as $$ begin
  if auth.uid() is null then raise exception using errcode='42501',message='AUTH_REQUIRED'; end if;
  perform pg_advisory_xact_lock(342,1);
  delete from public.family_groups where id=p_group and host_id=auth.uid();
  if not found then raise exception using errcode='42501',message='INVALID_GROUP'; end if;
  -- Only FK-linked memberships/invites/occupancy are removed. No subscription or ledger writes.
end $$;

-- Legacy leave_requested=true becomes immediate leave. Authenticated identities
-- cannot transfer/change membership. Existing DELETE own-side RLS stays in force.
create or replace function private.family_immediate_leave() returns trigger
language plpgsql security definer set search_path='' as $$ begin
  if new.leave_requested is true then
    delete from public.family_relationships where id=old.id;
    return null;
  end if;
  return new;
end $$;
drop trigger if exists z342_immediate_leave on public.family_relationships;
create trigger z342_immediate_leave before update on public.family_relationships for each row execute function private.family_immediate_leave();

create or replace function private.family_departure_notice() returns trigger
language plpgsql security definer set search_path='' as $$ begin
  perform public.record_notification(old.caregiver_id,'FAMILY_MEMBER_LEFT','Thành viên đã rời nhóm',
    'Một thành viên đã rời nhóm. Quyền chăm sóc của nhóm đã kết thúc.',jsonb_build_object('groupId',old.group_id),null);
  return old;
end $$;
drop trigger if exists z342_departure_notice on public.family_relationships;
create trigger z342_departure_notice after delete on public.family_relationships for each row execute function private.family_departure_notice();

-- Joined and hosted reads use one capacity contract. No caller-supplied user ID.
create or replace function public.my_family_context() returns jsonb
language sql stable security definer set search_path='' as $$
  select jsonb_build_object('id',g.id,'name',g.name,'host_id',g.host_id,
    'role',o.role,'capacity',public.group_capacity(g.host_id),'member_count',
    (select count(*) from private.family_occupancy x where x.group_id=g.id))
  from private.family_occupancy o join public.family_groups g on g.id=o.group_id where o.user_id=auth.uid();
$$;
-- Recheck a claimed notification immediately before delivery. Delayed messages
-- carry generic copy; opening them still requires current medication/health RLS.
create or replace function public.family_alert_target(p_caregiver uuid,p_patient uuid,p_log uuid) returns text
language sql stable security definer set search_path='' as $$
  select u.fcm_token::text from public.users u
  where u.id=p_caregiver and u.deleted_at is null and private.member_active(p_caregiver,p_patient)
    and exists(select 1 from public.medication_logs l join public.medication_schedules s on s.id=l.schedule_id
      join public.medication_plans p on p.id=s.plan_id where l.id=p_log and p.patient_id=p_patient);
$$;
revoke all on function public.family_alert_target(uuid,uuid,uuid) from public,anon,authenticated;
grant execute on function public.family_alert_target(uuid,uuid,uuid) to service_role;

create or replace function private.family_notification_visible(p_type text,p_data jsonb) returns boolean
language plpgsql stable security definer set search_path='' as $$ begin
  if p_type<>'MISSED_DOSE' then return true; end if;
  if coalesce(p_data->>'patientId','') !~* '^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$' then return false; end if;
  return private.can_access_patient((p_data->>'patientId')::uuid);
end $$;
revoke all on function private.family_notification_visible(text,jsonb) from public,anon;
grant execute on function private.family_notification_visible(text,jsonb) to authenticated;
drop policy if exists dfoi342_departed_alerts on public.notifications;
create policy dfoi342_departed_alerts on public.notifications as restrictive for select to authenticated
  using (private.family_notification_visible(type,data));
revoke all on function public.my_family_context(),public.disband_family_group(uuid) from public,anon;
grant execute on function public.my_family_context(),public.disband_family_group(uuid) to authenticated;
-- Revoke default PUBLIC execution on every new internal helper (including future direct calls).
revoke all on function private.family_write_lock(),private.family_identity_guard(),
  private.family_occupancy_insert(),private.family_invite_capacity(),private.family_immediate_leave(),
  private.family_departure_notice() from public,anon,authenticated,service_role;
notify pgrst,'reload schema';

-- 095 deliberately normalizes only the two family capacity columns on packages.
-- No new group/account, transfer, quota grant/refund or subscription mutation occurs.
commit;
