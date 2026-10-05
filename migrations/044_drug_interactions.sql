-- 044 · Cặp tương tác tuyển chọn (DFOI-60, DFOI-42) + alias "rượu" cho foods.
--
-- Vì sao: /ai/medication-check chỉ bắt tương tác khi chuyên luận ghi tên thuốc kia — kiểm trên
-- dữ liệu thật 05/10 chỉ 8/25 cặp kinh điển (phần tương tác của Digoxin, Methotrexat, Tramadol,
-- Losartan, Sildenafil trống). Bảng này viết tay từ tờ hướng dẫn sử dụng (HDSD) được FDA duyệt
-- của từng thuốc; BE đối chiếu nó cùng chuyên luận (InteractionTable, CuratedInteractions).
--
-- Mỗi dòng: hoạt chất bên A × hoạt chất bên B (drugs_b), hoặc × một nhóm thực phẩm (food_tag,
-- xem food_tags của 032). BE khớp nguyên từ trong tên chuyên luận, hoặc trong thành phần
-- (hoat_chat_chinh) của biệt dược khi không chuyên luận nào khớp, sau Verifier.key (chữ thường,
-- ph→f, bỏ chữ lặp): "Allopurinol" = "Alopurinol", "Fluconazol" khớp "Fluconazole". Tên dưới 5
-- chữ không bao giờ khớp — ghi rõ muối ("Sắt sulfat", "Calci carbonat"; "Calci" trơn sẽ khớp cả
-- "Calci pantothenat").
--
-- Mức: HIGH = không dùng chung khi chưa hỏi bác sĩ (chống chỉ định, hoặc phải đổi liều / theo dõi
-- xét nghiệm); CAUTION = dùng được nhưng cần lưu ý. Thực phẩm không bao giờ chặn lưu thuốc (S23
-- chỉ hiện lưu ý); ở chat chúng nâng nhãn nguy cơ.
--
-- CHƯA ĐƯỢC DƯỢC SĨ DUYỆT. reviewed_at null = cảnh báo kèm "chưa được dược sĩ DrFamilyOi duyệt".
-- Dược sĩ duyệt một dòng (SQL editor):
--   update public.drug_interactions set reviewed_by = '<tên>', reviewed_at = now() where id = '<id>';
-- BE cache 1 giờ. File này là nguồn sự thật: sửa nội dung một dòng rồi chạy lại thì dòng đó tự
-- mất dấu duyệt (nội dung mới chưa ai duyệt); dòng xoá khỏi file thì bị xoá khỏi bảng.
--
-- Chạy sau 032 (food_tags, foods). Chạy lại được: dòng không đổi giữ nguyên dấu duyệt.
-- Kiểm offline: cd scripts/interactions && npm install --no-save @electric-sql/pglite@0.5.8 && node test044.mjs

begin;

create table if not exists public.drug_interactions (
  id          text primary key,
  drugs_a     text[] not null check (cardinality(drugs_a) > 0),
  drugs_b     text[] not null default '{}',
  food_tag    text references public.food_tags (tag),
  severity    text not null check (severity in ('HIGH', 'CAUTION')),
  effect      text not null,
  advice      text not null,
  source      text not null,
  reviewed_by text,
  reviewed_at timestamptz,
  constraint drug_interactions_one_other_side check ((food_tag is null) = (cardinality(drugs_b) > 0))
);

alter table public.drug_interactions enable row level security;
drop policy if exists "interactions read all" on public.drug_interactions;
create policy "interactions read all" on public.drug_interactions for select to authenticated using (true);
revoke all on public.drug_interactions from anon, authenticated;
grant select on public.drug_interactions to authenticated;

