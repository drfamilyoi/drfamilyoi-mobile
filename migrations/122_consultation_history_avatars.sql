-- Include the saved pharmacist photo in My Consultations and booking history.
-- Apply after 065 and 068. Preserve the existing function permissions.

begin;

create or replace function public.consult_session_json(s public.consultation_sessions)
returns jsonb language sql stable set search_path = '' as $$
  select jsonb_build_object('id', s.id, 'status', s.status, 'topic', s.topic, 'requestNote', s.request_note,
    'patientId', s.patient_id, 'pharmacistId', s.pharmacist_id,
    'patientName', (select u.full_name from public.users u where u.id = s.patient_id),
    'pharmacistName', (select u.full_name from public.users u where u.id = s.pharmacist_id),
    'pharmacistAvatarUrl', (select u.avatar_url from public.users u
      where u.id = s.pharmacist_id and u.deleted_at is null),
    'createdAt', s.created_at, 'acceptedAt', s.accepted_at, 'endedAt', s.ended_at, 'endedBy', s.ended_by,
    'rating', s.rating, 'feedback', s.feedback);
$$;

create or replace function dfoi_consultation.booking_dto(p public.consultation_bookings, p_actor uuid, p_now timestamptz)
returns jsonb
language sql
stable
set search_path = ''
as $fn$
  select jsonb_build_object(
    'id', p.id,
    'role', case when p_actor = p.pharmacist_id then 'PHARMACIST' else 'PATIENT' end,
    'patientId', p.patient_id, 'patientName', pu.full_name,
    'pharmacistId', p.pharmacist_id, 'pharmacistName', hu.full_name,
    'pharmacistAvatarUrl', case when hu.deleted_at is null then hu.avatar_url end,
    'startsAt', p.starts_at, 'endsAt', p.ends_at,
    'topic', p.topic, 'requestNote', p.request_note,
    'status', dfoi_consultation.booking_status(p, p_now),
    'createdAt', p.created_at, 'expiresAt', p.expires_at, 'decidedAt', p.decided_at,
    'rejectReason', p.reject_reason, 'sessionId', p.session_id,
    'canJoin', p.session_id is not null
      or (p.status = 'CONFIRMED' and p_now >= p.starts_at - interval '5 minutes' and p_now < p.ends_at))
  from public.users pu, public.users hu
  where pu.id = p.patient_id and hu.id = p.pharmacist_id;
$fn$;

commit;
