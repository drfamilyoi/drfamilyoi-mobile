-- 087 · DFOI-277 · Tương tác thuốc – lối sống cho trợ lý AI, và thêm vài cặp thuốc – thực phẩm.
-- Lối sống dùng chung cơ chế với thực phẩm: mỗi chủ đề là một food_tags (không có món nào mang
-- tag này; agent gọi find_lifestyle để nêu chủ đề), drug_interactions.food_tag trỏ tới nó.
-- Hàng mới chưa duyệt (reviewed_at null): chat tự kèm câu "chưa được dược sĩ duyệt".
-- Chạy lại được (on conflict / not exists). Kiểm: câu cuối file ra 0 dòng.

begin;

insert into public.food_tags (tag, label_vi, rule, monograph_terms) values
  ('tap_luyen', 'Tập thể dục, gắng sức', 'lối sống: tập luyện, chơi thể thao, lao động nặng', array['gắng sức','vận động','thể thao']),
  ('lai_xe',    'Lái xe, vận hành máy',  'lối sống: lái xe, vận hành máy móc, làm việc trên cao', array['lái xe','vận hành máy']),
  ('giac_ngu',  'Giấc ngủ',              'lối sống: giờ uống so với giờ ngủ, mất ngủ, buồn ngủ', array['mất ngủ','buồn ngủ']),
  ('nang',      'Ánh nắng',              'lối sống: ra nắng, đi biển, tắm nắng', array['ánh sáng','nhạy cảm ánh sáng','ánh nắng']),
  ('hut_thuoc', 'Hút thuốc lá',          'lối sống: hút thuốc lá, thuốc lá điện tử', array['hút thuốc','thuốc lá'])
on conflict (tag) do nothing;

