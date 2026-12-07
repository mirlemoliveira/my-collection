-- my-collection
-- Estrutura usada pelo site, dentro do projeto Supabase "dazed cegs", mas separada:
-- tudo fica no schema "colecao" e no bucket "colecao-pcs". Nada aqui toca nas tabelas da Dazed.
-- Já foi rodado no banco. Guardado aqui como referência.

begin;
create schema if not exists colecao;

create table colecao.cards (
  id uuid primary key default gen_random_uuid(),
  user_id uuid not null default auth.uid() references auth.users on delete cascade,
  membro text, album text, versao text, pob text, nome text,
  tags text[] default '{}', estado text default 'tenho',
  img text, img_path text, cat text,
  created_at timestamptz default now()
);

create table colecao.binders (
  id uuid primary key default gen_random_uuid(),
  user_id uuid not null default auth.uid() references auth.users on delete cascade,
  nome text, bolsos int check (bolsos in (2,4,6,9)), paginas int default 10,
  slots jsonb default '{}', created_at timestamptz default now()
);

create table colecao.perfis (
  id uuid primary key references auth.users on delete cascade,
  settings jsonb default '{}',
  criado_em timestamptz default now()
);

create table colecao.cegs (
  id uuid primary key default gen_random_uuid(),
  user_id uuid not null default auth.uid() references auth.users on delete cascade,
  nome text, gom text, status text default 'andamento', prazo date, notas text,
  capa text, capa_path text, arquivos jsonb default '[]',
  created_at timestamptz default now()
);

create table colecao.ceg_itens (
  id uuid primary key default gen_random_uuid(),
  user_id uuid not null default auth.uid() references auth.users on delete cascade,
  ceg_id uuid references colecao.cegs on delete cascade,
  membro text, tipo text, album text, versao text, obs text,
  img text, img_path text, fav boolean default false,
  valores jsonb default '{}', pagos jsonb default '{}',
  etapa text default 'aguardando', enviado_em date, recebido_em date,
  card_id uuid references colecao.cards on delete set null, cat text,
  created_at timestamptz default now()
);

-- Cada pessoa só vê e mexe no que é dela
alter table colecao.cards enable row level security;
alter table colecao.binders enable row level security;
alter table colecao.perfis enable row level security;
alter table colecao.cegs enable row level security;
alter table colecao.ceg_itens enable row level security;
create policy dono on colecao.cards     for all to authenticated using ((select auth.uid()) = user_id) with check ((select auth.uid()) = user_id);
create policy dono on colecao.binders   for all to authenticated using ((select auth.uid()) = user_id) with check ((select auth.uid()) = user_id);
create policy dono on colecao.cegs      for all to authenticated using ((select auth.uid()) = user_id) with check ((select auth.uid()) = user_id);
create policy dono on colecao.ceg_itens for all to authenticated using ((select auth.uid()) = user_id) with check ((select auth.uid()) = user_id);
create policy dono on colecao.perfis    for all to authenticated using ((select auth.uid()) = id)      with check ((select auth.uid()) = id);

grant usage on schema colecao to authenticated;
grant select, insert, update, delete on all tables in schema colecao to authenticated;
revoke all on schema colecao from anon;

-- Fotos: bucket próprio; cada pessoa grava só na pasta com o seu id
insert into storage.buckets (id, name, public) values ('colecao-pcs', 'colecao-pcs', true) on conflict do nothing;
create policy "colecao pcs enviar" on storage.objects for insert to authenticated
  with check (bucket_id = 'colecao-pcs' and (storage.foldername(name))[1] = auth.uid()::text);
create policy "colecao pcs ver" on storage.objects for select to authenticated
  using (bucket_id = 'colecao-pcs' and (storage.foldername(name))[1] = auth.uid()::text);
create policy "colecao pcs trocar" on storage.objects for update to authenticated
  using (bucket_id = 'colecao-pcs' and (storage.foldername(name))[1] = auth.uid()::text);
create policy "colecao pcs apagar" on storage.objects for delete to authenticated
  using (bucket_id = 'colecao-pcs' and (storage.foldername(name))[1] = auth.uid()::text);
commit;

-- Área de administradora
begin;
create table if not exists colecao.admins (email text primary key);
alter table colecao.admins enable row level security;
revoke all on colecao.admins from anon, authenticated;
insert into colecao.admins(email) values ('mirlemoliveira94@gmail.com') on conflict do nothing;

create or replace function colecao.sou_admin() returns boolean
language sql stable security definer set search_path = '' as $f$
  select exists (select 1 from colecao.admins a
                 where lower(a.email) = lower(coalesce(auth.jwt()->>'email','')))
