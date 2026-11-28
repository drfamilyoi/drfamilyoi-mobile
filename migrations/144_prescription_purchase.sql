-- Review a prescription for free, separately from checkout and subscription quotas.
begin;

create table if not exists private.prescription_purchase_requests (
  id uuid primary key,
  patient_id uuid not null references public.users(id) on delete cascade,
  pharmacist_id uuid references public.users(id) on delete set null,
  status text not null default 'WAITING' check (status in ('WAITING', 'REVIEWING', 'REVIEWED')),
  drugs jsonb not null,
  review_note text,
  created_at timestamptz not null default now()
);
alter table private.prescription_purchase_requests enable row level security;
create index if not exists prescription_purchase_patient
  on private.prescription_purchase_requests (patient_id, created_at desc);
create index if not exists prescription_purchase_queue
  on private.prescription_purchase_requests (status, pharmacist_id, created_at);

insert into storage.buckets (id, name, public, file_size_limit, allowed_mime_types)
values ('prescription-purchase', 'prescription-purchase', false, 10485760, array['image/jpeg','image/png'])
on conflict (id) do update set public = false, file_size_limit = excluded.file_size_limit,
  allowed_mime_types = excluded.allowed_mime_types;

create or replace function private.prescription_purchase_can_read(p_name text)
returns boolean language sql stable security definer set search_path = '' as $$
  select exists (
    select 1 from private.prescription_purchase_requests r
    where r.patient_id::text || '/' || r.id::text = p_name
      and (r.patient_id = auth.uid() or
        (r.pharmacist_id = auth.uid() and private.plan_pharmacist_ok(auth.uid(), false)))
  );
$$;
revoke all on function private.prescription_purchase_can_read(text) from public, anon;
grant execute on function private.prescription_purchase_can_read(text) to authenticated;

drop policy if exists prescription_purchase_upload on storage.objects;
create policy prescription_purchase_upload on storage.objects for insert to authenticated
  with check (bucket_id = 'prescription-purchase' and
              name ~ ('^' || auth.uid()::text || '/[0-9a-f-]{36}$'));

drop policy if exists prescription_purchase_read on storage.objects;
create policy prescription_purchase_read on storage.objects for select to authenticated
  using (bucket_id = 'prescription-purchase' and
    (split_part(name, '/', 1) = auth.uid()::text or private.prescription_purchase_can_read(name)));

create or replace function public.prescription_purchase_submit(p_id uuid, p_drugs jsonb)
returns void language plpgsql security definer set search_path = '' as $$
declare
  v_patient uuid := auth.uid();
begin
  if not exists (select 1 from public.users where id = v_patient and deleted_at is null) then
    raise exception 'forbidden: patient required';
  end if;
  if exists (select 1 from private.prescription_purchase_requests where id = p_id and patient_id = v_patient) then
    return;
  end if;
  if p_id is null or jsonb_typeof(p_drugs) is distinct from 'array' then
    raise exception 'invalid: prescription';
  end if;
  if jsonb_array_length(p_drugs) > 50 or exists (
    select 1 from jsonb_array_elements(p_drugs) d
    where jsonb_typeof(d) <> 'object'
      or nullif(btrim(d ->> 'name'), '') is null or char_length(d ->> 'name') > 250
      or char_length(d ->> 'details') > 500
  ) then
    raise exception 'invalid: prescription lines';
  end if;
  if not exists (select 1 from storage.objects
    where bucket_id = 'prescription-purchase' and name = v_patient::text || '/' || p_id::text) then
    raise exception 'invalid: prescription image required';
  end if;

  insert into private.prescription_purchase_requests (id, patient_id, drugs)
  values (p_id, v_patient, (
    select coalesce(jsonb_agg(jsonb_build_object('name', btrim(d ->> 'name'),
      'details', btrim(d ->> 'details')) order by n), '[]'::jsonb)
    from jsonb_array_elements(p_drugs) with ordinality x(d, n)
  ))
  on conflict (id) do nothing;
  if not exists (select 1 from private.prescription_purchase_requests where id = p_id and patient_id = v_patient) then
    raise exception 'conflict: prescription request';
  end if;
end;
$$;

