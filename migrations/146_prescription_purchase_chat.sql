-- Use the existing consultation workspace for free prescription support.
begin;

alter table public.consultation_sessions add column if not exists prescription_purchase_id uuid
  references private.prescription_purchase_requests(id) on delete cascade;
alter table private.prescription_purchase_requests add column if not exists session_id uuid
  references public.consultation_sessions(id) on delete set null;

create index if not exists consultation_sessions_prescription_purchase
  on public.consultation_sessions (prescription_purchase_id) where prescription_purchase_id is not null;

-- Prescription support, like order support, can run alongside a regular consultation.
drop index if exists public.consultation_sessions_one_active_patient;
create unique index if not exists consultation_sessions_one_active_patient on public.consultation_sessions (patient_id)
  where status = 'ACTIVE' and order_id is null and prescription_purchase_id is null;

create or replace function private.one_active_session()
returns trigger language plpgsql security definer set search_path = '' as $function$
begin
  if new.status <> 'ACTIVE' or new.order_id is not null or new.prescription_purchase_id is not null or (tg_op = 'UPDATE' and old.status = 'ACTIVE') then -- 136
    return new;
  end if;
  -- Khoá theo bệnh nhân tới hết giao dịch: hai lần nhận / vào phiên cùng lúc của cùng một bệnh nhân chạy lần lượt,
  -- lần sau thấy phiên của lần trước. Dược sĩ không bị giới hạn số phiên.
  if new.patient_id is not null then
    perform pg_advisory_xact_lock(hashtextextended('active-session:' || new.patient_id::text, 0));
    if exists (select 1 from public.consultation_sessions s
                where s.patient_id = new.patient_id and s.status = 'ACTIVE' and s.id <> new.id
                  and s.order_id is null and s.prescription_purchase_id is null) then -- 136
      raise exception 'conflict: patient already in another session';
    end if;
  end if;
  return new;
end;
$function$;

-- Preserve the installed bodies and change only their consultation concurrency guards.
do $migration$
declare
  patch record;
  definition text;
begin
  for patch in select * from (values
    ('public.plan_call_create(uuid,uuid,text,text,uuid[])',
      'and order_id is null)', 'and order_id is null and prescription_purchase_id is null)'),
    ('public.quoted_plan_call_create(uuid,uuid,bigint,boolean,text,text,uuid[])',
      'and order_id is null)', 'and order_id is null and prescription_purchase_id is null)'),
    ('public.free_consult_create(uuid,text,text,uuid[])',
      'and order_id is null)', 'and order_id is null and prescription_purchase_id is null)'),
    ('public.create_consultation_payment(uuid,uuid,text,text,timestamptz,text,integer)',
      's.patient_id = p_user and s.status = ''ACTIVE'')',
      's.patient_id = p_user and s.status = ''ACTIVE'' and s.prescription_purchase_id is null)'),
    ('private.confirm_payment_core(text,numeric,text)',
      's.patient_id = v_pay.patient_id and s.status = ''ACTIVE'')',
      's.patient_id = v_pay.patient_id and s.status = ''ACTIVE'' and s.prescription_purchase_id is null)')
  ) as parts(signature, old_guard, new_guard)
  loop
    definition := pg_get_functiondef(patch.signature::regprocedure);
    if strpos(definition, patch.new_guard) > 0 then
      continue;
    end if;
    if strpos(definition, patch.old_guard) = 0 then
      raise exception 'Unexpected consultation guard in %', patch.signature;
    end if;
    execute replace(definition, patch.old_guard, patch.new_guard);
  end loop;
end;
$migration$;

create or replace function private.consultation_video_allowed(p_session public.consultation_sessions)
returns boolean language sql stable security definer set search_path = '' as $$
  select p_session.order_id is null and p_session.prescription_purchase_id is null
    and (p_session.consultation_mode is distinct from 'FREE'
    or public.active_package(p_session.patient_id) in ('FAMILY', 'GOLD')
    or (private.quota_owner(p_session.patient_id) <> p_session.patient_id
        and public.active_package(private.quota_owner(p_session.patient_id)) in ('FAMILY', 'GOLD')
        and private.quota_member_allowed(private.quota_owner(p_session.patient_id), p_session.patient_id)))
