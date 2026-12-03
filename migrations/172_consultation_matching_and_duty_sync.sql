begin;

create or replace function private.quick_candidates(p_patient uuid, p_mode text, p_max_fee integer, p_request uuid)
returns table (pharmacist_id uuid, free boolean, fee_vnd integer)
language sql volatile security definer set search_path = ''
as $$
  select p.user_id, f.free, p.consultation_fee_vnd
    from public.pharmacist_profiles p
    join public.users u on u.id = p.user_id
   cross join lateral (select p.consultation_fee_vnd = 0 or p.accepts_free_sessions as free) f
   where p.user_id <> p_patient
     and private.plan_pharmacist_ok(p.user_id, true)
     and (p_request is null or not exists (
           select 1 from public.plan_call_request_rejections j
            where j.request_id = p_request and j.pharmacist_id = p.user_id))
     and (p_mode is distinct from 'FREE' or f.free)
     and (p_mode is distinct from 'PAID' or not f.free)
     and (p_max_fee is null or (not f.free and p.consultation_fee_vnd <= p_max_fee))
     and not exists (
           select 1 from public.consultation_sessions s
            where s.pharmacist_id = p.user_id and s.status = 'ACTIVE'
              and s.order_id is null and s.prescription_purchase_id is null)
   order by f.free desc,
     case when f.free then 0 else p.consultation_fee_vnd end,
     coalesce(u.rating_avg, 0) desc,
     random()
$$;

-- After a free request exhausts its offers, quote paid service explicitly. Fresh searches still start with free.
create or replace function public.consultation_paid_fallback_quote(p_actor uuid)
returns jsonb language plpgsql volatile security definer set search_path = ''
as $$
declare
  v_pharmacist uuid;
begin
  if not exists (select 1 from public.users where id = p_actor and deleted_at is null
    and role in ('PATIENT', 'USER', 'HOST', 'MEMBER')) then
    return jsonb_build_object('code', 4007, 'httpStatus', 403, 'message', 'patient account required');
  end if;
  select pharmacist_id into v_pharmacist
    from private.quick_candidates(p_actor, 'PAID', null, null) limit 1;
  if v_pharmacist is null then
    return jsonb_build_object('code', 4004, 'httpStatus', 409, 'message', 'pharmacist unavailable');
  end if;
  return public.consultation_price_quote(p_actor, v_pharmacist);
end;
$$;
revoke all on function public.consultation_paid_fallback_quote(uuid) from public, anon, authenticated;
grant execute on function public.consultation_paid_fallback_quote(uuid) to service_role;

-- An uncached read of the public, on-duty cards for the visible customer tab.
create or replace function public.consultation_on_duty()
returns jsonb language sql stable security definer set search_path = ''
as $$
  select coalesce(jsonb_agg(jsonb_build_object(
    'id', p.user_id, 'name', u.full_name, 'onDuty', true,
    'specialties', coalesce(p.specialties, '{}'::text[]),
    'rating', coalesce(u.rating_avg, 0), 'ratingCount', coalesce(u.rating_count, 0),
    'yearsExperience', p.years_experience, 'avatarUrl', u.avatar_url,
    'pharmacyName', f.name, 'pharmacyAddress', f.address,
    'fee', jsonb_build_object('feeVnd', p.consultation_fee_vnd, 'priceVersion', p.consultation_fee_version)
  ) order by coalesce(u.rating_avg, 0) desc, p.user_id), '[]'::jsonb)
  from public.pharmacist_profiles p
  join public.users u on u.id = p.user_id
  left join public.pharmacies f on f.pharmacist_id = p.user_id
  where p.on_duty and private.plan_pharmacist_ok(p.user_id, true)
    and exists (select 1 from public.users actor
      where actor.id = (select auth.uid()) and actor.deleted_at is null
        and actor.role in ('PATIENT', 'USER', 'HOST', 'MEMBER', 'PHARMACIST'));
$$;
revoke all on function public.consultation_on_duty() from public, anon, authenticated;
grant execute on function public.consultation_on_duty() to authenticated;

notify pgrst, 'reload schema';
commit;