create or replace function public.prescription_purchase_list(p_queue boolean default false)
returns jsonb language plpgsql stable security definer set search_path = '' as $$
declare v_user uuid := auth.uid();
begin
  if p_queue and not private.plan_pharmacist_ok(v_user, false) then
    raise exception 'forbidden: approved pharmacist required';
  end if;
  return (
    select coalesce(jsonb_agg(jsonb_build_object('id', r.id, 'status', r.status, 'createdAt', r.created_at) ||
      case when r.patient_id = v_user or r.pharmacist_id = v_user then
        jsonb_build_object('imagePath', r.patient_id::text || '/' || r.id::text,
          'drugs', r.drugs, 'reviewNote', r.review_note)
      else '{}'::jsonb end order by r.priority, r.queue_time, r.created_at desc), '[]'::jsonb)
    from (
      select q.*, case
        when not p_queue then 0
        when q.pharmacist_id = v_user and q.status = 'REVIEWING' then 0
        when q.pharmacist_id is null then 1
        else 2 end as priority,
        case when p_queue and q.pharmacist_id is null then q.created_at end as queue_time
      from private.prescription_purchase_requests q
      where case when p_queue then
        q.pharmacist_id = v_user or
        (q.patient_id <> v_user and q.pharmacist_id is null and q.status in ('WAITING', 'REVIEWING')
          and private.free_pharmacist_ok(v_user))
      else q.patient_id = v_user end
      order by priority, queue_time, q.created_at desc
      limit 100
    ) r
  );
end;
$$;

create or replace function public.prescription_purchase_claim(p_id uuid)
returns void language plpgsql security definer set search_path = '' as $$
declare v_user uuid := auth.uid();
begin
  if not private.free_pharmacist_ok(v_user) then
    raise exception 'forbidden: available pharmacist required';
  end if;
  update private.prescription_purchase_requests
  set pharmacist_id = v_user, status = 'REVIEWING'
  where id = p_id and patient_id <> v_user
    and status in ('WAITING', 'REVIEWING')
    and (pharmacist_id is null or pharmacist_id = v_user);
  if not found then raise exception 'conflict: request already taken'; end if;
end;
$$;

create or replace function public.prescription_purchase_release(p_id uuid)
returns void language plpgsql security definer set search_path = '' as $$
begin
  update private.prescription_purchase_requests
  set pharmacist_id = null, status = 'WAITING'
  where id = p_id and pharmacist_id = auth.uid() and status = 'REVIEWING';
  if not found then raise exception 'conflict: request not assigned'; end if;
end;
$$;

create or replace function public.prescription_purchase_review(p_id uuid, p_matches uuid[], p_note text)
returns void language plpgsql security definer set search_path = '' as $$
declare
  r private.prescription_purchase_requests%rowtype;
  v_drugs jsonb;
begin
  if not private.plan_pharmacist_ok(auth.uid(), false) then
    raise exception 'forbidden: approved pharmacist required';
  end if;
  select * into r from private.prescription_purchase_requests
    where id = p_id and pharmacist_id = auth.uid() and status = 'REVIEWING' for update;
  if not found then raise exception 'conflict: request not assigned'; end if;
  if coalesce(cardinality(p_matches), 0) not between jsonb_array_length(r.drugs) and 50
    or char_length(p_note) > 1000 then raise exception 'invalid: review'; end if;
  if exists (select 1 from unnest(p_matches) m(id)
    where m.id is not null and not exists (select 1 from public.commercial_drugs d
      where d.id = m.id and coalesce(d.is_active, true) and not coalesce(d.is_da_rut_so_dang_ky, false)
        and not coalesce(d.is_het_han, false) and d.phan_loai_thuoc_enum in (1, 2))) then
    raise exception 'invalid: choose an active classified drug';
  end if;
  if (coalesce(cardinality(p_matches), 0) = 0 or array_position(p_matches, null::uuid) is not null)
    and nullif(btrim(p_note), '') is null then raise exception 'invalid: missing guidance'; end if;

  select coalesce(jsonb_agg(coalesce(r.drugs -> (x.n::integer - 1), jsonb_build_object('name', d.ten_thuoc)) || jsonb_build_object(
    'classification', case d.phan_loai_thuoc_enum when 1 then 'ETC' when 2 then 'OTC' end,
    'drugId', d.id, 'productName', d.ten_thuoc, 'strength', d.ham_luong, 'packaging', d.dong_goi
  ) order by x.n), '[]'::jsonb) into v_drugs
  from unnest(p_matches) with ordinality x(drug_id, n)
  left join public.commercial_drugs d on d.id = x.drug_id
  where x.n <= jsonb_array_length(r.drugs) or x.drug_id is not null;
  update private.prescription_purchase_requests
  set status = 'REVIEWED', drugs = v_drugs, review_note = nullif(btrim(p_note), '')
  where id = r.id;
end;
$$;

create or replace function public.prescription_purchase_pharmacies()
returns jsonb language sql stable security definer set search_path = '' as $$
  select coalesce(jsonb_agg(jsonb_build_object('name', x.name, 'address', x.address)
    order by x.name, x.address), '[]'::jsonb)
  from (select distinct p.name, p.address from public.pharmacies p
    where auth.uid() is not null and nullif(btrim(p.address), '') is not null
      and private.plan_pharmacist_ok(p.pharmacist_id, false)
    order by p.name, p.address limit 100) x;
