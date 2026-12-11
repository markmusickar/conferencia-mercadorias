-- Execute no SQL Editor do Supabase DEPOIS de supabase-historico-alteracoes.sql.
-- Salvar conferência mexendo só no que mudou.
--
-- Antes: ao salvar uma conferência já existente, a função apagava TODOS os itens e inseria todos de
-- novo (todos ganhavam id novo), mesmo que você tivesse mexido em um só.
-- Agora: compara os itens salvos com os enviados (código, descrição, quantidade, observação e foto)
-- e só apaga os que foram alterados ou removidos e só insere os que são novos ou alterados.
-- Os itens que você não mexeu continuam exatamente como estavam (mesmo id, mesma data).
--
-- Continua "tudo ou nada" (uma única chamada), com a trava de dois usuários e o histórico de
-- alterações de quantidade, iguais ao arquivo anterior. Não precisa de permissão nova de UPDATE:
-- usa só apagar e inserir, como já era permitido.
-- Se der algum problema, rode de novo o arquivo supabase-historico-alteracoes.sql para voltar à forma anterior.

begin;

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

    -- Compara item a item (código, descrição, quantidade, observação e foto). Linhas repetidas são
    -- comparadas na ordem. Só mexe no que mudou.
    with novos as (
      select trim(value->>'barcode') as barcode, trim(value->>'description') as description,
             (value->>'quantity')::numeric as quantity, coalesce(value->>'observation', '') as observation,
             coalesce(value->>'photo_path', '') as photo_path, coalesce(value->>'photo_url', '') as photo_url, ord
        from jsonb_array_elements(p_items) with ordinality as t(value, ord)
    ), novos_n as (
      select *, row_number() over (partition by barcode, description, quantity, observation, photo_path, photo_url order by ord) as rn
        from novos
    ), velhos as (
      select id, barcode, description, quantity, coalesce(observation, '') as observation,
             coalesce(photo_path, '') as photo_path, coalesce(photo_url, '') as photo_url,
             row_number() over (partition by barcode, description, quantity, coalesce(observation, ''), coalesce(photo_path, ''), coalesce(photo_url, '') order by id) as rn
        from public.conference_items where conference_id = p_id
    )
    delete from public.conference_items where id in (
      select v.id from velhos v
       where not exists (select 1 from novos_n n
                          where n.barcode = v.barcode and n.description = v.description and n.quantity = v.quantity
                            and n.observation = v.observation and n.photo_path = v.photo_path
                            and n.photo_url = v.photo_url and n.rn = v.rn));

    with novos as (
      select trim(value->>'barcode') as barcode, trim(value->>'description') as description,
             (value->>'quantity')::numeric as quantity, coalesce(value->>'observation', '') as observation,
             coalesce(value->>'photo_path', '') as photo_path, coalesce(value->>'photo_url', '') as photo_url, ord
        from jsonb_array_elements(p_items) with ordinality as t(value, ord)
    ), novos_n as (
      select *, row_number() over (partition by barcode, description, quantity, observation, photo_path, photo_url order by ord) as rn
        from novos
    ), velhos as (
      select barcode, description, quantity, coalesce(observation, '') as observation,
             coalesce(photo_path, '') as photo_path, coalesce(photo_url, '') as photo_url,
             row_number() over (partition by barcode, description, quantity, coalesce(observation, ''), coalesce(photo_path, ''), coalesce(photo_url, '') order by id) as rn
        from public.conference_items where conference_id = p_id
    )
    insert into public.conference_items(conference_id, barcode, description, quantity, observation, photo_path, photo_url)
    select p_id, n.barcode, n.description, n.quantity, n.observation, n.photo_path, n.photo_url
      from novos_n n
     where not exists (select 1 from velhos v
                        where v.barcode = n.barcode and v.description = n.description and v.quantity = n.quantity
                          and v.observation = n.observation and v.photo_path = n.photo_path
                          and v.photo_url = n.photo_url and v.rn = n.rn)
     order by n.ord;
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
    insert into public.conference_items(conference_id, barcode, description, quantity, observation, photo_path, photo_url)
    select p_id, trim(value->>'barcode'), trim(value->>'description'), (value->>'quantity')::numeric,
           coalesce(value->>'observation', ''), coalesce(value->>'photo_path', ''), coalesce(value->>'photo_url', '')
      from jsonb_array_elements(p_items);
  end if;


  return jsonb_build_object('id', conf.id, 'updated_at', conf.updated_at);
end; $$;

revoke all on function public.save_conference(uuid, text, text, jsonb, timestamptz) from public, anon;
grant execute on function public.save_conference(uuid, text, text, jsonb, timestamptz) to authenticated;
notify pgrst, 'reload schema';

commit;
