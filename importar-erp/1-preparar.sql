-- PASSO 1 de 4. Execute no SQL Editor do Supabase (uma vez).
-- Prepara o banco para receber os produtos do ERP. Não apaga nem altera nenhum produto.
--  - cria as colunas novas em products: erp_id, erp_price (preço de venda do ERP) e erp_reference
--  - cria a tabela temporária erp_import, onde os dados do ERP ficam antes de serem aplicados
--  - guarda uma cópia de segurança de products e product_codes (só na primeira vez)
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

create table if not exists public.products_backup_antes_erp as select * from public.products;
create table if not exists public.product_codes_backup_antes_erp as select * from public.product_codes;
alter table public.products_backup_antes_erp enable row level security;
alter table public.product_codes_backup_antes_erp enable row level security;
revoke all on public.products_backup_antes_erp, public.product_codes_backup_antes_erp from anon, authenticated;

notify pgrst, 'reload schema';
commit;
