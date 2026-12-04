-- 176 · DFOI-495: files on the booking note for plan-call and free (0₫) bookings.
--
-- Before: S55 attached files only to PAID bookings (the files hang off the payment through
-- link_consultation_note_attachments, 085). A booking made with a plan call or with a 0₫ pharmacist
-- (plan_booking_create, 106/134) has no payment, so S55 hid the picker.
--
-- Now:
--   1. consultation_attachments.booking_id: a file can belong to a booking. One target per file still
--      (consultation_attachments_one_target counts booking_id too). The client cannot set it (no INSERT
--      grant on the column, and the insert policy requires it null).
--   2. plan_booking_create reads optional p_arguments.attachmentIds (0–5 uuids) and links them in the same
--      transaction, only after the booking was created. A failed booking (4101 slot taken, 4002 no quota,
--      4102 three open bookings…) returns before the link, so no file is linked and the app keeps them.
--      Only the caller's own files that are not linked yet can be linked; a file still on one of the
--      caller's own unconverted payments (paid checkout opened then abandoned) moves to the booking, like
--      link_consultation_note_attachments does between payments. A bad id raises `invalid:` (BE → 400)
--      and the whole booking rolls back.
--   3. consultation_note_attachments(session, booking) and private.consultation_attachment_readable
--      (storage SELECT policy) also resolve files linked by booking_id: patient and pharmacist of the
--      booking see them on p47, and in the chat once the booking became a session.
--   4. cleanup_orphan_consultation_attachments (161) keeps booking-linked files.
--
-- Bodies are the live functions of 04/12/2026 with only the booking parts added.
-- Run before deploying the BE that sends attachmentIds. Old BE / old app keep working (the key is optional).
-- Run after 085, 106, 134, 161. Re-runnable.
begin;

alter table public.consultation_attachments
  add column if not exists booking_id uuid references public.consultation_bookings(id) on delete set null;

create index if not exists consultation_attachments_booking_idx
  on public.consultation_attachments (booking_id) where booking_id is not null;

alter table public.consultation_attachments drop constraint if exists consultation_attachments_one_target;
alter table public.consultation_attachments add constraint consultation_attachments_one_target
  check (num_nonnulls(payment_id, message_id, plan_request_id, booking_id) <= 1);

grant select (booking_id) on public.consultation_attachments to authenticated;

drop policy if exists "consultation attachments insert own" on public.consultation_attachments;
create policy "consultation attachments insert own" on public.consultation_attachments
  for insert to authenticated
  with check (owner_id = (select auth.uid()) and payment_id is null and message_id is null
              and plan_request_id is null and booking_id is null
              and exists (select 1 from storage.objects o
                           where o.bucket_id = 'consultation-attachments' and o.name = storage_path));

-- Links p_ids to a booking the actor just created. Raises `invalid:` on any id it may not link.
create or replace function private.link_booking_attachments(p_actor uuid, p_booking uuid, p_ids jsonb)
returns integer
language plpgsql security definer set search_path = '' as $$
declare
  v_ids uuid[];
  v_ok  integer;
begin
  if p_ids is null or jsonb_typeof(p_ids) = 'null' then return 0; end if;
  if jsonb_typeof(p_ids) <> 'array' then raise exception 'invalid: attachmentIds must be a list'; end if;
  begin
    v_ids := array(select distinct x::uuid from jsonb_array_elements_text(p_ids) x where x is not null);
  exception when invalid_text_representation then
    raise exception 'invalid: unknown or already used attachment';
  end;
  if cardinality(v_ids) = 0 then return 0; end if;
  if cardinality(v_ids) > 5 then raise exception 'invalid: 1 to 5 attachments'; end if;
  select count(*) into v_ok from public.consultation_attachments a
   where a.id = any(v_ids) and a.owner_id = p_actor
     and a.message_id is null and a.plan_request_id is null and a.booking_id is null
     and (a.payment_id is null
          or exists (select 1 from public.payments op
                      where op.id = a.payment_id and op.patient_id = p_actor
                        and op.session_id is null and op.booking_id is null
                        and op.status in ('PENDING', 'FAILED', 'CANCELLED')));
  if v_ok <> cardinality(v_ids) then raise exception 'invalid: unknown or already used attachment'; end if;
  update public.consultation_attachments set payment_id = null, booking_id = p_booking where id = any(v_ids);
  return cardinality(v_ids);
