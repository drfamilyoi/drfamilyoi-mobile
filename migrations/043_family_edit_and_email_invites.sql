-- 043 · Chủ nhóm gia đình mặc định sửa được thuốc của thành viên, và mời bằng email
-- (người nhận phải chấp nhận). Chạy sau 042.
--
-- Mời bằng email: chủ nhóm gõ email → một lời mời CHỜ, gắn với đúng người đó
-- (family_invites.invitee_id). Chưa ai được thêm vào nhóm, chưa ai có quyền gì. Người
-- nhận thấy lời mời ở S11 và chấp nhận (accept_family_invite) hoặc từ chối. Khác với
-- force_add_family_member cũ (036, 042 đã xoá): hàm đó thêm thẳng người khác vào nhóm,
-- caregiver đọc được thuốc của họ mà họ không hề biết.
--
-- Quyết định của nhóm (06/10/2026): vào nhóm bằng mã mời/QR là đồng ý cho chủ nhóm
-- (caregiver) xem VÀ sửa lịch thuốc của mình — S-màn nhập mã nói rõ điều đó.
-- Quyền sửa đi qua private.can_edit_patient() (005 block 4: medication_plans,
-- medication_schedules, medication_logs), hàm này đọc family_relationships.can_edit.
--
-- Client vẫn KHÔNG ghi được can_edit (042 chỉ grant update cột leave_requested):
-- muốn tắt quyền sửa cho một người thì làm trong SQL editor, hoặc thêm hàm riêng
-- cho chính thành viên đó gọi — không bao giờ để caregiver tự bật cho mình.
-- Chạy lại được.

begin;

alter table public.family_relationships alter column can_edit set default true;

-- Lời mời gắn với một người (mời bằng email). null = mã/QR, ai có mã cũng dùng được.
alter table public.family_invites
  add column if not exists invitee_id uuid references public.users(id);
create index if not exists family_invites_invitee_idx
  on public.family_invites (invitee_id) where invitee_id is not null;

-- KHÔNG bật cho quan hệ đã có: trước 042 ai cũng tạo được quan hệ mà người kia không
-- đồng ý (RLS tắt, force_add_family_member), bật hàng loạt là trao quyền sửa cho cả
-- những dòng đó. Chỉ quan hệ mới — vào bằng mã mời, đã thấy câu cảnh báo — được bật.
-- Nhóm cũ cần quyền sửa thì kiểm từng dòng rồi bật trong SQL editor:
--   update public.family_relationships set can_edit = true where id = '<id đã kiểm>';

-- accept_family_invite: như 042, chỉ khác can_edit = true.
create or replace function public.accept_family_invite(invite_token text, patient_relationship text)
returns void
language plpgsql
security definer
set search_path = ''
as $$
declare
  invite_row record;
  member_count int;
  existing_caregiver uuid;
begin
  if auth.uid() is null then
    raise exception 'Cần đăng nhập để tham gia nhóm.';
  end if;

  select * into invite_row
  from public.family_invites
  where token = invite_token
  limit 1;

  if not found or invite_row.status = 'expired' or invite_row.expires_at < now() then
    raise exception 'Mã mời/QR không hợp lệ hoặc đã hết hạn.';
  end if;

  if invite_row.status = 'revoked' then
    raise exception 'Lời mời này đã bị người quản lý nhóm thu hồi.';
  end if;

  if invite_row.status != 'pending' then
    raise exception 'Mã mời/QR không hợp lệ hoặc đã hết hạn.';
  end if;

  -- Lời mời bằng email chỉ người được mời dùng được, kể cả khi người khác có token.
  if invite_row.invitee_id is not null and invite_row.invitee_id <> auth.uid() then
    raise exception 'Mã mời/QR không hợp lệ hoặc đã hết hạn.';
  end if;

  if invite_row.caregiver_id = auth.uid() then
    raise exception 'Bạn không thể tham gia nhóm do chính mình làm chủ.';
  end if;

  -- BR-17: tối đa một nhóm
  select caregiver_id into existing_caregiver from public.family_relationships where patient_id = auth.uid() limit 1;
  if existing_caregiver is not null then
    if existing_caregiver = invite_row.caregiver_id then
       raise exception 'Bạn đã tham gia vào nhóm gia đình này.';
    else
       raise exception 'Bạn đã là thành viên của một nhóm gia đình khác.';
    end if;
  end if;

  select count(*) into member_count from public.family_relationships where caregiver_id = invite_row.caregiver_id;
  if member_count >= 6 then
    raise exception 'Nhóm gia đình này đã đạt số lượng thành viên tối đa.';
  end if;

  -- Mã mời không đổi trạng thái để còn dùng tiếp
  insert into public.family_relationships (caregiver_id, patient_id, relationship, can_edit)
  values (invite_row.caregiver_id, auth.uid(), patient_relationship, true);

  -- Lời mời bằng email dùng một lần; mã/QR thì dùng tiếp tới khi hết hạn.
  if invite_row.invitee_id is not null then
    update public.family_invites set status = 'accepted' where id = invite_row.id;
  end if;
