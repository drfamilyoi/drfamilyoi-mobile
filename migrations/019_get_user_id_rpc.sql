-- Lấy ID user từ email (Bỏ qua RLS để cho phép tính năng mời thành viên)
CREATE OR REPLACE FUNCTION public.get_user_id_by_email(email_address text)
RETURNS uuid
LANGUAGE plpgsql
SECURITY DEFINER
AS $$
DECLARE
  found_id uuid;
BEGIN
  SELECT id INTO found_id FROM public.users WHERE email = email_address LIMIT 1;
  RETURN found_id;
END;
$$;

-- Thêm thành viên vào nhóm bởi chủ nhóm (Bỏ qua RLS "chỉ patient được insert")
CREATE OR REPLACE FUNCTION public.force_add_family_member(caregiver_uuid uuid, patient_uuid uuid, rel text)
RETURNS void
LANGUAGE plpgsql
SECURITY DEFINER
AS $$
BEGIN
  INSERT INTO public.family_relationships (caregiver_id, patient_id, relationship, can_edit)
  VALUES (caregiver_uuid, patient_uuid, rel, false);
END;
$$;
