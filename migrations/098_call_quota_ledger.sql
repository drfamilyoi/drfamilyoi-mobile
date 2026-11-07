-- 098_call_quota_ledger.sql — DFOI-374 (lượt gọi dược sĩ theo gói) + phần DB của DFOI-375 (3 lượt gọi thử).
--
-- Sổ, không phải bộ đếm. Mỗi dòng GRANT là một "túi": một chu kỳ tháng của gói (source GROUP, chủ túi =
-- người mua gói = chủ nhóm) hoặc lượt thử (source TRIAL, chủ túi = chính người dùng). Mọi dòng khác trỏ về
-- túi của nó (grant_id). Số dư = tổng amount của các túi còn hạn (cycle_start <= now < cycle_end).
-- DEDUCT -1 / RETURN +1 theo phiên tư vấn và lượt (unit 1 = lượt đầu, 2 = gia hạn — 099). EXPIRE ghi số
-- còn lại khi túi hết hạn hoặc bị thay (nâng gói); ADJUST do Admin.
--
-- Chu kỳ theo ngày mua (mua ngày 7 → chu kỳ 7 → 7), gói năm cấp từng tháng. Không cộng dồn.
-- ponytail: không có cron cấp/hết hạn. Chu kỳ được cấp khi mua (trigger) và lần đầu có người đọc/trừ trong
-- chu kỳ đó; EXPIRE của túi đã hết được ghi cùng lúc. Số dư không bao giờ cần EXPIRE (túi hết hạn không
-- được tính), EXPIRE chỉ là vết kiểm. Cần EXPIRE đúng ngày cho Admin thì thêm cron gọi claim_call_quota_cycles.
--
-- Chạy sau 096. Chạy lại được. Không đổi gì của luồng trả phí từng phiên.

create table if not exists public.call_quota_ledger (
  id uuid primary key default gen_random_uuid(),
  owner_id uuid not null references public.users(id) on delete cascade,
  source text not null check (source in ('GROUP', 'TRIAL')),
  entry_type text not null check (entry_type in ('GRANT', 'DEDUCT', 'RETURN', 'EXPIRE', 'ADJUST')),
  amount integer not null,
  grant_id uuid references public.call_quota_ledger(id),
  cycle_start timestamptz,
  cycle_end timestamptz,
  subscription_id uuid references public.subscriptions(id) on delete set null,
  session_id uuid references public.consultation_sessions(id),
  member_id uuid references public.users(id) on delete set null,
  unit smallint,
  reason text,
  created_by uuid references public.users(id),
  created_at timestamptz not null default now(),
  constraint call_quota_pot check (
    (entry_type = 'GRANT' and grant_id is null and cycle_start is not null and cycle_end > cycle_start)
    or (entry_type <> 'GRANT' and grant_id is not null)),
  constraint call_quota_sign check (
    (entry_type = 'GRANT' and amount > 0) or (entry_type = 'DEDUCT' and amount = -1)
    or (entry_type = 'RETURN' and amount = 1) or (entry_type = 'EXPIRE' and amount < 0)
    or (entry_type = 'ADJUST' and amount <> 0)),
  constraint call_quota_session_unit check (
    entry_type not in ('DEDUCT', 'RETURN') or (session_id is not null and unit in (1, 2)))
);
create unique index if not exists call_quota_one_cycle on public.call_quota_ledger (owner_id, subscription_id, cycle_start)
  where entry_type = 'GRANT' and source = 'GROUP';
create unique index if not exists call_quota_one_trial on public.call_quota_ledger (owner_id)
  where entry_type = 'GRANT' and source = 'TRIAL';
create unique index if not exists call_quota_one_deduct on public.call_quota_ledger (session_id, unit) where entry_type = 'DEDUCT';
create unique index if not exists call_quota_one_return on public.call_quota_ledger (session_id, unit) where entry_type = 'RETURN';
create unique index if not exists call_quota_one_expire on public.call_quota_ledger (grant_id) where entry_type = 'EXPIRE';
create index if not exists call_quota_pots on public.call_quota_ledger (owner_id, source, cycle_end) where entry_type = 'GRANT';
create index if not exists call_quota_by_pot on public.call_quota_ledger (grant_id);

