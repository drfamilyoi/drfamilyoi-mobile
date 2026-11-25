\set ON_ERROR_STOP 0
\set H '00000000-0000-0000-0000-0000000000a1'
\set A '00000000-0000-0000-0000-0000000000a2'
\set B '00000000-0000-0000-0000-0000000000a3'
\set C '00000000-0000-0000-0000-0000000000a4'
\set X '00000000-0000-0000-0000-0000000000a5'
set role authenticated;
\echo == A (plain member) before deputy: plans visible, set deputy on B
set request.jwt.sub = :'A';
select name from medication_plans order by 1;
select set_family_deputy('00000000-0000-0000-0000-0000000000c3', true);
select my_family_context();
select create_family_invite_code('DFOI-ABCDEFGHJK');
\echo == X (other host) cannot set deputy in G1
set request.jwt.sub = :'X';
select set_family_deputy('00000000-0000-0000-0000-0000000000c2', true);
\echo == H grants A deputy
set request.jwt.sub = :'H';
select set_family_deputy('00000000-0000-0000-0000-0000000000c2', true);
\echo == A as deputy
set request.jwt.sub = :'A';
select my_family_context()->>'is_deputy' is_deputy;
select * from family_deputies();
select name from medication_plans order by 1;  -- B med, C med (not host, not Y)
insert into medication_plans(patient_id,name) values (:'B','B new by deputy');  -- ok
insert into medication_plans(patient_id,name) values (:'C','C new by deputy');  -- fails (can_edit false)
insert into medication_plans(patient_id,name) values (:'H','host new');        -- fails
select patient_id, relationship, can_edit, is_self from get_accessible_patients();
select private.caregiver_of(:'B', true) b_edit, private.caregiver_of(:'C', true) c_edit, private.caregiver_of(:'C', false) c_read, private.caregiver_of(:'H', false) h_read;
select caregiver_id = :'H' owned_by_host, invited_by = :'A' by_a, group_id from create_family_invite_code('DFOI-ABCDEFGHJK');
select invite_family_member_by_email('new@x') is not null email_ok;
select count(*) deputy_sees_invites from family_invites;
update family_invites set status='revoked' where token='DFOI-ABCDEFGHJK' returning status;
select set_family_deputy('00000000-0000-0000-0000-0000000000c3', true);  -- deputy can't grant
update family_relationships set is_deputy=false where id='00000000-0000-0000-0000-0000000000c2'; -- no grant
\echo == H still sees invites, host code path
set request.jwt.sub = :'H';
select count(*) host_sees from family_invites;
select (create_family_invite_code('DFOI-ZZZZZZZZZZ')).invited_by = :'H' host_code;
select set_family_deputy('00000000-0000-0000-0000-0000000000c2', false);
\echo == A after revoke
set request.jwt.sub = :'A';
select name from medication_plans order by 1;  -- none of others
select count(*) from family_invites;
select create_family_invite_code('DFOI-QQQQQQQQQQ');
select my_family_context()->>'is_deputy';
