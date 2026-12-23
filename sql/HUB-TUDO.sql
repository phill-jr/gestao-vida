-- HUB-TUDO (23/12/2026): tudo que o hub da vida precisa num banco novo, num copiar e colar só.
-- Junta THINK-TUDO (financeiro + diário, metas, conquistas) e THINK-02 (Canais Dark).

-- ═══════════════════════════════════════════════════════════════════
-- THINK-00 (08/11/2026): Financeiro pessoal no banco próprio do Think.
-- Mesmo esquema do masterinfo-gestao (CORREÇÃO 12 + 25), copiado pra
-- cá porque o Think saiu do banco da Master. Privado: só o dono.
-- ═══════════════════════════════════════════════════════════════════

create or replace function set_updated_at()
returns trigger language plpgsql as $$
begin
  new.updated_at := now();
  return new;
end $$;

-- ── contas (banco, cartão, dinheiro) ────────────────────────────
create table if not exists fin_contas (
  id           uuid primary key default gen_random_uuid(),
  dono         uuid not null default auth.uid() references auth.users (id) on delete cascade,
  nome         text not null,
  tipo         text not null default 'corrente'
               check (tipo in ('corrente','poupanca','cartao','dinheiro','investimento')),
  instituicao  text,
  ativa        boolean not null default true,
  created_at   timestamptz not null default now(),
  updated_at   timestamptz not null default now(),
  unique (dono, nome)
);

comment on table fin_contas is
  'Contas do financeiro pessoal. Privado: cada dono só enxerga as suas.';

-- ── categorias ──────────────────────────────────────────────────
create table if not exists fin_categorias (
  id          uuid primary key default gen_random_uuid(),
  dono        uuid not null default auth.uid() references auth.users (id) on delete cascade,
  nome        text not null,
  grupo       text not null default 'variavel'
              check (grupo in ('receita','fixo','variavel','divida','investimento','transferencia')),
  essencial   boolean not null default false,
  orcamento   numeric(12,2),
  cor         text,
  icone       text default 'money',
  ordem       int not null default 100,
  created_at  timestamptz not null default now(),
  updated_at  timestamptz not null default now(),
  unique (dono, nome)
);

comment on column fin_categorias.grupo is
  'transferencia não é gasto nem receita (PIX entre contas próprias, pagamento de fatura) — fica fora de toda soma.';
comment on column fin_categorias.essencial is
  'Separa o que você teria de pagar de qualquer jeito do que é escolha. É o corte que responde "dá para cortar quanto?".';
comment on column fin_categorias.orcamento is
  'Teto mensal em R$. Nulo = sem teto definido.';

-- ── regras aprendidas ───────────────────────────────────────────
create table if not exists fin_regras (
  id           uuid primary key default gen_random_uuid(),
  dono         uuid not null default auth.uid() references auth.users (id) on delete cascade,
  padrao       text not null,
  categoria_id uuid not null references fin_categorias (id) on delete cascade,
  prioridade   int not null default 100,
  origem       text not null default 'manual' check (origem in ('manual','aprendida')),
  created_at   timestamptz not null default now(),
  unique (dono, padrao)
);

comment on table fin_regras is
  'Trecho procurado na descrição → categoria. As regras daqui vencem as sementes embutidas no app: quando você corrige uma categoria, a correção fica.';
comment on column fin_regras.padrao is
  'Comparado em texto minúsculo e sem acento, por "contém". Menor prioridade é testada antes.';

-- ── lançamentos ─────────────────────────────────────────────────
create table if not exists fin_lancamentos (
  id                 uuid primary key default gen_random_uuid(),
  dono               uuid not null default auth.uid() references auth.users (id) on delete cascade,
  conta_id           uuid references fin_contas (id) on delete set null,
  data               date not null,
  descricao          text not null,
  descricao_original text,
  valor              numeric(14,2) not null,
  categoria_id       uuid references fin_categorias (id) on delete set null,
  origem             text not null default 'ofx' check (origem in ('ofx','csv','manual')),
  id_externo         text,
  impressao          text not null,
  ignorado           boolean not null default false,
  observacao         text,
  created_at         timestamptz not null default now(),
  updated_at         timestamptz not null default now(),
  unique (dono, impressao)
);

comment on column fin_lancamentos.valor is
  'Negativo é saída, positivo é entrada. Um só campo com sinal evita a dúvida eterna de qual coluna somar.';
comment on column fin_lancamentos.impressao is
  'Digital do lançamento (conta|data|valor|descrição). É o que impede o mesmo extrato de entrar duas vezes. Repetição legítima no mesmo dia ganha sufixo #1, #2 — por isso a contagem por ocorrência, e não um simples "já existe".';
comment on column fin_lancamentos.id_externo is
  'FITID do OFX quando o banco manda. Quando existe, ele vira a impressão: é identificador do próprio banco, mais confiável que qualquer digital montada por nós.';
