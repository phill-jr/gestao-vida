-- Think: espelho da planilha da casa e faturas da agência (29/12/2026)
-- fin_planilha       um mês da planilha "Finanças | Casa" por linha; quem grava é agentes/financas.py
-- think_fat_cadastros marca (1 linha), clientes e serviços da agência
-- think_faturas      as faturas; "atrasada" não é guardada: é enviada com vencimento no passado

create table if not exists fin_planilha (
  id            uuid primary key default gen_random_uuid(),
  dono          uuid not null default auth.uid() references auth.users (id) on delete cascade,
  mes           text not null,                       -- AAAA-MM
  linhas        jsonb not null default '[]'::jsonb,  -- [{lado, data, desc, cat, valor, quem, forma, tipo, parcela, termina, pago, grupo}]
  atualizado_em timestamptz not null default now(),
  unique (dono, mes)
);

create table if not exists think_fat_cadastros (
  id            uuid primary key default gen_random_uuid(),
  dono          uuid not null default auth.uid() references auth.users (id) on delete cascade,
  tipo          text not null check (tipo in ('marca','cliente','servico')),
  nome          text not null,
  dados         jsonb not null default '{}'::jsonb,
  criado_em     timestamptz not null default now(),
  atualizado_em timestamptz not null default now()
);

create table if not exists think_faturas (
  id            uuid primary key default gen_random_uuid(),
  dono          uuid not null default auth.uid() references auth.users (id) on delete cascade,
  numero        int not null,
  emissao       date not null default current_date,
  vencimento    date,
  cliente_id    uuid references think_fat_cadastros (id) on delete set null,
  cliente       jsonb not null default '{}'::jsonb,  -- cópia do cliente no dia da fatura
  itens         jsonb not null default '[]'::jsonb,  -- [{desc, qtd, preco}]
  desconto      numeric not null default 0,
  total         numeric not null default 0,
  obs           text,
  status        text not null default 'rascunho' check (status in ('rascunho','enviada','paga')),
  pago_em       date,
  criado_em     timestamptz not null default now(),
  atualizado_em timestamptz not null default now(),
  unique (dono, numero)
);

do $$
declare t text;
begin
  foreach t in array array['fin_planilha','think_fat_cadastros','think_faturas'] loop
    execute format('alter table %I enable row level security', t);
    execute format('drop policy if exists p_dono on %I', t);
    execute format('create policy p_dono on %I for all to authenticated using (dono = auth.uid()) with check (dono = auth.uid())', t);
  end loop;
end $$;

select 'fin_planilha' as tabela, count(*) from fin_planilha
union all select 'think_fat_cadastros', count(*) from think_fat_cadastros
union all select 'think_faturas', count(*) from think_faturas;