insert into public.drug_interactions (id, drugs_a, drugs_b, food_tag, severity, effect, advice, source) values
-- ── Thuốc × thuốc ──────────────────────────────────────────────────────────────────────────────
('vka-nsaid',
 '{Warfarin,Acenocoumarol}', '{Aspirin,Acid acetylsalicylic,Ibuprofen,Diclofenac,Naproxen,Meloxicam,Celecoxib,Piroxicam}', null, 'HIGH',
 'Dùng chung làm tăng rõ nguy cơ chảy máu, nhất là chảy máu dạ dày.',
 'Không tự uống thuốc giảm đau nhóm này khi đang dùng thuốc chống đông; hỏi bác sĩ — paracetamol thường an toàn hơn.',
 'Tờ HDSD Coumadin (warfarin), FDA — mục Tương tác thuốc (NSAID, aspirin)'),
('vka-azole',
 '{Warfarin,Acenocoumarol}', '{Fluconazol,Miconazol,Itraconazol,Ketoconazol}', null, 'HIGH',
 'Thuốc chống nấm nhóm azol làm chậm thải thuốc chống đông, INR tăng và dễ chảy máu.',
 'Báo bác sĩ trước khi dùng; thường cần xét nghiệm INR thêm và chỉnh liều thuốc chống đông.',
 'Tờ HDSD Coumadin (warfarin), FDA — mục Tương tác thuốc (chất ức chế CYP2C9, CYP3A4)'),
('vka-metronidazol-cotrimoxazol',
 '{Warfarin,Acenocoumarol}', '{Metronidazol,Sulfamethoxazol,Trimethoprim}', null, 'HIGH',
 'Làm tăng mạnh tác dụng chống đông, INR tăng nhanh, dễ chảy máu.',
 'Báo bác sĩ kê kháng sinh rằng bạn đang dùng thuốc chống đông; thường cần xét nghiệm INR trong những ngày đầu.',
 'Tờ HDSD Flagyl (metronidazol) và Coumadin (warfarin), FDA — mục Tương tác thuốc'),
('vka-antibiotic',
 '{Warfarin,Acenocoumarol}', '{Clarithromycin,Erythromycin,Ciprofloxacin,Levofloxacin,Amoxicilin}', null, 'CAUTION',
 'Một số kháng sinh làm tăng tác dụng chống đông, INR có thể tăng.',
 'Báo bác sĩ rằng bạn đang dùng thuốc chống đông; để ý dấu hiệu chảy máu (chảy máu chân răng, bầm tím, phân đen).',
 'Tờ HDSD Coumadin (warfarin), FDA — mục Tương tác thuốc (kháng sinh)'),
('vka-amiodaron',
 '{Warfarin,Acenocoumarol}', '{Amiodaron}', null, 'HIGH',
 'Amiodaron làm tăng mạnh tác dụng chống đông, và tác động còn kéo dài nhiều tuần sau khi ngừng.',
 'Bác sĩ thường phải giảm liều thuốc chống đông và theo dõi INR sát.',
 'Tờ HDSD Coumadin (warfarin), FDA — mục Tương tác thuốc (amiodaron)'),
('clopidogrel-ppi',
 '{Clopidogrel}', '{Omeprazol,Esomeprazol}', null, 'HIGH',
 'Omeprazol và esomeprazol làm giảm tác dụng chống kết tập tiểu cầu của clopidogrel; tờ HDSD khuyên tránh dùng chung.',
 'Hỏi bác sĩ đổi sang thuốc dạ dày khác (ví dụ pantoprazol); đừng tự ngừng clopidogrel.',
 'Tờ HDSD Plavix (clopidogrel), FDA — mục Cảnh báo và Tương tác thuốc'),
('statin-strong-cyp3a4',
 '{Simvastatin,Lovastatin}', '{Clarithromycin,Erythromycin,Itraconazol,Ketoconazol}', null, 'HIGH',
 'Nồng độ statin tăng cao, nguy cơ tổn thương cơ (đau cơ, tiêu cơ vân) — chống chỉ định dùng chung.',
 'Không dùng chung; bác sĩ thường cho tạm ngừng statin trong đợt dùng thuốc kia.',
 'Tờ HDSD Zocor (simvastatin) và Mevacor (lovastatin), FDA — mục Chống chỉ định'),
