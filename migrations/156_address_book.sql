-- 156 · DFOI-479: sổ địa chỉ ở "Tôi" + danh mục hành chính 2 cấp (từ 01/07/2025).
--
-- Danh mục: admin_provinces (34) / admin_wards (3.321), mã theo Quyết định 19/2025/QĐ-TTg
-- (tỉnh 2 số, xã 5 số). Dữ liệu ở 157, sinh bởi scripts/address/build.mjs. Đọc cho authenticated,
-- không ai ghi qua API (nạp lại bằng 157).
--
-- user_addresses: own-row RLS, tối đa 10 địa chỉ, đúng một mặc định khi sổ có địa chỉ (trigger lo:
-- địa chỉ đầu tiên là mặc định; đặt mặc định thì bỏ cái cũ; xoá mặc định thì địa chỉ mới nhất lên thay).
-- Lưu MÃ tỉnh/xã, không lưu tên — đổi tên đơn vị sau này không hỏng địa chỉ đã lưu. Đơn thuốc chụp
-- lại chuỗi địa chỉ lúc đặt (orders.delivery_address), nên sửa/xoá trong sổ không đổi đơn cũ.
--
-- Chạy trước 157 và trước khi cài bản app có sổ địa chỉ (thiếu 156 thì "Sổ địa chỉ" báo lỗi tải,
-- S65 vẫn cho gõ tay như cũ). Không cần deploy BE. Chạy lại được.
begin;

create table if not exists public.admin_provinces (
  code       text primary key check (code ~ '^[0-9]{2}$'),
  name       text not null,               -- 'Thành phố Hà Nội'
  short_name text not null,               -- 'Hà Nội'
  kind       text not null check (kind in ('Tỉnh', 'Thành phố'))
);

create table if not exists public.admin_wards (
  code          text primary key check (code ~ '^[0-9]{5}$'),
  province_code text not null references public.admin_provinces (code),
  name          text not null,            -- 'Phường Ba Đình'
  short_name    text not null,            -- 'Ba Đình'
  kind          text not null check (kind in ('Phường', 'Xã', 'Đặc khu')),
  unique (code, province_code)            -- cho khoá ngoại ghép của user_addresses
);
create index if not exists admin_wards_province on public.admin_wards (province_code);

alter table public.admin_provinces enable row level security;
alter table public.admin_wards enable row level security;
drop policy if exists "admin provinces read" on public.admin_provinces;
create policy "admin provinces read" on public.admin_provinces for select to authenticated using (true);
drop policy if exists "admin wards read" on public.admin_wards;
create policy "admin wards read" on public.admin_wards for select to authenticated using (true);
revoke all on public.admin_provinces, public.admin_wards from anon, authenticated;
grant select on public.admin_provinces, public.admin_wards to authenticated;

create table if not exists public.user_addresses (
  id              uuid primary key default gen_random_uuid(),
  user_id         uuid not null default auth.uid() references public.users (id) on delete cascade,
  label           text not null check (char_length(btrim(label)) between 1 and 40),
  recipient_name  text not null check (char_length(btrim(recipient_name)) between 1 and 100),
  recipient_phone text not null check (recipient_phone ~ '^0[0-9]{9}$'),
  province_code   text not null references public.admin_provinces (code),
  ward_code       text not null,
  street          text not null check (char_length(btrim(street)) between 1 and 200),
  is_default      boolean not null default false,
  created_at      timestamptz not null default now(),
  updated_at      timestamptz not null default now(),
  -- xã phải thuộc đúng tỉnh đã chọn
  foreign key (ward_code, province_code) references public.admin_wards (code, province_code)
);
create index if not exists user_addresses_user on public.user_addresses (user_id, created_at desc);
create unique index if not exists user_addresses_one_default on public.user_addresses (user_id) where is_default;

alter table public.user_addresses enable row level security;
drop policy if exists "addresses own read" on public.user_addresses;
create policy "addresses own read" on public.user_addresses for select to authenticated using (user_id = auth.uid());
drop policy if exists "addresses own insert" on public.user_addresses;
create policy "addresses own insert" on public.user_addresses for insert to authenticated with check (user_id = auth.uid());
drop policy if exists "addresses own update" on public.user_addresses;
create policy "addresses own update" on public.user_addresses for update to authenticated
  using (user_id = auth.uid()) with check (user_id = auth.uid());
drop policy if exists "addresses own delete" on public.user_addresses;
create policy "addresses own delete" on public.user_addresses for delete to authenticated using (user_id = auth.uid());
revoke all on public.user_addresses from anon, authenticated;
grant select, delete on public.user_addresses to authenticated;
-- user_id, created_at không ghi được từ client.
grant insert (label, recipient_name, recipient_phone, province_code, ward_code, street, is_default)
  on public.user_addresses to authenticated;
grant update (label, recipient_name, recipient_phone, province_code, ward_code, street, is_default)
  on public.user_addresses to authenticated;

-- Trước khi ghi: giới hạn 10, địa chỉ đầu là mặc định, đặt mặc định thì bỏ cái cũ.
create or replace function private.user_addresses_before()
returns trigger language plpgsql set search_path = '' as $$
begin
  -- Lệnh update của chính trigger này (bỏ mặc định cũ / đưa địa chỉ mới lên): cho qua nguyên.
  if pg_trigger_depth() > 1 then return new; end if;
  if tg_op = 'INSERT' then
    -- ponytail: đếm không khoá — hai lần thêm cùng lúc có thể ra 11; khoá hàng users nếu cần chặt.
    if (select count(*) from public.user_addresses where user_id = new.user_id) >= 10 then
      raise exception 'conflict: address book full' using errcode = 'P0001';
    end if;
    if not exists (select 1 from public.user_addresses where user_id = new.user_id) then
      new.is_default := true;
    end if;
  else
    new.user_id := old.user_id;
    new.created_at := old.created_at;
    new.updated_at := now();
    -- bỏ mặc định của chính địa chỉ mặc định: giữ nguyên (luôn có một mặc định)
    if old.is_default and not new.is_default then new.is_default := true; end if;
  end if;
  if new.is_default then
    update public.user_addresses set is_default = false
     where user_id = new.user_id and is_default and id <> new.id;
  end if;
  return new;
end;
$$;

-- Sau khi xoá địa chỉ mặc định: địa chỉ mới nhất còn lại lên thay.
create or replace function private.user_addresses_after_delete()
returns trigger language plpgsql set search_path = '' as $$
begin
  if old.is_default then
    update public.user_addresses set is_default = true
     where id = (select id from public.user_addresses where user_id = old.user_id
                  order by created_at desc, id limit 1);
  end if;
  return null;
end;
$$;

drop trigger if exists user_addresses_before on public.user_addresses;
create trigger user_addresses_before before insert or update on public.user_addresses
  for each row execute function private.user_addresses_before();
drop trigger if exists user_addresses_after_delete on public.user_addresses;
create trigger user_addresses_after_delete after delete on public.user_addresses
  for each row execute function private.user_addresses_after_delete();

commit;

-- Kiểm:
--   select count(*) from public.admin_provinces;  -- 34 (sau 157)
--   select count(*) from public.admin_wards;      -- 3321 (sau 157)
--   select policyname, cmd from pg_policies where tablename = 'user_addresses';  -- 4 dòng
-- RLS bằng JWT thật: tài khoản B `GET /rest/v1/user_addresses` không thấy dòng của A; scripts/address/test156.mjs.
-- Gỡ: drop table public.user_addresses; drop table public.admin_wards; drop table public.admin_provinces;
--     drop function private.user_addresses_before(); drop function private.user_addresses_after_delete();
