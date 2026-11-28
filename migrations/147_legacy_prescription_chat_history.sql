-- Open older reviewed prescriptions in the same consultation workspace. Their
-- original review is still on the prescription and no messages are fabricated.
begin;

lock table private.prescription_purchase_requests in share row exclusive mode;

with rooms as (
  insert into public.consultation_sessions
    (patient_id, pharmacist_id, status, created_at, topic, free, prescription_purchase_id)
  select r.patient_id, r.pharmacist_id, 'COMPLETED', r.created_at, 'Tư vấn toa thuốc', true, r.id
  from private.prescription_purchase_requests r
  where r.status = 'REVIEWED' and r.pharmacist_id is not null and r.session_id is null
  returning id, prescription_purchase_id
)
update private.prescription_purchase_requests r
set session_id = rooms.id
from rooms where r.id = rooms.prescription_purchase_id;

commit;
