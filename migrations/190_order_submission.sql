begin;

create table if not exists private.order_submissions (
  user_id uuid not null references public.users(id) on delete cascade,
  request_id uuid not null,
  request_body jsonb not null,
  order_id uuid not null references public.orders(id) on delete cascade,
  primary key (user_id, request_id)
);
revoke all on private.order_submissions from public, anon, authenticated;

-- The current order_create becomes private.order_create_once behind the wrapper below. If an older
-- migration (136/155/187) was re-run and replaced public.order_create, running this file again moves
-- that body behind the wrapper, so retry protection comes back instead of silently disappearing.
do $$
begin
  if pg_get_functiondef('public.order_create(uuid,jsonb)'::regprocedure) !~ 'order_create_once' then
    drop function if exists private.order_create_once(uuid, jsonb);
    alter function public.order_create(uuid,jsonb) rename to order_create_once;
    alter function public.order_create_once(uuid,jsonb) set schema private;
  end if;
end $$;
revoke all on function private.order_create_once(uuid,jsonb) from public, anon, authenticated, service_role;

create or replace function public.order_create(p_actor uuid, p_args jsonb)
returns jsonb language plpgsql security definer set search_path = '' as $$
declare
  v_id uuid;
  v_result jsonb;
  v_submission private.order_submissions%rowtype;
  v_order public.orders%rowtype;
begin
  if p_args->>'requestId' is null then
    return private.order_create_once(p_actor, p_args);
  end if;
  begin
    v_id := (p_args->>'requestId')::uuid;
  exception when invalid_text_representation then
    raise exception 'invalid: order submission reference';
  end;

  -- The original creator already locks the buyer. Acquire it before checking the
  -- key so simultaneous replays observe the first committed order.
  perform 1 from public.users where id = p_actor and deleted_at is null for update;
  if not found then raise exception 'forbidden: not signed in'; end if;
  p_args := p_args - 'requestId';
  select * into v_submission from private.order_submissions where user_id = p_actor and request_id = v_id;
  if found then
    if v_submission.request_body is distinct from p_args then
      raise exception 'conflict: order submission data changed';
    end if;
    select * into strict v_order from public.orders where id = v_submission.order_id;
    return private.order_dto(v_order) || jsonb_build_object('pushes', '[]'::jsonb);
  end if;
  v_result := private.order_create_once(p_actor, p_args);
  insert into private.order_submissions (user_id, request_id, request_body, order_id)
  values (p_actor, v_id, p_args, (v_result->>'id')::uuid);
  return v_result;
end;
$$;

revoke all on function public.order_create(uuid,jsonb) from public, anon, authenticated;
grant execute on function public.order_create(uuid,jsonb) to service_role;
notify pgrst, 'reload schema';
commit;

-- Kiểm (rollback): cùng requestId trả cùng một đơn, khác nội dung là conflict.
--   begin;
--   select public.order_create('<user>', '{"requestId":"00000000-0000-4000-8000-000000000001","deliveryMethod":"PICKUP","items":[{"drugId":"<drug>","quantity":1}]}')->>'id';
--   select public.order_create('<user>', '{"requestId":"00000000-0000-4000-8000-000000000001","deliveryMethod":"PICKUP","items":[{"drugId":"<drug>","quantity":1}]}')->>'id';  -- cùng id
--   rollback;
