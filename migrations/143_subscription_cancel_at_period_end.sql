-- Keep paid entitlements until their original end dates. cancelled_at still
-- represents an immediate termination, including historical and admin actions.
begin;

alter table public.subscriptions
  add column if not exists renewal_cancelled_at timestamptz;

create or replace function public.cancel_subscription(p_user uuid, p_reason text, p_dry_run boolean default false)
returns jsonb
language plpgsql
security definer
set search_path = ''
as $fn$
declare
  v_now timestamptz := transaction_timestamp();
  v_subs jsonb;
  v_end timestamptz;
  v_updated integer := 0;
begin
  if char_length(p_reason) > 500 then
    raise exception 'invalid: reason too long';
  end if;

  -- Serialize with subscription activation and concurrent cancellation.
  perform 1 from public.users where id = p_user for update;

  select jsonb_agg(jsonb_build_object('package', s.package, 'packageName', k.name,
           'startsAt', s.starts_at, 'endsAt', s.ends_at) order by s.starts_at),
         max(s.ends_at)
    into v_subs, v_end
    from public.subscriptions s
    join public.subscription_packages k on k.code = s.package
   where s.user_id = p_user
     and s.cancelled_at is null
     and s.ends_at > v_now;

  if v_subs is null then
    raise exception 'conflict: no active subscription';
  end if;

  if not p_dry_run then
    update public.subscriptions s
       set renewal_cancelled_at = v_now,
           cancel_reason = nullif(btrim(p_reason), '')
     where s.user_id = p_user
       and s.cancelled_at is null
       and s.renewal_cancelled_at is null
       and s.ends_at > v_now;
    get diagnostics v_updated = row_count;
  end if;

  return jsonb_build_object(
    'subscriptions', v_subs,
    'endsAt', v_end,
    'changed', v_updated > 0,
    'lockedMembers', '[]'::jsonb,
    'frozenGroups', '[]'::jsonb,
    'bookings', '[]'::jsonb,
    'token', (select fcm_token from public.users where id = p_user)
  );
end;
$fn$;

revoke execute on function public.cancel_subscription(uuid, text, boolean) from public, anon, authenticated;
grant execute on function public.cancel_subscription(uuid, text, boolean) to service_role;

commit;