end;
$$;
revoke all on function private.link_booking_attachments(uuid, uuid, jsonb) from public, anon, authenticated;

create or replace function public.plan_booking_create(p_actor uuid, p_arguments jsonb)
returns jsonb
language plpgsql security definer set search_path = '' as $$
declare
  v_res jsonb;
  v_quote jsonb;
  v_id uuid;
  v_free boolean := false;
  v_quoted boolean := p_arguments ? 'priceVersion';
begin
  if v_quoted then
    v_quote := private.check_consultation_quote(p_actor, (p_arguments->>'pharmacistId')::uuid,
      (p_arguments->>'priceVersion')::bigint, false);
    if v_quote ->> 'code' <> '0' then return v_quote; end if;
    v_free := (v_quote #>> '{data,free}')::boolean;
  end if;
  if not v_free and public.consultation_call_source(p_actor) ->> 'source' is distinct from 'GROUP_QUOTA' then
    return jsonb_build_object('code',4002,'httpStatus',403,'message','payment required');
  end if;
  begin
    v_res := public.consultation_booking_api('create', p_actor, p_arguments);
    if (v_res ->> 'code')::integer <> 0 then
      return v_res;
    end if;
    v_id := (v_res #>> '{data,booking,id}')::uuid;
    if not v_free then
      v_res := jsonb_set(v_res, '{data,quota}', private.quota_hold_booking(p_actor, v_id));
    end if;
    if v_quoted then
      update public.consultation_bookings set consultation_mode = case when v_free then 'FREE' else 'PLAN' end
       where id = v_id;
    end if;
    -- 176 (DFOI-495): files of the booking note, same transaction as the booking.
    perform private.link_booking_attachments(p_actor, v_id, p_arguments -> 'attachmentIds');
  exception when others then
    if sqlerrm like 'conflict: no quota left%' or sqlerrm like 'forbidden: member not allowed%' then
      return jsonb_build_object('code',4002,'httpStatus',403,'message','payment required');
    end if;
    raise;
  end;
  return v_res;
end;
$$;

-- 085 body + `a.booking_id is null`: a file already on a booking is "already used" for a payment too
-- (without it the one_target check would raise a raw constraint error instead of `invalid:`).
create or replace function public.link_consultation_note_attachments(p_payment uuid, p_ids uuid[])
returns integer
language plpgsql security definer set search_path = '' as $$
declare
  v_uid uuid := auth.uid();
  v_pay public.payments%rowtype;
  v_ids uuid[] := array(select distinct x from unnest(coalesce(p_ids, '{}')) x where x is not null);
  v_ok  integer;
begin
  if v_uid is null then raise exception 'forbidden: sign in required' using errcode = '42501'; end if;
  if cardinality(v_ids) not between 1 and 5 then raise exception 'invalid: 1 to 5 attachments'; end if;
  select * into v_pay from public.payments where id = p_payment for update;
  if not found or v_pay.patient_id <> v_uid or v_pay.purpose <> 'CONSULTATION' then
    raise exception 'forbidden: not your consultation payment' using errcode = '42501';
  end if;
  if v_pay.status <> 'PENDING' or v_pay.session_id is not null or v_pay.booking_id is not null then
    raise exception 'conflict: payment is no longer pending';
  end if;
  select count(*) into v_ok from public.consultation_attachments a
   where a.id = any(v_ids) and a.owner_id = v_uid and a.message_id is null and a.booking_id is null
     and (a.payment_id is null or a.payment_id = p_payment
          or exists (select 1 from public.payments op
                      where op.id = a.payment_id and op.patient_id = v_uid
                        and op.session_id is null and op.booking_id is null
                        and op.status in ('PENDING', 'FAILED', 'CANCELLED')));
  if v_ok <> cardinality(v_ids) then raise exception 'invalid: unknown or already used attachment'; end if;
  if (select count(*) from public.consultation_attachments
       where payment_id = p_payment and not (id = any(v_ids))) + cardinality(v_ids) > 5 then
    raise exception 'invalid: 1 to 5 attachments';
  end if;
  update public.consultation_attachments set payment_id = p_payment where id = any(v_ids);
  return cardinality(v_ids);
end;
$$;

create or replace function public.consultation_note_attachments(p_session uuid default null, p_booking uuid default null)
returns jsonb
language plpgsql stable security definer set search_path = '' as $$
declare
  v_uid uuid := auth.uid();
  v_pay uuid;
  v_req uuid;
  v_book uuid;
begin
  if p_booking is not null then
    select b.id, (select p.id from public.payments p where p.booking_id = b.id)
      into v_book, v_pay
      from public.consultation_bookings b
     where b.id = p_booking and v_uid in (b.patient_id, b.pharmacist_id);
  elsif p_session is not null then
    select coalesce(
             (select p.id from public.payments p where p.session_id = s.id and p.purpose = 'CONSULTATION'),
             (select p.id from public.consultation_bookings b join public.payments p on p.booking_id = b.id
               where b.session_id = s.id)),
           (select r.id from public.plan_call_requests r where r.session_id = s.id),
           (select b.id from public.consultation_bookings b where b.session_id = s.id)
      into v_pay, v_req, v_book
      from public.consultation_sessions s
     where s.id = p_session and v_uid in (s.patient_id, s.pharmacist_id);
  end if;
  if v_pay is null and v_req is null and v_book is null then return '[]'::jsonb; end if;
  return coalesce((select jsonb_agg(private.consultation_attachment_dto(a) order by a.created_at, a.id)
                     from public.consultation_attachments a
                    where (v_pay is not null and a.payment_id = v_pay)
                       or (v_req is not null and a.plan_request_id = v_req)
                       or (v_book is not null and a.booking_id = v_book)), '[]'::jsonb);
end;
$$;

create or replace function private.consultation_attachment_readable(p_path text)
returns boolean
language sql stable security definer set search_path = '' as $$
  select exists (
    select 1 from public.consultation_attachments a
      left join public.payments p on p.id = a.payment_id
      left join public.consultation_sessions ps on ps.id = p.session_id
      left join public.consultation_bookings pb on pb.id = p.booking_id
      left join public.chat_messages m on m.id = a.message_id
      left join public.consultation_sessions ms on ms.id = m.session_id
      left join public.plan_call_requests r on r.id = a.plan_request_id
      left join public.consultation_sessions rs on rs.id = r.session_id
      left join public.consultation_bookings ab on ab.id = a.booking_id
     where a.storage_path = p_path
       and (a.owner_id = auth.uid()
            or auth.uid() in (ps.patient_id, ps.pharmacist_id)
            or auth.uid() in (pb.patient_id, pb.pharmacist_id)
            or auth.uid() in (ms.patient_id, ms.pharmacist_id)
            or auth.uid() in (rs.patient_id, rs.pharmacist_id)
            or auth.uid() in (ab.patient_id, ab.pharmacist_id)));
$$;

create or replace function public.cleanup_orphan_consultation_attachments(p_older_than interval default '24:00:00'::interval)
returns integer
language plpgsql security definer set search_path = '' as $$
declare
  v_paths   text[];
  v_deleted integer := 0;
begin
  with orphans as (
    select id, storage_path
      from public.consultation_attachments
     where payment_id is null
       and message_id is null
       and plan_request_id is null
       and booking_id is null
       and created_at < now() - p_older_than
     order by created_at
     limit 200
     for update skip locked
  ),
  removed as (
    delete from public.consultation_attachments a
     using orphans o
     where a.id = o.id
    returning o.storage_path
  )
  select coalesce(array_agg(storage_path), '{}'), count(*)
    into v_paths, v_deleted
    from removed;

  if v_deleted > 0 then
    delete from storage.objects
     where bucket_id = 'consultation-attachments'
       and name = any(v_paths);
  end if;

  return v_deleted;
end;
$$;

commit;

-- Kiểm (rollback, sau khi chạy):
--   select pg_get_constraintdef(oid) from pg_constraint where conname = 'consultation_attachments_one_target';
--     → num_nonnulls(payment_id, message_id, plan_request_id, booking_id) <= 1
--   select position('booking_id is null' in pg_get_functiondef('public.cleanup_orphan_consultation_attachments(interval)'::regprocedure)) > 0;
--   select position('link_booking_attachments' in pg_get_functiondef('public.plan_booking_create(uuid,jsonb)'::regprocedure)) > 0;
-- Full flow: scripts/consultations/test176.sql (rollback only).