-- Bản đầu của 098 dùng on delete set null (CHECK đòi session_id khác null cho DEDUCT/RETURN): đổi sang chặn xoá.
alter table public.call_quota_ledger drop constraint if exists call_quota_ledger_session_id_fkey;
alter table public.call_quota_ledger add constraint call_quota_ledger_session_id_fkey
  foreign key (session_id) references public.consultation_sessions(id);

alter table public.call_quota_ledger enable row level security;
revoke all on public.call_quota_ledger from anon, authenticated;
grant select on public.call_quota_ledger to authenticated;
drop policy if exists call_quota_read_own on public.call_quota_ledger;
create policy call_quota_read_own on public.call_quota_ledger for select to authenticated
  using (owner_id = auth.uid() or member_id = auth.uid());

-- Phiên dùng lượt (376 đặt qua quota_reserve). NULL = phiên trả phí như cũ.
alter table public.consultation_sessions add column if not exists call_source text;
alter table public.consultation_sessions add column if not exists call_minutes smallint;
do $$
begin
  if not exists (select 1 from pg_constraint where conname = 'consultation_sessions_call_source') then
    alter table public.consultation_sessions add constraint consultation_sessions_call_source
      check (call_source is null or (call_source in ('TRIAL', 'GROUP_QUOTA') and call_minutes between 1 and 60));
  end if;
end $$;

-- Số đã dùng cho lượt thử: sống qua cả việc xoá tài khoản (một số một lần trọn đời).
create table if not exists private.trial_phones (
  phone text primary key,
  user_id uuid,
  granted_at timestamptz not null default now()
);
alter table private.trial_phones enable row level security;
revoke all on private.trial_phones from public, anon, authenticated;

-- ---------------------------------------------------------------- túi và chủ túi
create or replace function private.quota_pots(p_owner uuid, p_source text, p_at timestamptz)
returns table (grant_id uuid, cycle_start timestamptz, cycle_end timestamptz, remaining integer)
language sql stable security definer set search_path = '' as $$
  select g.id, g.cycle_start, g.cycle_end,
         (g.amount + coalesce((select sum(e.amount) from public.call_quota_ledger e where e.grant_id = g.id), 0))::integer
    from public.call_quota_ledger g
   where g.entry_type = 'GRANT' and g.owner_id = p_owner and g.source = p_source
     and g.cycle_start <= p_at and g.cycle_end > p_at
   order by g.cycle_end, g.created_at;
$$;

-- Chủ nhóm của nhóm mà người dùng là thành viên đang hoạt động; tự mình là chủ nhóm hoặc không ở nhóm nào: chính mình.
create or replace function private.quota_owner(p_user uuid)
returns uuid
language sql stable security definer set search_path = '' as $$
  select case
    when exists (select 1 from public.family_groups g where g.host_id = p_user) then p_user
    -- Thành viên tự mua gói có lượt gọi thì dùng gói của mình, không dùng của chủ nhóm.
    when exists (select 1 from public.subscriptions s
                   join public.subscription_packages k on k.code = s.package
                  where s.user_id = p_user and s.cancelled_at is null and now() >= s.starts_at and now() < s.ends_at
                    and k.monthly_call_quota > 0) then p_user
    else coalesce((
      select g.host_id from public.family_relationships fr
        join public.family_groups g on g.id = fr.group_id
       where fr.patient_id = p_user and fr.caregiver_id = g.host_id
         and not coalesce(fr.leave_requested, false)
         and private.member_active(fr.caregiver_id, fr.patient_id)
       order by fr.created_at, fr.id
       limit 1), p_user)
  end;
$$;

-- DFOI-378 (Huy) thay thân hàm này bằng công tắc của chủ nhóm. Mặc định: được dùng.
create or replace function private.quota_member_allowed(p_owner uuid, p_member uuid)
returns boolean
language sql stable set search_path = '' as $$
  select true;
$$;

revoke execute on function private.quota_member_allowed(uuid, uuid) from public, anon, authenticated;

-- Gói của một túi GROUP (gói đã cấp túi đó, không phải gói đang hiệu lực): túi của gói đã huỷ vẫn giữ số phút.
create or replace function private.quota_pot_package(p_grant uuid)
returns text
language sql stable security definer set search_path = '' as $$
  select s.package from public.call_quota_ledger g join public.subscriptions s on s.id = g.subscription_id
   where g.id = p_grant;
$$;
revoke all on function private.quota_pot_package(uuid) from public, anon, authenticated;

