-- 057 · DFOI-58 / DFOI-216 — daily health tips and admin-managed images.
-- Run manually in Supabase SQL Editor after migration 013.
-- Safe to run again. Do not place service-role credentials in either client.

begin;

alter table public.daily_tips
  add column if not exists updated_at timestamptz default current_timestamp;

update public.daily_tips
set updated_at = coalesce(updated_at, created_at, current_timestamp)
where updated_at is null;

alter table public.daily_tips enable row level security;

drop policy if exists "tips read active" on public.daily_tips;
drop policy if exists "daily tips read active" on public.daily_tips;
drop policy if exists "daily tips admin manage" on public.daily_tips;

create policy "daily tips read active"
  on public.daily_tips
  for select
  to authenticated
  using (is_active = true);

create policy "daily tips admin manage"
  on public.daily_tips
  for all
  to authenticated
  using (public.is_admin())
  with check (public.is_admin());

revoke all on table public.daily_tips from anon, authenticated;
grant select, insert, update, delete on table public.daily_tips to authenticated;

create index if not exists daily_tips_active_created_id_idx
  on public.daily_tips (created_at, id)
  where is_active = true;

-- Initial editorial set. Re-running 057 does not duplicate unchanged tips.
with seed(title, content) as (
  values
    ('Để nước trong tầm mắt', 'Mang theo một bình nước có thể tái sử dụng và đặt ở nơi dễ thấy. Việc này giúp bạn nhớ uống nước đều trong ngày, đặc biệt khi thời tiết nóng hoặc khi vận động.'),
    ('Chọn nước lọc khi khát', 'Khi khát, hãy ưu tiên nước lọc thay cho đồ uống nhiều đường. Đây là cách đơn giản để bổ sung nước mà không thêm đường vào khẩu phần.'),
    ('Uống nước đều khi trời nóng', 'Cơ thể có thể cần nhiều nước hơn trong thời tiết nóng hoặc khi hoạt động nhiều. Hãy uống đều và nghỉ ở nơi mát nếu cảm thấy quá nóng hoặc mệt.'),
    ('Ngủ và thức dậy đúng giờ', 'Cố gắng đi ngủ và thức dậy vào khung giờ tương đối ổn định mỗi ngày, kể cả cuối tuần. Một lịch ngủ đều đặn hỗ trợ thói quen nghỉ ngơi lành mạnh.'),
    ('Thư giãn trước giờ ngủ', 'Dành một khoảng thời gian yên tĩnh trước khi ngủ. Giảm ánh sáng mạnh và tạm rời công việc có thể giúp cơ thể chuyển sang trạng thái nghỉ ngơi.'),
    ('Mỗi chuyển động đều đáng giá', 'Đi bộ, đạp xe, chơi thể thao hoặc làm việc nhà đều là những hình thức vận động. Hãy chọn hoạt động phù hợp với khả năng và duy trì đều đặn.'),
    ('Đứng dậy sau khi ngồi lâu', 'Nếu phải ngồi làm việc lâu, hãy thỉnh thoảng đứng dậy, đi lại hoặc vận động nhẹ. Những khoảng nghỉ ngắn giúp bạn bớt duy trì một tư thế quá lâu.'),
    ('Tăng vận động từng bước', 'Nếu chưa quen vận động, hãy bắt đầu bằng thời lượng và cường độ vừa sức rồi tăng dần. Chọn mục tiêu thực tế thường dễ duy trì hơn thay đổi quá nhiều cùng lúc.'),
    ('Làm phong phú bữa ăn', 'Kết hợp nhiều nhóm thực phẩm như rau, trái cây, ngũ cốc nguyên hạt, các loại đậu và nguồn đạm phù hợp. Sự đa dạng giúp bữa ăn cân bằng hơn.'),
    ('Thêm màu sắc vào đĩa ăn', 'Hãy thêm rau hoặc trái cây vào các bữa ăn trong ngày. Có thể chọn loại tươi, đông lạnh hoặc đóng hộp không thêm nhiều đường hay muối.'),
    ('Thử một lựa chọn nguyên hạt', 'Khi thuận tiện, hãy thay một phần ngũ cốc tinh chế bằng yến mạch, gạo lứt, bánh mì nguyên hạt hoặc lựa chọn tương tự phù hợp với bữa ăn của bạn.'),
    ('Thêm đậu vào thực đơn', 'Đậu, đậu lăng và đậu gà có thể bổ sung sự đa dạng cho bữa ăn. Hãy lựa chọn cách chế biến ít muối và phù hợp với chế độ ăn của bạn.'),
    ('Nêm nhạt hơn một chút', 'Thử dùng rau thơm và gia vị để tạo hương vị thay vì thêm nhiều muối. Hãy nếm món ăn trước khi quyết định nêm thêm.'),
    ('Kiểm tra đường và natri', 'Khi mua thực phẩm đóng gói, hãy xem nhãn dinh dưỡng và so sánh lượng đường, natri và chất béo bão hòa giữa các sản phẩm tương tự.'),
    ('Rửa tay với xà phòng trong 20 giây', 'Làm ướt tay, tạo bọt với xà phòng, chà kỹ lòng bàn tay, mu bàn tay, kẽ ngón và dưới móng trong ít nhất 20 giây, sau đó rửa sạch và lau khô.'),
    ('Rửa tay đúng lúc', 'Hãy rửa tay trước khi ăn, sau khi đi vệ sinh, sau khi ho hoặc hắt hơi, sau khi chạm rác và khi tay nhìn thấy bẩn.'),
    ('Dùng dung dịch sát khuẩn đúng lúc', 'Khi không có xà phòng và nước, có thể dùng dung dịch sát khuẩn tay chứa ít nhất 60% cồn. Nếu tay nhìn thấy bẩn, hãy rửa bằng xà phòng và nước khi có thể.'),
    ('Đánh răng hai lần mỗi ngày', 'Đánh răng hai lần mỗi ngày bằng kem đánh răng có fluoride. Duy trì thói quen đều đặn và trao đổi với chuyên gia nha khoa nếu bạn có vấn đề răng miệng.'),
    ('Thử quy tắc 20-20-20', 'Sau khoảng 20 phút nhìn màn hình, hãy nhìn một vật cách khoảng 20 feet, tương đương khoảng 6 mét, trong 20 giây. Những khoảng nghỉ đều đặn có thể giúp giảm mỏi mắt.'),
    ('Không tự thay đổi cách dùng thuốc', 'Dùng thuốc theo đúng hướng dẫn đã được bác sĩ hoặc dược sĩ cung cấp. Nếu có thắc mắc, tác dụng không mong muốn hoặc muốn thay đổi cách dùng, hãy hỏi chuyên gia y tế trước.'),
    ('Bạn có biết? Thực phẩm cũng bổ sung nước', 'Tổng lượng nước hằng ngày không chỉ đến từ đồ uống. Nhiều loại trái cây và rau có hàm lượng nước cao cũng góp phần bổ sung nước cho cơ thể.'),
    ('Bạn có biết? Nước lọc không có calo', 'Nước lọc không cung cấp calo. Thay một đồ uống có đường bằng nước lọc là một thay đổi nhỏ có thể giúp giảm lượng đường và năng lượng nạp vào.'),
    ('Bạn có biết? Giấc ngủ thay đổi theo độ tuổi', 'Thời lượng ngủ phù hợp thay đổi theo độ tuổi. Người trưởng thành từ 18 đến 60 tuổi thường được khuyến nghị ngủ ít nhất 7 giờ mỗi ngày.'),
    ('Bạn có biết? Vận động không chỉ là tập thể thao', 'Hoạt động thể chất bao gồm chuyển động khi giải trí, đi lại, làm việc và làm việc nhà. Bạn không nhất thiết phải đến phòng tập mới có thể vận động.'),
    ('Bạn có biết? Chà tay tạo ra ma sát hữu ích', 'Khi rửa tay, xà phòng kết hợp với động tác chà giúp nâng bụi bẩn, dầu mỡ và vi sinh vật khỏi da để chúng được rửa trôi dưới vòi nước sạch.'),
    ('Bạn có biết? Rửa tay quá nhanh kém hiệu quả hơn', 'Chà tay khoảng 20 giây loại bỏ nhiều vi sinh vật hơn so với rửa trong thời gian ngắn hơn. Hãy nhớ chà cả kẽ ngón tay và dưới móng.'),
    ('Bạn có biết? Rau quả không chỉ có loại tươi', 'Rau quả tươi, đông lạnh và đóng hộp đều có thể góp phần tạo nên chế độ ăn đa dạng. Với sản phẩm đóng gói, nên ưu tiên loại không thêm nhiều đường hoặc natri.'),
    ('Bạn có biết? Cân bằng chỉ là một phần', 'Bốn nguyên tắc nền tảng của chế độ ăn lành mạnh là đầy đủ, cân bằng, điều độ và đa dạng. Không có một món ăn đơn lẻ nào quyết định toàn bộ chế độ ăn.'),
    ('Bạn có biết? Miệng khỏe hỗ trợ nhiều chức năng', 'Sức khỏe răng miệng góp phần vào các hoạt động thiết yếu như ăn, thở và nói. Vì vậy, vệ sinh răng miệng là một phần của chăm sóc sức khỏe tổng thể.'),
    ('Bạn có biết? Một khoảng nhìn xa ngắn cũng hữu ích', 'Quy tắc 20-20-20 chỉ cần khoảng 20 giây nhìn xa sau mỗi 20 phút dùng màn hình. Đây là một cách đơn giản để tạo thói quen nghỉ mắt đều đặn.')
)
insert into public.daily_tips (title, content, image_url, is_active, updated_at)
select seed.title, seed.content, null, true, current_timestamp
from seed
where not exists (
  select 1 from public.daily_tips existing
  where existing.title = seed.title and existing.content = seed.content
);

