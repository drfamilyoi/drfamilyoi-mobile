-- 178 · Tuổi và giới tính của người cần tư vấn trên thẻ yêu cầu chờ (p15, phản hồi 04/12/2026).
-- Chỉ dược sĩ (hồ sơ dược sĩ, không tạm ngưng) gọi được; chỉ yêu cầu đang chờ mà dược sĩ đó được thấy:
-- yêu cầu dùng lượt / miễn phí OPEN gửi chung hoặc gửi đúng người gọi, và yêu cầu trả phí PENDING của người gọi.
-- Không trả ngày sinh, chỉ số tuổi (giờ VN). Không cần deploy BE.
begin;

create or replace function public.waiting_patient_briefs(p_ids uuid[])
returns table(request_id uuid, age int, gender text)
language sql stable security definer set search_path = ''
as $$
  with me as (
    select 1 from public.pharmacist_profiles p
     where p.user_id = auth.uid() and not p.suspended
  ), reqs as (
    select q.id, q.patient_id from public.plan_call_requests q
     where q.id = any(p_ids) and q.status = 'OPEN'
       and (q.pharmacist_id is null or q.pharmacist_id = auth.uid())
    union all
    select s.id, s.patient_id from public.consultation_sessions s
     where s.id = any(p_ids) and s.status = 'PENDING' and s.pharmacist_id = auth.uid()
  )
  select r.id,
         case when h.date_of_birth is null then null
              else extract(year from age((now() at time zone 'Asia/Ho_Chi_Minh')::date, h.date_of_birth))::int end,
         upper(h.gender)
    from reqs r
    join me on true
    left join lateral (select hp.date_of_birth, hp.gender from public.health_profiles hp
                        where hp.user_id = r.patient_id order by hp.created_at desc limit 1) h on true
   limit 50;
$$;

revoke all on function public.waiting_patient_briefs(uuid[]) from public, anon;
grant execute on function public.waiting_patient_briefs(uuid[]) to authenticated;

commit;

-- Kiểm: SQL editor không có auth.uid() nên luôn rỗng — kiểm bằng JWT dược sĩ:
--   POST /rest/v1/rpc/waiting_patient_briefs {"p_ids": ["<id yêu cầu đang chờ>"]} → [{request_id, age, gender}]
--   Cùng lời gọi bằng JWT bệnh nhân → [].
-- Gỡ: drop function public.waiting_patient_briefs(uuid[]);