-- Cấp chu kỳ hiện tại của gói cao nhất đang hiệu lực (có lượt gọi); túi GROUP khác còn hạn bị thay (EXPIRE
-- REPLACED: nâng gói giữa chu kỳ = hết số cũ, cấp đủ số của gói mới). Ghi EXPIRE cho túi đã hết hạn.
create or replace function private.quota_grant_cycle(p_owner uuid, p_now timestamptz)
returns void
language plpgsql security definer set search_path = '' as $$
declare
  s       record;
  k       integer;
  v_start timestamptz;
  v_end   timestamptz;
  v_new   uuid;
begin
  perform 1 from public.users where id = p_owner for update; -- cùng khoá với quota_reserve
  -- Vết kiểm cho túi đã hết hạn còn lượt (mọi nguồn).
  insert into public.call_quota_ledger (owner_id, source, entry_type, amount, grant_id, reason)
  select g.owner_id, g.source, 'EXPIRE', -t.remaining, g.id, 'CYCLE_END'
    from public.call_quota_ledger g
    cross join lateral (select (g.amount + coalesce((select sum(e.amount) from public.call_quota_ledger e
                                                      where e.grant_id = g.id), 0))::integer as remaining) t
   where g.entry_type = 'GRANT' and g.owner_id = p_owner and g.cycle_end <= p_now and t.remaining > 0
  on conflict do nothing;

  select sub.id, sub.starts_at, sub.ends_at, k2.monthly_call_quota into s
    from public.subscriptions sub
    join public.subscription_packages k2 on k2.code = sub.package
   where sub.user_id = p_owner and sub.cancelled_at is null
     and p_now >= sub.starts_at and p_now < sub.ends_at and k2.monthly_call_quota > 0
   order by k2.sort desc, sub.starts_at
   limit 1;
  if not found then
    return;
  end if;

  k := (extract(year from age(p_now, s.starts_at)) * 12 + extract(month from age(p_now, s.starts_at)))::integer;
  loop
    v_start := s.starts_at + make_interval(months => k);
    v_end := least(s.starts_at + make_interval(months => k + 1), s.ends_at);
    exit when v_end > p_now;
    k := k + 1;
  end loop;

  insert into public.call_quota_ledger (owner_id, source, entry_type, amount, cycle_start, cycle_end, subscription_id, reason)
  values (p_owner, 'GROUP', 'GRANT', s.monthly_call_quota, v_start, v_end, s.id, 'MONTHLY')
  on conflict do nothing
  returning id into v_new;
  if v_new is null then
    return;
  end if;

  insert into public.call_quota_ledger (owner_id, source, entry_type, amount, grant_id, reason)
  select p_owner, 'GROUP', 'EXPIRE', -p.remaining, p.grant_id, 'REPLACED'
    from private.quota_pots(p_owner, 'GROUP', p_now) p
   where p.grant_id <> v_new and p.remaining > 0
  on conflict do nothing;
end;
$$;

-- Gói vừa kích hoạt: cấp ngay (AC1). Gói nối tiếp bắt đầu sau: cấp khi tới chu kỳ (lần đọc đầu).
create or replace function private.quota_on_subscription()
returns trigger
language plpgsql security definer set search_path = '' as $$
begin
  perform private.quota_grant_cycle(new.user_id, now());
  return null;
end;
$$;
drop trigger if exists call_quota_on_subscription on public.subscriptions;
create trigger call_quota_on_subscription after insert on public.subscriptions
  for each row execute function private.quota_on_subscription();

-- Lượt thử: khi số điện thoại đã xác minh lần đầu có trên tài khoản (088 chỉ chép số đã xác minh sang
-- public.users.phone). Một lần mỗi tài khoản, một lần mỗi số, trọn đời. Hết hạn sau 30 ngày.
-- Lưu ý: số thử của Supabase (849000001xx–3xx) qua được xác minh nên trên live có thể dùng để lấy thêm lượt thử.
create or replace function private.quota_grant_trial(p_user uuid, p_phone text)
returns void
language plpgsql security definer set search_path = '' as $$
declare
  v_calls integer;
