-- Q39. Read each pharmacist's own order assignments and mock payouts.
begin;

create index if not exists order_pharmacy_history_pharmacist
  on public.order_pharmacy_history (pharmacist_id, order_id);

create or replace function public.get_pharmacist_order_history(
  p_month date default null,
  p_before_at timestamptz default null,
  p_before_id uuid default null,
  p_limit integer default 24,
  p_order_id uuid default null
)
returns jsonb
language plpgsql stable security definer set search_path = ''
as $$
declare
  v_actor uuid := auth.uid();
  v_month timestamp := date_trunc('month', p_month::timestamp);
  v_result jsonb;
begin
  if not exists (
    select 1 from public.users u
    where u.id = v_actor and u.role = 'PHARMACIST' and u.deleted_at is null
  ) then
    raise exception 'pharmacist required' using errcode = '42501';
  end if;

  if p_limit is null or p_limit not between 1 and 50
      or (p_before_at is null) <> (p_before_id is null) then
    raise exception 'invalid history page' using errcode = '22023';
  end if;

  with assigned as (
    select o.id from public.orders o
    where o.pharmacist_id = v_actor and (p_order_id is null or o.id = p_order_id)
    union
    select h.order_id from public.order_pharmacy_history h
    where h.pharmacist_id = v_actor
      and (p_order_id is null or h.order_id = p_order_id)
  ), entries as (
    select o.id, private.order_code(o) as code, o.user_id,
           case
             when o.pharmacist_id = v_actor
               then coalesce(h.closed_at, o.delivered_at, h.routed_at, o.routed_at, o.created_at)
             else coalesce(h.closed_at, h.routed_at, o.created_at)
           end as occurred_at,
           case
             when h.outcome in ('REFUSED', 'TIMEOUT', 'TRANSFERRED') then 'TRANSFERRED'
             when h.outcome in ('CANCELLED', 'DELIVERED') then h.outcome
             when o.pharmacist_id = v_actor then o.status
             else 'TRANSFERRED'
           end as status,
           h.outcome, coalesce(h.reason, case when o.pharmacist_id = v_actor
                                              then o.cancel_reason end) as reason,
           coalesce(p.gross_vnd, case when o.pharmacist_id = v_actor
                                      then o.total_vnd end) as total_vnd,
           p.commission_rate, p.commission_vnd, p.status as payout_status,
           case p.status when 'PAID' then p.net_vnd when 'NO_ACCOUNT' then 0 end
             as paid_out_vnd
    from assigned a
    join public.orders o on o.id = a.id
    left join public.order_pharmacy_history h
      on h.order_id = o.id and h.pharmacist_id = v_actor
    left join public.order_payouts p
      on p.order_id = o.id and p.pharmacist_id = v_actor
  ), limited as (
    select *
    from entries e
    where (p_month is null or (
      e.occurred_at >= (v_month at time zone 'Asia/Ho_Chi_Minh')
      and e.occurred_at < ((v_month + interval '1 month') at time zone 'Asia/Ho_Chi_Minh')
    ))
      and (p_before_at is null or (e.occurred_at, e.id) < (p_before_at, p_before_id))
    order by e.occurred_at desc, e.id desc
    limit p_limit + 1
  ), numbered as (
    select *, row_number() over (order by occurred_at desc, id desc) as position
    from limited
  )
  select jsonb_build_object(
    'items', coalesce(jsonb_agg(jsonb_build_object(
      'id', n.id, 'code', n.code, 'occurredAt', n.occurred_at,
      'customerName', substring(rtrim(u.full_name, E' \t\n\r') from '[^[:space:]]+$'),
      'status', n.status, 'outcome', n.outcome, 'reason', n.reason,
      'totalVnd', n.total_vnd, 'commissionRate', n.commission_rate,
      'commissionVnd', n.commission_vnd, 'payoutStatus', n.payout_status,
      'paidOutVnd', n.paid_out_vnd
    ) order by n.position) filter (where n.position <= p_limit), '[]'::jsonb),
    'next', case when count(*) > p_limit then (
      select jsonb_build_object('occurredAt', occurred_at, 'id', id)
      from numbered where position = p_limit
    ) end
  ) into v_result
  from numbered n
  join public.users u on u.id = n.user_id;

  return v_result;
end;
$$;

revoke all on function public.get_pharmacist_order_history(date, timestamptz, uuid, integer, uuid)
  from public, anon, authenticated;
grant execute on function public.get_pharmacist_order_history(date, timestamptz, uuid, integer, uuid)
  to authenticated;

notify pgrst, 'reload schema';
commit;
