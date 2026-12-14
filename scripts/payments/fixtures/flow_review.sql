-- For test199.mjs only. An empty PGlite database with synthetic accounts,
-- minimal older tables and stand-ins for identity, plan limits and push tokens.
create schema private;
create schema extensions;
create schema dfoi_consultation;
create schema auth;
create role anon;
create role authenticated;
create role service_role;
set search_path to public, extensions;
set timezone = 'Asia/Ho_Chi_Minh';
set plpgsql.check_asserts = on;
create extension btree_gist with schema extensions;

create table users (id uuid primary key, role text, deleted_at timestamptz, full_name text, email text,
  avatar_url text, fcm_token text, address text, rating_avg numeric, rating_count int);
insert into users (id,role,email) values
  ('00000000-0000-4000-8000-000000000001','PHARMACIST',null),
  ('00000000-0000-4000-8000-000000000002','PATIENT',null),
  ('00000000-0000-4000-8000-000000000003','PATIENT','member@example.test'),
  ('00000000-0000-4000-8000-000000000004','ADMIN',null);
set test.uid = '00000000-0000-4000-8000-000000000002';
create function auth.uid() returns uuid language sql stable as $$ select current_setting('test.uid')::uuid $$;
create function private.can_edit_patient(uuid) returns boolean language sql as $$ select $1 = auth.uid() $$;
create function private.user_push_tokens(uuid) returns jsonb language sql as $$ select '[]'::jsonb $$;
create table pharmacist_applications (id uuid primary key, user_id uuid, status text);
create table pharmacist_profiles (user_id uuid primary key, application_id uuid, suspended boolean,
  booking_slot_minutes int, consultation_setup_completed_at timestamptz, consultation_fee_vnd int, on_duty boolean);
create table availability_periods (user_id uuid, weekday int, starts_at time, ends_at time);
insert into pharmacist_applications select gen_random_uuid(),id,'APPROVED' from users where role = 'PHARMACIST';
insert into pharmacist_profiles select user_id,id,false,30,now(),60000,true from pharmacist_applications;
insert into availability_periods select user_id,i,'08:00','17:00' from pharmacist_profiles, generate_series(1,7) i;
create function private.plan_pharmacist_ok(uuid, boolean) returns boolean language sql as $$
  select not suspended and (not $2 or on_duty) from public.pharmacist_profiles where user_id = $1
$$;
create table medication_plans (id uuid primary key, patient_id uuid, custom_medicine_name text,
  commercial_drug_id uuid, dosage text, instructions text, frequency_type text, stock_quantity numeric,
  start_date date, end_date date, status text, remind_before boolean, alarm_enabled boolean,
  schedule_mode text, meal_offset_minutes int, tracking_ended_at timestamptz);
create table medication_schedules (id uuid primary key default gen_random_uuid(), plan_id uuid references medication_plans,
  reminder_time time not null, meal text);
create table medication_logs (id uuid primary key default gen_random_uuid(), schedule_id uuid references medication_schedules,
  scheduled_date date, scheduled_time time, status text, taken_at timestamptz, alerted_at timestamptz,
  unique(schedule_id,scheduled_date,scheduled_time));

create table consultation_sessions (id uuid primary key default gen_random_uuid(), status text, patient_id uuid,
  pharmacist_id uuid, topic text, request_note text, free boolean, order_id uuid, prescription_purchase_id uuid,
  call_minutes int, call_source text, consultation_mode text, auto_voice boolean, created_at timestamptz,
  accepted_at timestamptz, ended_at timestamptz, ended_by uuid, cancelled_by uuid, rating int, feedback text, rated_at timestamptz);
create table chat_messages (session_id uuid, sender_id uuid, created_at timestamptz);
create table dfoi_consultation.room_receipts (session_id uuid, user_id uuid);
create table call_records (id uuid, session_id uuid, started_at timestamptz, ended_at timestamptz, connected_at timestamptz,
  caller_id uuid, caller_joined_at timestamptz, callee_joined_at timestamptz);
create table call_quota_ledger (booking_id uuid, session_id uuid, entry_type text, owner_id uuid, source text,
  amount int, grant_id uuid, member_id uuid, unit int, reason text);
create table plan_call_requests (status text, expires_at timestamptz, closed_at timestamptz, close_reason text);
create function private.plan_units(uuid) returns int language sql as $$ select 1 $$;
create function private.plan_used_seconds(uuid,timestamptz) returns int language sql as $$ select 0 $$;
create function private.consultation_video_allowed(consultation_sessions) returns boolean language sql as $$ select false $$;
create table consultation_invoices (id uuid, payment_id uuid, details jsonb);
create table payments (id uuid primary key default gen_random_uuid(), patient_id uuid, pharmacist_id uuid, booking_id uuid,
  session_id uuid, order_id uuid, purpose text, status text, amount int, list_price_vnd int, tier int, multiplier numeric,
  request jsonb, created_at timestamptz default now(), gateway text, payment_method text, gateway_txn_id text, paid_at timestamptz,
  refunded_at timestamptz, refund_reason text, refund_report_id uuid, refund_gateway_ref text, refund_requested_at timestamptz,
  refund_next_attempt_at timestamptz, refund_attempts int, refund_failure text, refund_escalated_at timestamptz, updated_at timestamptz);
create table payment_events (payment_id uuid, type text, data jsonb);
create table pharmacist_payouts (id uuid, pharmacist_id uuid);
create table notifications (id uuid primary key default gen_random_uuid(), user_id uuid, category text, type text,
  title text, body text, data jsonb);
create table platform_settings (order_accept_minutes int);
insert into platform_settings values (5);
create table commercial_drugs (id uuid primary key default gen_random_uuid(), ten_thuoc text, is_active boolean);
insert into commercial_drugs (ten_thuoc,is_active) values ('Test A',true);
create table private.prescription_purchase_requests (id uuid, drugs jsonb, quote_delivery_fee_vnd int);
create table family_relationships (caregiver_id uuid, patient_id uuid, can_edit boolean);
create function private.member_active(uuid,uuid) returns boolean language sql as $$ select false $$;
create table family_groups (id uuid primary key default gen_random_uuid(), host_id uuid);
insert into family_groups (host_id) values (auth.uid());
create table family_invites (id uuid primary key default gen_random_uuid(), caregiver_id uuid, invited_by uuid, invitee_id uuid,
  token text, expires_at timestamptz, group_id uuid, created_at timestamptz default now(), status text default 'pending');
create table private.family_occupancy (group_id uuid, user_id uuid);
create function private.deputy_group(uuid) returns uuid language sql as $$ select null::uuid $$;
create function public.group_capacity(uuid) returns int language sql as $$ select 5 $$;
create table ai_chat_messages (session_id uuid, role text, content text);
create table reports (id uuid primary key default gen_random_uuid(), status text, updated_at timestamptz);