comment on column fin_lancamentos.ignorado is
  'Fica no histórico mas sai das somas. Para estorno, duplicata do banco, lançamento que não é seu.';

create index if not exists idx_fin_lanc_dono_data on fin_lancamentos (dono, data desc);
create index if not exists idx_fin_lanc_categoria on fin_lancamentos (categoria_id);

-- ── updated_at ──────────────────────────────────────────────────
do $$ declare t text;
begin
  foreach t in array array['fin_contas','fin_categorias','fin_lancamentos'] loop
    execute format('drop trigger if exists trg_updated_at on %I', t);
    execute format('create trigger trg_updated_at before update on %I
                    for each row execute function set_updated_at()', t);
  end loop;
end $$;

-- ── RLS: só o dono, ponto ───────────────────────────────────────
-- Sem exceção para administrador. Extrato bancário não tem por que
-- ter porta dos fundos, e uma porta que existe um dia é usada.
do $$ declare t text;
begin
  foreach t in array array['fin_contas','fin_categorias','fin_regras','fin_lancamentos'] loop
    execute format('alter table %I enable row level security', t);
    execute format('drop policy if exists p_dono on %I', t);
    execute format('create policy p_dono on %I for all to authenticated
                    using (dono = auth.uid()) with check (dono = auth.uid())', t);
    execute format('grant all on %I to authenticated', t);
  end loop;
end $$;

-- ── saldo das contas ────────────────────────────────────────────
alter table fin_contas add column if not exists saldo numeric(14,2);
alter table fin_contas add column if not exists saldo_em date;

comment on column fin_contas.saldo is
  'Quanto tem na conta hoje, digitado à mão. Em cartão é a fatura em aberto (positivo) e entra subtraindo do total.';
comment on column fin_contas.saldo_em is
  'Dia em que o saldo foi atualizado — para a tela avisar quando o número envelheceu.';

-- ── contas fixas (o que repete todo mês) ────────────────────────
create table if not exists fin_fixas (
  id           uuid primary key default gen_random_uuid(),
  dono         uuid not null default auth.uid() references auth.users (id) on delete cascade,
  nome         text not null,
  tipo         text not null default 'pagar' check (tipo in ('pagar','receber')),
  valor        numeric(12,2) not null default 0,
  dia          int not null default 10 check (dia between 1 and 31),
  categoria_id uuid references fin_categorias (id) on delete set null,
  ativa        boolean not null default true,
  created_at   timestamptz not null default now(),
  updated_at   timestamptz not null default now(),
  unique (dono, nome)
);

comment on table fin_fixas is
  'Contas e entradas que repetem todo mês (aluguel, luz, salário). O valor é o previsto; o pago de cada mês fica em fin_fixas_mes.';

-- Uma linha por conta fixa por mês, só quando foi paga/recebida.
-- Mês sem linha = ainda em aberto. Assim virar o mês não exige nada.
create table if not exists fin_fixas_mes (
  id         uuid primary key default gen_random_uuid(),
  dono       uuid not null default auth.uid() references auth.users (id) on delete cascade,
  fixa_id    uuid not null references fin_fixas (id) on delete cascade,
  mes        text not null check (mes ~ '^\d{4}-\d{2}$'),
  valor      numeric(12,2),
  pago_em    date not null default current_date,
  created_at timestamptz not null default now(),
  unique (dono, fixa_id, mes)
);

comment on column fin_fixas_mes.valor is
  'Quanto foi pago de fato. Nulo = o valor previsto da conta fixa.';

-- ── metas / caixinhas ───────────────────────────────────────────
create table if not exists fin_metas (
  id         uuid primary key default gen_random_uuid(),
  dono       uuid not null default auth.uid() references auth.users (id) on delete cascade,
  nome       text not null,
  alvo       numeric(14,2) not null check (alvo > 0),
  guardado   numeric(14,2) not null default 0,
  prazo      date,
  cor        text,
  ordem      int not null default 100,
  concluida  boolean not null default false,
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now(),
  unique (dono, nome)
);

comment on table fin_metas is
  'Caixinhas com objetivo (reserva de emergência, viagem). Guardado é atualizado à mão.';

-- ── updated_at ──────────────────────────────────────────────────
do $$ declare t text;
begin
  foreach t in array array['fin_fixas','fin_metas'] loop
    execute format('drop trigger if exists trg_updated_at on %I', t);
    execute format('create trigger trg_updated_at before update on %I
                    for each row execute function set_updated_at()', t);
  end loop;
end $$;

-- ── RLS: só o dono ──────────────────────────────────────────────
do $$ declare t text;
begin
  foreach t in array array['fin_fixas','fin_fixas_mes','fin_metas'] loop
    execute format('alter table %I enable row level security', t);
    execute format('drop policy if exists p_dono on %I', t);
    execute format('create policy p_dono on %I for all to authenticated
                    using (dono = auth.uid()) with check (dono = auth.uid())', t);
    execute format('grant all on %I to authenticated', t);
  end loop;
end $$;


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
