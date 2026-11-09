-- 102_ai_chat_quota.sql — DFOI-318: giới hạn tin nhắn trợ lý AI theo gói.
--
-- Miễn phí: 5 tin / 7 ngày cuộn (cửa sổ mở ở tin đầu tiên được tính, đóng sau đúng 7 ngày; tin kế tiếp
-- mở cửa sổ mới). Gói trả phí: ai_daily_limit tin mỗi ngày, đặt lại 00:00 giờ VN.
-- Một đơn vị = một tin người dùng gửi (chữ hoặc giọng nói), chỉ tính khi Gemini trả lời được:
-- BE gọi ai_quota_reserve TRƯỚC Gemini, lỗi thì ai_quota_return.
--
-- Chọn túi (pool):
--   * Chủ nhóm có gói trả phí: gói của chủ nhóm CHÍNH LÀ gói nhóm → chỉ trừ túi GROUP (khoá theo chủ nhóm).
--   * Thành viên đang hoạt động của nhóm trả phí, được chủ nhóm cho dùng AI
--     (private.family_feature_allowed(member, 'AI_CHAT')): gói trả phí của mình trước (OWN), rồi túi GROUP.
--     Thành viên Miễn phí đi thẳng vào túi GROUP; hết túi nhóm thì 429, không lùi về 5/tuần.
--   * Còn lại (không nhóm, chủ nhóm Miễn phí, chủ nhóm tắt AI): gói trả phí của mình (OWN), không có thì FREE.
-- Túi GROUP = hạn mức ngày của gói chủ nhóm, dùng chung cả nhóm, không nhân theo số người.
-- Túi GROUP lưu CHUNG bộ đếm OWN của chủ nhóm (`store` = 'OWN', chủ túi = chủ nhóm): gói của chủ nhóm chính là gói
-- nhóm, nên chủ nhóm trước và sau khi lập nhóm, và mọi thành viên dùng túi nhóm, cùng trừ một con số — lập nhóm giữa
-- ngày không sinh thêm một hạn mức ngày mới. `pool` trong kết quả vẫn là 'GROUP' (S28 hiện "Nhóm còn …").
-- Đếm Miễn phí (FREE) và trả phí (OWN/GROUP) tách nhau: nâng gói có ngay đủ ngày; hạ gói thì cửa sổ
-- Miễn phí mới mở ở tin kế tiếp. Đổi giữa hai gói trả phí giữa ngày không đặt lại (OWN không gắn với gói).
--
-- Cấu hình: subscription_packages.ai_weekly_limit (mới) — có giá trị thì gói đó tính theo 7 ngày cuộn,
-- null thì theo ngày với ai_daily_limit (096). FREE = 5/tuần; ai_daily_limit của FREE không còn dùng.
--
-- Đồng thời: mọi lần trừ khoá pg_advisory_xact_lock theo (chủ túi, túi), nên nhiều máy / nhiều thành viên
-- gửi cùng lúc không vượt hạn mức, và hai tin đầu tiên cùng lúc không mở hai cửa sổ Miễn phí.
--
-- Bảng ai_quota_windows / ai_quota_usage: RLS bật, 0 policy CỐ Ý — chỉ đi qua các hàm dưới.
-- Chạy lại được. Chạy sau 096. Chạy TRƯỚC khi deploy BE có ai_quota_reserve (BE đó gọi hàm này mỗi tin;
-- thiếu hàm thì /ai/chat trả 502) và trước khi cài bản app đọc my_ai_quota (thiếu thì S28 chỉ ẩn dòng hạn mức).

begin;

-- ---------------------------------------------------------------- cấu hình
alter table public.subscription_packages add column if not exists ai_weekly_limit integer;
do $$
begin
  if not exists (select 1 from pg_constraint where conname = 'subscription_packages_ai_weekly_limit') then
    alter table public.subscription_packages add constraint subscription_packages_ai_weekly_limit
      check (ai_weekly_limit is null or ai_weekly_limit >= 0);
  end if;
end $$;
update public.subscription_packages set ai_weekly_limit = 5 where code = 'FREE' and ai_weekly_limit is null;
comment on column public.subscription_packages.ai_weekly_limit is
  'DFOI-318: số tin AI mỗi 7 ngày cuộn. Có giá trị thì thay cho ai_daily_limit; null = theo ngày (00:00 VN).';

