begin;

-- Reuse the inbox projection for the one toa attached to an authorized session.
create function private.prescription_purchase_rows(p_queue boolean, p_session uuid, p_request uuid)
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
          'drugs', coalesce((
            select jsonb_agg(case when private.prescription_counter_only(l.drug)
              then (l.drug - 'unitPriceVnd') || jsonb_build_object('classification', 'ETC')
              else l.drug end order by l.n)
            from jsonb_array_elements(r.drugs) with ordinality as l(drug, n)
          ), '[]'::jsonb), 'reviewNote', r.review_note, 'sessionId', r.session_id,
          'quoteDeliveryFeeVnd', r.quote_delivery_fee_vnd, 'counterAddress', r.counter_address,
          'pharmacy', case when r.status = 'REVIEWED' or (p_queue and r.pharmacist_id = v_user) then (
            select jsonb_build_object('name', p.name, 'address', p.address)
            from public.pharmacies p where p.pharmacist_id = r.pharmacist_id
              and nullif(btrim(p.address), '') is not null
            order by p.name, p.address limit 1
          ) end)
      else '{}'::jsonb end order by r.priority, r.queue_time, r.created_at desc), '[]'::jsonb)
    from (
      select q.*,
        case when p_queue then nullif(btrim(u.full_name), '') end as patient_name,
        case
        when not p_queue then 0
        when q.pharmacist_id = v_user and q.status = 'REVIEWING' then 0
        when q.pharmacist_id is null then 1
        else 2 end as priority,
        case when p_queue and q.pharmacist_id is null then q.created_at end as queue_time
      from private.prescription_purchase_requests q
      join public.users u on u.id = q.patient_id
      where (p_request is null or q.id = p_request)
        and (p_session is null or (q.session_id = p_session and q.pharmacist_id = v_user))
        and case when p_queue then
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
revoke all on function private.prescription_purchase_rows(boolean,uuid,uuid) from public, anon, authenticated;

create or replace function public.prescription_purchase_list(p_queue boolean default false)
returns jsonb language sql stable security definer set search_path = '' as $$
  select private.prescription_purchase_rows(p_queue, null, null);
$$;

create function public.prescription_purchase_for_session(p_session uuid)
returns jsonb language sql stable security definer set search_path = '' as $$
  select private.prescription_purchase_rows(true, p_session, null) -> 0
  where p_session is not null;
$$;

create function public.prescription_purchase_claim_and_open(p_id uuid)
returns jsonb language plpgsql security definer set search_path = '' as $$
declare v_details jsonb;
begin
  perform public.prescription_purchase_claim(p_id);
  v_details := private.prescription_purchase_rows(true, null, p_id) -> 0;
  if nullif(v_details ->> 'sessionId', '') is null then
    raise exception 'conflict: could not open the assigned prescription';
  end if;
  return v_details;
end;
$$;

revoke all on function public.prescription_purchase_for_session(uuid),
  public.prescription_purchase_claim_and_open(uuid) from public, anon;
grant execute on function public.prescription_purchase_for_session(uuid),
  public.prescription_purchase_claim_and_open(uuid) to authenticated;

create or replace function dfoi_consultation.session_dto(s public.consultation_sessions, p_now timestamptz)
returns jsonb language sql stable set search_path = '' as $$
  select jsonb_build_object('id', s.id, 'patientId', s.patient_id, 'pharmacistId', s.pharmacist_id,
    'patientName', (select u.full_name from public.users u where u.id = s.patient_id),
    'patientAvatarUrl', (select u.avatar_url from public.users u
      where u.id = s.patient_id and u.deleted_at is null),
    'pharmacistName', (select u.full_name from public.users u where u.id = s.pharmacist_id),
    'pharmacistAvatarUrl', (select u.avatar_url from public.users u
      where u.id = s.pharmacist_id and u.deleted_at is null),
    'topic', s.topic, 'requestNote', s.request_note,
    'prescriptionPurchaseId', s.prescription_purchase_id,
    'videoAllowed', coalesce(private.consultation_video_allowed(s), false),
    'autoVoice', s.auto_voice and not exists (select 1 from public.call_records c where c.session_id = s.id),
    'status', case when s.status = 'PENDING' and dfoi_consultation.request_expired(s.created_at,p_now)
      then 'EXPIRED' else s.status end,
    'createdAt', s.created_at, 'acceptedAt', s.accepted_at,
    'endedAt', case when s.status = 'PENDING' and dfoi_consultation.request_expired(s.created_at,p_now)
      then s.created_at + interval '15 minutes' else s.ended_at end,
    'endedBy', s.ended_by, 'cancelledBy', s.cancelled_by, 'expiresAt', s.created_at + interval '15 minutes');
$$;

notify pgrst, 'reload schema';
commit;
