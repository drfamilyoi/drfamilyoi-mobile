-- DFOI-339 · kiểm 086. Chạy trong SQL editor SAU KHI chạy 086; tự rollback, không để lại gì.
begin;
do $t$
declare
  v_ph uuid := (select user_id from public.pharmacist_profiles p join public.users u on u.id = p.user_id
                 where u.role = 'PHARMACIST' and not p.suspended limit 1);
  v_admin uuid := (select id from public.users where role = 'ADMIN' and deleted_at is null limit 1);
  v_fee integer;
  v_req uuid;
  v_out jsonb;
begin
  -- backfill: không ai dưới 50.000, mọi giá chia hết cho 1.000
  assert not exists (select 1 from public.pharmacist_profiles where consultation_fee_vnd < 50000 or consultation_fee_vnd % 1000 <> 0), 'backfill';
  assert not exists (select 1 from public.pharmacist_applications where proposed_fee_vnd is null), 'applications backfill';

  -- consultation_fees đọc cột mới, tier/multiplier rỗng
  select fee_vnd into v_fee from public.consultation_fees(array[v_ph]);
  assert v_fee = (select consultation_fee_vnd from public.pharmacist_profiles where user_id = v_ph), 'fees read column';
  assert (select tier is null and multiplier is null from public.consultation_fees(array[v_ph])), 'no tier';

  -- dưới mức tối thiểu bị chặn ở cả hai bảng
  begin
    update public.pharmacist_profiles set consultation_fee_vnd = 40000 where user_id = v_ph;
    assert false, 'profile below min must fail';
  exception when raise_exception then null; end;

  -- giả làm dược sĩ cho RPC dùng auth.uid()
  perform set_config('request.jwt.claims', json_build_object('sub', v_ph, 'role', 'authenticated')::text, true);
  begin
    perform public.request_fee_change(v_fee, 'Lý do đủ hai mươi ký tự để qua kiểm tra');
    assert false, 'same fee must fail';
  exception when raise_exception then null; end;
  begin
    perform public.request_fee_change(v_fee + 10000, 'ngắn');
    assert false, 'short reason must fail';
  exception when raise_exception then null; end;
  v_req := (public.request_fee_change(v_fee + 10000, 'Đã làm 3 năm trên nền tảng, đánh giá 4.9')).id;
  begin
    perform public.request_fee_change(v_fee + 20000, 'Đề nghị thứ hai khi đề nghị đầu còn chờ');
    assert false, 'second pending must fail';
  exception when raise_exception then null; end;

  -- admin duyệt: giá đổi ngay; duyệt lần hai là conflict
  v_out := public.admin_review_fee_change(v_admin, v_req, true, null);
  assert v_out->>'status' = 'APPROVED', 'approved';
  assert (select consultation_fee_vnd from public.pharmacist_profiles where user_id = v_ph) = v_fee + 10000, 'fee applied';
  begin
    perform public.admin_review_fee_change(v_admin, v_req, false, 'Từ chối sau khi đã duyệt');
    assert false, 'second review must fail';
  exception when raise_exception then null; end;

  -- từ chối cần lý do, giá không đổi
  v_req := (public.request_fee_change(v_fee + 30000, 'Đề nghị tiếp theo để thử từ chối có lý do')).id;
  begin
    perform public.admin_review_fee_change(v_admin, v_req, false, null);
    assert false, 'reject without reason must fail';
  exception when raise_exception then null; end;
  v_out := public.admin_review_fee_change(v_admin, v_req, false, 'Giá tăng quá nhanh so với số phiên');
  assert v_out->>'status' = 'REJECTED', 'rejected';
  assert (select consultation_fee_vnd from public.pharmacist_profiles where user_id = v_ph) = v_fee + 10000, 'fee unchanged';

  -- số năm kinh nghiệm không đổi giá (AC6)
  perform public.admin_set_years_experience(v_admin, v_ph, 15);
  assert (select fee_vnd from public.consultation_fees(array[v_ph])) = v_fee + 10000, 'years do not change fee';
  raise notice 'test086 OK';
end
$t$;
rollback;
