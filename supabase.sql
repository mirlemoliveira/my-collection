-- Coleção de photocards: banco de dados no Supabase
-- Cole tudo no SQL Editor do seu projeto Supabase e clique em Run.

-- PCs da coleção
create table if not exists public.cards (
  id uuid primary key default gen_random_uuid(),
  user_id uuid not null default auth.uid() references auth.users on delete cascade,
  membro text,
  album text,
  versao text,
  pob text,
  nome text,
  tags text[] not null default '{}',
  estado text not null default 'tenho',
  img text,
  img_path text,
  cat text,
  created_at timestamptz not null default now()
);
create index if not exists cards_user_idx on public.cards (user_id);

-- Binders: slots guarda { "posição": id_do_pc }
create table if not exists public.binders (
  id uuid primary key default gen_random_uuid(),
  user_id uuid not null default auth.uid() references auth.users on delete cascade,
  nome text not null,
  bolsos int not null check (bolsos in (2, 4, 6, 9)),
  paginas int not null default 10,
  slots jsonb not null default '{}',
  created_at timestamptz not null default now()
);
create index if not exists binders_user_idx on public.binders (user_id);

-- CEGs (compras em grupo) e os itens de cada uma
create table if not exists public.cegs (
  id uuid primary key default gen_random_uuid(),
  user_id uuid not null default auth.uid() references auth.users on delete cascade,
  nome text not null,
  gom text,
  status text not null default 'andamento',
  prazo date,
  notas text,
  capa text,
  capa_path text,
  arquivos jsonb not null default '[]',
  created_at timestamptz not null default now()
);
create index if not exists cegs_user_idx on public.cegs (user_id);

create table if not exists public.ceg_itens (
  id uuid primary key default gen_random_uuid(),
  user_id uuid not null default auth.uid() references auth.users on delete cascade,
  ceg_id uuid not null references public.cegs on delete cascade,
  membro text,
  tipo text,
  album text,
  versao text,
  obs text,
  img text,
  img_path text,
  fav boolean not null default false,
  valores jsonb not null default '{}',
  pagos jsonb not null default '{}',
  etapa text not null default 'aguardando',
  enviado_em date,
  recebido_em date,
  card_id uuid references public.cards on delete set null,
  cat text,
  created_at timestamptz not null default now()
);
create index if not exists ceg_itens_user_idx on public.ceg_itens (user_id);

-- Preferências de cada pessoa (cores, foto de fundo, nome do site)
create table if not exists public.perfis (
  id uuid primary key references auth.users on delete cascade,
  settings jsonb not null default '{}'
);

-- Cada pessoa só vê e mexe no que é dela
alter table public.cards enable row level security;
alter table public.binders enable row level security;
alter table public.perfis enable row level security;
alter table public.cegs enable row level security;
alter table public.ceg_itens enable row level security;

drop policy if exists "dono" on public.cards;
create policy "dono" on public.cards for all
  using (auth.uid() = user_id) with check (auth.uid() = user_id);

drop policy if exists "dono" on public.binders;
create policy "dono" on public.binders for all
  using (auth.uid() = user_id) with check (auth.uid() = user_id);

drop policy if exists "dono" on public.cegs;
create policy "dono" on public.cegs for all
  using (auth.uid() = user_id) with check (auth.uid() = user_id);

drop policy if exists "dono" on public.ceg_itens;
create policy "dono" on public.ceg_itens for all
  using (auth.uid() = user_id) with check (auth.uid() = user_id);

drop policy if exists "dono" on public.perfis;
create policy "dono" on public.perfis for all
  using (auth.uid() = id) with check (auth.uid() = id);

-- Fotos: cada pessoa grava só na própria pasta (pcs/<id da pessoa>/...)
insert into storage.buckets (id, name, public)
values ('pcs', 'pcs', true)
on conflict (id) do nothing;

drop policy if exists "pcs enviar" on storage.objects;
create policy "pcs enviar" on storage.objects for insert to authenticated
  with check (bucket_id = 'pcs' and (storage.foldername(name))[1] = auth.uid()::text);

drop policy if exists "pcs trocar" on storage.objects;
create policy "pcs trocar" on storage.objects for update to authenticated
  using (bucket_id = 'pcs' and (storage.foldername(name))[1] = auth.uid()::text);

drop policy if exists "pcs apagar" on storage.objects;
create policy "pcs apagar" on storage.objects for delete to authenticated
  using (bucket_id = 'pcs' and (storage.foldername(name))[1] = auth.uid()::text);

drop policy if exists "pcs ver" on storage.objects;
create policy "pcs ver" on storage.objects for select to authenticated
  using (bucket_id = 'pcs' and (storage.foldername(name))[1] = auth.uid()::text);

-- Se você já tinha rodado uma versão anterior deste arquivo:
alter table public.cards add column if not exists cat text;
alter table public.ceg_itens add column if not exists cat text;