insert into public.drug_interactions (id, drugs_a, drugs_b, food_tag, severity, effect, advice, source)
select lower(v.a[1]) || '-' || v.tag, v.a, '{}'::text[], v.tag, v.sev, v.effect, v.advice, v.src
  from (values
    -- lái xe
    (array['Clorpheniramin','Diphenhydramin','Promethazin'], 'lai_xe', 'HIGH',
     'Thuốc kháng histamin thế hệ 1 gây buồn ngủ, chậm phản xạ.',
     'Không lái xe hay vận hành máy trong lúc dùng; nếu cần lái xe, hỏi dược sĩ thuốc thay thế ít gây buồn ngủ.',
     'Dược thư Quốc gia VN 2018 — mục Thận trọng'),
    (array['Diazepam','Alprazolam'], 'lai_xe', 'HIGH',
     'Thuốc an thần nhóm benzodiazepin làm giảm tỉnh táo, kéo dài tới hôm sau.',
     'Không lái xe, không vận hành máy khi đang dùng thuốc.',
     'Dược thư Quốc gia VN 2018 — mục Thận trọng'),
    (array['Tramadol','Codein','Gabapentin','Pregabalin'], 'lai_xe', 'CAUTION',
     'Có thể gây chóng mặt, buồn ngủ, nhất là những ngày đầu hoặc khi tăng liều.',
     'Chưa lái xe tới khi biết thuốc ảnh hưởng tới mình thế nào.',
     'Tờ hướng dẫn sử dụng — mục Ảnh hưởng lên khả năng lái xe'),
    (array['Cetirizin'], 'lai_xe', 'CAUTION',
     'Ít gây buồn ngủ hơn thế hệ 1 nhưng vẫn gặp ở một số người.',
     'Thận trọng khi lái xe ở lần dùng đầu.',
     'Tờ hướng dẫn sử dụng — mục Ảnh hưởng lên khả năng lái xe'),
    -- ánh nắng
    (array['Doxycyclin','Tetracyclin','Ciprofloxacin','Levofloxacin'], 'nang', 'CAUTION',
     'Tăng nhạy cảm với ánh nắng, dễ bỏng nắng, nổi ban.',
     'Hạn chế ra nắng gắt, mặc áo dài tay, dùng kem chống nắng trong thời gian uống thuốc.',
     'Dược thư Quốc gia VN 2018 — mục Tác dụng không mong muốn'),
    (array['Hydroclorothiazid','Amiodaron'], 'nang', 'CAUTION',
     'Có thể gây phản ứng da khi ra nắng.',
     'Che chắn và dùng kem chống nắng khi ra ngoài.',
     'Dược thư Quốc gia VN 2018 — mục Tác dụng không mong muốn'),
    -- tập luyện
    (array['Insulin','Glibenclamid','Gliclazid'], 'tap_luyen', 'CAUTION',
     'Gắng sức làm tăng nguy cơ hạ đường huyết.',
     'Ăn nhẹ trước khi tập, mang theo kẹo/đường, đo đường huyết nếu thấy run, vã mồ hôi.',
     'Dược thư Quốc gia VN 2018 — mục Thận trọng'),
    (array['Furosemid','Hydroclorothiazid'], 'tap_luyen', 'CAUTION',
     'Thuốc lợi tiểu cộng với ra mồ hôi khi tập dễ gây mất nước, chóng mặt.',
     'Uống đủ nước khi tập, tránh tập nặng lúc trời nóng.',
     'Tờ hướng dẫn sử dụng — mục Thận trọng'),
    (array['Propranolol','Atenolol','Bisoprolol'], 'tap_luyen', 'CAUTION',
     'Thuốc chẹn beta làm tim không tăng nhịp như bình thường khi gắng sức.',
     'Tăng cường độ từ từ; đừng dựa vào nhịp tim để đo sức tập.',
     'Tờ hướng dẫn sử dụng — mục Thận trọng'),
    (array['Atorvastatin','Simvastatin'], 'tap_luyen', 'CAUTION',
     'Đau cơ là tác dụng phụ của statin và dễ nhầm với đau cơ do tập.',
     'Đau cơ bất thường, yếu cơ hoặc nước tiểu sẫm màu thì ngưng tập và báo bác sĩ.',
     'Dược thư Quốc gia VN 2018 — mục Tác dụng không mong muốn'),
    (array['Warfarin'], 'tap_luyen', 'CAUTION',
     'Dễ chảy máu, bầm tím khi va chạm.',
     'Tránh môn đối kháng (bóng đá, võ); đi bộ, bơi, đạp xe nhẹ thì được.',
     'Tờ hướng dẫn sử dụng Warfarin — mục Thận trọng'),
    -- giấc ngủ
    (array['Prednisolon','Methylprednisolon'], 'giac_ngu', 'CAUTION',
     'Corticoid có thể gây mất ngủ, nhất là khi uống buổi tối.',
     'Uống một lần vào buổi sáng, sau ăn.',
     'Dược thư Quốc gia VN 2018 — mục Liều lượng và cách dùng'),
    (array['Furosemid'], 'giac_ngu', 'CAUTION',
     'Uống chiều tối làm phải dậy đi tiểu đêm.',
     'Uống buổi sáng.',
     'Tờ hướng dẫn sử dụng — mục Cách dùng'),
    (array['Fluoxetin','Pseudoephedrin'], 'giac_ngu', 'CAUTION',
     'Có thể gây mất ngủ.',
     'Uống buổi sáng; báo bác sĩ nếu mất ngủ kéo dài.',
     'Tờ hướng dẫn sử dụng — mục Tác dụng không mong muốn'),
    -- hút thuốc
    (array['Theophylin'], 'hut_thuoc', 'CAUTION',
     'Hút thuốc làm thuốc thải nhanh hơn; bỏ thuốc lá đột ngột làm nồng độ thuốc tăng.',
     'Báo bác sĩ khi bắt đầu hoặc bỏ hút thuốc để chỉnh liều.',
     'Dược thư Quốc gia VN 2018 — mục Tương tác thuốc'),
    (array['Ethinylestradiol'], 'hut_thuoc', 'HIGH',
     'Hút thuốc khi dùng thuốc tránh thai phối hợp làm tăng nguy cơ huyết khối, đột quỵ, nhất là trên 35 tuổi.',
     'Không hút thuốc khi dùng thuốc; trên 35 tuổi và hút thuốc thì hỏi bác sĩ biện pháp khác.',
     'Tờ hướng dẫn sử dụng — mục Chống chỉ định'),
    -- thực phẩm bổ sung
    (array['Diazepam','Alprazolam'], 'co_con', 'HIGH',
     'Rượu bia cộng với thuốc an thần gây buồn ngủ sâu, ức chế hô hấp.',
     'Không uống rượu bia khi đang dùng thuốc.',
     'Dược thư Quốc gia VN 2018 — mục Tương tác thuốc'),
    (array['Clorpheniramin','Diphenhydramin','Promethazin','Cetirizin'], 'co_con', 'CAUTION',
     'Rượu bia làm tăng buồn ngủ của thuốc kháng histamin.',
     'Tránh rượu bia trong thời gian dùng thuốc.',
     'Tờ hướng dẫn sử dụng — mục Tương tác thuốc'),
    (array['Insulin','Glibenclamid','Gliclazid'], 'co_con', 'CAUTION',
     'Rượu bia, nhất là khi đói, dễ gây hạ đường huyết.',
     'Nếu uống thì uống ít, trong bữa ăn; không uống khi bụng đói.',
     'Dược thư Quốc gia VN 2018 — mục Tương tác thuốc'),
    (array['Aspirin','Acid acetylsalicylic','Ibuprofen'], 'co_con', 'CAUTION',
     'Rượu bia cộng với thuốc giảm đau chống viêm làm tăng nguy cơ viêm loét, xuất huyết dạ dày.',
     'Hạn chế rượu bia; đau thượng vị hoặc đi ngoài phân đen thì đi khám ngay.',
     'Tờ hướng dẫn sử dụng — mục Tương tác thuốc'),
    (array['Ciprofloxacin','Theophylin'], 'cafein', 'CAUTION',
     'Thuốc làm chậm thải cafein: dễ hồi hộp, mất ngủ khi uống cà phê, trà đặc.',
     'Bớt cà phê, trà đặc trong thời gian dùng thuốc.',
     'Dược thư Quốc gia VN 2018 — mục Tương tác thuốc'),
    (array['Enalapril','Lisinopril','Losartan'], 'giau_kali', 'CAUTION',
     'Thuốc giữ kali; ăn nhiều thực phẩm giàu kali hoặc muối ăn kiêng có kali có thể làm kali máu tăng.',
     'Không cần kiêng chuối, cam; tránh muối thay thế chứa kali và báo bác sĩ nếu có bệnh thận.',
     'Tờ hướng dẫn sử dụng — mục Tương tác thuốc'),
    (array['Amlodipin','Felodipin'], 'buoi', 'CAUTION',
     'Bưởi chùm (grapefruit) có thể làm tăng nồng độ thuốc, dễ tụt huyết áp, phù chân.',
     'Tránh nước bưởi chùm trong thời gian dùng thuốc.',
     'Tờ hướng dẫn sử dụng — mục Tương tác thuốc'),
    (array['Doxycyclin'], 'giau_calci', 'CAUTION',
     'Sữa và thực phẩm giàu calci làm giảm hấp thu thuốc.',
     'Uống thuốc cách sữa, sữa chua, phô mai ít nhất 2 giờ.',
     'Dược thư Quốc gia VN 2018 — mục Tương tác thuốc')
  ) as v (a, tag, sev, effect, advice, src)
 where not exists (select 1 from public.drug_interactions d where d.drugs_a = v.a and d.food_tag = v.tag)
on conflict (id) do nothing;

commit;

-- Kiểm 1: mọi tên trong drug_interactions khớp một chuyên luận (phải ra 0 dòng).
-- select distinct n from public.drug_interactions, unnest(drugs_a || drugs_b) n
--  where not exists (select 1 from public.clinical_monographs m
--                     where lower(unaccent(m.active_ingredient_name)) like lower(unaccent(n)) || '%');
-- Kiểm 2: select food_tag, count(*) from public.drug_interactions where food_tag is not null group by 1 order by 1;
