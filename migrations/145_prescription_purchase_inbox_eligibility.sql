-- Prescription support follows the medicine-order inbox: approved pharmacists
-- on duty can receive requests regardless of their general consultation fees
-- or intake settings. Existing submissions remain in the same queue.
begin;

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
          'drugs', r.drugs, 'reviewNote', r.review_note)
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
declare v_user uuid := auth.uid();
begin
  if not private.plan_pharmacist_ok(v_user, true) then
    raise exception 'forbidden: available pharmacist required';
  end if;
  update private.prescription_purchase_requests
  set pharmacist_id = v_user, status = 'REVIEWING'
  where id = p_id and patient_id <> v_user
    and status in ('WAITING', 'REVIEWING')
    and (pharmacist_id is null or pharmacist_id = v_user);
  if not found then raise exception 'conflict: request already taken'; end if;
end;
$$;

commit;