insert into storage.buckets (id, name, public, file_size_limit, allowed_mime_types)
values (
  'daily-tip-images',
  'daily-tip-images',
  true,
  5242880,
  array['image/jpeg', 'image/png', 'image/webp', 'image/gif']
)
on conflict (id) do update set
  public = excluded.public,
  file_size_limit = excluded.file_size_limit,
  allowed_mime_types = excluded.allowed_mime_types;

drop policy if exists "daily tip images read" on storage.objects;
drop policy if exists "daily tip images admin insert" on storage.objects;
drop policy if exists "daily tip images admin update" on storage.objects;
drop policy if exists "daily tip images admin delete" on storage.objects;

create policy "daily tip images read"
  on storage.objects
  for select
  to authenticated
  using (bucket_id = 'daily-tip-images');

create policy "daily tip images admin insert"
  on storage.objects
  for insert
  to authenticated
  with check (
    bucket_id = 'daily-tip-images'
    and public.is_admin()
    and (storage.foldername(name))[1] = (select auth.uid())::text
  );

create policy "daily tip images admin update"
  on storage.objects
  for update
  to authenticated
  using (bucket_id = 'daily-tip-images' and public.is_admin())
  with check (
    bucket_id = 'daily-tip-images'
    and public.is_admin()
    and (storage.foldername(name))[1] = (select auth.uid())::text
  );

create policy "daily tip images admin delete"
  on storage.objects
  for delete
  to authenticated
  using (bucket_id = 'daily-tip-images' and public.is_admin());

commit;

-- Hosted verification (do not replace the migration with these checks):
-- select policyname, cmd from pg_policies where tablename = 'daily_tips';
-- select id, public, file_size_limit, allowed_mime_types
-- from storage.buckets where id = 'daily-tip-images';
-- select policyname, cmd from pg_policies
-- where schemaname = 'storage' and tablename = 'objects'
--   and policyname like 'daily tip images%';
