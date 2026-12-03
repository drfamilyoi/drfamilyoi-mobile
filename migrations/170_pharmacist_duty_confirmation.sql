-- Apply after 169. Install the updated app for pharmacists when cutting over:
-- existing device-less shifts are closed once and the app starts device-bound shifts through the RPC.
begin;

alter table public.pharmacist_profiles
  add column if not exists duty_device_id text,
  add column if not exists duty_session_id uuid,
  add column if not exists duty_confirm_at timestamptz,
  add column if not exists duty_reminded_at timestamptz;

update public.pharmacist_profiles set on_duty = false
 where on_duty and duty_confirm_at is null;

revoke update (on_duty) on public.pharmacist_profiles from public, anon, authenticated;
revoke select (duty_device_id, duty_session_id, duty_confirm_at, duty_reminded_at),
       update (duty_device_id, duty_session_id, duty_confirm_at, duty_reminded_at)
  on public.pharmacist_profiles from public, anon, authenticated;

create index if not exists pharmacist_duty_due
  on public.pharmacist_profiles (duty_confirm_at) where duty_confirm_at is not null;

-- The deadline gates routing even while the periodic job is between runs.
create or replace function private.pharmacist_receiving(p public.pharmacist_profiles)
returns boolean language sql stable security definer set search_path = ''
as $$
  select coalesce(p.on_duty and not p.suspended and p.duty_confirm_at > statement_timestamp(), false)
    and exists (
      select 1 from auth.sessions s where s.id = p.duty_session_id and s.user_id = p.user_id
        and (s.not_after is null or s.not_after > statement_timestamp())
    );
$$;
revoke all on function private.pharmacist_receiving(public.pharmacist_profiles) from public, anon, authenticated;

-- Retain the installed eligibility, authorization and directory bodies, changing only the duty predicates.
do $migration$
declare
  patch record;
  definition text;
