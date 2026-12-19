-- PASSO 3 de 4. Só olha, não altera nada. Rode as duas consultas, uma de cada vez.

-- Consulta A: resumo
with codigos as (
  select code, count(distinct erp_id) as produtos from public.erp_import group by code
)
select
  (select count(distinct erp_id) from public.erp_import)                               as produtos_no_arquivo,
  (select count(*) from public.erp_import)                                             as codigos_no_arquivo,
  (select count(*) from codigos where produtos > 1)                                    as codigos_repetidos_em_varios_produtos_nao_serao_importados,
  (select count(*) from public.products)                                               as produtos_hoje_no_sistema,
  (select count(*) from public.products p where exists (select 1 from public.erp_import e where e.code = p.barcode)) as produtos_do_sistema_que_aparecem_no_erp,
  (select count(*) from public.product_codes)                                          as codigos_extras_hoje;

-- Consulta B: códigos que aparecem em mais de um produto do ERP (ficam de fora da importação)
select e.code as codigo, e.erp_id, e.description as descricao, e.price as preco
from public.erp_import e
where e.code in (select code from public.erp_import group by code having count(distinct erp_id) > 1)
order by e.code, e.erp_id;
