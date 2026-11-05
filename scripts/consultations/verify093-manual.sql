-- Huy-MANUAL ONLY. Never run against real patient/provider accounts.
-- First create/identify two dedicated synthetic patient users and >=3 dedicated synthetic
-- approved pharmacists with mixed rated consultation fixtures. Fill ONLY those explicit UUIDs below.
-- This is a write test even though it rolls back. No credentials belong here.
begin;
do $test$
declare
  fixture_ids_confirmed boolean := false;
  actor uuid := null;
  other_actor uuid := null;
  pharmacists uuid[] := '{}';
  r jsonb; original jsonb := '[]'; replay jsonb := '[]'; refreshed jsonb := '[]';
  cursor text; start_cursor text; first_next text; sid uuid;
begin
  if not fixture_ids_confirmed or actor is null or other_actor is null or actor=other_actor
    or cardinality(pharmacists)<3 then
    raise exception 'Fill and explicitly confirm dedicated synthetic fixture UUIDs before running'; end if;
  if (select count(*) from public.pharmacist_profiles where user_id=any(pharmacists))<>cardinality(pharmacists) then
    raise exception 'Missing dedicated pharmacist fixtures'; end if;
  r:=public.consultation_ranked_directory_api('ranked_directory',actor,'{"limit":2}');
  if (r->>'code')::int<>0 then raise exception 'Initial browse failed: %',r->>'code'; end if;
  start_cursor:=r#>>'{data,snapshotCursor}'; first_next:=r#>>'{data,nextCursor}';
  loop
    original:=original || jsonb_path_query_array(r,'$.data.items[*].id');
    cursor:=r#>>'{data,nextCursor}'; exit when cursor is null;
    r:=public.consultation_ranked_directory_api('ranked_directory',actor,jsonb_build_object('limit',2,'cursor',cursor));
  end loop;
  if jsonb_array_length(original)<=2 then raise exception 'Need >2 eligible profiles to exercise paging'; end if;
  update public.pharmacist_profiles set on_duty=not on_duty,years_experience=50 where user_id=any(pharmacists);
  update public.consultation_sessions set rating=1 where pharmacist_id=any(pharmacists) and rating is not null;
  cursor:=start_cursor;
  loop
    r:=public.consultation_ranked_directory_api('ranked_directory',actor,jsonb_build_object('limit',2,'cursor',cursor));
    replay:=replay || jsonb_path_query_array(r,'$.data.items[*].id');
    cursor:=r#>>'{data,nextCursor}'; exit when cursor is null;
  end loop;
  if replay<>original then raise exception 'Ordering changed inside browse'; end if;
  if (public.consultation_ranked_directory_api('ranked_directory',other_actor,
    jsonb_build_object('limit',2,'cursor',start_cursor))->>'code')::int<>4401 then raise exception 'Cross-actor cursor accepted'; end if;
  if (public.consultation_ranked_directory_api('ranked_directory',actor,
    jsonb_build_object('limit',3,'cursor',start_cursor))->>'code')::int<>4402 then raise exception 'Changed limit accepted'; end if;
  update public.pharmacist_profiles set suspended=true where user_id=pharmacists[1];
  replay:='[]'; cursor:=start_cursor;
  loop
    r:=public.consultation_ranked_directory_api('ranked_directory',actor,jsonb_build_object('limit',2,'cursor',cursor));
    replay:=replay || jsonb_path_query_array(r,'$.data.items[*].id');
    cursor:=r#>>'{data,nextCursor}'; exit when cursor is null;
  end loop;
  if replay @> jsonb_build_array(pharmacists[1]) then raise exception 'Suspended row leaked'; end if;
  update public.pharmacist_profiles set suspended=false where user_id=pharmacists[1];
  r:=public.consultation_ranked_directory_api('ranked_directory',actor,'{"limit":2}');
  loop
    refreshed:=refreshed || jsonb_path_query_array(r,'$.data.items[*].id');
    cursor:=r#>>'{data,nextCursor}'; exit when cursor is null;
    r:=public.consultation_ranked_directory_api('ranked_directory',actor,jsonb_build_object('limit',2,'cursor',cursor));
  end loop;
  if not refreshed @> jsonb_build_array(pharmacists[1]) then raise exception 'Refresh missed restored eligible row'; end if;
  select snapshot_id into sid from dfoi_consultation.directory_cursors where token=start_cursor::uuid;
  update dfoi_consultation.directory_snapshots set expires_at=now()-interval '1 second' where id=sid;
  if (public.consultation_ranked_directory_api('ranked_directory',actor,
    jsonb_build_object('limit',2,'cursor',start_cursor))->>'code')::int<>4401 then raise exception 'Expired snapshot accepted'; end if;
  raise notice 'PASS manual stable paging, eligibility, actor/query binding and expiry; transaction will roll back';
end $test$;
rollback;

-- Separate READ ONLY grant check after 093:
begin read only;
select has_function_privilege('authenticated','public.consultation_ranked_directory_api(text,uuid,jsonb)','execute') client_rpc,
       has_table_privilege('authenticated','dfoi_consultation.directory_snapshots','select') client_table;
-- Both false. Only service_role executes the public directory and cleanup RPCs.
commit;
