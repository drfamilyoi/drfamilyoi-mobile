-- 101_payroll_kpi.sql — DFOI-379 (bảng lương tháng ngày 05) + DFOI-380 (KPI và quỹ thưởng) + phần duyệt của DFOI-328.
--
-- Từ ngày 05 (giờ VN), lần chạy payouts-run đầu tiên: (1) compute_kpi_bonus chấm KPI tháng trước, chia quỹ
-- thưởng = kpi_pool_rate × doanh thu gói tháng trước cho dược sĩ đủ điều kiện, ghi KPI_BONUS; (2) mỗi dược sĩ một
-- kỳ gồm mọi dòng chưa trả của các tháng trước, TRỪ dòng của phiên đang bị khiếu nại (OPEN/IN_PROGRESS — giữ tới
-- kỳ sau; khiếu nại được chấp nhận thì 082 ghi REVERSAL như cũ). Phí nền tảng chỉ trên CONSULTATION/REVERSAL/
-- ADJUSTMENT; PLAN_CALL (099) và KPI_BONUS đã là số tiền thực nhận. Kỳ mới ở PENDING_APPROVAL; Admin duyệt
-- (admin_approve_payout) mới chuyển PROCESSING và BE chuyển tiền như 083.
-- Kind PLAN_CALL/KPI_BONUS và ràng buộc dấu của pharmacist_earnings đã mở ở 099, không đổi lại ở đây.
-- Chạy sau 099. Chạy lại được. Deploy BE có /admin/payouts/{id}/approve ngay sau (không có nó kỳ mới nằm chờ).

alter table public.platform_settings
  add column if not exists kpi_pool_rate numeric(5,4) not null default 0.05,
  add column if not exists kpi_weights jsonb not null default '{"rating": 0.5, "acceptance": 0.3, "chats": 0.2}'::jsonb,
  add column if not exists kpi_min_ratings integer not null default 10,
  add column if not exists kpi_min_rating numeric(3,2) not null default 4.0;

alter table public.pharmacist_payouts drop constraint if exists pharmacist_payouts_status_check;
alter table public.pharmacist_payouts add constraint pharmacist_payouts_status_check
  check (status in ('PENDING_APPROVAL', 'PROCESSING', 'PAID', 'FAILED'));
alter table public.pharmacist_payouts add column if not exists approved_by uuid references public.users(id);
alter table public.pharmacist_payouts add column if not exists approved_at timestamptz;

create table if not exists public.pharmacist_kpi_results (
  pharmacist_id uuid not null references public.users(id),
  month date not null check (extract(day from month) = 1),
  ratings_count integer not null,
  rating_avg numeric(3,2),
  requests_received integer not null,
  requests_accepted integer not null,
  acceptance_rate numeric(5,4) not null,
  resolved_chats integer not null,
  eligible boolean not null,
  score numeric(7,5) not null,
  pool_vnd bigint not null,
  bonus_vnd bigint not null,
  computed_at timestamptz not null default now(),
  primary key (pharmacist_id, month)
);
alter table public.pharmacist_kpi_results enable row level security;
revoke all on public.pharmacist_kpi_results from anon, authenticated;
grant select on public.pharmacist_kpi_results to authenticated;
drop policy if exists kpi_read_own on public.pharmacist_kpi_results;
create policy kpi_read_own on public.pharmacist_kpi_results for select to authenticated using (pharmacist_id = auth.uid());

create unique index if not exists pharmacist_earnings_one_kpi_bonus
  on public.pharmacist_earnings (pharmacist_id, earned_month) where kind = 'KPI_BONUS';

create or replace function public.compute_kpi_bonus(p_now timestamptz default now())
returns jsonb
language plpgsql security definer set search_path = '' as $$
declare
  v_today   date := (p_now at time zone 'Asia/Ho_Chi_Minh')::date;
  v_month   date := (date_trunc('month', v_today) - interval '1 month')::date;
  v_from    timestamptz;
  v_to      timestamptz;
  v_set     public.platform_settings%rowtype;
  v_revenue numeric;
  v_pool    bigint;
  v_w_r     numeric;
  v_w_a     numeric;
  v_w_c     numeric;