('statin-fibrat-ciclosporin',
 '{Simvastatin,Lovastatin}', '{Gemfibrozil,Ciclosporin}', null, 'HIGH',
 'Tăng mạnh nguy cơ tổn thương cơ (đau cơ, tiêu cơ vân) — chống chỉ định dùng chung.',
 'Không dùng chung; hỏi bác sĩ để đổi thuốc hạ mỡ máu.',
 'Tờ HDSD Zocor (simvastatin), FDA — mục Chống chỉ định (gemfibrozil, ciclosporin)'),
('simvastatin-amiodaron',
 '{Simvastatin}', '{Amiodaron}', null, 'CAUTION',
 'Dùng chung làm tăng nguy cơ tổn thương cơ.',
 'Khi dùng chung, liều simvastatin không quá 20 mg/ngày; báo bác sĩ nếu đau hay yếu cơ.',
 'Tờ HDSD Zocor (simvastatin), FDA — mục Liều dùng và Tương tác thuốc'),
('atorvastatin-cyp3a4',
 '{Atorvastatin}', '{Clarithromycin,Itraconazol,Ketoconazol}', null, 'CAUTION',
 'Nồng độ atorvastatin tăng, nguy cơ đau cơ, tổn thương cơ.',
 'Bác sĩ có thể giảm liều atorvastatin; báo ngay nếu đau hay yếu cơ.',
 'Tờ HDSD Lipitor (atorvastatin), FDA — mục Tương tác thuốc'),
('digoxin-amiodaron',
 '{Digoxin}', '{Amiodaron}', null, 'HIGH',
 'Amiodaron làm tăng nồng độ digoxin, có thể gây ngộ độc digoxin (buồn nôn, nhìn mờ, loạn nhịp).',
 'Bác sĩ thường giảm liều digoxin khi bắt đầu amiodaron và kiểm nồng độ digoxin.',
 'Tờ HDSD Lanoxin (digoxin), FDA — mục Tương tác thuốc'),
('digoxin-verapamil-clarithromycin',
 '{Digoxin}', '{Verapamil,Clarithromycin}', null, 'CAUTION',
 'Làm tăng nồng độ digoxin.',
 'Báo bác sĩ; có thể cần kiểm nồng độ digoxin và chỉnh liều.',
 'Tờ HDSD Lanoxin (digoxin), FDA — mục Tương tác thuốc'),
('methotrexat-cotrimoxazol',
 '{Methotrexat}', '{Trimethoprim,Sulfamethoxazol}', null, 'HIGH',
 'Tăng độc tính của methotrexat lên tuỷ xương (giảm bạch cầu, tiểu cầu).',
 'Không dùng chung khi chưa hỏi bác sĩ kê methotrexat.',
 'Tờ HDSD methotrexat, FDA — mục Tương tác thuốc'),
('methotrexat-nsaid',
 '{Methotrexat}', '{Aspirin,Acid acetylsalicylic,Ibuprofen,Diclofenac,Naproxen,Meloxicam,Celecoxib,Piroxicam}', null, 'CAUTION',
 'Thuốc giảm đau nhóm NSAID làm chậm thải methotrexat, tăng độc tính — nặng nhất với methotrexat liều cao.',
 'Hỏi bác sĩ trước khi dùng thuốc giảm đau nhóm này.',
 'Tờ HDSD methotrexat, FDA — mục Tương tác thuốc'),
('lithi-nsaid-acei',
 '{Lithi}', '{Ibuprofen,Diclofenac,Naproxen,Meloxicam,Celecoxib,Piroxicam,Enalapril,Captopril,Lisinopril,Perindopril,Losartan,Hydroclorothiazid}', null, 'HIGH',
 'Làm tăng nồng độ lithi trong máu, có thể gây ngộ độc lithi (run tay, lú lẫn, nôn).',
 'Báo bác sĩ trước khi dùng; thường cần kiểm nồng độ lithi.',
 'Tờ HDSD lithi carbonat, FDA — mục Tương tác thuốc'),
