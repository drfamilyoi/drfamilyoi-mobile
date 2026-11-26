-- DFOI-473. Bounded closed history for the pharmacist workspace.
-- Keep the existing consultation_booking_api and all existing callers intact.
begin;

create function public.consultation_closed_booking_page(
  p_actor uuid,
  p_sort text default 'startsAt',
  p_after uuid default null,
  p_limit integer default 24
)
returns jsonb
language plpgsql stable security definer set search_path = ''
as $$
declare
  v_now timestamptz := statement_timestamp();
  v_after_at timestamptz;
  v_items jsonb;
  v_next uuid;
begin
  if p_sort is null or p_sort not in ('startsAt', 'createdAt')
     or p_limit is null or p_limit < 1 or p_limit > 50 then
    return jsonb_build_object('code', 4001, 'httpStatus', 400, 'message', 'invalid page');
  end if;
  if not exists (
    select 1 from public.users u
    where u.id = p_actor and u.role = 'PHARMACIST' and u.deleted_at is null
  ) then
    return jsonb_build_object('code', 4007, 'httpStatus', 403, 'message', 'pharmacist required');
  end if;

  if p_after is not null then
    select case p_sort when 'createdAt' then b.created_at else b.starts_at end
    into v_after_at
    from public.consultation_bookings b
    where b.id = p_after and b.pharmacist_id = p_actor
      and dfoi_consultation.booking_status(b, v_now) in ('REJECTED', 'EXPIRED', 'CANCELLED');
    if not found then
      return jsonb_build_object('code', 4001, 'httpStatus', 400, 'message', 'invalid booking cursor');
    end if;
  end if;

  with limited as (
    select b as booking, b.id,
           case p_sort when 'createdAt' then b.created_at else b.starts_at end as sort_at
    from public.consultation_bookings b
    where b.pharmacist_id = p_actor
      and dfoi_consultation.booking_status(b, v_now) in ('REJECTED', 'EXPIRED', 'CANCELLED')
      and (p_after is null or
           (case p_sort when 'createdAt' then b.created_at else b.starts_at end, b.id)
             > (v_after_at, p_after))
    order by sort_at, b.id
    limit p_limit + 1
  ), numbered as (
    select *, row_number() over (order by sort_at, id) as position
    from limited
  )
  select coalesce(
           jsonb_agg(dfoi_consultation.booking_dto(booking, p_actor, v_now) order by position)
             filter (where position <= p_limit),
           '[]'::jsonb
         ),
         case when count(*) > p_limit then (array_agg(id order by position))[p_limit] end
  into v_items, v_next
  from numbered;

  return jsonb_build_object(
    'code', 0, 'httpStatus', 200, 'message', 'OK',
    'data', jsonb_build_object('items', v_items, 'serverNow', v_now, 'nextCursor', v_next)
  );
end;
$$;

revoke all on function public.consultation_closed_booking_page(uuid, text, uuid, integer)
  from public, anon, authenticated;
grant execute on function public.consultation_closed_booking_page(uuid, text, uuid, integer)
  to service_role;

notify pgrst, 'reload schema';
commit;