begin
  if p_phone is null or exists (select 1 from public.call_quota_ledger
                                 where owner_id = p_user and source = 'TRIAL' and entry_type = 'GRANT') then
    return;
  end if;
  select trial_calls into v_calls from public.subscription_packages where code = 'FREE';
  if coalesce(v_calls, 0) <= 0 then
    return;
  end if;
  insert into private.trial_phones (phone, user_id) values (p_phone, p_user) on conflict do nothing;
  if not found then
    return;
  end if;
  insert into public.call_quota_ledger (owner_id, source, entry_type, amount, cycle_start, cycle_end, reason)
  values (p_user, 'TRIAL', 'GRANT', v_calls, now(), now() + interval '30 days', 'PHONE_VERIFIED')
  on conflict do nothing;
end;
$$;

create or replace function private.quota_on_phone()
returns trigger
language plpgsql security definer set search_path = '' as $$
begin
  perform private.quota_grant_trial(new.id, new.phone);
  return null;
end;
$$;
drop trigger if exists call_quota_on_phone on public.users;
create trigger call_quota_on_phone after insert or update of phone on public.users
  for each row when (new.phone is not null) execute function private.quota_on_phone();

-- Tài khoản đã có số đã xác minh trước 098 (088 đã xoá số chưa xác minh).
do $$
declare r record;
begin
  for r in select id, phone from public.users where phone is not null and deleted_at is null order by created_at loop
    perform private.quota_grant_trial(r.id, r.phone);
  end loop;
end $$;

-- ---------------------------------------------------------------- đọc
create or replace function public.consultation_call_source(p_user uuid)
returns jsonb
language plpgsql security definer set search_path = '' as $$
declare
  v_owner   uuid := private.quota_owner(p_user);
  v_trial   integer;
  v_trial_end timestamptz;
  v_group   integer;
  v_group_end timestamptz;
  v_allowed boolean;
  v_pkg     public.subscription_packages%rowtype;
  v_free    public.subscription_packages%rowtype;
  v_source  text;
  v_pot     uuid;
begin
  if p_user is null then
    raise exception 'forbidden: not signed in';
  end if;
  perform private.quota_grant_cycle(v_owner, now());
  if v_owner <> p_user then
    perform private.quota_grant_cycle(p_user, now()); -- vết EXPIRE lượt thử của chính mình
  end if;
  select coalesce(sum(remaining), 0), min(cycle_end) filter (where remaining > 0) into v_trial, v_trial_end
    from private.quota_pots(p_user, 'TRIAL', now());
  select coalesce(sum(remaining), 0), min(cycle_end) filter (where remaining > 0) into v_group, v_group_end
    from private.quota_pots(v_owner, 'GROUP', now());
  v_allowed := v_owner = p_user or private.quota_member_allowed(v_owner, p_user);
  select grant_id into v_pot from private.quota_pots(v_owner, 'GROUP', now()) where remaining > 0 limit 1;
  select * into v_pkg from public.subscription_packages
   where code = coalesce(private.quota_pot_package(v_pot), public.active_package(v_owner));
  select * into v_free from public.subscription_packages where code = 'FREE';
  v_source := case when v_trial > 0 then 'TRIAL' when v_group > 0 and v_allowed then 'GROUP_QUOTA' else 'NONE' end;
  return jsonb_build_object(
    'source', v_source,
    'trialRemaining', v_trial, 'trialExpiresAt', v_trial_end,
    'groupRemaining', v_group, 'groupCycleEndsAt', v_group_end,
    'memberAllowed', v_allowed, 'ownerId', v_owner, 'package', v_pkg.code,
    'maxCallMinutes', case v_source when 'TRIAL' then v_free.max_call_minutes else v_pkg.max_call_minutes end,
    'priorityMatching', coalesce(v_pkg.priority_matching, false),
    'canChoosePharmacist', coalesce(v_pkg.can_choose_pharmacist, false));
end;
$$;
revoke execute on function public.consultation_call_source(uuid) from public, anon, authenticated;
grant  execute on function public.consultation_call_source(uuid) to service_role;

create or replace function public.my_call_quota()
returns jsonb
language sql security definer set search_path = '' as $$
  select public.consultation_call_source(auth.uid()) - 'ownerId';
$$;
revoke execute on function public.my_call_quota() from public, anon;
grant  execute on function public.my_call_quota() to authenticated;

