-- ═══════════════════════════════════════════════════════════════════
-- THINK-02 (23/12/2026): menu Canais Dark do hub.
-- A fábrica continua no PC (render, voz, edição). O hub só mostra e
-- decide: o PC manda a esteira e as peças pra aprovar; você aprova ou
-- não aprova no link; o PC lê a decisão e segue a linha.
-- Privado: só o dono lê e decide. O PC grava com a chave secreta.
-- ═══════════════════════════════════════════════════════════════════

-- um registro por canal, com a foto da esteira que o PC mandou por último
create table if not exists dark_canais (
  id            uuid primary key default gen_random_uuid(),
  dono          uuid not null default auth.uid() references auth.users (id) on delete cascade,
  slug          text not null,
  nome          text not null,
  nicho         text,
  plataforma    text default 'YouTube',
  link          text,
  status        text not null default 'montando' check (status in ('montando','no_ar','pausado')),
  esteira       jsonb not null default '{}'::jsonb,   -- estações, vídeos e maestro, como o PC vê
  pc_visto_em   timestamptz,                          -- última vez que o PC falou com o hub
  criado_em     timestamptz not null default now(),
  atualizado_em timestamptz not null default now(),
  unique (dono, slug)
);
comment on table dark_canais is 'Hub › Canais Dark: canais e a última foto da linha de produção.';

-- fila de aprovação: cada peça que precisa de um sim ou um não
create table if not exists dark_itens (
  id            uuid primary key default gen_random_uuid(),
  dono          uuid not null default auth.uid() references auth.users (id) on delete cascade,
  canal         text not null,                        -- slug do canal
  chave         text not null,                        -- quem é a peça pro PC (linha:23:edicao, avulso:...)
  origem        text not null default 'avulso' check (origem in ('linha','avulso')),
  tipo          text not null default 'video'
                check (tipo in ('video','voz','thumb','roteiro','titulo','estilo','pauta')),
  titulo        text not null,
  olhar         text,                                 -- o que olhar antes de decidir
  texto         text,                                 -- roteiro ou texto da peça, quando tem
  midia         jsonb not null default '[]'::jsonb,   -- [{t:'video'|'imagem'|'audio', nome, caminho}]
  opcoes        jsonb not null default '[]'::jsonb,   -- escolhas (ex.: 3 títulos)
  status        text not null default 'pendente' check (status in ('pendente','aprovado','reprovado')),
  escolha       int,                                  -- opção escolhida (1, 2, 3)
  motivos       jsonb not null default '[]'::jsonb,   -- etiquetas do não
  comentario    text,                                 -- o que mudar, com as palavras dele
  decidido_em   timestamptz,
  aplicado_em   timestamptz,                          -- quando o PC leu a decisão
  aplicado_nota text,                                 -- o que o PC fez com ela
  criado_em     timestamptz not null default now(),
  atualizado_em timestamptz not null default now(),
  unique (dono, chave)
);
create index if not exists dark_itens_dono_status on dark_itens (dono, status, criado_em desc);
comment on table dark_itens is 'Hub › Canais Dark: fila do aprova e não aprova. O PC cria, o dono decide, o PC aplica.';

do $$
declare t text;
begin
  foreach t in array array['dark_canais','dark_itens'] loop
    execute format('alter table %I enable row level security', t);
    execute format('drop policy if exists p_dono on %I', t);
    execute format('create policy p_dono on %I for all to authenticated
                    using (dono = auth.uid()) with check (dono = auth.uid())', t);
  end loop;
end $$;

-- arquivos das peças (prévia, thumb, áudio): balde fechado, pasta = id do dono
insert into storage.buckets (id, name, public, file_size_limit)
values ('dark', 'dark', false, 52428800)
on conflict (id) do nothing;

drop policy if exists dark_dono_le on storage.objects;
create policy dark_dono_le on storage.objects for select to authenticated
  using (bucket_id = 'dark' and (storage.foldername(name))[1] = auth.uid()::text);
