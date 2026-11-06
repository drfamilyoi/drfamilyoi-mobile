"""Offline only. Build exact-ID SQL from Huy's reviewed preview JSON; never connect.
Usage: python -B scripts/family/dfoi342_prepare_cleanup.py <preview.json>
Writes only scripts/family/dfoi342_cleanup.sql (existing directory).
"""
import json
import sys
from pathlib import Path

BASE = Path(__file__).resolve().parent


def build(review):
    if review.get('version') != 1 or review['residual_over_six']:
        raise ValueError('Stop: unsupported preview or residual over-six group; separate decision required')
    # The only accepted cascades before 095 are the two existing family group FKs.
    edges = review['cascade_catalog']
    if len(edges) != 2 or {x['child'] for x in edges} != {'family_relationships', 'family_invites'} or any(
        x['parent'] != 'family_groups' or x['definition'] != 'FOREIGN KEY (group_id) REFERENCES family_groups(id) ON DELETE CASCADE' for x in edges
    ):
        raise ValueError('Unexpected cascade dependency; review before proceeding')
    # Only reviewed, non-delete triggers are allowed. Any new/delete trigger aborts.
    triggers = review['trigger_catalog']
    allowed = {
        'CREATE TRIGGER family_relationships_group BEFORE INSERT ON public.family_relationships FOR EACH ROW EXECUTE FUNCTION private.family_group_fill()',
        'CREATE TRIGGER family_invites_group BEFORE INSERT ON public.family_invites FOR EACH ROW EXECUTE FUNCTION private.family_group_fill()',
        'CREATE TRIGGER guard_family_relationship_update BEFORE UPDATE ON public.family_relationships FOR EACH ROW EXECUTE FUNCTION private.guard_family_relationship_update()',
    }
    if set(triggers) != allowed:
        raise ValueError('Unexpected family trigger catalog')
    payload = json.dumps(review, ensure_ascii=True, sort_keys=True).replace("'", "''")
    preview = (BASE / 'dfoi342_preview.sql').read_text(encoding='utf-8')
    query = preview[preview.index('with recursive'):preview.rindex('commit;')].strip().rstrip(';')
    migration = (BASE.parent.parent / 'migrations/095_single_family_group.sql').read_text(encoding='utf-8')
    migration = migration[migration.index('begin;') + len('begin;'):migration.rindex('commit;')]
    return f"""-- HUY-MANUAL ONLY. Review exact IDs below. Stop ALL writers, including jobs.
-- Atomic cleanup + 095. Back up first. No Auth/account/health/subscription deletion.
-- No-op rerun after successful installation; never performs deletion twice.
begin;
do $check$ begin
  if to_regclass('private.family_occupancy') is not null then
    raise exception 'ALREADY_INSTALLED: no cleanup replay; run verification only';
  end if;
end $check$;
-- Lock every public physical table to stabilize protected fingerprints and cascades.
do $lock$ declare t record; begin
  for t in select c.relname from pg_class c join pg_namespace n on n.oid=c.relnamespace
    where n.nspname='public' and c.relkind in ('r','p') order by c.relname loop
    execute format('lock table public.%I in access exclusive mode',t.relname);
  end loop;
end $lock$;
do $cleanup$
declare reviewed jsonb := '{payload}'::jsonb; current_preview jsonb; after_protected jsonb;
begin
  {query.rsplit(' result from decision',1)[0]} into current_preview from decision d cross join snapshot s;
  if current_preview is distinct from reviewed then
    raise exception 'PREVIEW_CHANGED: rollback; regenerate and review';
  end if;
  if jsonb_array_length(current_preview->'residual_over_six')<>0 then raise exception 'OVER_SIX_STOP'; end if;
  delete from public.family_invites where id in (select value::uuid from jsonb_array_elements_text(reviewed->'remove_invites'));
  delete from public.family_relationships where id in (select value::uuid from jsonb_array_elements_text(reviewed->'remove_relationships'));
  delete from public.family_groups where id in (select value::uuid from jsonb_array_elements_text(reviewed->'remove_groups'));
  select jsonb_object_agg(c.relname,query_to_xml(format(
    'select count(*) n, md5(coalesce(string_agg(to_jsonb(t)::text,chr(10) order by to_jsonb(t)::text),'''')) digest from public.%I t',c.relname),false,true,'')::text)
    into after_protected from pg_class c join pg_namespace n on n.oid=c.relnamespace
    where n.nspname='public' and c.relkind in ('r','p') and c.relname not in ('family_groups','family_relationships','family_invites');
  if after_protected is distinct from reviewed->'protected_fingerprints' then raise exception 'PROTECTED_DATA_CHANGED'; end if;
  if (select md5(coalesce(string_agg(to_jsonb(u)::text,chr(10) order by id),'')) from auth.users u)
    is distinct from reviewed->>'auth_fingerprint' then raise exception 'AUTH_CHANGED'; end if;
end $cleanup$;
{migration}
-- 095 deliberately normalizes only the two family capacity columns on packages.
-- No new group/account, transfer, quota grant/refund or subscription mutation occurs.
commit;
"""


if __name__ == '__main__':
    raw = sys.stdin.read() if sys.argv[1] == '-' else Path(sys.argv[1]).resolve().read_text(encoding='utf-8-sig')
    review = json.loads(raw)
    if isinstance(review, list):
        review = review[0]['result']
    if isinstance(review, dict) and 'result' in review:
        review = review['result']
    sql = build(review)
    if '--stdout' in sys.argv:
        print(sql)
    else:
        (BASE / 'dfoi342_cleanup.sql').write_text(sql, encoding='utf-8')
        print('Prepared scripts/family/dfoi342_cleanup.sql; not executed')