('spironolacton-kali',
 '{Spironolacton}', '{Kali clorid}', null, 'HIGH',
 'Dùng chung có thể làm kali máu tăng cao nguy hiểm (loạn nhịp tim).',
 'Không tự bổ sung kali khi đang dùng spironolacton; hỏi bác sĩ.',
 'Tờ HDSD Aldactone (spironolacton), FDA — mục Cảnh báo (tăng kali máu)'),
('spironolacton-acei',
 '{Spironolacton}', '{Enalapril,Captopril,Lisinopril,Perindopril,Losartan}', null, 'CAUTION',
 'Cả hai đều giữ kali, dùng chung dễ tăng kali máu.',
 'Cần xét nghiệm kali máu định kỳ theo hẹn của bác sĩ.',
 'Tờ HDSD Aldactone (spironolacton), FDA — mục Tương tác thuốc'),
('kali-acei',
 '{Kali clorid}', '{Enalapril,Captopril,Lisinopril,Perindopril,Losartan}', null, 'CAUTION',
 'Thuốc huyết áp nhóm này giữ kali; bổ sung thêm kali dễ làm kali máu tăng cao.',
 'Chỉ bổ sung kali khi bác sĩ chỉ định và có xét nghiệm kali máu.',
 'Tờ HDSD Vasotec (enalapril), FDA — mục Tương tác thuốc (bổ sung kali)'),
('tramadol-ssri',
 '{Tramadol}', '{Sertralin,Fluoxetin,Paroxetin,Citalopram,Escitalopram}', null, 'HIGH',
 'Tăng nguy cơ hội chứng serotonin (sốt, vã mồ hôi, run, kích động) và co giật.',
 'Hỏi bác sĩ trước khi dùng chung; đi khám ngay nếu có các dấu hiệu trên.',
 'Tờ HDSD Ultram (tramadol), FDA — mục Cảnh báo (hội chứng serotonin, co giật)'),
('serotonergic-maoi',
 '{Tramadol,Sertralin,Fluoxetin,Paroxetin,Citalopram,Escitalopram}', '{Selegilin,Linezolid}', null, 'HIGH',
 'Nguy cơ hội chứng serotonin nặng — chống chỉ định dùng chung.',
 'Không dùng chung; hỏi bác sĩ kê đơn.',
 'Tờ HDSD Zoloft (sertralin) và Ultram (tramadol), FDA — mục Chống chỉ định (thuốc ức chế MAO, kể cả linezolid)'),
('theophylin-ciprofloxacin',
 '{Theophylin}', '{Ciprofloxacin}', null, 'HIGH',
 'Ciprofloxacin làm tăng nồng độ theophylin; đã có ca phản ứng nặng, kể cả tử vong.',
 'Tránh dùng chung; nếu bắt buộc, bác sĩ phải theo dõi nồng độ theophylin.',
 'Tờ HDSD Cipro (ciprofloxacin), FDA — mục Cảnh báo (theophylin)'),
('theophylin-macrolid',
 '{Theophylin}', '{Clarithromycin,Erythromycin}', null, 'CAUTION',
 'Làm tăng nồng độ theophylin (buồn nôn, tim nhanh).',
 'Báo bác sĩ; có thể cần chỉnh liều theophylin.',
 'Tờ HDSD Biaxin (clarithromycin), FDA — mục Tương tác thuốc'),
('carbamazepin-macrolid',
 '{Carbamazepin}', '{Clarithromycin,Erythromycin}', null, 'HIGH',
 'Làm tăng nồng độ carbamazepin, có thể gây ngộ độc (chóng mặt, nhìn đôi, đi loạng choạng).',
 'Báo bác sĩ; thường cần đổi kháng sinh hoặc theo dõi nồng độ carbamazepin.',
 'Tờ HDSD Tegretol (carbamazepin), FDA — mục Tương tác thuốc (chất ức chế CYP3A4)'),
