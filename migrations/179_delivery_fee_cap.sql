-- 179_delivery_fee_cap (DFOI-498): phí giao hàng 0–100.000₫ thay cho 0–1.000.000₫.
-- Ràng buộc bảng chặn mọi đường ghi (order_price, prescription_purchase_quote, prescription_purchase_quote_with_counter,
-- gọi thẳng), nên không chép lại thân ba hàm ở đây; 181/182 thay hai trong số đó và sửa câu báo lỗi.
-- Không cần deploy BE. Chạy lại được.
-- Dòng cũ > 100.000₫ làm migration dừng (live 04/12/2026: 0 đơn, 0 báo giá) — xem câu kiểm 1 ở cuối file.
begin;

do $$
begin
  if exists (select 1 from public.orders where delivery_fee_vnd > 100000)
     or exists (select 1 from private.prescription_purchase_requests where quote_delivery_fee_vnd > 100000) then
    raise exception '179: còn đơn hoặc báo giá có phí giao > 100.000₫ (câu kiểm 1 cuối file); xử lý trước khi chạy';
  end if;
end $$;

alter table public.orders drop constraint if exists orders_delivery_fee_vnd_check;
alter table public.orders
  add constraint orders_delivery_fee_vnd_check check (delivery_fee_vnd between 0 and 100000);

alter table private.prescription_purchase_requests
  drop constraint if exists prescription_purchase_requests_quote_delivery_fee_vnd_check;
alter table private.prescription_purchase_requests
  add constraint prescription_purchase_requests_quote_delivery_fee_vnd_check
  check (quote_delivery_fee_vnd between 0 and 100000);

commit;

-- Kiểm:
-- 1. Phải ra 0 dòng trước khi chạy:
--    select 'order' kind, id, delivery_fee_vnd from public.orders where delivery_fee_vnd > 100000
--    union all select 'quote', id, quote_delivery_fee_vnd from private.prescription_purchase_requests where quote_delivery_fee_vnd > 100000;
-- 2. Sau khi chạy, hai dòng "between 0 and 100000":
--    select conname, pg_get_constraintdef(oid) from pg_constraint
--     where conname in ('orders_delivery_fee_vnd_check', 'prescription_purchase_requests_quote_delivery_fee_vnd_check');
-- 3. scripts/payments/test179.sql