-- ---------------------------------------------------------------- bảng
create table if not exists public.ai_quota_windows (
  id         uuid primary key default gen_random_uuid(),
  owner_id   uuid not null references public.users(id) on delete cascade,
  pool       text not null check (pool in ('OWN', 'GROUP', 'FREE')),
  starts_at  timestamptz not null,
  ends_at    timestamptz not null,
  used       integer not null default 0 check (used >= 0),
  created_at timestamptz not null default now(),
  constraint ai_quota_windows_span check (ends_at > starts_at),
  constraint ai_quota_windows_one unique (owner_id, pool, starts_at)
);
create index if not exists ai_quota_windows_current on public.ai_quota_windows (owner_id, pool, ends_at desc);

create table if not exists public.ai_quota_usage (
  id          uuid primary key default gen_random_uuid(),
  user_id     uuid not null references public.users(id) on delete cascade,
  window_id   uuid not null references public.ai_quota_windows(id) on delete cascade,
  created_at  timestamptz not null default now(),
  returned_at timestamptz
);
create index if not exists ai_quota_usage_by_window on public.ai_quota_usage (window_id);
create index if not exists ai_quota_usage_by_user on public.ai_quota_usage (user_id, created_at desc);

alter table public.ai_quota_windows enable row level security;
alter table public.ai_quota_usage enable row level security;
revoke all on public.ai_quota_windows from public, anon, authenticated;
revoke all on public.ai_quota_usage from public, anon, authenticated;

-- ---------------------------------------------------------------- hàm nội bộ
-- DFOI-378 (Huy) thay thân hàm này bằng công tắc của chủ nhóm. Mặc định: được dùng.
create or replace function private.family_feature_allowed(p_member uuid, p_feature text)
returns boolean
language sql stable set search_path = '' as $$
  select true;
$$;

-- 00:00 giờ VN của ngày chứa p_at.
create or replace function private.ai_vn_day_start(p_at timestamptz)
returns timestamptz
language sql immutable set search_path = '' as $$
  select (date_trunc('day', p_at at time zone 'Asia/Ho_Chi_Minh')) at time zone 'Asia/Ho_Chi_Minh';
$$;

-- Chủ nhóm của nhóm mà p_user là thành viên đang hoạt động (không phải chủ nhóm); null nếu không có.
create or replace function private.ai_group_host(p_user uuid)
returns uuid
language sql stable security definer set search_path = '' as $$
  select g.host_id
    from public.family_relationships fr
    join public.family_groups g on g.id = fr.group_id and g.host_id = fr.caregiver_id
   where fr.patient_id = p_user and g.host_id <> p_user
     and private.member_active(fr.caregiver_id, fr.patient_id)
   order by fr.created_at, fr.id
   limit 1;
$$;

-- Hạn mức và chu kỳ của một gói: {limit, period: DAY|WEEK}.
create or replace function private.ai_package_limit(p_package text)
returns jsonb
language sql stable security definer set search_path = '' as $$
  select case when k.ai_weekly_limit is not null
              then jsonb_build_object('limit', k.ai_weekly_limit, 'period', 'WEEK')
              else jsonb_build_object('limit', k.ai_daily_limit, 'period', 'DAY') end
    from public.subscription_packages k where k.code = p_package;
$$;

-- Gói kế tiếp để mời nâng cấp (theo gói của chính người dùng); null ở gói cao nhất.
create or replace function private.ai_upgrade_target(p_package text)
returns text
language sql stable security definer set search_path = '' as $$
  select n.code from public.subscription_packages n
   where n.sellable and n.sort > (select k.sort from public.subscription_packages k where k.code = p_package)
   order by n.sort limit 1;
$$;

-- Ai được dùng túi nào, theo thứ tự trừ. Không đọc số đã dùng.
-- {plan, upgradeTo, isHost, hostId, hostPlan, aiBlockedByHost, pools: [{pool, store, owner, package, limit, period}]}
-- pool = nhãn hiển thị (OWN/GROUP/FREE); store = bộ đếm thật trong ai_quota_windows (GROUP dùng OWN của chủ nhóm).
create or replace function private.ai_quota_pools(p_user uuid)
returns jsonb
language plpgsql stable security definer set search_path = '' as $$
declare
  v_plan      text := public.active_package(p_user);
  v_is_host   boolean := exists (select 1 from public.family_groups g where g.host_id = p_user);
  v_host      uuid;
  v_host_plan text;
  v_blocked   boolean := false;
  v_pools     jsonb := '[]'::jsonb;
  v_lim       jsonb;
