-- DFOI-39 · Read-only post-migration verification
-- Run only after migrations/032_patient_caregiver_dashboard.sql succeeds.
-- Every statement below is SELECT-only and does not call application RPCs.

-- 1. RLS: expect four rows, all with check_result = PASS.
with expected(table_name) as (
  values
    ('family_relationships'),
    ('medication_plans'),
    ('medication_schedules'),
    ('medication_logs')
)
select
  e.table_name,
  coalesce(c.relrowsecurity, false) as rls_enabled,
  case when c.relrowsecurity then 'PASS' else 'FAIL' end as check_result
from expected e
left join pg_namespace n on n.nspname = 'public'
left join pg_class c
  on c.relnamespace = n.oid
 and c.relname = e.table_name
 and c.relkind in ('r', 'p')
order by e.table_name;

-- 2. Policies: expect ten rows, all PASS.
with expected(table_name, policy_name, command) as (
  values
    ('family_relationships', 'family read own side', 'SELECT'),
    ('family_relationships', 'family insert by patient', 'INSERT'),
    ('family_relationships', 'family update own side', 'UPDATE'),
    ('family_relationships', 'family delete own side', 'DELETE'),
    ('medication_plans', 'plans read accessible', 'SELECT'),
    ('medication_plans', 'plans write editable', 'ALL'),
    ('medication_schedules', 'schedules read accessible', 'SELECT'),
    ('medication_schedules', 'schedules write editable', 'ALL'),
    ('medication_logs', 'logs read accessible', 'SELECT'),
    ('medication_logs', 'logs write editable', 'ALL')
)
select
  e.table_name,
  e.policy_name,
  e.command,
  p.roles,
  p.qual,
  p.with_check,
  case
    when p.policyname is not null
      and p.roles @> array['authenticated']::name[]
    then 'PASS'
    else 'FAIL'
  end as check_result
from expected e
left join pg_policies p
  on p.schemaname = 'public'
 and p.tablename = e.table_name
 and p.policyname = e.policy_name
 and p.cmd = e.command
order by e.table_name, e.policy_name;

-- 3. Functions: expect ten rows, all present and SECURITY DEFINER.
with expected(signature) as (
  values
    ('private.can_access_patient(uuid)'),
    ('private.can_edit_patient(uuid)'),
    ('private.plan_patient(uuid)'),
    ('private.schedule_patient(uuid)'),
    ('private.guard_family_relationship_update()'),
    ('public.force_add_family_member(uuid,uuid,text)'),
    ('public.get_family_group_members(uuid)'),
    ('public.get_accessible_patients()'),
    ('public.get_daily_medication_timeline(uuid,date)'),
    ('public.mark_medication_taken(uuid,date)')
)
select
  e.signature,
  p.oid is not null as installed,
  coalesce(p.prosecdef, false) as security_definer,
  obj_description(p.oid, 'pg_proc') as comment,
  case
    when p.oid is not null and p.prosecdef then 'PASS'
    else 'FAIL'
  end as check_result
from expected e
left join pg_proc p on p.oid = to_regprocedure(e.signature)
order by e.signature;

-- 4. RPC/helper grants: authenticated must pass; anon must fail.
-- The trigger function is intentionally omitted because it is not callable RPC.
with expected(signature) as (
  values
    ('private.can_access_patient(uuid)'),
    ('private.can_edit_patient(uuid)'),
    ('private.plan_patient(uuid)'),
    ('private.schedule_patient(uuid)'),
    ('public.force_add_family_member(uuid,uuid,text)'),
    ('public.get_family_group_members(uuid)'),
    ('public.get_accessible_patients()'),
    ('public.get_daily_medication_timeline(uuid,date)'),
    ('public.mark_medication_taken(uuid,date)')
), resolved as (
  select signature, to_regprocedure(signature) as function_oid
  from expected
)
select
  signature,
  case
    when function_oid is null then null
    else has_function_privilege('authenticated', function_oid, 'EXECUTE')
  end as authenticated_can_execute,
  case
    when function_oid is null then null
    else has_function_privilege('anon', function_oid, 'EXECUTE')
  end as anon_can_execute,
  case
    when function_oid is not null
      and has_function_privilege('authenticated', function_oid, 'EXECUTE')
      and not has_function_privilege('anon', function_oid, 'EXECUTE')
    then 'PASS'
    else 'FAIL'
  end as check_result
from resolved
order by signature;

