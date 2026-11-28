begin;

create function public.admin_pharmacy_summary()
returns jsonb language sql stable set search_path = '' as $$
  select jsonb_build_object(
    'active', count(*) filter (where is_active),
    'inactive', count(*) filter (where not is_active),
    'needsDetails', count(*) filter (where is_active and needs_admin_details)
  )
  from public.pharmacy_locations;
$$;

create function public.admin_order_summary(
  p_pharmacy uuid default null,
  p_from timestamptz default null,
  p_until timestamptz default null
)
returns jsonb language sql stable set search_path = '' as $$
  select jsonb_build_object(
    'pending', count(*) filter (where status = 'PENDING'),
    'awaitingPayment', count(*) filter (where status = 'AWAITING_PAYMENT'),
    'cannotFulfil', count(*) filter (where status = 'CANNOT_FULFIL')
  )
  from public.orders
  where status in ('PENDING', 'AWAITING_PAYMENT', 'CANNOT_FULFIL')
    and (p_pharmacy is null or pharmacy_id = p_pharmacy)
    and (p_from is null or created_at >= p_from)
    and (p_until is null or created_at < p_until);
$$;

revoke all on function public.admin_pharmacy_summary(),
  public.admin_order_summary(uuid, timestamptz, timestamptz) from public, anon, authenticated;
grant execute on function public.admin_pharmacy_summary(),
  public.admin_order_summary(uuid, timestamptz, timestamptz) to service_role;

notify pgrst, 'reload schema';
commit;
