-- HUY-MANUAL, READ ONLY, AFTER atomic cleanup+095. Every violation count must be 0.
begin read only;
select 'cross_role_duplicates' check_name,count(*) violations from (
  select user_id from (select host_id user_id from public.family_groups union all
    select patient_id from public.family_relationships) x group by user_id having count(*)>1
) conflicts
union all select 'over_six',count(*) from public.family_groups g where
  1+(select count(*) from public.family_relationships r where r.group_id=g.id)>6
union all select 'missing_or_extra_occupancy',count(*) from (
  (select host_id user_id,id group_id,'HOST'::text role,null::uuid relationship_id from public.family_groups
   union all select patient_id,group_id,'MEMBER',id from public.family_relationships)
  except select user_id,group_id,role,relationship_id from private.family_occupancy
  union all
  (select user_id,group_id,role,relationship_id from private.family_occupancy except
    (select host_id,id,'HOST'::text,null::uuid from public.family_groups union all
     select patient_id,group_id,'MEMBER',id from public.family_relationships))
) mismatches
union all select 'wrong_host_link',count(*) from public.family_relationships r
  left join public.family_groups g on g.id=r.group_id
  where g.id is null or g.host_id<>r.caregiver_id or g.host_id=r.patient_id
union all select 'wrong_capacity',count(*) from public.subscription_packages where
  max_group_members<>6 or group_capacity<>6
union all select 'frozen_groups',count(*) from public.family_groups g where private.group_frozen(g.id);

-- All false. Private occupancy is inaccessible to Data API users and service-role DML.
select has_table_privilege('authenticated','private.family_occupancy','INSERT') client_insert,
       has_table_privilege('service_role','private.family_occupancy','UPDATE') service_update,
       has_function_privilege('anon','public.create_family_group(text)','EXECUTE') anon_create,
       has_function_privilege('authenticated','public.disband_family_group()','EXECUTE') unsafe_disband,
       has_function_privilege('authenticated','public.family_alert_target(uuid,uuid,uuid)','EXECUTE') client_alert_target;
-- Inspect retained ID sets against the reviewed preview. No extra enrolled people.
select id,host_id,1+(select count(*) from public.family_relationships r where r.group_id=g.id) people
  from public.family_groups g order by created_at,id;
commit;