$$;
revoke all on function private.consultation_video_allowed(public.consultation_sessions) from public, anon, authenticated;

create or replace function public.prescription_purchase_list(p_queue boolean default false)
returns jsonb language plpgsql stable security definer set search_path = '' as $$
declare v_user uuid := auth.uid();
begin
  if p_queue and not private.plan_pharmacist_ok(v_user, false) then
    raise exception 'forbidden: approved pharmacist required';
  end if;
  return (
    select coalesce(jsonb_agg(jsonb_build_object('id', r.id, 'status', r.status, 'createdAt', r.created_at) ||
      case when r.patient_id = v_user or r.pharmacist_id = v_user then
        jsonb_build_object('imagePath', r.patient_id::text || '/' || r.id::text,
          'drugs', r.drugs, 'reviewNote', r.review_note, 'sessionId', r.session_id)
      else '{}'::jsonb end order by r.priority, r.queue_time, r.created_at desc), '[]'::jsonb)
    from (
      select q.*, case
        when not p_queue then 0
        when q.pharmacist_id = v_user and q.status = 'REVIEWING' then 0
        when q.pharmacist_id is null then 1
        else 2 end as priority,
        case when p_queue and q.pharmacist_id is null then q.created_at end as queue_time
      from private.prescription_purchase_requests q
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

create or replace function public.prescription_purchase_claim(p_id uuid)
returns void language plpgsql security definer set search_path = '' as $$
declare
  v_user uuid := auth.uid();
  v_request private.prescription_purchase_requests%rowtype;
  v_session uuid;
  v_now timestamptz := now();
begin
  if not private.plan_pharmacist_ok(v_user, true) then
    raise exception 'forbidden: available pharmacist required';
  end if;
  update private.prescription_purchase_requests
  set pharmacist_id = v_user, status = 'REVIEWING'
  where id = p_id and patient_id <> v_user
    and status in ('WAITING', 'REVIEWING')
    and (pharmacist_id is null or pharmacist_id = v_user)
  returning * into v_request;
  if not found then raise exception 'conflict: request already taken'; end if;
  if v_request.session_id is not null then return; end if;

  insert into public.consultation_sessions
    (patient_id, pharmacist_id, status, created_at, accepted_at, topic, free, prescription_purchase_id)
  values (v_request.patient_id, v_user, 'ACTIVE', v_now, v_now, 'Tư vấn toa thuốc', true, v_request.id)
  returning id into v_session;
  update private.prescription_purchase_requests set session_id = v_session where id = p_id;
end;
$$;

create or replace function public.prescription_purchase_release(p_id uuid)
returns void language plpgsql security definer set search_path = '' as $$
begin
  update private.prescription_purchase_requests
  set pharmacist_id = null, status = 'WAITING', session_id = null
  where id = p_id and pharmacist_id = auth.uid() and status = 'REVIEWING';
  if not found then raise exception 'conflict: request not assigned'; end if;
end;
$$;

create or replace function private.prescription_purchase_close_chat()
returns trigger language plpgsql security definer set search_path = '' as $$
begin
  perform private.end_order_chat(old.session_id, now());
  return new;
end;
$$;

revoke all on function private.prescription_purchase_close_chat() from public, anon, authenticated;
drop trigger if exists prescription_purchase_close_chat on private.prescription_purchase_requests;
create trigger prescription_purchase_close_chat
  after update of status on private.prescription_purchase_requests
  for each row when (old.status = 'REVIEWING' and new.status <> 'REVIEWING' and old.session_id is not null)
  execute function private.prescription_purchase_close_chat();

-- Give prescriptions already being processed a room as well.
with rooms as (
  insert into public.consultation_sessions
    (patient_id, pharmacist_id, status, created_at, accepted_at, topic, free, prescription_purchase_id)
  select r.patient_id, r.pharmacist_id, 'ACTIVE', now(), now(), 'Tư vấn toa thuốc', true, r.id
  from private.prescription_purchase_requests r
  where r.status = 'REVIEWING' and r.pharmacist_id is not null and r.session_id is null
    and private.plan_pharmacist_ok(r.pharmacist_id, false)
  returning id, prescription_purchase_id
)
update private.prescription_purchase_requests r
set session_id = rooms.id
from rooms where r.id = rooms.prescription_purchase_id;

commit;