begin
  for patch in select * from (values
    ('private.plan_pharmacist_ok(uuid,boolean)', 'not p_on_duty or p.on_duty is true',
      'not p_on_duty or private.pharmacist_receiving(p)'),
    ('dfoi_consultation.directory_eligible()', 'coalesce(p.on_duty,false)',
      'private.pharmacist_receiving(p)'),
    ('public.consultation_profile_api(text,uuid,jsonb)', '''onDuty'',p.on_duty',
      '''onDuty'',private.pharmacist_receiving(p)'),
    ('dfoi_consultation.request_api(text,uuid,jsonb)', 'not v_pharmacist.on_duty',
      'not private.pharmacist_receiving(v_pharmacist)'),
    ('dfoi_consultation.request_api(text,uuid,jsonb)', 'rating_count, p.on_duty,',
      'rating_count, private.pharmacist_receiving(p) on_duty,'),
    ('dfoi_consultation.pharmacist_request_api(text,uuid,jsonb)', 'v_profile.on_duty is distinct from true',
      'not private.pharmacist_receiving(v_profile)'),
    ('public.create_consultation_payment(uuid,uuid,text,text,timestamptz,text,integer)',
      'p.user_id = p_pharmacist and p.on_duty)', 'p.user_id = p_pharmacist and private.pharmacist_receiving(p))')
  ) as parts(signature, old_fragment, new_fragment)
  loop
    definition := pg_get_functiondef(patch.signature::regprocedure);
    if strpos(definition, patch.new_fragment) > 0 then continue; end if;
    if strpos(definition, patch.old_fragment) = 0 then
      raise exception 'Unexpected duty predicate in %', patch.signature;
    end if;
    execute replace(definition, patch.old_fragment, patch.new_fragment);
  end loop;
end;
$migration$;

create or replace function public.pharmacist_duty(p_device text, p_action text default 'STATUS')
returns jsonb language plpgsql security definer set search_path = ''
as $$
declare
  v_user uuid := auth.uid();
  v_session uuid := (auth.jwt()->>'session_id')::uuid;
  p public.pharmacist_profiles%rowtype;
  v_now timestamptz;
  v_active boolean;
  v_owner boolean;
begin
  if v_user is null or not exists (
    select 1 from auth.sessions s where s.id = v_session and s.user_id = v_user
      and (s.not_after is null or s.not_after > clock_timestamp())
  ) then
    raise exception 'forbidden: Phiên đăng nhập đã hết hạn.';
  end if;
  if p_device is null or length(p_device) not between 8 and 64
     or p_action is null or p_action not in ('STATUS', 'START', 'STOP', 'CONFIRM', 'TAKEOVER') then
    raise exception 'invalid: Thiết bị hoặc thao tác không hợp lệ.';
  end if;

  if p_action = 'STATUS' then
    select * into p from public.pharmacist_profiles where user_id = v_user;
  else
    select * into p from public.pharmacist_profiles where user_id = v_user for update;
  end if;
  v_now := clock_timestamp();
  v_active := coalesce(not p.suspended and p.duty_confirm_at + interval '5 minutes' > v_now, false);
  v_owner := coalesce(p.duty_device_id = p_device and p.duty_session_id = v_session, false);
  if p_action <> 'STATUS' and (p.user_id is null or p.suspended or not exists (
    select 1 from public.users u
      join public.pharmacist_applications a on a.id = p.application_id and a.user_id = u.id
     where u.id = v_user and u.role = 'PHARMACIST' and u.deleted_at is null and a.status = 'APPROVED'
  )) then
    raise exception 'forbidden: Tài khoản dược sĩ không thể đổi ca.';
  end if;

  if p_action = 'STOP' and v_active then
    if not v_owner then raise exception 'conflict: Hãy ra ca trên thiết bị đang giữ ca.'; end if;
    update public.pharmacist_profiles set on_duty = false, duty_device_id = null, duty_session_id = null,
           duty_confirm_at = null, duty_reminded_at = null where user_id = v_user;
    v_active := false;
  elsif p_action = 'CONFIRM' then
    if not v_active then raise exception 'conflict: Ca trực đã hết hạn. Vui lòng vào ca lại.'; end if;
    if not v_owner then raise exception 'conflict: Ca trực đang được giữ trên thiết bị khác.'; end if;
  elsif p_action = 'START' and v_active and not v_owner then
    raise exception 'conflict: Ca trực đang được giữ trên thiết bị khác.';
  elsif p_action = 'TAKEOVER' and not v_active then
    raise exception 'conflict: Ca trực đã hết hạn. Vui lòng vào ca lại.';
  end if;

  if (p_action = 'START' and not v_active)
     or (p_action = 'CONFIRM' and p.duty_confirm_at <= v_now)
     or (p_action = 'TAKEOVER' and not v_owner) then
    update public.pharmacist_profiles set on_duty = true, duty_device_id = p_device, duty_session_id = v_session,
           duty_confirm_at = v_now + interval '60 minutes', duty_reminded_at = null
     where user_id = v_user returning * into p;
    v_active := true;
    v_owner := true;
  end if;

  return jsonb_build_object('state', case
    when not v_active then 'OFF'
    when not v_owner then 'OTHER_DEVICE'
    when p.duty_confirm_at <= v_now then 'CONFIRM'
    else 'ON' end);
end;
$$;
revoke all on function public.pharmacist_duty(text,text) from public, anon, authenticated;
grant execute on function public.pharmacist_duty(text,text) to authenticated;

-- Suspension clears the lease even during the grace period.
create or replace function private.clear_suspended_duty()
returns trigger language plpgsql set search_path = ''
as $$
begin
  new.on_duty := false;
  new.duty_device_id := null;
  new.duty_session_id := null;
  new.duty_confirm_at := null;
  new.duty_reminded_at := null;
  return new;
end;
$$;
revoke all on function private.clear_suspended_duty() from public, anon, authenticated;
drop trigger if exists clear_suspended_duty on public.pharmacist_profiles;
create trigger clear_suspended_duty before update of suspended on public.pharmacist_profiles
  for each row when (new.suspended and not old.suspended) execute function private.clear_suspended_duty();

-- Push only the device holding the shift. Flipping on_duty at the reminder also triggers the directory broadcast.
create or replace function public.claim_pharmacist_duty_reminders()
returns jsonb language plpgsql security definer set search_path = ''
as $$
declare
  v_now timestamptz := clock_timestamp();
  v_reminders jsonb;
begin
  update public.pharmacist_profiles p
     set on_duty = false, duty_device_id = null, duty_session_id = null,
         duty_confirm_at = null, duty_reminded_at = null
   where p.duty_confirm_at is not null
     and (p.duty_confirm_at + interval '5 minutes' <= v_now or not exists (
       select 1 from auth.sessions s where s.id = p.duty_session_id and s.user_id = p.user_id
         and (s.not_after is null or s.not_after > v_now)
     ));

  with due as (
    update public.pharmacist_profiles p
       set on_duty = false, duty_reminded_at = v_now
     where p.duty_confirm_at <= v_now and p.duty_reminded_at is null
       and p.duty_confirm_at + interval '5 minutes' > v_now
       and not p.suspended
     returning p.user_id, p.duty_device_id, p.duty_confirm_at
  )
  select coalesce(jsonb_agg(jsonb_build_object(
    'recipientId', due.user_id, 'token', d.fcm_token,
    'expiresAt', due.duty_confirm_at + interval '5 minutes')), '[]'::jsonb) into v_reminders
  from due join public.user_devices d on d.user_id = due.user_id and d.device_id = due.duty_device_id;
  return v_reminders;
end;
$$;
revoke all on function public.claim_pharmacist_duty_reminders() from public, anon, authenticated;
grant execute on function public.claim_pharmacist_duty_reminders() to service_role;

notify pgrst, 'reload schema';
commit;