begin
  if v_is_host and v_plan <> 'FREE' then
    v_lim := private.ai_package_limit(v_plan);
    v_pools := jsonb_build_array(v_lim || jsonb_build_object('pool', 'GROUP', 'store', 'OWN', 'owner', p_user, 'package', v_plan));
  else
    if not v_is_host then
      v_host := private.ai_group_host(p_user);
      if v_host is not null then
        v_host_plan := public.active_package(v_host);
        if v_host_plan = 'FREE' then
          v_host := null;                       -- nhóm Miễn phí không có túi chung
        elsif not private.family_feature_allowed(p_user, 'AI_CHAT') then
          v_blocked := true;
        end if;
      end if;
    end if;
    if v_plan <> 'FREE' then
      v_pools := v_pools || jsonb_build_array(private.ai_package_limit(v_plan)
        || jsonb_build_object('pool', 'OWN', 'store', 'OWN', 'owner', p_user, 'package', v_plan));
    end if;
    if v_host is not null and not v_blocked then
      v_pools := v_pools || jsonb_build_array(private.ai_package_limit(v_host_plan)
        || jsonb_build_object('pool', 'GROUP', 'store', 'OWN', 'owner', v_host, 'package', v_host_plan));
    end if;
    if jsonb_array_length(v_pools) = 0 then
      v_pools := jsonb_build_array(private.ai_package_limit('FREE')
        || jsonb_build_object('pool', 'FREE', 'store', 'FREE', 'owner', p_user, 'package', 'FREE'));
    end if;
  end if;
  return jsonb_build_object('plan', v_plan, 'upgradeTo', private.ai_upgrade_target(v_plan),
    'isHost', v_is_host and v_plan <> 'FREE', 'hostId', v_host, 'hostPlan', v_host_plan,
    'aiBlockedByHost', v_blocked, 'pools', v_pools);
end;
$$;

-- Cửa sổ đang chạy của một túi lúc p_at (null nếu chưa có).
-- DAY: đúng ngày VN của p_at. WEEK: cửa sổ cuộn chứa p_at.
create or replace function private.ai_quota_window(p_owner uuid, p_pool text, p_period text, p_at timestamptz)
returns public.ai_quota_windows
language sql stable security definer set search_path = '' as $$
  select w.* from public.ai_quota_windows w
   where w.owner_id = p_owner and w.pool = p_pool
     and case when p_period = 'DAY' then w.starts_at = private.ai_vn_day_start(p_at)
              else w.starts_at <= p_at and w.ends_at > p_at end
   order by w.starts_at desc
   limit 1;
$$;

-- Một dòng hiển thị của một túi: {pool, limit, used, remaining, period, resetsAt}.
-- WEEK chưa mở cửa sổ: used 0, resetsAt null (đếm 7 ngày từ tin đầu tiên).
create or replace function private.ai_quota_line(p_pool jsonb, p_at timestamptz)
returns jsonb
language plpgsql stable security definer set search_path = '' as $$
declare
  v_w     public.ai_quota_windows;
  v_limit integer := (p_pool->>'limit')::int;
  v_used  integer;
  v_reset timestamptz;
begin
  v_w := private.ai_quota_window((p_pool->>'owner')::uuid, p_pool->>'store', p_pool->>'period', p_at);
  v_used := coalesce(v_w.used, 0);
  v_reset := case when p_pool->>'period' = 'DAY' then private.ai_vn_day_start(p_at) + interval '1 day'
                  else v_w.ends_at end;
  return jsonb_build_object('pool', p_pool->>'pool', 'limit', v_limit, 'used', v_used,
    'remaining', greatest(v_limit - v_used, 0), 'period', p_pool->>'period', 'resetsAt', v_reset);
end;
$$;

-- Trừ 1 tin lúc p_at (tách ra để test dời giờ được; BE gọi bản public với now()).
create or replace function private.ai_quota_reserve_at(p_user uuid, p_at timestamptz)
returns jsonb
language plpgsql security definer set search_path = '' as $$
declare
  v_ctx   jsonb;
  v_pool  jsonb;
  v_line  jsonb;
  v_last  jsonb;
  v_reset timestamptz;
  v_w     public.ai_quota_windows;
  v_start timestamptz;
  v_end   timestamptz;
  v_usage uuid;
