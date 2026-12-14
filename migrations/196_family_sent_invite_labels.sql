begin;

create table if not exists private.family_invite_email_labels (
  invite_id uuid primary key references public.family_invites(id) on delete cascade,
  email text not null
);
revoke all on private.family_invite_email_labels from public, anon, authenticated;

-- Same self-healing move as 190: re-running 130/095 replaces the wrapper; running this file again restores it.
do $$
begin
  if pg_get_functiondef('public.invite_family_member_by_email(text,uuid)'::regprocedure) !~ 'create_family_email_invite' then
    drop function if exists private.create_family_email_invite(text, uuid);
    alter function public.invite_family_member_by_email(text,uuid) rename to create_family_email_invite;
    alter function public.create_family_email_invite(text,uuid) set schema private;
  end if;
end $$;
revoke all on function private.create_family_email_invite(text,uuid)
  from public, anon, authenticated, service_role;

create or replace function public.invite_family_member_by_email(p_email text, p_group uuid default null)
returns uuid language plpgsql security definer set search_path = '' as $$
declare
  v_id uuid;
begin
  v_id := private.create_family_email_invite(p_email, p_group);
  insert into private.family_invite_email_labels (invite_id, email)
    values (v_id, btrim(p_email)) on conflict (invite_id) do nothing;
  return v_id;
end;
$$;
revoke all on function public.invite_family_member_by_email(text,uuid) from public, anon;
grant execute on function public.invite_family_member_by_email(text,uuid) to authenticated, service_role;

-- Return the address the sender entered. Later account email changes stay private.
create or replace function public.sent_family_email_invites(p_group uuid default null)
returns jsonb language sql stable security definer set search_path = '' as $$
  select coalesce(jsonb_agg(jsonb_build_object('id', i.id, 'email', label.email,
    'expiresAt', i.expires_at, 'createdAt', i.created_at) order by i.created_at desc), '[]')
  from public.family_invites i
  left join private.family_invite_email_labels label on label.invite_id = i.id
  where (i.caregiver_id = auth.uid() or i.group_id = private.deputy_group(auth.uid()))
    and (p_group is null or i.group_id = p_group)
    and i.invitee_id is not null and i.status = 'pending' and i.expires_at > statement_timestamp();
$$;
revoke all on function public.sent_family_email_invites(uuid) from public, anon;
grant execute on function public.sent_family_email_invites(uuid) to authenticated;
notify pgrst, 'reload schema';
commit;

-- Kiểm bằng JWT chủ nhóm (SQL editor không có auth.uid()): select public.sent_family_email_invites();