$$;

revoke all on function public.prescription_purchase_submit(uuid,jsonb),
  public.prescription_purchase_list(boolean), public.prescription_purchase_claim(uuid),
  public.prescription_purchase_release(uuid), public.prescription_purchase_review(uuid,uuid[],text),
  public.prescription_purchase_pharmacies() from public, anon;
grant execute on function public.prescription_purchase_submit(uuid,jsonb),
  public.prescription_purchase_list(boolean), public.prescription_purchase_claim(uuid),
  public.prescription_purchase_release(uuid), public.prescription_purchase_review(uuid,uuid[],text),
  public.prescription_purchase_pharmacies() to authenticated;

-- The existing order API and substitution RPCs share these tables.
create or replace function private.order_drug_online_ok(p_drug uuid)
returns boolean language sql stable security definer set search_path = '' as $$
  select exists (select 1 from public.commercial_drugs d where d.id = p_drug
    and d.phan_loai_thuoc_enum = 2 and coalesce(d.is_active, true)
    and not coalesce(d.is_da_rut_so_dang_ky, false) and not coalesce(d.is_het_han, false));
$$;

create or replace function private.order_item_otc_only()
returns trigger language plpgsql security definer set search_path = '' as $$
begin
  if tg_op = 'INSERT' or new.commercial_drug_id is distinct from old.commercial_drug_id then
    if not private.order_drug_online_ok(new.commercial_drug_id) then
      raise exception 'invalid: only active OTC drugs can be ordered online';
    end if;
  end if;
  if new.substitute_drug_id is not null and not private.order_drug_online_ok(new.substitute_drug_id) then
    raise exception 'invalid: only active OTC drugs can be substituted';
  end if;
  return new;
end;
$$;

drop trigger if exists order_item_otc_only on public.order_items;
create trigger order_item_otc_only
  before insert or update of commercial_drug_id, substitute_drug_id on public.order_items
  for each row execute function private.order_item_otc_only();

create or replace function private.order_otc_payment_only()
returns trigger language plpgsql security definer set search_path = '' as $$
begin
  if exists (select 1 from public.order_items i where i.order_id = new.order_id
    and i.available and not private.order_drug_online_ok(i.commercial_drug_id)) then
    raise exception 'invalid: only active OTC drugs can be paid online';
  end if;
  return new;
end;
$$;
drop trigger if exists order_otc_payment_only on public.payments;
create trigger order_otc_payment_only before insert on public.payments for each row
  when (new.purpose = 'ORDER' and new.order_id is not null)
  execute function private.order_otc_payment_only();

revoke all on function private.order_drug_online_ok(uuid), private.order_item_otc_only(),
  private.order_otc_payment_only() from public, anon, authenticated;

-- Include the catalog classification in the shop detail response.
create or replace function public.get_drug_dictionary_entry(p_id uuid)
returns jsonb
language sql
stable
security invoker
set search_path = public, extensions
as $$
  select jsonb_build_object(
    'id', d.id, 'ten_thuoc', d.ten_thuoc,
    'phan_loai_thuoc_enum', d.phan_loai_thuoc_enum, 'is_active', d.is_active,
    'hoat_chat_chinh', d.hoat_chat_chinh, 'ham_luong', d.ham_luong,
    'dang_bao_che', d.dang_bao_che, 'duong_dung', d.duong_dung,
    'dong_goi', d.dong_goi,
    'so_dang_ky', d.so_dang_ky, 'cong_ty_san_xuat', d.cong_ty_san_xuat,
    'is_da_rut_so_dang_ky', d.is_da_rut_so_dang_ky, 'is_het_han', d.is_het_han,
    'indications', x.indications, 'dosage_instructions', x.dosage_instructions,
    'administration_instructions', x.administration_instructions,
    'contraindications', x.contraindications, 'side_effects', x.side_effects,
    'interactions', x.interactions, 'precautions', x.precautions,
    'source_url', x.source_url, 'monographs', coalesce(m.monographs, '[]'::jsonb)
  )
  from public.commercial_drugs d
  left join public.commercial_drug_details x on x.commercial_drug_id = d.id
  left join lateral (
    select jsonb_agg(to_jsonb(cm) - 'created_at' order by cm.active_ingredient_name) as monographs
      from public.clinical_monographs cm
     where cm.id = d.monograph_id
        or cm.id in (
          select mm.monograph_id
            from public.match_monographs(array(
              select part from public.ingredient_parts(d.hoat_chat_chinh) as ip(part)
            )) mm
        )
  ) m on true
  where d.id = p_id;
$$;

commit;
