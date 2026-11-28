-- Return the complete count alongside the capped list in a single request.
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
    raise exception 'Apply 146_prescription_purchase_chat before migration 149';
  end if;
end;
$migration$;

create or replace function public.prescription_purchase_inbox()
returns jsonb language sql stable security definer set search_path = '' as $$
  select jsonb_build_object(
    'items', public.prescription_purchase_list(true),
    'pendingCount', (
      select count(*)
      from private.prescription_purchase_requests r
      where r.pharmacist_id is null and r.status in ('WAITING', 'REVIEWING')
        and r.patient_id <> auth.uid()
        and private.plan_pharmacist_ok(auth.uid(), true)
    )
  );
$$;
revoke all on function public.prescription_purchase_inbox() from public, anon;
grant execute on function public.prescription_purchase_inbox() to authenticated;

commit;