('colchicin-cyp3a4',
 '{Colchicin}', '{Clarithromycin,Erythromycin,Ketoconazol,Itraconazol,Verapamil}', null, 'HIGH',
 'Làm tăng nồng độ colchicin; đã có ca ngộ độc colchicin tử vong, nhất là với clarithromycin.',
 'Không dùng chung khi chưa hỏi bác sĩ; thường phải giảm liều hoặc tạm ngừng colchicin.',
 'Tờ HDSD Colcrys (colchicin), FDA — mục Cảnh báo và Tương tác thuốc'),
('alopurinol-azathioprin',
 '{Allopurinol}', '{Azathioprin,Mercaptopurin}', null, 'HIGH',
 'Allopurinol làm chậm thải azathioprin và mercaptopurin, tăng độc tính lên tuỷ xương.',
 'Khi dùng chung, bác sĩ phải giảm liều azathioprin/mercaptopurin còn khoảng 1/3 đến 1/4.',
 'Tờ HDSD Imuran (azathioprin), FDA — mục Tương tác thuốc'),
('pde5-nitrat',
 '{Sildenafil,Tadalafil}', '{Glyceryl trinitrat,Nitroglycerin,Isosorbid}', null, 'HIGH',
 'Gây tụt huyết áp nặng, có thể nguy hiểm tính mạng — chống chỉ định.',
 'Không dùng chung dưới bất kỳ hình thức nào.',
 'Tờ HDSD Viagra (sildenafil) và Cialis (tadalafil), FDA — mục Chống chỉ định'),
('levothyroxin-calci-sat',
 '{Levothyroxin}', '{Calci carbonat,Calci gluconat,Calci lactat,Calci citrat,Sắt sulfat,Sắt (II) sulfat,Sắt fumarat,Sắt (II) fumarat,Sắt gluconat}', null, 'CAUTION',
 'Calci và sắt làm giảm hấp thu levothyroxin.',
 'Uống levothyroxin cách thuốc calci/sắt ít nhất 4 giờ.',
 'Tờ HDSD Synthroid (levothyroxin), FDA — mục Liều dùng và Tương tác thuốc'),
('khang-sinh-calci-sat',
 '{Ciprofloxacin,Levofloxacin,Doxycyclin,Tetracyclin}', '{Calci carbonat,Calci gluconat,Calci lactat,Calci citrat,Sắt sulfat,Sắt (II) sulfat,Sắt fumarat,Sắt (II) fumarat,Sắt gluconat}', null, 'CAUTION',
 'Calci và sắt gắn với kháng sinh trong ruột, kháng sinh hấp thu kém và kém hiệu quả.',
 'Uống kháng sinh cách xa thuốc calci/sắt vài giờ (với ciprofloxacin: trước 2 giờ hoặc sau 6 giờ); hỏi dược sĩ giờ uống cụ thể.',
 'Tờ HDSD Cipro (ciprofloxacin), FDA — mục Liều dùng (thuốc chứa ion đa hoá trị)'),
-- ── Thuốc × thực phẩm (food_tags của 032) ──────────────────────────────────────────────────────
('vka-vitamin-k',
 '{Warfarin,Acenocoumarol}', '{}', 'giau_vitamin_k', 'CAUTION',
 'Rau lá xanh đậm giàu vitamin K (cải xanh, rau muống, bông cải…) làm giảm tác dụng chống đông.',
 'Không cần kiêng, nhưng giữ lượng rau xanh đều đặn mỗi ngày; đừng đột ngột ăn nhiều hay bỏ hẳn.',
 'Tờ HDSD Coumadin (warfarin), FDA — Hướng dẫn cho người bệnh (chế độ ăn, vitamin K)'),
('vka-ruou',
 '{Warfarin,Acenocoumarol}', '{}', 'co_con', 'CAUTION',
 'Rượu bia làm INR dao động, tăng nguy cơ chảy máu.',
 'Hạn chế rượu bia; tránh uống nhiều trong một lần.',
 'Tờ HDSD Coumadin (warfarin), FDA — Hướng dẫn cho người bệnh (rượu)'),
