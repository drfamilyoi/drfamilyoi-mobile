-- The inbox is written in the same transaction as the request. The existing
-- orders-routing job delivers device pushes from the private queue.
begin;

-- Validate the chat schema up front. PL/pgSQL may otherwise only resolve
-- the list query's column references when the app first calls the function.
do $migration$
begin
  if not exists (
    select 1 from pg_attribute
    where attrelid = 'private.prescription_purchase_requests'::regclass
      and attname = 'session_id' and not attisdropped
  ) then
    raise exception 'Apply 146_prescription_purchase_chat before migration 148';
  end if;
end;
$migration$;

create table if not exists private.prescription_purchase_push_queue (
  notification_id uuid primary key references public.notifications(id) on delete cascade,
  prescription_id uuid not null references private.prescription_purchase_requests(id) on delete cascade,
  available_at timestamptz not null default now(),
  lease_id uuid
);
alter table private.prescription_purchase_push_queue enable row level security;
create index if not exists prescription_purchase_push_available
  on private.prescription_purchase_push_queue (available_at);

create or replace function private.prescription_purchase_notify()
returns trigger language plpgsql security definer set search_path = '' as $$
begin
  with notices as (
    insert into public.notifications (user_id, category, type, title, body, data)
    select p.user_id, 'GENERAL', 'PRESCRIPTION_PURCHASE_NEW', 'Có toa thuốc cần tư vấn',
      'Mở hàng đợi để xem và tiếp nhận yêu cầu.',
      jsonb_build_object('prescriptionId', new.id, 'recipientId', p.user_id)
    from public.pharmacist_profiles p
    where p.user_id <> new.patient_id and p.on_duty
      and private.plan_pharmacist_ok(p.user_id, true)
    returning id
  )
  insert into private.prescription_purchase_push_queue (notification_id, prescription_id)
  select id, new.id from notices;
  return new;
end;
$$;
revoke all on function private.prescription_purchase_notify() from public, anon, authenticated;
drop trigger if exists prescription_purchase_notify on private.prescription_purchase_requests;
create trigger prescription_purchase_notify after insert on private.prescription_purchase_requests
  for each row when (new.status = 'WAITING') execute function private.prescription_purchase_notify();

create or replace function public.prescription_purchase_claim_pushes()
returns jsonb language sql security definer set search_path = '' as $$
  with batch as (
    select q.notification_id
    from private.prescription_purchase_push_queue q
    where q.available_at <= now()
    order by q.available_at, q.notification_id
    limit 20
    for update skip locked
  ), leased as (
    update private.prescription_purchase_push_queue q
    set lease_id = gen_random_uuid(), available_at = now() + interval '10 minutes'
    from batch where q.notification_id = batch.notification_id
    returning q.*
  )
  select coalesce(jsonb_agg(jsonb_build_object(
    'id', n.id, 'leaseId', l.lease_id, 'recipientId', n.user_id,
    'prescriptionId', l.prescription_id, 'type', n.type, 'title', n.title, 'body', n.body,
    'tokens', case when r.status = 'WAITING' and r.pharmacist_id is null
      and private.plan_pharmacist_ok(n.user_id, true) then private.user_push_tokens(n.user_id) else '[]'::jsonb end
  )), '[]'::jsonb)
  from leased l
  join public.notifications n on n.id = l.notification_id
  join private.prescription_purchase_requests r on r.id = l.prescription_id;
$$;

create or replace function public.prescription_purchase_ack_push(p_notification uuid, p_lease uuid)
returns void language sql security definer set search_path = '' as $$
  delete from private.prescription_purchase_push_queue
    where notification_id = p_notification and lease_id = p_lease;
$$;

revoke all on function public.prescription_purchase_claim_pushes(),
  public.prescription_purchase_ack_push(uuid,uuid) from public, anon, authenticated;
grant execute on function public.prescription_purchase_claim_pushes(),
  public.prescription_purchase_ack_push(uuid,uuid) to service_role;

create or replace function public.prescription_purchase_list(p_queue boolean default false)
returns jsonb language plpgsql stable security definer set search_path = '' as $$
declare v_user uuid := auth.uid();
begin
  if p_queue and not private.plan_pharmacist_ok(v_user, false) then
    raise exception 'forbidden: approved pharmacist required';
  end if;
  return (
    select coalesce(jsonb_agg(jsonb_build_object('id', r.id, 'status', r.status, 'createdAt', r.created_at) ||
      case when p_queue then jsonb_build_object('patientName', r.patient_name,
        'drugCount', jsonb_array_length(r.drugs)) else '{}'::jsonb end ||
      case when r.patient_id = v_user or r.pharmacist_id = v_user then
        jsonb_build_object('imagePath', r.patient_id::text || '/' || r.id::text,
          'drugs', r.drugs, 'reviewNote', r.review_note, 'sessionId', r.session_id)
      else '{}'::jsonb end order by r.priority, r.queue_time, r.created_at desc), '[]'::jsonb)
    from (
      select q.*,
        case when not p_queue then null
             when q.pharmacist_id = v_user then nullif(btrim(u.full_name), '')
             else nullif(regexp_replace(btrim(u.full_name), '^.*[[:space:]]+', ''), '')
        end as patient_name,
        case
        when not p_queue then 0
        when q.pharmacist_id = v_user and q.status = 'REVIEWING' then 0
        when q.pharmacist_id is null then 1
        else 2 end as priority,
        case when p_queue and q.pharmacist_id is null then q.created_at end as queue_time
      from private.prescription_purchase_requests q
      join public.users u on u.id = q.patient_id
      where case when p_queue then
        q.pharmacist_id = v_user or
        (q.patient_id <> v_user and q.pharmacist_id is null and q.status in ('WAITING', 'REVIEWING')
          and private.plan_pharmacist_ok(v_user, true))
      else q.patient_id = v_user end
      order by priority, queue_time, q.created_at desc
      limit 100
    ) r
  );
end;
$$;

commit;
