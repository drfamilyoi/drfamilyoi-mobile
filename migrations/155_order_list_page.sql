-- 155 · DFOI-472: S66 / p59 lọc đơn theo trạng thái ở máy chủ và đọc từng trang.
-- Thay order_list của 136 (3 tham số) bằng bản 5 tham số có mặc định — BE cũ gọi
-- (p_actor, p_role, p_status) vẫn chạy, chỉ thêm `next`.
--
--   p_status: danh sách trạng thái cách nhau dấu phẩy (`PENDING,ACCEPTED,CANNOT_FULFIL`), null = tất cả.
--             Thêm `GONE` (chỉ vai dược sĩ): đơn đã rời người gọi (chuyển đi, hết giờ, mình từ chối).
--             Vai dược sĩ + trạng thái thường: chỉ đơn người gọi đang giữ (đơn đã rời mình là GONE).
--   p_limit:  1–100 (mặc định 100 như cũ).
--   p_before: `next` của trang trước (created_at của đơn cuối), null = trang đầu.
--   Trả {items, next}: next null = hết.
-- Chạy lại được. Không cần bản app mới; app cũ vẫn lọc ở máy như trước.
begin;

drop function if exists public.order_list(uuid, text, text);

create or replace function public.order_list(p_actor uuid, p_role text, p_status text default null,
                                             p_limit int default 100, p_before timestamptz default null)
returns jsonb language sql stable security definer set search_path = '' as $$
  -- ponytail: cursor chỉ theo created_at — hai đơn trùng đúng micro giây ở mép trang thì sót một; thêm id vào cursor nếu gặp.
  with args as (
    select upper(coalesce(p_role, 'USER')) = 'PHARMACIST' as pharm,
           string_to_array(upper(replace(p_status, ' ', '')), ',') as wanted,
           least(greatest(coalesce(p_limit, 100), 1), 100) as lim
  ), page as (
    select o.* from public.orders o, args a
     where case when a.pharm then o.pharmacist_id = p_actor
                  or exists (select 1 from public.order_pharmacy_history h
                              where h.order_id = o.id and h.pharmacist_id = p_actor)
                else o.user_id = p_actor end
       and (a.wanted is null
            or (a.pharm and 'GONE' = any(a.wanted) and o.pharmacist_id is distinct from p_actor)
            or (o.status = any(a.wanted) and (not a.pharm or o.pharmacist_id = p_actor)))
       and (p_before is null or o.created_at < p_before)
     order by o.created_at desc, o.id
     limit (select lim from args)
  )
  select jsonb_build_object(
    'items', coalesce((select jsonb_agg(private.order_dto(p) order by p.created_at desc, p.id) from page p), '[]'::jsonb),
    'next', (select case when count(*) = (select lim from args) then min(created_at) end from page));
$$;

revoke all on function public.order_list(uuid, text, text, int, timestamptz) from public, anon, authenticated;
grant execute on function public.order_list(uuid, text, text, int, timestamptz) to service_role;

commit;

-- Kiểm (service_role / SQL editor), thay <uid>:
--   select public.order_list('<uid>', 'USER', 'PENDING,ACCEPTED,CANNOT_FULFIL', 2);   -- 2 đơn, next khác null nếu còn
--   select public.order_list('<uid>', 'USER', null, 2, '<next ở trên>');                -- trang sau
--   select public.order_list('<dược sĩ>', 'PHARMACIST', 'CANCELLED,CANNOT_FULFIL,GONE'); -- tab "Đã huỷ" của p59
-- Gỡ: chạy lại khối order_list của 136 (sau khi drop bản 5 tham số).