$f$;

-- Resumo de cadastros: conta só contas do my collection (criadas pelo site ou com perfil no schema colecao)
create or replace function colecao.admin_resumo() returns jsonb
language plpgsql stable security definer set search_path = '' as $f$
declare r jsonb;
begin
  if not colecao.sou_admin() then
    raise exception 'sem permissao' using errcode = '42501';
  end if;
  with us as (
    select u.id, u.email, u.created_at, u.last_sign_in_at,
           (u.email_confirmed_at is not null) as confirmado
    from auth.users u
    where u.raw_user_meta_data->>'app' = 'my-collection'
       or exists (select 1 from colecao.perfis p where p.id = u.id)
  ), l as (
    select us.*,
      (select count(*) from colecao.cards c where c.user_id = us.id) as pcs,
      (select count(*) from colecao.binders b where b.user_id = us.id) as binders,
      (select count(*) from colecao.cegs g where g.user_id = us.id) as cegs
    from us
  )
  select jsonb_build_object(
    'total',       (select count(*) from l),
    'confirmados', (select count(*) from l where confirmado),
    'ult7',        (select count(*) from l where created_at > now() - interval '7 days'),
    'ult30',       (select count(*) from l where created_at > now() - interval '30 days'),
    'ativos7',     (select count(*) from l where last_sign_in_at > now() - interval '7 days'),
    'pcs',         (select coalesce(sum(pcs),0) from l),
    'binders',     (select coalesce(sum(binders),0) from l),
    'cegs',        (select coalesce(sum(cegs),0) from l),
    'usuarios',    coalesce((select jsonb_agg(to_jsonb(l) - 'id' order by l.created_at desc) from l), '[]'::jsonb)
  ) into r;
  return r;
end
$f$;

revoke all on function colecao.sou_admin() from public, anon;
revoke all on function colecao.admin_resumo() from public, anon;
grant execute on function colecao.sou_admin() to authenticated;
grant execute on function colecao.admin_resumo() to authenticated;
commit;

-- Pastas da wishlist (cada pessoa cria as suas)
begin;
create table if not exists colecao.listas (
  id uuid primary key default gen_random_uuid(),
  user_id uuid not null default auth.uid() references auth.users on delete cascade,
  nome text not null, cor text, ordem int default 0,
  created_at timestamptz default now()
);
alter table colecao.listas enable row level security;
create policy dono on colecao.listas for all to authenticated using ((select auth.uid()) = user_id) with check ((select auth.uid()) = user_id);
grant select, insert, update, delete on colecao.listas to authenticated;
alter table colecao.cards add column if not exists lista_id uuid references colecao.listas on delete set null;
create index if not exists cards_lista_idx on colecao.cards(lista_id);
commit;

-- Comunidades (as CEGs ficam dentro delas) e rastreio dos itens
begin;
create table if not exists colecao.comunidades (
  id uuid primary key default gen_random_uuid(),
  user_id uuid not null default auth.uid() references auth.users on delete cascade,
  nome text not null, goms jsonb default '[]'::jsonb,
  created_at timestamptz default now()
);
alter table colecao.comunidades enable row level security;
create policy dono on colecao.comunidades for all to authenticated using ((select auth.uid()) = user_id) with check ((select auth.uid()) = user_id);
grant select, insert, update, delete on colecao.comunidades to authenticated;
alter table colecao.cegs add column if not exists comunidade_id uuid references colecao.comunidades on delete set null;
create index if not exists cegs_comunidade_idx on colecao.cegs(comunidade_id);
alter table colecao.ceg_itens add column if not exists transportadora text;
alter table colecao.ceg_itens add column if not exists rastreio text;
commit;

-- Vitrine: venda e troca
alter table colecao.cards add column if not exists venda numeric;
alter table colecao.cards add column if not exists troca boolean default false;

-- Pastas da Minha coleção
begin;
create table if not exists colecao.pastas (
  id uuid primary key default gen_random_uuid(),
  user_id uuid not null default auth.uid() references auth.users on delete cascade,
  nome text not null, pai uuid references colecao.pastas on delete set null, cor text,
  created_at timestamptz default now()
);
alter table colecao.pastas enable row level security;
create policy dono on colecao.pastas for all to authenticated using ((select auth.uid()) = user_id) with check ((select auth.uid()) = user_id);
grant select, insert, update, delete on colecao.pastas to authenticated;
alter table colecao.cards add column if not exists pasta_id uuid references colecao.pastas on delete set null;
commit;

-- Binder: cor e estampa
alter table colecao.binders add column if not exists cor text;
alter table colecao.binders add column if not exists estilo text;
