-- Think: notícias do mercado (uma edição por dia, escrita pelo agente de notícias).
-- 29/12/2026. Pode rodar mais de uma vez: só cria o que falta.

create table if not exists think_noticias (
  id            uuid primary key default gen_random_uuid(),
  dono          uuid not null default auth.uid() references auth.users (id) on delete cascade,
  data          date not null,
  titulo        text not null,
  resumo        text,
  secoes        jsonb not null default '[]'::jsonb,   -- [{ t, itens:[{ t, texto, fonte }] }]
  ideias        jsonb not null default '[]'::jsonb,   -- ["ideia de conteúdo", ...]
  criado_em     timestamptz not null default now(),
  atualizado_em timestamptz not null default now(),
  unique (dono, data)
);
comment on table think_noticias is 'Think: edições das notícias do mercado. Privado.';

alter table think_noticias enable row level security;
drop policy if exists p_dono on think_noticias;
create policy p_dono on think_noticias for all to authenticated
  using (dono = auth.uid()) with check (dono = auth.uid());
grant all on think_noticias to authenticated;

select 'think_noticias' as tabela, count(*) from think_noticias;