end;
$$;

-- Chủ nhóm mời bằng email. Trả id lời mời; mời lại cùng người thì trả lời mời cũ còn hạn.
-- Báo "không có tài khoản" là lộ email nào đã đăng ký — email_taken() (011) vốn đã lộ
-- điều đó ở S05, nên không giấu ở đây.
create or replace function public.invite_family_member_by_email(p_email text)
returns uuid
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_invitee uuid;
  v_id uuid;
begin
  if auth.uid() is null then
    raise exception 'Cần đăng nhập để mời thành viên.';
  end if;

  select id into v_invitee from public.users
   where lower(email) = lower(btrim(p_email)) and deleted_at is null
   limit 1;
  if v_invitee is null then
    raise exception 'Không tìm thấy tài khoản DrFamilyOi nào với email này.';
  end if;
  if v_invitee = auth.uid() then
    raise exception 'Bạn không thể tự mời chính mình.';
  end if;
  if exists (select 1 from public.family_relationships
              where caregiver_id = auth.uid() and patient_id = v_invitee) then
    raise exception 'Người này đã ở trong nhóm của bạn.';
  end if;

  select id into v_id from public.family_invites
   where caregiver_id = auth.uid() and invitee_id = v_invitee
     and status = 'pending' and expires_at > now()
   limit 1;
  if v_id is not null then
    return v_id;
  end if;

  insert into public.family_invites (caregiver_id, invitee_id, token, expires_at)
  values (auth.uid(), v_invitee,
          'DFOI-' || upper(substr(replace(gen_random_uuid()::text, '-', ''), 1, 10)),
          now() + interval '7 days')
  returning id into v_id;
  return v_id;
end;
$$;

-- Lời mời đang chờ gửi tới mình, kèm tên/email người mời (bảng users chỉ cho đọc
-- hàng của chính mình nên phải đi qua hàm này).
create or replace function public.my_family_invites()
returns table (
  invite_id uuid,
  token character varying,
  caregiver_name character varying,
  caregiver_email character varying,
  expires_at timestamp with time zone
)
language sql
stable
security definer
set search_path = ''
as $$
  select i.id, i.token, u.full_name, u.email, i.expires_at
  from public.family_invites i
  join public.users u on u.id = i.caregiver_id
  where i.invitee_id = auth.uid()
    and i.status = 'pending'
    and i.expires_at > now()
  order by i.created_at desc;
$$;

create or replace function public.decline_family_invite(p_invite uuid)
returns void
language sql
security definer
set search_path = ''
as $$
  update public.family_invites set status = 'declined'
   where id = p_invite and invitee_id = auth.uid() and status = 'pending';
$$;

revoke execute on function public.invite_family_member_by_email(text) from public, anon;
revoke execute on function public.my_family_invites() from public, anon;
revoke execute on function public.decline_family_invite(uuid) from public, anon;
grant execute on function public.invite_family_member_by_email(text) to authenticated;
grant execute on function public.my_family_invites() to authenticated;
grant execute on function public.decline_family_invite(uuid) to authenticated;

revoke execute on function public.accept_family_invite(text, text) from public, anon;
grant execute on function public.accept_family_invite(text, text) to authenticated;

commit;

-- Kiểm tra (mong đợi):
-- select column_default from information_schema.columns
--  where table_name = 'family_relationships' and column_name = 'can_edit';                 -- true
-- select has_column_privilege('authenticated', 'public.family_relationships', 'can_edit', 'update'); -- false
-- select has_function_privilege('anon', 'public.invite_family_member_by_email(text)', 'execute');  -- false
-- select count(*) from public.family_invites where invitee_id is not null;  -- số lời mời email đã gửi
