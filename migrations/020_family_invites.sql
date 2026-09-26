-- Bảng lưu trữ lời mời tham gia nhóm gia đình
CREATE TABLE public.family_invites (
  id uuid NOT NULL DEFAULT uuid_generate_v4(),
  caregiver_id uuid NOT NULL,
  token character varying NOT NULL UNIQUE,
  status character varying DEFAULT 'pending'::character varying, -- pending, accepted, revoked
  expires_at timestamp with time zone NOT NULL,
  created_at timestamp with time zone DEFAULT CURRENT_TIMESTAMP,
  CONSTRAINT family_invites_pkey PRIMARY KEY (id),
  CONSTRAINT family_invites_caregiver_id_fkey FOREIGN KEY (caregiver_id) REFERENCES public.users(id)
);

-- Bật RLS
ALTER TABLE public.family_invites ENABLE ROW LEVEL SECURITY;

-- Chủ nhóm có thể tạo, xem, và thu hồi lời mời của mình
CREATE POLICY "invites caregiver manage" ON public.family_invites
  FOR ALL TO authenticated
  USING ( (SELECT auth.uid()) = caregiver_id );

-- Người được mời (bất kỳ ai đăng nhập) đều có thể xem lời mời qua token
CREATE POLICY "invites read by anyone" ON public.family_invites
  FOR SELECT TO authenticated
  USING ( true );

-- Chấp nhận lời mời (Atomically update invite & insert relationship)
CREATE OR REPLACE FUNCTION public.accept_family_invite(invite_token text, patient_relationship text)
RETURNS void
LANGUAGE plpgsql
SECURITY DEFINER
AS $$
DECLARE
  invite_row record;
  member_count int;
  existing_caregiver uuid;
BEGIN
  -- Lấy thông tin lời mời
  SELECT * INTO invite_row 
  FROM public.family_invites 
  WHERE token = invite_token
  LIMIT 1;

  IF NOT FOUND OR invite_row.status = 'expired' OR invite_row.expires_at < now() THEN
    RAISE EXCEPTION 'Mã mời/QR không hợp lệ hoặc đã hết hạn.';
  END IF;

  IF invite_row.status = 'revoked' THEN
    RAISE EXCEPTION 'Lời mời này đã bị người quản lý nhóm thu hồi.';
  END IF;
  
  IF invite_row.status != 'pending' THEN
    RAISE EXCEPTION 'Mã mời/QR không hợp lệ hoặc đã hết hạn.';
  END IF;

  IF invite_row.caregiver_id = auth.uid() THEN
    RAISE EXCEPTION 'Bạn không thể tham gia nhóm do chính mình làm chủ.';
  END IF;

  -- Kiểm tra BR-17: Đã là thành viên của nhóm nào chưa?
  SELECT caregiver_id INTO existing_caregiver FROM public.family_relationships WHERE patient_id = auth.uid() LIMIT 1;
  IF existing_caregiver IS NOT NULL THEN
    IF existing_caregiver = invite_row.caregiver_id THEN
       RAISE EXCEPTION 'Bạn đã tham gia vào nhóm gia đình này.';
    ELSE
       RAISE EXCEPTION 'Bạn đã là thành viên của một nhóm gia đình khác.';
    END IF;
  END IF;

  -- Kiểm tra dung lượng nhóm
  SELECT count(*) INTO member_count FROM public.family_relationships WHERE caregiver_id = invite_row.caregiver_id;
  IF member_count >= 6 THEN
    RAISE EXCEPTION 'Nhóm gia đình này đã đạt số lượng thành viên tối đa.';
  END IF;

  -- Cập nhật lời mời và thêm thành viên
  UPDATE public.family_invites 
  SET status = 'accepted' 
  WHERE id = invite_row.id;

  INSERT INTO public.family_relationships (caregiver_id, patient_id, relationship, can_edit)
  VALUES (invite_row.caregiver_id, auth.uid(), patient_relationship, false);
END;
$$;

-- Đảm bảo RLS cho phép xóa thành viên (Cả chủ nhóm và thành viên đều có thể tự thoát)
-- Tạm thời disable theo yêu cầu để fix lỗi xóa thành viên ở local
ALTER TABLE public.family_relationships DISABLE ROW LEVEL SECURITY;

-- Bổ sung cột leave_requested để hỗ trợ luồng xin phép rời nhóm
ALTER TABLE public.family_relationships ADD COLUMN IF NOT EXISTS leave_requested boolean DEFAULT false;

-- Lấy danh sách thành viên trong nhóm (bỏ qua RLS để thành viên có thể thấy nhau)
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
SECURITY DEFINER
AS $$
  SELECT 
    fr.id as rel_id,
    fr.caregiver_id,
    fr.patient_id,
    fr.relationship,
    fr.can_edit,
    fr.created_at,
    u.email as patient_email,
    u.full_name as patient_full_name,
    u.avatar_url as patient_avatar_url,
    fr.leave_requested
  FROM public.family_relationships fr
  JOIN public.users u ON fr.patient_id = u.id
  WHERE fr.caregiver_id = cg_id;
$$;
