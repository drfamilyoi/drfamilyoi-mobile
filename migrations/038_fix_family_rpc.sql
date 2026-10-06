-- 038 (từng là 023 trên nhánh dfoi-41). Fix "structure of query does not match function result type" by casting all SELECT columns 
-- to explicitly match the RETURNS TABLE definition.

DROP FUNCTION IF EXISTS public.get_family_group_members(uuid);

CREATE OR REPLACE FUNCTION public.get_family_group_members(cg_id uuid)
RETURNS TABLE (
  rel_id uuid,
  caregiver_id uuid,
  patient_id uuid,
  relationship character varying,
  can_edit boolean,
  created_at timestamp with time zone,
  patient_email character varying,
  patient_full_name character varying,
  patient_avatar_url character varying,
  leave_requested boolean
)
LANGUAGE sql
STABLE
SECURITY DEFINER
SET search_path = ''
AS $$
  SELECT 
    fr.id::uuid as rel_id,
    fr.caregiver_id::uuid,
    fr.patient_id::uuid,
    fr.relationship::character varying,
    fr.can_edit::boolean,
    fr.created_at::timestamp with time zone,
    u.email::character varying as patient_email,
    u.full_name::character varying as patient_full_name,
    u.avatar_url::character varying as patient_avatar_url,
    fr.leave_requested::boolean
  FROM public.family_relationships fr
  JOIN public.users u ON fr.patient_id = u.id
  WHERE fr.caregiver_id = cg_id
    -- Chỉ chủ nhóm, hoặc một thành viên của chính nhóm đó (loadJoinedGroup), mới đọc được.
    -- Thiếu dòng này thì ai cũng liệt kê được email/tên thành viên nhóm của bất kỳ ai.
    AND (cg_id = auth.uid() OR EXISTS (
      SELECT 1 FROM public.family_relationships me
      WHERE me.caregiver_id = cg_id AND me.patient_id = auth.uid()));
$$;

REVOKE EXECUTE ON FUNCTION public.get_family_group_members(uuid) FROM public, anon;
GRANT EXECUTE ON FUNCTION public.get_family_group_members(uuid) TO authenticated;

-- Kiểm tra: anon không gọi được, authenticated gọi được.
-- select has_function_privilege('anon', 'public.get_family_group_members(uuid)', 'execute'),        -- false
--        has_function_privilege('authenticated', 'public.get_family_group_members(uuid)', 'execute'); -- true