begin
  if extract(day from v_today) < 5 then
    return jsonb_build_object('skipped', 'before the 5th');
  end if;
  perform pg_advisory_xact_lock(hashtext('compute_kpi_bonus:' || v_month));
  if exists (select 1 from public.pharmacist_kpi_results where month = v_month) then
    return jsonb_build_object('skipped', 'done', 'month', v_month);
  end if;
  v_from := v_month::timestamp at time zone 'Asia/Ho_Chi_Minh';
  v_to := (v_month + interval '1 month')::timestamp at time zone 'Asia/Ho_Chi_Minh';
  select * into v_set from public.platform_settings limit 1;
  v_w_r := coalesce((v_set.kpi_weights ->> 'rating')::numeric, 0.5);
  v_w_a := coalesce((v_set.kpi_weights ->> 'acceptance')::numeric, 0.3);
  v_w_c := coalesce((v_set.kpi_weights ->> 'chats')::numeric, 0.2);
  select coalesce(sum(p.amount), 0) into v_revenue from public.payments p
   where p.purpose = 'SUBSCRIPTION' and p.status in ('PAID', 'SETTLED') and p.paid_at >= v_from and p.paid_at < v_to;
  v_pool := floor(v_revenue * coalesce(v_set.kpi_pool_rate, 0.05))::bigint;

  insert into public.pharmacist_kpi_results (pharmacist_id, month, ratings_count, rating_avg, requests_received,
    requests_accepted, acceptance_rate, resolved_chats, eligible, score, pool_vnd, bonus_vnd)
  with ph as (
    select u.id from public.users u join public.pharmacist_profiles pp on pp.user_id = u.id where u.role = 'PHARMACIST'),
  r as (
    select s.pharmacist_id, count(*)::integer n, avg(s.rating)::numeric a from public.consultation_sessions s
     where s.rating is not null and s.rated_at >= v_from and s.rated_at < v_to group by 1),
  q as (
    select s.pharmacist_id,
           count(*) filter (where not (s.status = 'CANCELLED' and s.accepted_at is null and s.cancelled_by = s.patient_id))::integer received,
           count(*) filter (where s.accepted_at is not null)::integer accepted
      from public.consultation_sessions s
     where s.created_at >= v_from and s.created_at < v_to
       and not exists (select 1 from public.consultation_bookings b where b.session_id = s.id)
     group by 1),
  c as (
    select s.pharmacist_id, count(*)::integer chats from public.consultation_sessions s
     where s.status = 'COMPLETED' and s.rated_at is not null and s.ended_at >= v_from and s.ended_at < v_to
       and not exists (select 1 from public.call_records cr where cr.session_id = s.id and cr.connected_at is not null)
     group by 1),
  base as (
    select ph.id, coalesce(r.n, 0) n, r.a, coalesce(q.received, 0) received, coalesce(q.accepted, 0) accepted,
           coalesce(c.chats, 0) chats,
           coalesce(r.n, 0) >= coalesce(v_set.kpi_min_ratings, 10) and coalesce(r.a, 0) >= coalesce(v_set.kpi_min_rating, 4.0) eligible
      from ph left join r on r.pharmacist_id = ph.id left join q on q.pharmacist_id = ph.id left join c on c.pharmacist_id = ph.id),
  mx as (select coalesce(max(chats) filter (where eligible), 0) m from base),
  scored as (
    select b.*, case when b.received > 0 then b.accepted::numeric / b.received else 0 end acc,
           case when b.eligible then
             v_w_r * (b.a - 1) / 4
             + v_w_a * (case when b.received > 0 then b.accepted::numeric / b.received else 0 end)
             + v_w_c * (case when mx.m > 0 then b.chats::numeric / mx.m else 0 end)
           else 0 end score
      from base b, mx),
  tot as (select coalesce(sum(score), 0) t from scored)
  select s.id, v_month, s.n, round(s.a, 2), s.received, s.accepted, round(s.acc, 4), s.chats, s.eligible,
         round(s.score, 5), v_pool,
         case when s.eligible and tot.t > 0 then floor(v_pool * s.score / tot.t)::bigint else 0 end
    from scored s, tot
  on conflict do nothing;

  insert into public.pharmacist_earnings (pharmacist_id, kind, amount_vnd, earned_month, reason)
  select k.pharmacist_id, 'KPI_BONUS', k.bonus_vnd, v_month, 'KPI ' || to_char(v_month, 'MM/YYYY')
    from public.pharmacist_kpi_results k where k.month = v_month and k.bonus_vnd > 0
  on conflict do nothing;

  return jsonb_build_object('month', v_month, 'revenueVnd', v_revenue, 'poolVnd', v_pool,
    'eligible', (select count(*) from public.pharmacist_kpi_results where month = v_month and eligible));