-- ---------------------------------------------------------------- trừ / trả
create or replace function public.quota_reserve(p_user uuid, p_session uuid, p_unit smallint default 1)
returns jsonb
language plpgsql security definer set search_path = '' as $$
declare
  v_owner   uuid;
  v_source  text;
  v_first   public.call_quota_ledger%rowtype;
  v_pot     uuid;
  v_minutes integer;
  v_left    integer;
  v_s       public.consultation_sessions%rowtype;
begin
  if p_unit is null or p_unit not in (1, 2) then
    raise exception 'invalid: unit must be 1 or 2';
  end if;
  select * into v_s from public.consultation_sessions where id = p_session;
  if not found then
    raise exception 'not found: consultation';
  end if;
  if v_s.patient_id is distinct from p_user then
    raise exception 'forbidden: not the patient of this consultation';
  end if;

  if p_unit = 1 then
    v_owner := private.quota_owner(p_user);
  else
    select * into v_first from public.call_quota_ledger
     where session_id = p_session and unit = 1 and entry_type = 'DEDUCT';
    if not found then
      raise exception 'conflict: consultation has no plan call';
    end if;
    v_owner := v_first.owner_id;
  end if;

  -- Khoá theo thứ tự cố định: chủ túi nhóm rồi người dùng. Hai thành viên cùng trừ một túi xếp hàng ở đây.
  perform 1 from public.users where id = v_owner for update;
  if v_owner <> p_user then
    perform 1 from public.users where id = p_user for update;
  end if;

  if exists (select 1 from public.call_quota_ledger where session_id = p_session and unit = p_unit and entry_type = 'DEDUCT') then
    return jsonb_build_object('source', v_s.call_source, 'callMinutes', v_s.call_minutes, 'duplicate', true,
      'remaining', (select coalesce(sum(remaining), 0) from private.quota_pots(
         (select owner_id from public.call_quota_ledger where session_id = p_session and unit = p_unit and entry_type = 'DEDUCT'),
         (select source from public.call_quota_ledger where session_id = p_session and unit = p_unit and entry_type = 'DEDUCT'), now())));
  end if;

  if v_s.status not in ('PENDING', 'ACTIVE') then
    raise exception 'conflict: consultation is not open';
  end if;
  if exists (select 1 from public.payments where session_id = p_session and purpose = 'CONSULTATION') then
    raise exception 'conflict: consultation is already paid';
  end if;
  perform private.quota_grant_cycle(v_owner, now());
  if p_unit = 1 then
    select grant_id into v_pot from private.quota_pots(p_user, 'TRIAL', now()) where remaining > 0 limit 1;
    if v_pot is not null then
      v_source := 'TRIAL';
      v_owner := p_user;
    else
      if v_owner <> p_user and not private.quota_member_allowed(v_owner, p_user) then
        raise exception 'forbidden: member not allowed';
      end if;
      select grant_id into v_pot from private.quota_pots(v_owner, 'GROUP', now()) where remaining > 0 limit 1;
      v_source := 'GROUP';
    end if;
  else
    v_source := v_first.source;
    if v_source = 'GROUP' and v_owner <> p_user and not private.quota_member_allowed(v_owner, p_user) then
      raise exception 'forbidden: member not allowed';
    end if;
    select grant_id into v_pot from private.quota_pots(v_owner, v_source, now()) where remaining > 0 limit 1;
  end if;
  if v_pot is null then
    raise exception 'conflict: no quota left';
  end if;

  insert into public.call_quota_ledger (owner_id, source, entry_type, amount, grant_id, session_id, member_id, unit, reason)
  values (v_owner, v_source, 'DEDUCT', -1, v_pot, p_session, p_user, p_unit, case p_unit when 1 then 'CALL' else 'EXTENSION' end);

  if p_unit = 1 then
    select case v_source when 'TRIAL' then f.max_call_minutes else k.max_call_minutes end into v_minutes
      from public.subscription_packages f, public.subscription_packages k
     where f.code = 'FREE' and k.code = coalesce(private.quota_pot_package(v_pot), public.active_package(v_owner));
    update public.consultation_sessions
       set call_source = case v_source when 'TRIAL' then 'TRIAL' else 'GROUP_QUOTA' end, call_minutes = v_minutes
     where id = p_session;
  else
    v_minutes := v_s.call_minutes;
  end if;
  select coalesce(sum(remaining), 0) into v_left from private.quota_pots(v_owner, v_source, now());
  return jsonb_build_object('source', case v_source when 'TRIAL' then 'TRIAL' else 'GROUP_QUOTA' end,
    'ownerId', v_owner, 'grantId', v_pot, 'unit', p_unit, 'callMinutes', v_minutes, 'remaining', v_left);
