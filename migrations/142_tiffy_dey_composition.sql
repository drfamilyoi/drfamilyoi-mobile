-- Quyết định 854/QĐ-QLD (2022), Phụ lục I, STT 171.
-- Chỉ hiệu chỉnh viên nén Tiffy Dey theo số đăng ký VD-19229-13.
begin;

update public.commercial_drugs
set hoat_chat_chinh = 'Paracetamol; Chlorpheniramin maleat; Phenylephrin HCl',
    ham_luong = '500 mg; 2 mg; 10 mg'
where upper(btrim(so_dang_ky)) = 'VD-19229-13'
  and lower(btrim(ten_thuoc)) = 'tiffy dey'
  and (hoat_chat_chinh, ham_luong) is distinct from
      ('Paracetamol; Chlorpheniramin maleat; Phenylephrin HCl', '500 mg; 2 mg; 10 mg');

commit;
