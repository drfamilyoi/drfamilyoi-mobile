-- READ ONLY. Complete global deterministic preview. No Auth, row or schema writes.
begin read only;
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
) result from decision d cross join snapshot s;
commit;