end;
$$;
revoke execute on function public.compute_kpi_bonus(timestamptz) from public, anon, authenticated;
grant  execute on function public.compute_kpi_bonus(timestamptz) to service_role;

-- 083 + các dòng đánh dấu "-- 101:". Kỳ mới KHÔNG vào danh sách trả về (BE chuyển mọi thứ trong đó).
create or replace function public.claim_due_payouts(p_now timestamptz default now())
returns jsonb
language plpgsql
security definer
set search_path = ''
as $fn$
declare
  v_today  date := (p_now at time zone 'Asia/Ho_Chi_Minh')::date;
  v_month  date := date_trunc('month', v_today)::date;
  v_period date := (date_trunc('month', v_today) - interval '1 month')::date;
  v_rate   numeric;
  v_comm   bigint;
  v_bank   jsonb;
  v_out    jsonb := '[]'::jsonb;
  v_p      public.pharmacist_payouts%rowtype;
  r        record;
begin
  -- Thử lại: cùng cổng với kỳ mới (tạm ngưng / không TK thì giữ), và trả vào TK đã xác minh hiện tại.
  for v_p in
    update public.pharmacist_payouts x
       set status = 'PROCESSING', bank_snapshot = private.verified_bank(x.pharmacist_id), updated_at = p_now
     where x.status = 'FAILED' and x.attempts < 3 and x.next_attempt_at <= p_now
       and not private.payout_held(x.pharmacist_id)
    returning *
  loop
    v_out := v_out || private.payout_claim(v_p);
  end loop;

  -- PROCESSING bỏ dở: chỉ chặn khi tạm ngưng. KHÔNG làm mới TK và KHÔNG chặn theo TK, vì lần chuyển trước
  -- có thể đã chạy với id kỳ này; cổng nhận id kỳ làm khoá idempotent nên phải gửi lại đúng TK cũ.
  for v_p in
    update public.pharmacist_payouts x set updated_at = p_now
     where x.status = 'PROCESSING' and x.updated_at < p_now - interval '15 minutes'
       and not exists (select 1 from public.pharmacist_profiles pp where pp.user_id = x.pharmacist_id and pp.suspended)
    returning *
  loop
    v_out := v_out || private.payout_claim(v_p);
  end loop;

  if extract(day from v_today) >= 5 then
    perform public.compute_kpi_bonus(p_now); -- 101: thưởng KPI vào sổ trước khi gom kỳ
    select commission_rate into v_rate from public.platform_settings;
    v_rate := coalesce(v_rate, 0.3);
    for r in
      select e.pharmacist_id, sum(e.amount_vnd)::bigint as gross,
             -- 101: phí chỉ trên tiền phiên; cuộc gọi gói và thưởng KPI là tiền thực nhận
             coalesce(sum(e.amount_vnd) filter (where e.kind not in ('PLAN_CALL', 'KPI_BONUS')), 0)::bigint as commissionable,
             array_agg(e.id) as ids
        from public.pharmacist_earnings e
        join public.pharmacist_profiles pp on pp.user_id = e.pharmacist_id and not pp.suspended
       where e.payout_id is null and e.earned_month < v_month
         and not exists (select 1 from public.pharmacist_payouts x
                          where x.pharmacist_id = e.pharmacist_id and x.period = v_period)
         -- 101: phiên đang bị khiếu nại thì giữ lại kỳ sau
         and not exists (select 1 from public.reports rp
                          where rp.session_id = e.session_id and rp.status in ('OPEN', 'IN_PROGRESS'))
       group by e.pharmacist_id
       order by e.pharmacist_id
    loop
      v_comm := round(r.commissionable * v_rate);         -- 101: trên commissionable thay vì gross
      continue when r.gross - v_comm <= 0;                 -- net ≤ 0: chờ tháng sau (BR-new-12)
      v_bank := private.verified_bank(r.pharmacist_id);
      continue when v_bank is null;                        -- chưa có TK đã xác minh: giữ lại
      -- 101: kỳ mới ở PENDING_APPROVAL (cột status ghi rõ)
      insert into public.pharmacist_payouts (pharmacist_id, period, gross_vnd, commission_rate, commission_vnd,
                                             net_vnd, bank_snapshot, status, created_at, updated_at)
      values (r.pharmacist_id, v_period, r.gross, v_rate, v_comm, r.gross - v_comm, v_bank, 'PENDING_APPROVAL', p_now, p_now)
      on conflict (pharmacist_id, period) do nothing
      returning * into v_p;
      continue when not found;                             -- lần chạy song song đã tạo kỳ này
      update public.pharmacist_earnings set payout_id = v_p.id
       where id = any(r.ids);
      -- 101: không thêm vào v_out, không chuyển ngay — chờ admin_approve_payout.
    end loop;
  end if;
  return jsonb_build_object('payouts', v_out);