('metronidazol-ruou',
 '{Metronidazol}', '{}', 'co_con', 'HIGH',
 'Uống rượu bia có thể gây đỏ bừng mặt, đau bụng, buồn nôn, nôn, nhức đầu.',
 'Không uống rượu bia trong khi dùng thuốc và ít nhất 3 ngày sau liều cuối.',
 'Tờ HDSD Flagyl (metronidazol), FDA — mục Chống chỉ định (rượu)'),
('metformin-ruou',
 '{Metformin}', '{}', 'co_con', 'CAUTION',
 'Uống nhiều rượu bia làm tăng nguy cơ nhiễm toan lactic và hạ đường huyết.',
 'Tránh uống nhiều rượu bia, nhất là uống nhiều trong một lần.',
 'Tờ HDSD Glucophage (metformin), FDA — mục Cảnh báo (rượu)'),
('paracetamol-ruou',
 '{Paracetamol}', '{}', 'co_con', 'CAUTION',
 'Uống rượu bia thường xuyên khi dùng paracetamol làm tăng nguy cơ tổn thương gan.',
 'Người uống từ 3 ly rượu bia mỗi ngày nên hỏi bác sĩ trước khi dùng paracetamol.',
 'Nhãn thuốc không kê đơn chứa acetaminophen (paracetamol), FDA — Cảnh báo gan'),
('tramadol-ruou',
 '{Tramadol}', '{}', 'co_con', 'HIGH',
 'Rượu bia cộng thêm tác dụng an thần của tramadol, có thể gây buồn ngủ sâu và ức chế hô hấp.',
 'Không uống rượu bia khi đang dùng tramadol.',
 'Tờ HDSD Ultram (tramadol), FDA — mục Cảnh báo (rượu và thuốc ức chế thần kinh trung ương)'),
('statin-buoi',
 '{Simvastatin,Lovastatin,Atorvastatin}', '{}', 'buoi', 'CAUTION',
 'Nước bưởi chùm (grapefruit) làm tăng nồng độ statin, tăng nguy cơ đau cơ; bưởi ta cũng chứa các chất này nhưng ít được nghiên cứu hơn.',
 'Simvastatin, lovastatin: tránh nước bưởi. Atorvastatin: tránh uống nhiều nước bưởi.',
 'Tờ HDSD Zocor (simvastatin) và Lipitor (atorvastatin), FDA — mục Tương tác (nước bưởi chùm)'),
('maoi-tyramin',
 '{Linezolid,Selegilin}', '{}', 'tyramin', 'CAUTION',
 'Món lên men, ủ lâu nhiều tyramin (mắm, dưa muối, phô mai, xúc xích…) có thể làm huyết áp tăng đột ngột.',
 'Tránh ăn nhiều các món này trong thời gian dùng thuốc.',
 'Tờ HDSD Zyvox (linezolid), FDA — mục Cảnh báo (thực phẩm giàu tyramin)'),
('khang-sinh-sua',
 '{Ciprofloxacin,Tetracyclin}', '{}', 'giau_calci', 'CAUTION',
 'Sữa và chế phẩm giàu calci làm giảm hấp thu kháng sinh.',
 'Không uống thuốc cùng sữa; uống với nước lọc, cách bữa có sữa vài giờ.',
 'Tờ HDSD Cipro (ciprofloxacin) và tetracyclin, FDA — mục Liều dùng (sữa và chế phẩm từ sữa)'),
('levothyroxin-dau-nanh',
 '{Levothyroxin}', '{}', 'dau_nanh', 'CAUTION',
 'Đậu nành (đậu phụ, sữa đậu nành) có thể làm giảm hấp thu levothyroxin.',
 'Uống levothyroxin lúc đói, cách bữa ăn 30–60 phút, và giữ thói quen ăn uống đều đặn.',
 'Tờ HDSD Synthroid (levothyroxin), FDA — mục Tương tác với thực phẩm (bột đậu nành)'),