begin
  if p_user is null or not exists (select 1 from public.users u where u.id = p_user) then
    raise exception 'not found: user';
  end if;
  v_ctx := private.ai_quota_pools(p_user);

  -- Khoá mọi túi sẽ xét, luôn theo thứ tự OWN/FREE rồi GROUP: không bao giờ khoá chéo.
  for v_pool in select * from jsonb_array_elements(v_ctx->'pools') loop
    perform pg_advisory_xact_lock(hashtextextended('ai_quota:' || (v_pool->>'owner') || ':' || (v_pool->>'store'), 0));
  end loop;

  for v_pool in select * from jsonb_array_elements(v_ctx->'pools') loop
    v_line := private.ai_quota_line(v_pool, p_at);
    v_last := v_line;
    if v_line->>'resetsAt' is not null then
      v_reset := least(coalesce(v_reset, (v_line->>'resetsAt')::timestamptz), (v_line->>'resetsAt')::timestamptz);
    end if;
    continue when (v_line->>'remaining')::int <= 0;

    v_w := private.ai_quota_window((v_pool->>'owner')::uuid, v_pool->>'store', v_pool->>'period', p_at);
    if v_w.id is null then
      if v_pool->>'period' = 'DAY' then
        v_start := private.ai_vn_day_start(p_at); v_end := v_start + interval '1 day';
      else
        v_start := p_at; v_end := p_at + interval '7 days';
      end if;
      insert into public.ai_quota_windows (owner_id, pool, starts_at, ends_at, used)
      values ((v_pool->>'owner')::uuid, v_pool->>'store', v_start, v_end, 1)
      on conflict (owner_id, pool, starts_at) do update set used = public.ai_quota_windows.used + 1
      returning * into v_w;
    else
      update public.ai_quota_windows set used = used + 1 where id = v_w.id returning * into v_w;
    end if;
    insert into public.ai_quota_usage (user_id, window_id, created_at) values (p_user, v_w.id, p_at)
    returning id into v_usage;

    return jsonb_build_object('allowed', true, 'pool', v_pool->>'pool', 'usageId', v_usage,
      'limit', (v_pool->>'limit')::int, 'used', v_w.used, 'remaining', greatest((v_pool->>'limit')::int - v_w.used, 0),
      'period', v_pool->>'period', 'resetsAt', v_w.ends_at,
      'plan', v_ctx->>'plan', 'upgradeTo', v_ctx->>'upgradeTo');
  end loop;

  -- Hết mọi túi: báo túi cuối đã xét (GROUP nếu có), resetsAt = lúc túi sớm nhất đầy lại.
  return jsonb_build_object('allowed', false, 'pool', v_last->>'pool', 'usageId', null,
    'limit', (v_last->>'limit')::int, 'used', (v_last->>'used')::int, 'remaining', 0,
    'period', v_last->>'period', 'resetsAt', v_reset,
    'plan', v_ctx->>'plan', 'upgradeTo', v_ctx->>'upgradeTo');
end;
$$;

-- Hiển thị của S28 lúc p_at.
create or replace function private.ai_quota_view(p_user uuid, p_at timestamptz)
returns jsonb
language plpgsql stable security definer set search_path = '' as $$
declare
  v_ctx   jsonb := private.ai_quota_pools(p_user);
  v_pool  jsonb;
  v_own   jsonb;
  v_group jsonb;
begin
  for v_pool in select * from jsonb_array_elements(v_ctx->'pools') loop
    if v_pool->>'pool' = 'GROUP' then
      v_group := private.ai_quota_line(v_pool, p_at) || jsonb_build_object('hostPlan', v_pool->>'package');
    else
      v_own := private.ai_quota_line(v_pool, p_at);
    end if;
  end loop;
  return jsonb_build_object('plan', v_ctx->>'plan', 'upgradeTo', v_ctx->>'upgradeTo',
    'isHost', (v_ctx->>'isHost')::boolean, 'aiBlockedByHost', (v_ctx->>'aiBlockedByHost')::boolean,
    'own', v_own, 'group', v_group);
end;
$$;

