-- 126_family_invite_preview (DFOI-421): S99 hiện tên nhóm + chủ nhóm của lời mời trước khi
-- người dùng bấm "Tham gia" (link mời mở thẳng S99). Chỉ đọc — vào nhóm vẫn chỉ qua
-- accept_family_invite (095). Luật hợp lệ chép từ accept_family_invite.
-- Trả jsonb: {status: OK | INVITE_INVALID | ALREADY_IN_GROUP | GROUP_FULL,
--             groupName, hostName, memberCount, capacity} (4 trường sau chỉ khi lời mời hợp lệ).
-- Chạy lại được. Gỡ: drop function public.family_invite_preview(text);

create or replace function public.family_invite_preview(p_token text) returns jsonb
language plpgsql stable security definer set search_path='' as $$
declare
  i public.family_invites;
  g public.family_groups;
  v_count int;
  v_capacity int;
  v_host text;
begin
  if auth.uid() is null then raise exception using errcode='42501', message='AUTH_REQUIRED'; end if;
  select * into i from public.family_invites where token = p_token;
  if not found or i.status <> 'pending' or i.expires_at <= clock_timestamp()
     or (i.invitee_id is not null and i.invitee_id <> auth.uid()) then
    return jsonb_build_object('status', 'INVITE_INVALID');
  end if;
  select * into g from public.family_groups where id = i.group_id and host_id = i.caregiver_id;
  if not found then return jsonb_build_object('status', 'INVITE_INVALID'); end if;
  select coalesce(nullif(btrim(full_name), ''), 'Chủ nhóm') into v_host from public.users where id = i.caregiver_id;
  select count(*) into v_count from private.family_occupancy where group_id = g.id;
  v_capacity := public.group_capacity(i.caregiver_id);
  return jsonb_build_object(
    'status', case
      when exists (select 1 from private.family_occupancy where user_id = auth.uid()) then 'ALREADY_IN_GROUP'
      when v_count >= v_capacity then 'GROUP_FULL'
      else 'OK' end,
    'groupName', g.name,
    'hostName', v_host,
    'memberCount', v_count,
    'capacity', v_capacity);
end $$;

revoke execute on function public.family_invite_preview(text) from public, anon;
grant execute on function public.family_invite_preview(text) to authenticated;

-- Kiểm (SQL editor không có auth.uid() nên gọi hàm sẽ báo AUTH_REQUIRED — kiểm bằng JWT thật trong app):
-- select proname, prosecdef from pg_proc where proname = 'family_invite_preview';  -- 1 dòng, prosecdef = true
-- select has_function_privilege('anon', 'public.family_invite_preview(text)', 'execute');  -- false
