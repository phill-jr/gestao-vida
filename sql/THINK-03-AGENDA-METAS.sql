-- Think: agenda (eventos, aniversários) e metas do ano (mural do sonho, quadro 9 por 9).
-- 29/12/2026. Pode rodar mais de uma vez: só cria o que falta.

create table if not exists think_eventos (
  id            uuid primary key default gen_random_uuid(),
  dono          uuid not null default auth.uid() references auth.users (id) on delete cascade,
  data          date not null,
  hora          time,
  titulo        text not null,
  tipo          text not null default 'compromisso',
  nota          text,
  criado_em     timestamptz not null default now(),
  atualizado_em timestamptz not null default now()
);
comment on table think_eventos is 'Think: eventos e feriados, com contagem de dias. Privado.';
create index if not exists think_eventos_data on think_eventos (dono, data);

create table if not exists think_aniversarios (
  id            uuid primary key default gen_random_uuid(),
  dono          uuid not null default auth.uid() references auth.users (id) on delete cascade,
  nome          text not null,
  dia           int  not null check (dia between 1 and 31),
  mes           int  not null check (mes between 1 and 12),
  ano           int,
  relacao       text,
  nota          text,
  criado_em     timestamptz not null default now(),
  atualizado_em timestamptz not null default now()
);
comment on table think_aniversarios is 'Think: aniversários, com contagem regressiva. Privado.';

create table if not exists think_mural (
  id            uuid primary key default gen_random_uuid(),
  dono          uuid not null default auth.uid() references auth.users (id) on delete cascade,
  ano           int  not null,
  foto          text not null,          -- JPEG encolhido no aparelho, guardado como data URL
  titulo        text,
  area          text,
  realizado     boolean not null default false,
  ordem         int  not null default 0,
  criado_em     timestamptz not null default now(),
  atualizado_em timestamptz not null default now()
);
comment on table think_mural is 'Think: mural do sonho (fotos por ano). Privado.';

create table if not exists think_mandala (
  id            uuid primary key default gen_random_uuid(),
  dono          uuid not null default auth.uid() references auth.users (id) on delete cascade,
  ano           int  not null,
  centro        text,
  pilares       jsonb not null default '[]'::jsonb,   -- 8 x { t, a[8], f[8] }
  criado_em     timestamptz not null default now(),
  atualizado_em timestamptz not null default now(),
  unique (dono, ano)
);
comment on table think_mandala is 'Think: quadro 9 por 9 (meta, 8 pilares, 64 ações), um por ano. Privado.';

do $$ declare t text;
begin
  foreach t in array array['think_eventos','think_aniversarios','think_mural','think_mandala'] loop
    execute format('alter table %I enable row level security', t);
    execute format('drop policy if exists p_dono on %I', t);
    execute format('create policy p_dono on %I for all to authenticated
                    using (dono = auth.uid()) with check (dono = auth.uid())', t);
    execute format('grant all on %I to authenticated', t);
  end loop;
end $$;

select 'think_eventos' as tabela, count(*) from think_eventos
union all select 'think_aniversarios', count(*) from think_aniversarios
union all select 'think_mural', count(*) from think_mural
union all select 'think_mandala', count(*) from think_mandala;
