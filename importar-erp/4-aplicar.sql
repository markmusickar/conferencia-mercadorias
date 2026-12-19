-- PASSO 4 de 4. Aplica a importação dos produtos do ERP. Rode UMA vez, depois de conferir (passo 3).
-- Tudo ou nada: se der erro em qualquer ponto, nada é gravado.
--
-- Regras:
--  - Código de barras repetido em mais de um produto do ERP NÃO é importado (não dá para saber de qual é).
--  - O primeiro código de cada produto do ERP vira o código principal. Os outros viram "códigos extras",
--    que contam no mesmo produto (como o botão de vincular códigos do sistema).
--  - A descrição do ERP substitui a descrição que já estava no sistema para o mesmo código.
--  - Um vínculo que alguém já fez no sistema entre dois códigos não é desfeito. Esse caso fica de fora.
--  - Um código extra que já existia como produto separado é unido ao produto principal, como no botão de vincular.
--  - Preço zero no ERP vira "sem preço" (nulo).
--  - Cópia de segurança antes: tabelas products_backup_antes_erp e product_codes_backup_antes_erp (passo 1).
begin;
lock table public.products, public.product_codes in share row exclusive mode;

create temp table _cod on commit drop as
  select e.erp_id, e.seq, trim(e.code) as code, trim(e.description) as description,
         nullif(e.price, 0) as price, nullif(trim(coalesce(e.reference, '')), '') as reference
    from public.erp_import e
   where e.code in (select code from public.erp_import group by code having count(distinct erp_id) = 1);

-- código principal: o primeiro de cada produto
create temp table _prod on commit drop as
  select distinct on (erp_id) erp_id, code as main, description, price, reference
    from _cod order by erp_id, seq;

-- se o código principal já é código extra de outro produto no sistema, quem vinculou manda: fica de fora
create temp table _pulados on commit drop as
  select p.erp_id, p.main from _prod p
   where exists (select 1 from public.product_codes pc where pc.code = p.main);
delete from _prod p where p.erp_id in (select erp_id from _pulados);

insert into public.products (barcode, description, updated_at, erp_id, erp_price, erp_reference)
select main, description, now(), erp_id, price, reference from _prod
on conflict (barcode) do update
   set description = excluded.description, updated_at = now(),
       erp_id = excluded.erp_id, erp_price = excluded.erp_price, erp_reference = excluded.erp_reference;

-- códigos extras
create temp table _extra on commit drop as
  select c.erp_id, c.code, p.main
    from _cod c join _prod p on p.erp_id = c.erp_id
   where c.code <> p.main;

-- já vinculado a outro produto no sistema: não mexe
create temp table _extras_ja_vinculados on commit drop as
  select x.* from _extra x
   where exists (select 1 from public.product_codes pc where pc.code = x.code and pc.product_barcode <> x.main);
delete from _extra x where exists (select 1 from _extras_ja_vinculados j where j.code = x.code);

-- o código extra já existia como produto separado: leva os extras dele para o principal e apaga o repetido
update public.product_codes pc set product_barcode = x.main
  from _extra x where pc.product_barcode = x.code and pc.code <> x.main;
delete from public.product_codes pc using _extra x where pc.product_barcode = x.code;
delete from public.products pr using _extra x where pr.barcode = x.code;

insert into public.product_codes (code, product_barcode)
select code, main from _extra
on conflict (code) do nothing;

select
  (select count(*) from _prod)                  as produtos_importados_ou_atualizados,
  (select count(*) from _extra)                 as codigos_extras_vinculados,
  (select count(*) from _pulados)               as produtos_pulados_por_vinculo_existente,
  (select count(*) from _extras_ja_vinculados)  as extras_pulados_por_vinculo_existente,
  (select count(*) from public.products)        as produtos_no_sistema_agora;

commit;