-- ---------------------------------------------------------------- hàm public
-- BE gọi trước Gemini. {allowed, pool, usageId, limit, used, remaining, period, resetsAt, plan, upgradeTo}
create or replace function public.ai_quota_reserve(p_user uuid)
returns jsonb
language sql security definer set search_path = '' as $$
  select private.ai_quota_reserve_at(p_user, now());
$$;

-- BE gọi khi Gemini/agent lỗi: trả lại đúng một tin. Gọi lặp vô hại. true nếu lần này mới trả.
create or replace function public.ai_quota_return(p_usage uuid)
returns boolean
language plpgsql security definer set search_path = '' as $$
declare
  v_window uuid;
begin
  update public.ai_quota_usage set returned_at = now()
   where id = p_usage and returned_at is null
  returning window_id into v_window;
  if v_window is null then
    return false;
  end if;
  update public.ai_quota_windows set used = greatest(used - 1, 0) where id = v_window;
  return true;
end;
$$;

-- S28: {plan, upgradeTo, isHost, aiBlockedByHost,
--       own: {pool OWN|FREE, limit, used, remaining, period, resetsAt} | null,
--       group: {pool GROUP, limit, used, remaining, period, resetsAt, hostPlan} | null}
create or replace function public.my_ai_quota()
returns jsonb
language sql stable security definer set search_path = '' as $$
  select case when auth.uid() is null then null else private.ai_quota_view(auth.uid(), now()) end;
$$;

-- ---------------------------------------------------------------- quyền
revoke execute on function public.ai_quota_reserve(uuid) from public, anon, authenticated;
grant  execute on function public.ai_quota_reserve(uuid) to service_role;
revoke execute on function public.ai_quota_return(uuid) from public, anon, authenticated;
grant  execute on function public.ai_quota_return(uuid) to service_role;
revoke execute on function public.my_ai_quota() from public, anon;
grant  execute on function public.my_ai_quota() to authenticated;

revoke all on function private.family_feature_allowed(uuid, text) from public, anon, authenticated;
revoke all on function private.ai_vn_day_start(timestamptz) from public, anon, authenticated;
revoke all on function private.ai_group_host(uuid) from public, anon, authenticated;
revoke all on function private.ai_package_limit(text) from public, anon, authenticated;
revoke all on function private.ai_upgrade_target(text) from public, anon, authenticated;
revoke all on function private.ai_quota_pools(uuid) from public, anon, authenticated;
revoke all on function private.ai_quota_window(uuid, text, text, timestamptz) from public, anon, authenticated;
revoke all on function private.ai_quota_line(jsonb, timestamptz) from public, anon, authenticated;
revoke all on function private.ai_quota_reserve_at(uuid, timestamptz) from public, anon, authenticated;
revoke all on function private.ai_quota_view(uuid, timestamptz) from public, anon, authenticated;

commit;

-- ---------------------------------------------------------------------------
-- Kiểm (SQL editor):
--
-- Cấu hình: FREE 5/tuần, FAMILY 15/ngày, GOLD 30/ngày.
--   select code, ai_daily_limit, ai_weekly_limit from public.subscription_packages order by sort;
--
-- Hai bảng RLS bật, 0 policy (cố ý):
--   select relname, relrowsecurity from pg_class where relname in ('ai_quota_windows', 'ai_quota_usage');
--   select count(*) from pg_policies where tablename in ('ai_quota_windows', 'ai_quota_usage');   → 0
--
-- Chỉ service_role gọi được reserve/return; authenticated gọi my_ai_quota:
--   select p.proname, r.rolname from pg_proc p
--     join pg_namespace n on n.oid = p.pronamespace
--     cross join lateral aclexplode(p.proacl) a join pg_roles r on r.oid = a.grantee
--    where n.nspname = 'public' and p.proname in ('ai_quota_reserve', 'ai_quota_return', 'my_ai_quota')
--    order by 1, 2;
--
-- Xem một tài khoản sẽ trừ túi nào (không ghi gì):
--   select private.ai_quota_view('<user id>', now());
--
-- Không cửa sổ nào vượt hạn mức đã dùng:
--   select w.* from public.ai_quota_windows w
--    where w.used <> (select count(*) from public.ai_quota_usage u where u.window_id = w.id and u.returned_at is null);
--   → 0 dòng
