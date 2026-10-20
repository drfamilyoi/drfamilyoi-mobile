-- MANUAL: run after064 (and later installed consultation migrations).
-- Adds the existing pharmacist_profiles.years_experience to approved directory items.
-- Surgical function-body edit: preserves authorization, pagination, decisions and grants.
begin;
do $migration$
declare
  v_oid regprocedure := to_regprocedure('dfoi_consultation.request_api(text,uuid,jsonb)');
  v_definition text;
  v_select text := 'coalesce(u.rating_count,0) rating_count, p.on_duty';
  v_json text := '''rating'',rating,''ratingCount'',rating_count,''onDuty'',on_duty)';
begin
  if v_oid is null then raise exception '078: consultation request API missing; apply predecessors first'; end if;
  select pg_get_functiondef(v_oid) into v_definition;
  if position(v_select || ', p.years_experience' in v_definition) > 0
     and position('''yearsExperience'',years_experience' in v_definition) > 0 then
    return; -- Already applied; retain data and permissions.
  end if;
  if (length(v_definition)-length(replace(v_definition,v_select,''))) / length(v_select) <> 1
     or (length(v_definition)-length(replace(v_definition,v_json,''))) / length(v_json) <> 1 then
    raise exception '078: unexpected directory function; stop and review without replacing it';
  end if;
  v_definition := replace(v_definition,v_select,v_select || ', p.years_experience');
  v_definition := replace(v_definition,v_json,
    '''rating'',rating,''ratingCount'',rating_count,''onDuty'',on_duty,''yearsExperience'',years_experience)');
  execute v_definition;
end
$migration$;
notify pgrst,'reload schema';
commit;