('spironolacton-kali-thuc-pham',
 '{Spironolacton}', '{}', 'giau_kali', 'CAUTION',
 'Thực phẩm rất giàu kali và muối ăn kiêng có kali làm tăng kali máu khi dùng spironolacton.',
 'Không dùng muối thay thế có kali; hỏi bác sĩ về lượng trái cây, rau giàu kali.',
 'Tờ HDSD Aldactone (spironolacton), FDA — mục Cảnh báo (chế độ ăn giàu kali)')
on conflict (id) do update set
  drugs_a = excluded.drugs_a, drugs_b = excluded.drugs_b, food_tag = excluded.food_tag,
  severity = excluded.severity, effect = excluded.effect, advice = excluded.advice, source = excluded.source,
  -- Nội dung đổi thì dấu duyệt cũ không còn đúng.
  reviewed_by = case when (drug_interactions.drugs_a, drug_interactions.drugs_b, drug_interactions.food_tag,
                           drug_interactions.severity, drug_interactions.effect, drug_interactions.advice,
                           drug_interactions.source)
                     is not distinct from (excluded.drugs_a, excluded.drugs_b, excluded.food_tag, excluded.severity,
                                           excluded.effect, excluded.advice, excluded.source)
                     then drug_interactions.reviewed_by end,
  reviewed_at = case when (drug_interactions.drugs_a, drug_interactions.drugs_b, drug_interactions.food_tag,
                           drug_interactions.severity, drug_interactions.effect, drug_interactions.advice,
                           drug_interactions.source)
                     is not distinct from (excluded.drugs_a, excluded.drugs_b, excluded.food_tag, excluded.severity,
                                           excluded.effect, excluded.advice, excluded.source)
                     then drug_interactions.reviewed_at end;

-- Dòng đã bỏ khỏi file thì bỏ khỏi bảng.
delete from public.drug_interactions where id <> all (array[
  'vka-nsaid', 'vka-azole', 'vka-metronidazol-cotrimoxazol', 'vka-antibiotic', 'vka-amiodaron', 'clopidogrel-ppi',
  'statin-strong-cyp3a4', 'statin-fibrat-ciclosporin', 'simvastatin-amiodaron', 'atorvastatin-cyp3a4',
  'digoxin-amiodaron', 'digoxin-verapamil-clarithromycin', 'methotrexat-cotrimoxazol', 'methotrexat-nsaid',
  'lithi-nsaid-acei', 'spironolacton-kali', 'spironolacton-acei', 'kali-acei', 'tramadol-ssri', 'serotonergic-maoi',
  'theophylin-ciprofloxacin', 'theophylin-macrolid', 'carbamazepin-macrolid', 'colchicin-cyp3a4',
  'alopurinol-azathioprin', 'pde5-nitrat', 'levothyroxin-calci-sat', 'khang-sinh-calci-sat',
  'vka-vitamin-k', 'vka-ruou', 'metronidazol-ruou', 'metformin-ruou', 'paracetamol-ruou', 'tramadol-ruou',
  'statin-buoi', 'maoi-tyramin', 'khang-sinh-sua', 'levothyroxin-dau-nanh', 'spironolacton-kali-thuc-pham']);

-- "rượu" từng khớp nhầm "Rươi, tươi" (find_foods, 05/10). Nguồn: scripts/foods/aliases.csv,
-- 035 build lại đã có; dòng này cho DB đang chạy khỏi phải chạy lại cả 035.
update public.foods set aliases = array_append(aliases, 'rượu')
 where code = '14012' and not ('rượu' = any (aliases));

commit;

-- Kiểm tra (mong đợi):
-- select count(*), count(*) filter (where food_tag is not null) from public.drug_interactions;  -- 39, 11
-- select count(*) from public.drug_interactions where reviewed_at is not null;                   -- 0 (tới khi dược sĩ duyệt)
-- select policyname, cmd from pg_policies where tablename = 'drug_interactions';               -- interactions read all / SELECT
-- select public.find_foods(array['rượu']) -> 0 -> 'food' ->> 'name_vi';                       -- Rượu trắng (cồn 39 g)
