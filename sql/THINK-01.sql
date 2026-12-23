-- ═══════════════════════════════════════════════════════════════════
-- THINK-01 (08/11/2026): tabelas do diário de bordo, caixa de entrada
-- e revisão da semana. Privado: só o dono lê e grava, sem exceção.
-- Rodar uma vez no SQL Editor do projeto Supabase do Think.
-- Enquanto não rodar, o app guarda no aparelho e avisa na tela.
-- ═══════════════════════════════════════════════════════════════════

-- um registro por dia
create table if not exists think_dias (
  id            uuid primary key default gen_random_uuid(),
  dono          uuid not null default auth.uid() references auth.users (id) on delete cascade,
  data          date not null,
  energia       smallint check (energia between 1 and 5),
  humor         smallint check (humor between 1 and 5),
  foco          smallint check (foco between 1 and 5),
  habitos       jsonb not null default '{}'::jsonb,
  intencao      text,
  prioridades   jsonb not null default '[]'::jsonb,
  aconteceu     text,
  de_onde       text,
  decisao       text,
  aprendizado   text,
  gratidao      text,
  criado_em     timestamptz not null default now(),
  atualizado_em timestamptz not null default now(),
  unique (dono, data)
);
comment on table think_dias is 'Think: diário de bordo, um registro por dia. Privado.';

-- tudo que é jogado na caixa de entrada
create table if not exists think_entradas (
  id            uuid primary key default gen_random_uuid(),
  dono          uuid not null default auth.uid() references auth.users (id) on delete cascade,
  data          date not null default (now() at time zone 'America/Sao_Paulo')::date,
  texto         text not null,
  tipo          text not null default 'captura'
                check (tipo in ('captura','ideia','frase','tarefa','conteudo')),
  status        text not null default 'caixa' check (status in ('caixa','organizado','arquivo')),
  area          text,
  privado       boolean not null default false,
  origem        text not null default 'app',   -- app | telegram
  criado_em     timestamptz not null default now(),
  atualizado_em timestamptz not null default now()
);
create index if not exists think_entradas_dono_data on think_entradas (dono, data desc);
comment on table think_entradas is 'Think: capturas, ideias, frases e tarefas. privado = nunca vai pra IA nem pra conteúdo.';

-- revisão da semana (semana = segunda-feira)
create table if not exists think_revisoes (
  id            uuid primary key default gen_random_uuid(),
  dono          uuid not null default auth.uid() references auth.users (id) on delete cascade,
  semana        date not null,
  repetiu       text,
  aprendi       text,
  prioridades   jsonb not null default '[]'::jsonb,
  criado_em     timestamptz not null default now(),
  atualizado_em timestamptz not null default now(),
  unique (dono, semana)
);
comment on table think_revisoes is 'Think: revisão de domingo. Privado.';

-- RLS: só o dono, ponto
do $$ declare t text;
begin
  foreach t in array array['think_dias','think_entradas','think_revisoes'] loop
    execute format('alter table %I enable row level security', t);
    execute format('drop policy if exists p_dono on %I', t);
    execute format('create policy p_dono on %I for all to authenticated
                    using (dono = auth.uid()) with check (dono = auth.uid())', t);
    execute format('grant all on %I to authenticated', t);
  end loop;
end $$;

-- ═══ Metas e Conquistas (08/11/2026) ═══════════════════════════════
-- metas dos 3 focos; marcos ficam num jsonb [{t, feito, em}]
create table if not exists think_metas (
  id            uuid primary key default gen_random_uuid(),
  dono          uuid not null default auth.uid() references auth.users (id) on delete cascade,
  foco          text not null default 'curto' check (foco in ('curto','medio','longo','outro')),
  titulo        text not null,
  descricao     text,
  tipo          text not null default 'numero' check (tipo in ('numero','marcos','diario')),
  alvo          numeric,
  atual         numeric,
  unidade       text,
  marcos        jsonb not null default '[]'::jsonb,
  inicio        date,
  prazo         date,
  status        text not null default 'ativa' check (status in ('ativa','pausada','concluida')),
  concluida_em  date,
  ordem         int not null default 99,
  criado_em     timestamptz not null default now(),
  atualizado_em timestamptz not null default now()
);
comment on table think_metas is 'Think: metas dos 3 focos (curto Master, médio Agência, longo Marca Pessoal). Privado.';

-- conquistas: manuais e metas batidas (os selos são calculados, não ficam no banco)
create table if not exists think_conquistas (
  id            uuid primary key default gen_random_uuid(),
  dono          uuid not null default auth.uid() references auth.users (id) on delete cascade,
  data          date not null,
  titulo        text not null,
  descricao     text,
  area          text,
  origem        text not null default 'manual' check (origem in ('manual','meta')),
  meta_id       uuid references think_metas (id) on delete set null,
  criado_em     timestamptz not null default now(),
  atualizado_em timestamptz not null default now()
);
comment on table think_conquistas is 'Think: conquistas (manuais e metas batidas). Privado.';

do $$ declare t text;
begin
  foreach t in array array['think_metas','think_conquistas'] loop
    execute format('alter table %I enable row level security', t);
    execute format('drop policy if exists p_dono on %I', t);
    execute format('create policy p_dono on %I for all to authenticated
                    using (dono = auth.uid()) with check (dono = auth.uid())', t);
    execute format('grant all on %I to authenticated', t);
  end loop;
end $$;

select 'think_dias' as tabela, count(*) from think_dias
union all select 'think_entradas', count(*) from think_entradas
union all select 'think_revisoes', count(*) from think_revisoes
union all select 'think_metas', count(*) from think_metas
union all select 'think_conquistas', count(*) from think_conquistas;
