-- 108 · kiểm quyền. Chạy trong SQL editor SAU KHI chạy 108; tự rollback, không để lại gì.
-- Cần ít nhất một thành viên đang hoạt động trong một nhóm gia đình. Đổi vai bằng request.jwt.claims vì auth.uid() đọc từ đó.
begin;
do $t$
declare
  v_host uuid;
  v_member uuid;
  v_stranger uuid;
  v_ok jsonb;
  v_refused boolean;
begin
  select fr.caregiver_id, fr.patient_id into v_host, v_member
    from public.family_relationships fr
   where private.member_active(fr.caregiver_id, fr.patient_id)
   limit 1;
  assert v_host is not null, 'needs one active family member';
  select id into v_stranger from public.users u
   where u.id not in (v_host, v_member)
     and not exists (select 1 from public.family_relationships r
                      where r.caregiver_id = u.id and r.patient_id = v_member)
   limit 1;

  update public.family_relationships set can_edit = true
   where caregiver_id = v_host and patient_id = v_member;

  -- Chủ nhóm: đọc được. Thành viên chưa có hồ sơ thì null, vẫn không lỗi.
  perform set_config('request.jwt.claims', json_build_object('sub', v_host, 'role', 'authenticated')::text, true);
  perform public.member_medical_data(v_member);
  v_ok := public.member_meal_times(v_member);
  assert v_ok is null or v_ok ? 'breakfast_time', 'meal times keep their keys';
  -- Chỉ 3 giờ ăn, không kèm phần khác của hồ sơ.
  assert v_ok is null or (select count(*) from jsonb_object_keys(v_ok)) = 3, 'meal times only';

  -- Người ngoài nhóm: 42501.
  perform set_config('request.jwt.claims', json_build_object('sub', v_stranger, 'role', 'authenticated')::text, true);
  v_refused := false;
  begin perform public.member_medical_data(v_member);
  exception when insufficient_privilege then v_refused := true; end;
  assert v_refused, 'stranger must not read medical data';
  v_refused := false;
  begin perform public.member_meal_times(v_member);
  exception when insufficient_privilege then v_refused := true; end;
  assert v_refused, 'stranger must not read meal times';

  -- Thành viên không đọc ngược được hồ sơ chủ nhóm.
  perform set_config('request.jwt.claims', json_build_object('sub', v_member, 'role', 'authenticated')::text, true);
  v_refused := false;
  begin perform public.member_medical_data(v_host);
  exception when insufficient_privilege then v_refused := true; end;
  assert v_refused, 'member must not read the host';

  -- Thu quyền sửa thì chủ nhóm cũng bị từ chối.
  update public.family_relationships set can_edit = false
   where caregiver_id = v_host and patient_id = v_member;
  perform set_config('request.jwt.claims', json_build_object('sub', v_host, 'role', 'authenticated')::text, true);
  v_refused := false;
  begin perform public.member_medical_data(v_member);
  exception when insufficient_privilege then v_refused := true; end;
  assert v_refused, 'can_edit = false must refuse';

  -- anon không có quyền gọi; authenticated thì có.
  assert not has_function_privilege('anon', 'public.member_medical_data(uuid)', 'execute');
  assert not has_function_privilege('anon', 'public.member_meal_times(uuid)', 'execute');
  assert has_function_privilege('authenticated', 'public.member_medical_data(uuid)', 'execute');
  raise notice 'test108 ok';
end;
$t$;
rollback;
