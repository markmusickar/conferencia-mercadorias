-- Execute no SQL Editor do Supabase, uma vez, depois de supabase-precos.sql.
-- Preço de compra (opcional) dos itens de uma conferência. SOMENTE o administrador vê e altera.
-- Fica numa tabela separada do preço de venda porque o perfil "compras" pode ler a tabela conference_prices.
begin;

create table if not exists public.conference_costs (
  conference_id uuid not null references public.conferences(id) on delete cascade,
  barcode text not null check (length(trim(barcode)) > 0),
  price numeric(12,2) not null check (price > 0),
  updated_at timestamptz not null default now(),
  primary key (conference_id, barcode)
);

alter table public.conference_costs enable row level security;
revoke all on public.conference_costs from anon, authenticated;
grant select, insert, update, delete on public.conference_costs to authenticated;
drop policy if exists "so admin cuida do preco de compra" on public.conference_costs;
create policy "so admin cuida do preco de compra" on public.conference_costs for all to authenticated
using (public.my_role() = 'admin')
with check (public.my_role() = 'admin');

notify pgrst, 'reload schema';
commit;
