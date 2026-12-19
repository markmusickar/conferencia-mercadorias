-- Execute UMA vez no SQL Editor do Supabase.
-- Habilita a tela "Atualizar produtos do ERP" (aba Produtos cadastrados, só para o admin).
-- Depois disso, para atualizar os produtos basta exportar o CSV do ERP e escolher o arquivo na tela:
-- não precisa mais colar SQL.
--
-- Não apaga nem altera nenhum produto agora. Só cria colunas/tabelas de apoio e duas funções que só o admin consegue chamar.
-- As regras de importação são as mesmas do 4-aplicar.sql (código repetido em vários produtos não entra,
-- o primeiro código é o principal, os outros viram códigos extras, vínculos feitos no sistema nunca são desfeitos).
begin;

alter table public.products add column if not exists erp_id text;
alter table public.products add column if not exists erp_price numeric(12,2) check (erp_price is null or erp_price >= 0);
alter table public.products add column if not exists erp_reference text;

create table if not exists public.erp_import (
  erp_id text not null,
  seq integer not null,
  code text not null check (length(trim(code)) > 0),
  description text not null check (length(trim(description)) > 0),
  price numeric(12,2),
  reference text,
  status text,
  primary key (erp_id, seq)
);
alter table public.erp_import enable row level security;
revoke all on public.erp_import from anon, authenticated;

-- cópia de segurança (só se ainda não existir)
create table if not exists public.products_backup_antes_erp as select * from public.products;
create table if not exists public.product_codes_backup_antes_erp as select * from public.product_codes;
alter table public.products_backup_antes_erp enable row level security;
alter table public.product_codes_backup_antes_erp enable row level security;
revoke all on public.products_backup_antes_erp, public.product_codes_backup_antes_erp from anon, authenticated;

-- Recebe um pedaço do arquivo. O primeiro pedaço (p_reset = true) limpa a área de carga antes.
create or replace function public.erp_import_chunk(p_rows jsonb, p_reset boolean default false)
returns integer language plpgsql security definer set search_path = '' as $$
declare n integer;
begin
  if public.my_role() is distinct from 'admin' then raise exception 'Somente o admin pode atualizar os produtos'; end if;
  if jsonb_typeof(p_rows) is distinct from 'array' or jsonb_array_length(p_rows) > 3000 then raise exception 'Pedaço inválido'; end if;
  if p_reset then delete from public.erp_import where true; end if;
  insert into public.erp_import (erp_id, seq, code, description, price, reference, status)
  select trim(r->>'erp_id'), (r->>'seq')::integer, trim(r->>'code'), trim(r->>'description'),
         nullif(r->>'price', '')::numeric(12,2), nullif(trim(coalesce(r->>'reference', '')), ''), r->>'status'
    from jsonb_array_elements(p_rows) r
  on conflict (erp_id, seq) do update
     set code = excluded.code, description = excluded.description, price = excluded.price,
         reference = excluded.reference, status = excluded.status;
  get diagnostics n = row_count;
  return n;
end $$;

-- Aplica a carga nos produtos. Tudo ou nada.
create or replace function public.erp_import_apply()
returns jsonb language plpgsql security definer set search_path = '' as $$
declare
  v_prod integer; v_extra integer; v_pulados integer; v_extras_pulados integer; v_total integer;
begin
  if public.my_role() is distinct from 'admin' then raise exception 'Somente o admin pode atualizar os produtos'; end if;
  if not exists (select 1 from public.erp_import) then raise exception 'Nenhum dado carregado do ERP'; end if;
  lock table public.products, public.product_codes in share row exclusive mode;

  create temp table _cod on commit drop as
    select e.erp_id, e.seq, trim(e.code) as code, trim(e.description) as description,
           nullif(e.price, 0) as price, nullif(trim(coalesce(e.reference, '')), '') as reference
      from public.erp_import e
     where e.code in (select code from public.erp_import group by code having count(distinct erp_id) = 1);

  create temp table _prod on commit drop as
    select distinct on (erp_id) erp_id, code as main, description, price, reference
      from _cod order by erp_id, seq;

  create temp table _pulados on commit drop as
    select p.erp_id, p.main from _prod p
     where exists (select 1 from public.product_codes pc where pc.code = p.main);
  delete from _prod p where p.erp_id in (select erp_id from _pulados);

  insert into public.products (barcode, description, updated_at, erp_id, erp_price, erp_reference)
  select main, description, now(), erp_id, price, reference from _prod
  on conflict (barcode) do update
     set description = excluded.description, updated_at = now(),
         erp_id = excluded.erp_id, erp_price = excluded.erp_price, erp_reference = excluded.erp_reference;

  create temp table _extra on commit drop as
    select c.erp_id, c.code, p.main
      from _cod c join _prod p on p.erp_id = c.erp_id
     where c.code <> p.main;

  create temp table _extras_ja_vinculados on commit drop as
    select x.* from _extra x
     where exists (select 1 from public.product_codes pc where pc.code = x.code and pc.product_barcode <> x.main);
  delete from _extra x where exists (select 1 from _extras_ja_vinculados j where j.code = x.code);

  update public.product_codes pc set product_barcode = x.main
    from _extra x where pc.product_barcode = x.code and pc.code <> x.main;
  delete from public.product_codes pc using _extra x where pc.product_barcode = x.code;
  delete from public.products pr using _extra x where pr.barcode = x.code;

  insert into public.product_codes (code, product_barcode)
  select code, main from _extra
  on conflict (code) do nothing;

  select count(*) into v_prod from _prod;
  select count(*) into v_extra from _extra;
  select count(*) into v_pulados from _pulados;
  select count(*) into v_extras_pulados from _extras_ja_vinculados;
  select count(*) into v_total from public.products;
  return jsonb_build_object('produtos', v_prod, 'extras', v_extra, 'pulados', v_pulados,
                            'extras_pulados', v_extras_pulados, 'total', v_total);
end $$;

revoke all on function public.erp_import_chunk(jsonb, boolean) from public, anon;
revoke all on function public.erp_import_apply() from public, anon;
grant execute on function public.erp_import_chunk(jsonb, boolean) to authenticated;
grant execute on function public.erp_import_apply() to authenticated;

notify pgrst, 'reload schema';
commit;