-- 5. Table grants: expect sixteen rows, all PASS.
with expected(table_name, privilege_name) as (
  select table_name, privilege_name
  from (
    values
      ('public.family_relationships'),
      ('public.medication_plans'),
      ('public.medication_schedules'),
      ('public.medication_logs')
  ) as tables(table_name)
  cross join (
    values ('SELECT'), ('INSERT'), ('UPDATE'), ('DELETE')
  ) as privileges(privilege_name)
)
select
  table_name,
  privilege_name,
  has_table_privilege('authenticated', table_name, privilege_name) as granted,
  case
    when has_table_privilege('authenticated', table_name, privilege_name)
    then 'PASS'
    else 'FAIL'
  end as check_result
from expected
order by table_name, privilege_name;

-- 6. Indexes: expect seven rows, all PASS.
with expected(index_name) as (
  values
    ('family_relationships_one_group_per_patient'),
    ('family_relationships_caregiver_id_idx'),
    ('family_relationships_patient_id_idx'),
    ('medication_plans_patient_active_dates_idx'),
    ('medication_schedules_plan_id_idx'),
    ('medication_logs_schedule_date_time_idx'),
    ('medication_logs_one_per_dose')
)
select
  e.index_name,
  i.tablename,
  i.indexdef,
  case when i.indexname is not null then 'PASS' else 'FAIL' end as check_result
from expected e
left join pg_indexes i
  on i.schemaname = 'public'
 and i.indexname = e.index_name
order by e.index_name;

-- 7. Relationship guard trigger: expect one PASS row.
select
  'guard_family_relationship_update' as trigger_name,
  exists (
    select 1
    from pg_trigger t
    join pg_class c on c.oid = t.tgrelid
    join pg_namespace n on n.oid = c.relnamespace
    where n.nspname = 'public'
      and c.relname = 'family_relationships'
      and t.tgname = 'guard_family_relationship_update'
      and not t.tgisinternal
      and t.tgenabled <> 'D'
  ) as installed_and_enabled,
  case
    when exists (
      select 1
      from pg_trigger t
      join pg_class c on c.oid = t.tgrelid
      join pg_namespace n on n.oid = c.relnamespace
      where n.nspname = 'public'
        and c.relname = 'family_relationships'
        and t.tgname = 'guard_family_relationship_update'
        and not t.tgisinternal
        and t.tgenabled <> 'D'
    ) then 'PASS'
    else 'FAIL'
  end as check_result;

-- 8. Required comments: expect five rows, all PASS.
with expected(object_type, signature) as (
  values
    ('function', 'public.get_accessible_patients()'),
    ('function', 'public.get_daily_medication_timeline(uuid,date)'),
    ('function', 'public.mark_medication_taken(uuid,date)'),
    ('index', 'public.family_relationships_one_group_per_patient'),
    ('index', 'public.medication_logs_one_per_dose')
), descriptions as (
  select
    e.object_type,
    e.signature,
    case
      when e.object_type = 'function'
        then obj_description(to_regprocedure(e.signature), 'pg_proc')
      when e.object_type = 'index'
        then obj_description(to_regclass(e.signature), 'pg_class')
    end as object_comment
  from expected e
)
select
  object_type,
  signature,
  object_comment,
  case when object_comment is not null then 'PASS' else 'FAIL' end as check_result
from descriptions
order by object_type, signature;