end;
$$;
revoke execute on function public.quota_reserve(uuid, uuid, smallint) from public, anon, authenticated;
grant  execute on function public.quota_reserve(uuid, uuid, smallint) to service_role;

create or replace function public.quota_return(p_session uuid, p_unit smallint default null, p_reason text default 'NOT_COUNTED')
returns integer
language plpgsql security definer set search_path = '' as $$
declare
  v_n integer;
  v_used boolean;
begin
  -- Quyết định 10: lượt 1 đã dùng (tổng thời gian kết nối các cuộc gọi của phiên >= 60 giây) thì không trả.
  -- Lượt 2 (gia hạn) không bị chặn ở đây: 099 quyết định.
  v_used := coalesce((select sum(connected_seconds) from public.call_records where session_id = p_session), 0) >= 60;
  insert into public.call_quota_ledger (owner_id, source, entry_type, amount, grant_id, session_id, member_id, unit, reason)
  select d.owner_id, d.source, 'RETURN', 1, d.grant_id, d.session_id, d.member_id, d.unit, left(p_reason, 100)
    from public.call_quota_ledger d
   where d.session_id = p_session and d.entry_type = 'DEDUCT' and (p_unit is null or d.unit = p_unit)
     and not (v_used and d.unit = 1)
  on conflict do nothing;
  get diagnostics v_n = row_count;
  return v_n;
end;
$$;
revoke execute on function public.quota_return(uuid, smallint, text) from public, anon, authenticated;
grant  execute on function public.quota_return(uuid, smallint, text) to service_role;

-- ---------------------------------------------------------------- Admin
create or replace function public.admin_call_quota_ledger(p_admin uuid, p_owner uuid)
returns jsonb
language plpgsql stable security definer set search_path = '' as $$
begin
  if not exists (select 1 from public.users where id = p_admin and role = 'ADMIN') then
    raise exception 'forbidden: admin only';
  end if;
  return jsonb_build_object(
    'ownerId', p_owner,
    'groupRemaining', (select coalesce(sum(remaining), 0) from private.quota_pots(p_owner, 'GROUP', now())),
    'trialRemaining', (select coalesce(sum(remaining), 0) from private.quota_pots(p_owner, 'TRIAL', now())),
    'entries', coalesce((
      select jsonb_agg(jsonb_build_object(
        'id', e.id, 'source', e.source, 'entryType', e.entry_type, 'amount', e.amount, 'grantId', e.grant_id,
        'cycleStart', coalesce(e.cycle_start, g.cycle_start), 'cycleEnd', coalesce(e.cycle_end, g.cycle_end),
        'sessionId', e.session_id, 'memberId', e.member_id, 'memberName', u.full_name,
        'unit', e.unit, 'reason', e.reason, 'createdAt', e.created_at) order by e.created_at desc, e.id)
        from public.call_quota_ledger e
        left join public.call_quota_ledger g on g.id = e.grant_id
        left join public.users u on u.id = e.member_id
       where e.owner_id = p_owner), '[]'::jsonb));
end;
$$;
revoke execute on function public.admin_call_quota_ledger(uuid, uuid) from public, anon, authenticated;
grant  execute on function public.admin_call_quota_ledger(uuid, uuid) to service_role;

revoke all on function private.quota_pots(uuid, text, timestamptz) from public, anon, authenticated;
revoke all on function private.quota_owner(uuid) from public, anon, authenticated;
revoke all on function private.quota_grant_cycle(uuid, timestamptz) from public, anon, authenticated;
revoke all on function private.quota_grant_trial(uuid, text) from public, anon, authenticated;

-- Kiểm (SQL editor):
--   select owner_id, source, entry_type, amount, cycle_end from call_quota_ledger order by created_at desc limit 20;
--   -- số dư không bao giờ âm:
--   select g.id from call_quota_ledger g where g.entry_type = 'GRANT'
--    and g.amount + coalesce((select sum(e.amount) from call_quota_ledger e where e.grant_id = g.id), 0) < 0;  → 0 dòng
--   select public.consultation_call_source('<user id>');
