-- Execute UMA vez no SQL Editor do Supabase.
-- Libera a página preco.html (consultar preço sem senha).
-- Quem não está logado NÃO ganha acesso às tabelas: só pode chamar esta função,
-- que devolve ID do ERP, código, descrição, referência e preço de venda (no máximo 20 produtos por busca).
-- Para desligar a consulta pública:  drop function public.consulta_preco(text);
begin;

-- apaga a versão anterior, porque as colunas devolvidas mudaram
drop function if exists public.consulta_preco(text);

create or replace function public.consulta_preco(p_busca text)
returns table (barcode text, description text, erp_price numeric, erp_reference text, erp_id text)
language plpgsql stable security definer set search_path = '' as $$
#variable_conflict use_column
declare
  v_de constant text := 'áàâãäéèêëíìîïóòôõöúùûüç';
  v_para constant text := 'aaaaaeeeeiiiiooooouuuuc';
  v_texto text := left(trim(coalesce(p_busca, '')), 60);
  v_principal text;
  v_palavras text[];
begin
  if length(v_texto) < 2 then return; end if;

  -- código de barras exato (principal ou extra)
  select c.product_barcode into v_principal from public.product_codes c where c.code = v_texto;
  return query
    select p.barcode, p.description, p.erp_price::numeric, p.erp_reference, p.erp_id
      from public.products p where p.barcode = coalesce(v_principal, v_texto);
  if found then return; end if;

  -- por nome, referência ou parte do código: pelo menos 3 letras
  if length(v_texto) < 3 then return; end if;
  v_palavras := regexp_split_to_array(translate(lower(v_texto), v_de, v_para), '\s+');
  return query
    select p.barcode, p.description, p.erp_price::numeric, p.erp_reference, p.erp_id
      from public.products p
     where not exists (
       select 1 from unnest(v_palavras) as w(palavra)
        where strpos(translate(lower(p.barcode || ' ' || p.description || ' ' || coalesce(p.erp_reference, '')), v_de, v_para), w.palavra) = 0)
     order by p.description
     limit 20;
end $$;

revoke all on function public.consulta_preco(text) from public;
grant execute on function public.consulta_preco(text) to anon, authenticated;

notify pgrst, 'reload schema';
commit;
