-- 067 · Ai được yêu cầu tư vấn (DFOI-51 × DFOI-47)
--
-- Một người được tư vấn khi gói đang hiệu lực của chính họ, hoặc của chủ nhóm gia đình
-- họ đang ở (family_relationships.caregiver_id), có includes_consultation — hiện chỉ GOLD.
-- BE gọi hàm này trong ConsultationEligibility trước khi tạo yêu cầu (DFOI-235); app không gọi.
--
-- Chạy sau 060 (active_package, subscription_packages). Chạy lại được.

create or replace function public.consultation_covered(p_user uuid)
returns boolean
language sql
stable
security definer
set search_path = ''
as $fn$
  select exists (
    select 1
      from public.subscription_packages k
     where k.includes_consultation
       and k.code in (
         select public.active_package(p_user)
         union
         select public.active_package(r.caregiver_id)
           from public.family_relationships r
          where r.patient_id = p_user));
$fn$;

revoke execute on function public.consultation_covered(uuid) from public, anon, authenticated;
grant  execute on function public.consultation_covered(uuid) to service_role;

-- ---------------------------------------------------------------------------
-- Kiểm tra.
--
-- Chỉ service_role (và postgres) gọi được:
--   select grantee, privilege_type from information_schema.routine_privileges
--    where routine_name = 'consultation_covered';
--
-- Người không có gói nào → false:
--   select public.consultation_covered(gen_random_uuid());
