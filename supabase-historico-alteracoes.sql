-- Execute no SQL Editor do Supabase DEPOIS de supabase-salvar-conferencia.sql.
-- Histórico de alterações de quantidade em conferências já salvas.
--
-- Quando alguém abre uma conferência salva e muda a quantidade de um item (ou inclui/exclui um item),
-- o banco guarda: produto, quantidade antes, quantidade depois, quem alterou e quando.
-- O app mostra isso como aviso "ALTERADO: 10 → 12" no item, no histórico e na tela de preços.
--
-- O registro é feito pelo próprio banco, dentro de save_conference, comparando o que estava salvo
-- com o que está sendo salvo agora. Ninguém consegue editar ou apagar o histórico pelo app
-- (só some junto se a conferência inteira for excluída).

begin;

create table if not exists public.conference_item_changes (
  id bigint generated always as identity primary key,
  conference_id uuid not null references public.conferences(id) on delete cascade,
  barcode text not null,
  description text not null default '',
  old_quantity numeric,          -- nulo = item incluído depois de salvar
  new_quantity numeric,          -- nulo = item excluído depois de salvar
  changed_by uuid default auth.uid(),
  changed_by_name text not null default '',
  changed_at timestamptz not null default now()
);
create index if not exists conference_item_changes_conf_idx on public.conference_item_changes(conference_id, changed_at);

alter table public.conference_item_changes enable row level security;
revoke all on public.conference_item_changes from anon, authenticated;
grant select, insert on public.conference_item_changes to authenticated;

-- Vê o histórico quem consegue ver a conferência (a regra da própria tabela conferences vale aqui).
drop policy if exists "ver historico de quem ve a conferencia" on public.conference_item_changes;
create policy "ver historico de quem ve a conferencia" on public.conference_item_changes for select to authenticated
using (exists (select 1 from public.conferences c where c.id = conference_id));

-- Só grava em nome de si mesmo, em conferência que a pessoa enxerga, e só conferente/admin.
drop policy if exists "gravar historico ao salvar" on public.conference_item_changes;
create policy "gravar historico ao salvar" on public.conference_item_changes for insert to authenticated
with check (
  changed_by = auth.uid()
  and coalesce(public.my_role(), '') in ('conferente', 'admin')
  and exists (select 1 from public.conferences c where c.id = conference_id)
);

-- Mesma função de supabase-salvar-conferencia.sql, agora registrando as alterações antes de trocar os itens.
create or replace function public.save_conference(
  p_id uuid, p_invoice text, p_inspector text, p_items jsonb, p_expected_updated_at timestamptz
) returns jsonb language plpgsql security invoker set search_path = public as $$
declare
  conf public.conferences%rowtype;
  item jsonb;
  editor text := coalesce(nullif(split_part(coalesce(auth.jwt()->>'email', ''), '@', 1), ''), '');
begin
  if auth.uid() is null or coalesce(public.my_role(), '') not in ('conferente', 'admin') then
    raise exception 'Sem permissão para salvar conferências';
  end if;
  if p_id is null or nullif(trim(p_invoice), '') is null or nullif(trim(p_inspector), '') is null
     or jsonb_typeof(p_items) is distinct from 'array' then
    raise exception 'Conferência inválida';
  end if;
  if jsonb_array_length(p_items) < 1 or jsonb_array_length(p_items) > 500 then
    raise exception 'Quantidade de itens inválida';
  end if;
  for item in select value from jsonb_array_elements(p_items) loop
    if jsonb_typeof(item) is distinct from 'object'
       or nullif(trim(item->>'barcode'), '') is null
       or nullif(trim(item->>'description'), '') is null
       or coalesce(item->>'quantity', '') !~ '^[0-9]+([.][0-9]+)?$'
       or (item->>'quantity')::numeric < 1 or (item->>'quantity')::numeric > 1000000000 then
      raise exception 'Item inválido na conferência';
    end if;
  end loop;

  -- Trava a conferência enquanto salva, para duas pessoas não gravarem ao mesmo tempo.
  perform pg_advisory_xact_lock(20261112, hashtext(p_id::text));
  select * into conf from public.conferences where id = p_id;

  if found then
    if conf.record_kind is distinct from 'conference' then
      raise exception 'Este registro não é uma conferência';
    end if;
    if p_expected_updated_at is not null and conf.updated_at is distinct from p_expected_updated_at then
      raise exception 'CONFERENCIA_ALTERADA: esta conferência foi alterada por outra pessoa depois que você a abriu';
    end if;
    update public.conferences
       set invoice_number = trim(p_invoice), inspector_name = trim(p_inspector), status = 'salva', updated_at = now()
     where id = p_id
    returning * into conf;
    if not found then raise exception 'Sem permissão para alterar esta conferência'; end if;

    -- Compara a quantidade de cada produto (somando linhas repetidas) antes x depois.
    insert into public.conference_item_changes(conference_id, barcode, description, old_quantity, new_quantity, changed_by, changed_by_name)
    select p_id, coalesce(n.barcode, o.barcode), coalesce(n.description, o.description), o.qty, n.qty, auth.uid(), editor
      from (select barcode, max(description) as description, sum(quantity) as qty
              from public.conference_items where conference_id = p_id group by barcode) o
      full join (select trim(value->>'barcode') as barcode, max(trim(value->>'description')) as description,
                        sum((value->>'quantity')::numeric) as qty
                   from jsonb_array_elements(p_items) group by 1) n on n.barcode = o.barcode
     where o.qty is distinct from n.qty;

    delete from public.conference_items where conference_id = p_id;
  else
    if p_expected_updated_at is not null then
      raise exception 'CONFERENCIA_NAO_ENCONTRADA: esta conferência não existe mais (pode ter sido excluída)';
    end if;
    begin
      insert into public.conferences(id, invoice_number, inspector_name, status, created_by, record_kind, created_at, updated_at)
      values (p_id, trim(p_invoice), trim(p_inspector), 'salva', auth.uid(), 'conference', now(), now())
      returning * into conf;
    exception when unique_violation then
      raise exception 'Sem permissão para alterar esta conferência';
    end;
  end if;

  insert into public.conference_items(conference_id, barcode, description, quantity, observation, photo_path, photo_url)
  select p_id, trim(value->>'barcode'), trim(value->>'description'), (value->>'quantity')::numeric,
         coalesce(value->>'observation', ''), coalesce(value->>'photo_path', ''), coalesce(value->>'photo_url', '')
    from jsonb_array_elements(p_items);

  return jsonb_build_object('id', conf.id, 'updated_at', conf.updated_at);
end; $$;

revoke all on function public.save_conference(uuid, text, text, jsonb, timestamptz) from public, anon;
grant execute on function public.save_conference(uuid, text, text, jsonb, timestamptz) to authenticated;
notify pgrst, 'reload schema';

commit;
