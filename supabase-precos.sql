-- Execute no SQL Editor do Supabase antes de publicar a interface.
-- Preço de venda dos itens de uma conferência, para cadastrar depois.
-- Fica numa tabela separada: se o conferente salvar a conferência de novo, os preços não se perdem.
-- Só administrador e compras veem e alteram.
--
-- Para a pessoa que vai colocar os preços (sem ser administrador), mude o perfil dela:
--   update public.profiles set role = 'compras' where email = 'usuario@lojaosuper20cupira.com.br';
begin;

create table if not exists public.conference_prices (
  conference_id uuid not null references public.conferences(id) on delete cascade,
  barcode text not null check (length(trim(barcode)) > 0),
  price numeric(12,2) not null check (price > 0),
  updated_at timestamptz not null default now(),
  primary key (conference_id, barcode)
);

alter table public.conference_prices enable row level security;
revoke all on public.conference_prices from anon, authenticated;
grant select, insert, update, delete on public.conference_prices to authenticated;
drop policy if exists "admin e compras cuidam dos precos" on public.conference_prices;
create policy "admin e compras cuidam dos precos" on public.conference_prices for all to authenticated
using (public.my_role() in ('admin', 'compras'))
with check (public.my_role() in ('admin', 'compras'));

notify pgrst, 'reload schema';
commit;