end;
$fn$;
revoke execute on function public.claim_due_payouts(timestamptz) from public, anon, authenticated;
grant  execute on function public.claim_due_payouts(timestamptz) to service_role;

-- Admin duyệt một kỳ PENDING_APPROVAL: lấy TK đã xác minh mới nhất, PROCESSING, rồi BE chuyển ngay trong request
-- (như admin_retry_payout của 083).
create or replace function public.admin_approve_payout(p_admin uuid, p_payout uuid)
returns jsonb
language plpgsql security definer set search_path = '' as $$
declare
  v_p    public.pharmacist_payouts%rowtype;
  v_bank jsonb;
begin
  perform private.require_admin(p_admin);
  select * into v_p from public.pharmacist_payouts where id = p_payout for update;
  if not found then
    raise exception 'not found: payout';
  end if;
  if v_p.status <> 'PENDING_APPROVAL' then
    raise exception 'conflict: not pending approval';
  end if;
  if exists (select 1 from public.pharmacist_profiles where user_id = v_p.pharmacist_id and suspended) then
    raise exception 'conflict: pharmacist suspended';
  end if;
  v_bank := private.verified_bank(v_p.pharmacist_id);
  if v_bank is null then
    raise exception 'conflict: no verified bank account';
  end if;
  update public.pharmacist_payouts
     set status = 'PROCESSING', bank_snapshot = v_bank, approved_by = p_admin, approved_at = now(), updated_at = now()
   where id = v_p.id
  returning * into v_p;
  return private.payout_claim(v_p);
end;
$$;
revoke execute on function public.admin_approve_payout(uuid, uuid) from public, anon, authenticated;
grant  execute on function public.admin_approve_payout(uuid, uuid) to service_role;

notify pgrst, 'reload schema';

-- Kiểm (SQL editor, sau ngày 05):
--   select status, count(*) from pharmacist_payouts group by 1;          → kỳ mới ở PENDING_APPROVAL
--   select * from pharmacist_kpi_results order by month desc, bonus_vnd desc limit 20;
--   select pg_get_functiondef('public.claim_due_payouts'::regproc) ~ 'PENDING_APPROVAL';  → true