-- 9. Consolidated summary for the Supabase SQL Editor.
-- Supabase may display only the final result grid when a script contains
-- several SELECT statements. Expect nine rows below, all PASS.
with
expected_tables(table_name) as (
  values
    ('family_relationships'),
    ('medication_plans'),
    ('medication_schedules'),
    ('medication_logs')
),
expected_policies(table_name, policy_name, command) as (
  values
    ('family_relationships', 'family read own side', 'SELECT'),
    ('family_relationships', 'family insert by patient', 'INSERT'),
    ('family_relationships', 'family update own side', 'UPDATE'),
    ('family_relationships', 'family delete own side', 'DELETE'),
    ('medication_plans', 'plans read accessible', 'SELECT'),
    ('medication_plans', 'plans write editable', 'ALL'),
    ('medication_schedules', 'schedules read accessible', 'SELECT'),
    ('medication_schedules', 'schedules write editable', 'ALL'),
    ('medication_logs', 'logs read accessible', 'SELECT'),
    ('medication_logs', 'logs write editable', 'ALL')
),
expected_functions(signature) as (
  values
    ('private.can_access_patient(uuid)'),
    ('private.can_edit_patient(uuid)'),
    ('private.plan_patient(uuid)'),
    ('private.schedule_patient(uuid)'),
    ('private.guard_family_relationship_update()'),
    ('public.force_add_family_member(uuid,uuid,text)'),
    ('public.get_family_group_members(uuid)'),
    ('public.get_accessible_patients()'),
    ('public.get_daily_medication_timeline(uuid,date)'),
    ('public.mark_medication_taken(uuid,date)')
),
expected_executable_functions(signature) as (
  values
    ('private.can_access_patient(uuid)'),
    ('private.can_edit_patient(uuid)'),
    ('private.plan_patient(uuid)'),
    ('private.schedule_patient(uuid)'),
    ('public.force_add_family_member(uuid,uuid,text)'),
    ('public.get_family_group_members(uuid)'),
    ('public.get_accessible_patients()'),
    ('public.get_daily_medication_timeline(uuid,date)'),
    ('public.mark_medication_taken(uuid,date)')
),
expected_table_grants(table_name, privilege_name) as (
  select table_name, privilege_name
  from (
    values
      ('public.family_relationships'),
      ('public.medication_plans'),
      ('public.medication_schedules'),
      ('public.medication_logs')
  ) as tables(table_name)
  cross join (
    values ('SELECT'), ('INSERT'), ('UPDATE'), ('DELETE')
  ) as privileges(privilege_name)
),
expected_indexes(index_name) as (
  values
    ('family_relationships_one_group_per_patient'),
    ('family_relationships_caregiver_id_idx'),
    ('family_relationships_patient_id_idx'),
    ('medication_plans_patient_active_dates_idx'),
    ('medication_schedules_plan_id_idx'),
    ('medication_logs_schedule_date_time_idx'),
    ('medication_logs_one_per_dose')
),
expected_comments(object_type, signature) as (
  values
    ('function', 'public.get_accessible_patients()'),
    ('function', 'public.get_daily_medication_timeline(uuid,date)'),
    ('function', 'public.mark_medication_taken(uuid,date)'),
    ('index', 'public.family_relationships_one_group_per_patient'),
    ('index', 'public.medication_logs_one_per_dose')
),
summary as (
  select
    '1. RLS enabled'::text as check_name,
    4::bigint as expected_count,
    count(*) filter (where c.relrowsecurity)::bigint as actual_count
  from expected_tables e
  left join pg_namespace n on n.nspname = 'public'
  left join pg_class c
    on c.relnamespace = n.oid
   and c.relname = e.table_name
   and c.relkind in ('r', 'p')

  union all

  select
    '2. Required policies',
    10,
    count(p.policyname) filter (
      where p.roles @> array['authenticated']::name[]
    )
  from expected_policies e
  left join pg_policies p
    on p.schemaname = 'public'
   and p.tablename = e.table_name
   and p.policyname = e.policy_name
   and p.cmd = e.command

  union all

  select
    '3. Unexpected policies',
    0,
    count(*)
  from pg_policies p
  where p.schemaname = 'public'
    and p.tablename in (select table_name from expected_tables)
    and not exists (
      select 1
      from expected_policies e
      where e.table_name = p.tablename
        and e.policy_name = p.policyname
        and e.command = p.cmd
    )

  union all

  select
    '4. Security-definer functions',
    10,
    count(*) filter (
      where p.oid is not null and p.prosecdef
    )
  from expected_functions e
  left join pg_proc p on p.oid = to_regprocedure(e.signature)

  union all

  select
    '5. Function grants',
    9,
    count(*) filter (
      where function_oid is not null
        and has_function_privilege('authenticated', function_oid, 'EXECUTE')
        and not has_function_privilege('anon', function_oid, 'EXECUTE')
    )
  from (
    select to_regprocedure(signature) as function_oid
    from expected_executable_functions
  ) resolved

  union all

  select
    '6. Table grants',
    16,
    count(*) filter (
      where has_table_privilege(
        'authenticated', table_name, privilege_name
      )
    )
  from expected_table_grants

  union all

  select
    '7. Required indexes',
    7,
    count(i.indexname)
  from expected_indexes e
  left join pg_indexes i
    on i.schemaname = 'public'
   and i.indexname = e.index_name

  union all

  select
    '8. Relationship guard trigger',
    1,
    count(*)
  from pg_trigger t
  join pg_class c on c.oid = t.tgrelid
  join pg_namespace n on n.oid = c.relnamespace
  where n.nspname = 'public'
    and c.relname = 'family_relationships'
    and t.tgname = 'guard_family_relationship_update'
    and not t.tgisinternal
    and t.tgenabled <> 'D'

  union all

  select
    '9. Required comments',
    5,
    count(*) filter (where object_comment is not null)
  from (
    select
      case
        when object_type = 'function'
          then obj_description(to_regprocedure(signature), 'pg_proc')
        when object_type = 'index'
          then obj_description(to_regclass(signature), 'pg_class')
      end as object_comment
    from expected_comments
  ) comments
)
select
  check_name,
  expected_count,
  actual_count,
  case
    when actual_count = expected_count then 'PASS'
    else 'FAIL'
  end as check_result
from summary
order by check_name;
