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
-- my-collection: pacote (templates próprios, sugestões, excluir conta, repetidos, vitrine pública, uso de espaço)
begin;
alter table colecao.cards add column if not exists qtd int default 1;

create table if not exists colecao.tpl_usuario (
  id uuid primary key default gen_random_uuid(),
  user_id uuid not null default auth.uid() references auth.users on delete cascade,
  nome text not null, img text, img_path text, meta jsonb, emb text, col text,
  publico boolean default false, ordem int default 0,
  created_at timestamptz default now()
);
alter table colecao.tpl_usuario enable row level security;
drop policy if exists ver on colecao.tpl_usuario;
drop policy if exists criar on colecao.tpl_usuario;
drop policy if exists mudar on colecao.tpl_usuario;
drop policy if exists apagar on colecao.tpl_usuario;
create policy ver on colecao.tpl_usuario for select to authenticated using (publico or (select auth.uid()) = user_id);
create policy criar on colecao.tpl_usuario for insert to authenticated with check ((select auth.uid()) = user_id and (not publico or colecao.sou_admin()));
create policy mudar on colecao.tpl_usuario for update to authenticated using ((select auth.uid()) = user_id) with check ((select auth.uid()) = user_id and (not publico or colecao.sou_admin()));
create policy apagar on colecao.tpl_usuario for delete to authenticated using ((select auth.uid()) = user_id);
grant select, insert, update, delete on colecao.tpl_usuario to authenticated;

create table if not exists colecao.sugestoes (
  id uuid primary key default gen_random_uuid(),
  user_id uuid not null default auth.uid() references auth.users on delete cascade,
  email text, texto text not null, lida boolean default false,
  created_at timestamptz default now()
);
alter table colecao.sugestoes enable row level security;
drop policy if exists dono on colecao.sugestoes;
create policy dono on colecao.sugestoes for all to authenticated using ((select auth.uid()) = user_id) with check ((select auth.uid()) = user_id);
grant select, insert on colecao.sugestoes to authenticated;

create or replace function colecao.admin_sugestoes() returns jsonb
language plpgsql stable security definer set search_path = '' as $f$
begin
  if not colecao.sou_admin() then raise exception 'sem permissao' using errcode = '42501'; end if;
  return coalesce((select jsonb_agg(jsonb_build_object('id', s.id, 'email', s.email, 'texto', s.texto, 'lida', s.lida, 'created_at', s.created_at) order by s.created_at desc) from colecao.sugestoes s), '[]'::jsonb);
end $f$;
create or replace function colecao.admin_marcar_sugestao(p_id uuid, p_lida boolean) returns void
language plpgsql security definer set search_path = '' as $f$
begin
  if not colecao.sou_admin() then raise exception 'sem permissao' using errcode = '42501'; end if;
  update colecao.sugestoes set lida = p_lida where id = p_id;
end $f$;

create or replace function colecao.excluir_minha_conta() returns text
language plpgsql security definer set search_path = '' as $f$
declare u uuid := auth.uid(); em text; app text;
begin
  if u is null then raise exception 'sem login' using errcode = '42501'; end if;
  select email, raw_user_meta_data->>'app' into em, app from auth.users where id = u;
  delete from colecao.ceg_itens where user_id = u; delete from colecao.cegs where user_id = u; delete from colecao.comunidades where user_id = u;
  delete from colecao.cards where user_id = u; delete from colecao.binders where user_id = u; delete from colecao.listas where user_id = u;
  delete from colecao.pastas where user_id = u; delete from colecao.tpl_usuario where user_id = u; delete from colecao.sugestoes where user_id = u;
  delete from colecao.perfis where id = u;
  -- só apaga o login de contas criadas pelo my collection (nunca contas da Dazed nem de administradoras)
  if coalesce(app, '') <> 'my-collection' or exists (select 1 from colecao.admins a where lower(a.email) = lower(em)) then return 'dados'; end if;
  delete from auth.users where id = u;
  return 'conta';
end $f$;

create or replace function colecao.vitrine_publica(p_slug text) returns jsonb
language plpgsql stable security definer set search_path = '' as $f$
declare pid uuid; st jsonb;
begin
  select id, settings into pid, st from colecao.perfis where lower(settings->>'vitrineSlug') = lower(p_slug) and coalesce((settings->>'vitrinePublica')::boolean, false) limit 1;
  if pid is null then return null; end if;
  return jsonb_build_object(
    'nome', st->>'nome', 'arroba', st->>'arroba', 'accent', st->>'accent', 'tema', st->>'tema',
    'wts', coalesce((select jsonb_agg(jsonb_build_object('membro', c.membro, 'album', c.album, 'versao', c.versao, 'pob', c.pob, 'img', c.img, 'venda', c.venda) order by c.created_at desc) from colecao.cards c where c.user_id = pid and c.estado <> 'quero' and c.venda is not null), '[]'::jsonb),
    'wtt', coalesce((select jsonb_agg(jsonb_build_object('membro', c.membro, 'album', c.album, 'versao', c.versao, 'pob', c.pob, 'img', c.img) order by c.created_at desc) from colecao.cards c where c.user_id = pid and c.estado <> 'quero' and c.troca), '[]'::jsonb),
    'wtb', coalesce((select jsonb_agg(jsonb_build_object('membro', c.membro, 'album', c.album, 'versao', c.versao, 'pob', c.pob, 'img', c.img) order by c.created_at desc) from colecao.cards c where c.user_id = pid and (c.estado = 'quero' or (c.estado = 'vitrine' and 'wtb' = any(c.tags)))), '[]'::jsonb)
  );
end $f$;

create or replace function colecao.admin_resumo() returns jsonb
language plpgsql stable security definer set search_path = '' as $f$
declare r jsonb;
begin
  if not colecao.sou_admin() then raise exception 'sem permissao' using errcode = '42501'; end if;
  with us as (
    select u.id, u.email, u.created_at, u.last_sign_in_at, (u.email_confirmed_at is not null) as confirmado
    from auth.users u
    where u.raw_user_meta_data->>'app' = 'my-collection' or exists (select 1 from colecao.perfis p where p.id = u.id)
  ), l as (
    select us.*,
      (select count(*) from colecao.cards c where c.user_id = us.id) as pcs,
      (select count(*) from colecao.binders b where b.user_id = us.id) as binders,
      (select count(*) from colecao.cegs g where g.user_id = us.id) as cegs,
      (select count(*) from storage.objects o where o.bucket_id = 'colecao-pcs' and (storage.foldername(o.name))[1] = us.id::text) as fotos,
      (select round(coalesce(sum((o.metadata->>'size')::bigint), 0) / 1048576.0, 1) from storage.objects o where o.bucket_id = 'colecao-pcs' and (storage.foldername(o.name))[1] = us.id::text) as mb
    from us
  )
  select jsonb_build_object(
    'total', (select count(*) from l), 'confirmados', (select count(*) from l where confirmado),
    'ult7', (select count(*) from l where created_at > now() - interval '7 days'),
    'ult30', (select count(*) from l where created_at > now() - interval '30 days'),
    'ativos7', (select count(*) from l where last_sign_in_at > now() - interval '7 days'),
    'pcs', (select coalesce(sum(pcs), 0) from l), 'binders', (select coalesce(sum(binders), 0) from l), 'cegs', (select coalesce(sum(cegs), 0) from l),
    'fotos', (select coalesce(sum(fotos), 0) from l), 'mb', (select coalesce(sum(mb), 0) from l),
    'sugestoes', (select count(*) from colecao.sugestoes where not lida),
    'usuarios', coalesce((select jsonb_agg(to_jsonb(l) - 'id' order by l.created_at desc) from l), '[]'::jsonb)
  ) into r;
  return r;
end $f$;

revoke all on function colecao.admin_sugestoes() from public, anon;
revoke all on function colecao.admin_marcar_sugestao(uuid, boolean) from public, anon;
revoke all on function colecao.excluir_minha_conta() from public, anon;
grant execute on function colecao.admin_sugestoes() to authenticated;
grant execute on function colecao.admin_marcar_sugestao(uuid, boolean) to authenticated;
grant execute on function colecao.excluir_minha_conta() to authenticated;
revoke all on all tables in schema colecao from anon;
grant usage on schema colecao to anon;
revoke all on function colecao.vitrine_publica(text) from public;
grant execute on function colecao.vitrine_publica(text) to anon, authenticated;
commit;
select (select count(*) from pg_proc p join pg_namespace n on n.oid = p.pronamespace where n.nspname = 'colecao') as funcoes,
       (select count(*) from pg_policies where schemaname = 'colecao') as regras;

-- my-collection: uso da identificação automática (IA) por pessoa por dia
create table if not exists colecao.ia_uso (
  user_id uuid not null references auth.users on delete cascade,
  dia date not null,
  fotos int not null default 0,
  conferir int not null default 0,
  primary key (user_id, dia)
);
alter table colecao.ia_uso enable row level security;
drop policy if exists ver on colecao.ia_uso;
create policy ver on colecao.ia_uso for select to authenticated using ((select auth.uid()) = user_id);
grant select on colecao.ia_uso to authenticated;
grant select, insert, update on colecao.ia_uso to service_role;
grant usage on schema colecao to service_role;
grant select on colecao.admins to service_role;

-- my-collection: prazo de pagamento por item da CEG
alter table colecao.ceg_itens add column if not exists prazo date;
-- my-collection: apoiadoras (ganham mais identificações automáticas por dia; a administradora liga na mão)
create table if not exists colecao.apoiadoras (
  user_id uuid primary key references auth.users on delete cascade,
  email text,
  created_at timestamptz default now()
);
alter table colecao.apoiadoras enable row level security;
drop policy if exists ver on colecao.apoiadoras;
create policy ver on colecao.apoiadoras for select to authenticated using ((select auth.uid()) = user_id);
grant select on colecao.apoiadoras to authenticated;
grant select on colecao.apoiadoras to service_role;

create or replace function colecao.admin_apoiadoras() returns jsonb
language plpgsql stable security definer set search_path = '' as $f$
begin
  if not colecao.sou_admin() then raise exception 'sem permissao' using errcode = '42501'; end if;
  return coalesce((select jsonb_agg(a.email) from colecao.apoiadoras a), '[]'::jsonb);
end $f$;

create or replace function colecao.admin_set_apoiadora(p_email text, p_on boolean) returns void
language plpgsql volatile security definer set search_path = '' as $f$
declare uid uuid;
begin
  if not colecao.sou_admin() then raise exception 'sem permissao' using errcode = '42501'; end if;
  select u.id into uid from auth.users u where lower(u.email) = lower(p_email) limit 1;
  if uid is null then raise exception 'pessoa nao encontrada'; end if;
  if p_on then insert into colecao.apoiadoras (user_id, email) values (uid, lower(p_email)) on conflict (user_id) do nothing;
  else delete from colecao.apoiadoras where user_id = uid; end if;
end $f$;
revoke all on function colecao.admin_apoiadoras() from public, anon;
revoke all on function colecao.admin_set_apoiadora(text, boolean) from public, anon;
grant execute on function colecao.admin_apoiadoras() to authenticated;
grant execute on function colecao.admin_set_apoiadora(text, boolean) to authenticated;
select 'ok' as ok;

-- my-collection: valor de cada PC na coleção
alter table colecao.cards add column if not exists valor numeric;
-- my-collection: registro de erros do site (só a administradora vê)
create table if not exists colecao.erros (
  id bigint generated always as identity primary key,
  user_id uuid default auth.uid() references auth.users on delete cascade,
  email text, msg text not null check (length(msg) <= 1000), stack text check (length(stack) <= 4000),
  pagina text check (length(pagina) <= 200), navegador text check (length(navegador) <= 300), versao text check (length(versao) <= 40),
  created_at timestamptz default now()
);
alter table colecao.erros enable row level security;
drop policy if exists registrar on colecao.erros;
create policy registrar on colecao.erros for insert to authenticated with check (user_id = (select auth.uid()));
grant insert on colecao.erros to authenticated;
create or replace function colecao.admin_erros() returns jsonb
language plpgsql stable security definer set search_path = '' as $f$
begin
  if not colecao.sou_admin() then raise exception 'sem permissao' using errcode = '42501'; end if;
  return coalesce((select jsonb_agg(x order by x.created_at desc) from (select e.id, e.email, e.msg, e.stack, e.pagina, e.navegador, e.versao, e.created_at from colecao.erros e order by e.created_at desc limit 100) x), '[]'::jsonb);
end $f$;
create or replace function colecao.admin_limpar_erros() returns void
language plpgsql security definer set search_path = '' as $f$
begin
  if not colecao.sou_admin() then raise exception 'sem permissao' using errcode = '42501'; end if;
  delete from colecao.erros where true;
end $f$;
revoke all on function colecao.admin_erros() from public, anon;
revoke all on function colecao.admin_limpar_erros() from public, anon;
grant execute on function colecao.admin_erros() to authenticated;
grant execute on function colecao.admin_limpar_erros() to authenticated;

-- my-collection: colunas de repasse (já existiam no banco antigo)
alter table colecao.cards add column if not exists repasse numeric;
alter table colecao.cards add column if not exists repasse_ceg text;
alter table colecao.ceg_itens add column if not exists repasse numeric;

-- my-collection: Administração exige o código do app autenticador (MFA, nível aal2)
create or replace function colecao.sou_admin_email() returns boolean
language sql stable security definer set search_path = '' as $f$
  select exists (select 1 from colecao.admins a where lower(a.email) = lower(coalesce(auth.jwt()->>'email','')))
$f$;
revoke all on function colecao.sou_admin_email() from public, anon;
grant execute on function colecao.sou_admin_email() to authenticated;
create or replace function colecao.sou_admin() returns boolean
language sql stable security definer set search_path = '' as $f$
  select coalesce(auth.jwt()->>'aal','aal1') = 'aal2'
     and exists (select 1 from colecao.admins a where lower(a.email) = lower(coalesce(auth.jwt()->>'email','')))
$f$;

-- my-collection: administradora pode apagar um cadastro (menos o de administradoras)
create or replace function colecao.admin_apagar_usuario(p_email text) returns void
language plpgsql volatile security definer set search_path = '' as $f$
declare uid uuid;
begin
  if not colecao.sou_admin() then raise exception 'sem permissao' using errcode = '42501'; end if;
  if exists (select 1 from colecao.admins a where lower(a.email) = lower(p_email)) then raise exception 'nao da para apagar uma administradora'; end if;
  select u.id into uid from auth.users u where lower(u.email) = lower(p_email) limit 1;
  if uid is null then raise exception 'pessoa nao encontrada'; end if;
  delete from auth.users where id = uid;
end $f$;
revoke all on function colecao.admin_apagar_usuario(text) from public, anon;
grant execute on function colecao.admin_apagar_usuario(text) to authenticated;

-- my-collection: quem tem código do app (MFA) só acessa os dados depois de confirmar o código (aal2)
create or replace function colecao.mfa_ok() returns boolean
language sql stable security definer set search_path = '' as $f$
  select coalesce(auth.jwt()->>'aal','aal1') = 'aal2'
      or not exists (select 1 from auth.mfa_factors f where f.user_id = auth.uid() and f.status = 'verified')
$f$;
revoke all on function colecao.mfa_ok() from public, anon;
grant execute on function colecao.mfa_ok() to authenticated;
do $$ declare t text; begin
  foreach t in array array['apoiadoras','binders','cards','ceg_itens','cegs','comunidades','erros','ia_uso','listas','pastas','perfis','sugestoes','tpl_usuario'] loop
    execute format('drop policy if exists mfa on colecao.%I', t);
    execute format('create policy mfa on colecao.%I as restrictive for all to authenticated using ((select colecao.mfa_ok())) with check ((select colecao.mfa_ok()))', t);
  end loop;
end $$;
drop policy if exists "colecao pcs mfa" on storage.objects;
create policy "colecao pcs mfa" on storage.objects as restrictive for all to authenticated
  using (bucket_id <> 'colecao-pcs' or (select colecao.mfa_ok())) with check (bucket_id <> 'colecao-pcs' or (select colecao.mfa_ok()));

-- my-collection: armazenamento por pessoa (1 GB; administradora sem limite)
create or replace function colecao.meu_espaco() returns jsonb
language sql stable security definer set search_path = '' as $f$
  select jsonb_build_object(
    'bytes', coalesce(sum((o.metadata->>'size')::bigint), 0),
    'arquivos', count(o.*),
    'limite', case when colecao.sou_admin_email() then null else 1073741824 end)
  from storage.objects o where o.bucket_id = 'colecao-pcs' and (storage.foldername(o.name))[1] = auth.uid()::text
$f$;
revoke all on function colecao.meu_espaco() from public, anon;
grant execute on function colecao.meu_espaco() to authenticated;
create or replace function colecao.espaco_ok() returns boolean
language sql stable security definer set search_path = '' as $f$
  select colecao.sou_admin_email() or coalesce((select sum((o.metadata->>'size')::bigint) from storage.objects o
    where o.bucket_id = 'colecao-pcs' and (storage.foldername(o.name))[1] = auth.uid()::text), 0) < 1073741824
$f$;
revoke all on function colecao.espaco_ok() from public, anon;
grant execute on function colecao.espaco_ok() to authenticated;
drop policy if exists "colecao pcs limite" on storage.objects;
create policy "colecao pcs limite" on storage.objects as restrictive for insert to authenticated
  with check (bucket_id <> 'colecao-pcs' or (select colecao.espaco_ok()));

-- my-collection: avisos para cada pessoa (ex.: "o erro que aconteceu com você foi corrigido")
create table if not exists colecao.avisos (
  id bigint generated always as identity primary key,
  user_id uuid not null references auth.users on delete cascade,
  titulo text not null check (length(titulo) <= 120), texto text check (length(texto) <= 600),
  lido boolean not null default false, created_at timestamptz default now()
);
create index if not exists avisos_user on colecao.avisos (user_id, lido);
alter table colecao.avisos enable row level security;
drop policy if exists dono_ver on colecao.avisos;
create policy dono_ver on colecao.avisos for select to authenticated using (user_id = (select auth.uid()));
drop policy if exists dono_ler on colecao.avisos;
create policy dono_ler on colecao.avisos for update to authenticated using (user_id = (select auth.uid())) with check (user_id = (select auth.uid()));
drop policy if exists mfa on colecao.avisos;
create policy mfa on colecao.avisos as restrictive for all to authenticated using ((select colecao.mfa_ok())) with check ((select colecao.mfa_ok()));
grant select on colecao.avisos to authenticated;
grant update (lido) on colecao.avisos to authenticated;

alter table colecao.erros add column if not exists corrigido_em timestamptz;
create or replace function colecao.admin_erros() returns jsonb
language plpgsql stable security definer set search_path = '' as $f$
begin
  if not colecao.sou_admin() then raise exception 'sem permissao' using errcode = '42501'; end if;
  return coalesce((select jsonb_agg(x order by x.created_at desc) from (select e.id, e.email, e.msg, e.stack, e.pagina, e.navegador, e.versao, e.created_at, e.corrigido_em,
    (select count(distinct o.user_id) from colecao.erros o where o.msg = e.msg) pessoas from colecao.erros e order by e.created_at desc limit 100) x), '[]'::jsonb);
end $f$;
-- Marca o erro como corrigido (e os iguais) e avisa cada pessoa que teve esse erro, uma vez
create or replace function colecao.admin_erro_corrigido(p_id bigint) returns integer
language plpgsql security definer set search_path = '' as $f$
declare m text; n integer;
begin
  if not colecao.sou_admin() then raise exception 'sem permissao' using errcode = '42501'; end if;
  select msg into m from colecao.erros where id = p_id;
  if m is null then return 0; end if;
  insert into colecao.avisos (user_id, titulo, texto)
    select distinct e.user_id, 'Problema corrigido ✅',
      'Um erro que aconteceu na sua tela foi corrigido. Atualize o site (botão de atualizar lá em cima) para pegar a correção. Valeu pela paciência! 💜'
    from colecao.erros e where e.msg = m and e.corrigido_em is null and e.user_id is not null;
  get diagnostics n = row_count;
  update colecao.erros set corrigido_em = now() where msg = m and corrigido_em is null;
  return n;
end $f$;
revoke all on function colecao.admin_erro_corrigido(bigint) from public, anon;
grant execute on function colecao.admin_erro_corrigido(bigint) to authenticated;

-- my-collection: sugestão/problema atendido -> aviso no sininho da pessoa
alter table colecao.sugestoes add column if not exists atendida_em timestamptz;
create or replace function colecao.admin_sugestoes() returns jsonb
language plpgsql stable security definer set search_path = '' as $f$
begin
  if not colecao.sou_admin() then raise exception 'sem permissao' using errcode = '42501'; end if;
  return coalesce((select jsonb_agg(jsonb_build_object('id', s.id, 'email', s.email, 'texto', s.texto, 'lida', s.lida, 'atendida_em', s.atendida_em, 'created_at', s.created_at) order by s.created_at desc) from colecao.sugestoes s), '[]'::jsonb);
end $f$;
create or replace function colecao.admin_sugestao_atendida(p_id uuid) returns void
language plpgsql security definer set search_path = '' as $f$
declare s colecao.sugestoes; prob boolean; trecho text;
begin
  if not colecao.sou_admin() then raise exception 'sem permissao' using errcode = '42501'; end if;
  select * into s from colecao.sugestoes where id = p_id;
  if s.id is null or s.atendida_em is not null then return; end if;
  prob := s.texto like '[Problema]%';
  trecho := btrim(regexp_replace(s.texto, '^\[(Problema|Sugestão)\]\s*', ''));
  if length(trecho) > 90 then trecho := left(trecho, 90) || '…'; end if;
  insert into colecao.avisos (user_id, titulo, texto) values (s.user_id,
    case when prob then 'Problema resolvido ✅' else 'Sua sugestão virou realidade! 💜' end,
    case when prob then 'O problema que você nos contou foi resolvido. Valeu por avisar, você ajudou muito! Atualize o site para pegar a correção.'
         else 'A ideia que você enviou foi aceita e já está no site. Valeu por contribuir para deixar o My Collection Kpop cada vez melhor! Atualize o site para ver a novidade.' end
    || ' Você escreveu: "' || trecho || '"');
  update colecao.sugestoes set atendida_em = now(), lida = true where id = p_id;
end $f$;
revoke all on function colecao.admin_sugestao_atendida(uuid) from public, anon;
grant execute on function colecao.admin_sugestao_atendida(uuid) to authenticated;

-- my-collection: armazenamento geral (só a administradora)
create or replace function colecao.admin_armazenamento() returns jsonb
language plpgsql stable security definer set search_path = '' as $f$
begin
  if not colecao.sou_admin() then raise exception 'sem permissao' using errcode = '42501'; end if;
  return jsonb_build_object(
    'fotos_bytes', coalesce((select sum((o.metadata->>'size')::bigint) from storage.objects o where o.bucket_id = 'colecao-pcs'), 0),
    'fotos_n', (select count(*) from storage.objects o where o.bucket_id = 'colecao-pcs'),
    'banco_bytes', pg_database_size(current_database()),
    'pessoas_com_fotos', (select count(distinct (storage.foldername(o.name))[1]) from storage.objects o where o.bucket_id = 'colecao-pcs'),
    'top', coalesce((select jsonb_agg(x order by x.bytes desc) from (
      select u.email, sum((o.metadata->>'size')::bigint) bytes, count(*) n
      from storage.objects o left join auth.users u on u.id::text = (storage.foldername(o.name))[1]
      where o.bucket_id = 'colecao-pcs' group by u.email order by 2 desc limit 10) x), '[]'::jsonb));
end $f$;
revoke all on function colecao.admin_armazenamento() from public, anon;
grant execute on function colecao.admin_armazenamento() to authenticated;

-- my-collection: apagar sugestões/problemas da lista (administradora)
create or replace function colecao.admin_apagar_sugestoes(p_ids uuid[]) returns integer
language plpgsql security definer set search_path = '' as $f$
declare n integer;
begin
  if not colecao.sou_admin() then raise exception 'sem permissao' using errcode = '42501'; end if;
  delete from colecao.sugestoes where id = any(p_ids);
  get diagnostics n = row_count; return n;
end $f$;
revoke all on function colecao.admin_apagar_sugestoes(uuid[]) from public, anon;
grant execute on function colecao.admin_apagar_sugestoes(uuid[]) to authenticated;

-- my-collection: tipo do item da coleção (null = photocard; album, lightstick, merch)
alter table colecao.cards add column if not exists tipo text check (tipo in ('album','lightstick','merch'));

-- my-collection: capa do binder (foto)
alter table colecao.binders add column if not exists capa text, add column if not exists capa_path text;
create or replace function colecao.admin_resumo() returns jsonb
language plpgsql stable security definer set search_path = '' as $f$
declare r jsonb;
begin
  if not colecao.sou_admin() then raise exception 'sem permissao' using errcode = '42501'; end if;
  with us as (
    select u.id, u.email, u.created_at, u.last_sign_in_at, (u.email_confirmed_at is not null) as confirmado
    from auth.users u
    where u.raw_user_meta_data->>'app' = 'my-collection' or exists (select 1 from colecao.perfis p where p.id = u.id)
  ), st as (
    select split_part(o.name, '/', 1) as uid, count(*) as fotos, sum((o.metadata->>'size')::bigint) as bytes
    from storage.objects o where o.bucket_id = 'colecao-pcs' group by 1
  ), cc as (select user_id, count(*) n from colecao.cards group by 1),
     bb as (select user_id, count(*) n from colecao.binders group by 1),
     gg as (select user_id, count(*) n from colecao.cegs group by 1),
  l as (
    select us.*, coalesce(cc.n, 0) as pcs, coalesce(bb.n, 0) as binders, coalesce(gg.n, 0) as cegs,
      coalesce(st.fotos, 0) as fotos, round(coalesce(st.bytes, 0) / 1048576.0, 1) as mb
    from us left join cc on cc.user_id = us.id left join bb on bb.user_id = us.id left join gg on gg.user_id = us.id
      left join st on st.uid = us.id::text
  )
  select jsonb_build_object(
    'total', (select count(*) from l), 'confirmados', (select count(*) from l where confirmado),
    'ult7', (select count(*) from l where created_at > now() - interval '7 days'),
    'ult30', (select count(*) from l where created_at > now() - interval '30 days'),
    'ativos7', (select count(*) from l where last_sign_in_at > now() - interval '7 days'),
    'pcs', (select coalesce(sum(pcs), 0) from l), 'binders', (select coalesce(sum(binders), 0) from l), 'cegs', (select coalesce(sum(cegs), 0) from l),
    'fotos', (select coalesce(sum(fotos), 0) from l), 'mb', (select coalesce(sum(mb), 0) from l),
    'sugestoes', (select count(*) from colecao.sugestoes where not lida),
    'usuarios', coalesce((select jsonb_agg(to_jsonb(l) - 'id' order by l.created_at desc) from l), '[]'::jsonb)
  ) into r;
  return r;
end $f$;
-- my-collection: responder sugestões e problemas (a resposta chega no sininho da pessoa)
alter table colecao.sugestoes add column if not exists resposta text;
alter table colecao.sugestoes add column if not exists respondida_em timestamptz;
create or replace function colecao.admin_sugestoes() returns jsonb
language plpgsql stable security definer set search_path = '' as $f$
begin
  if not colecao.sou_admin() then raise exception 'sem permissao' using errcode = '42501'; end if;
  return coalesce((select jsonb_agg(jsonb_build_object('id', s.id, 'email', s.email, 'texto', s.texto, 'lida', s.lida, 'atendida_em', s.atendida_em, 'resposta', s.resposta, 'respondida_em', s.respondida_em, 'created_at', s.created_at) order by s.created_at desc) from colecao.sugestoes s), '[]'::jsonb);
end $f$;
create or replace function colecao.admin_responder_sugestao(p_id uuid, p_texto text) returns void
language plpgsql security definer set search_path = '' as $f$
declare s colecao.sugestoes; t text := btrim(coalesce(p_texto, ''));
begin
  if not colecao.sou_admin() then raise exception 'sem permissao' using errcode = '42501'; end if;
  if t = '' then raise exception 'resposta vazia'; end if;
  if length(t) > 600 then t := left(t, 599) || '…'; end if;
  select * into s from colecao.sugestoes where id = p_id;
  if s.id is null then return; end if;
  insert into colecao.avisos (user_id, titulo, texto) values (s.user_id,
    case when s.texto like '[Problema]%' then 'Resposta sobre o problema que você enviou 💬' else 'Resposta à sua sugestão 💬' end, t);
  update colecao.sugestoes set resposta = t, respondida_em = now(), lida = true where id = p_id;
end $f$;
revoke all on function colecao.admin_responder_sugestao(uuid, text) from public, anon;
grant execute on function colecao.admin_responder_sugestao(uuid, text) to authenticated;

-- my-collection: Amigos (seguir pelo @, ver wishlist/troco/coleção/binders que a pessoa liberar)
create table if not exists colecao.perfil_social (
  user_id uuid primary key default auth.uid() references auth.users on delete cascade,
  handle text unique check (handle ~ '^[a-z0-9._]{3,20}$'),
  publico boolean not null default false,
  ver_wishlist boolean not null default false,
  ver_troco boolean not null default false,
  ver_colecao boolean not null default false,
  ver_binders boolean not null default false,
  atualizado timestamptz default now()
);
alter table colecao.perfil_social enable row level security;
drop policy if exists dono on colecao.perfil_social;
create policy dono on colecao.perfil_social for select to authenticated using (user_id = (select auth.uid()));
grant select on colecao.perfil_social to authenticated;

create table if not exists colecao.seguidores (
  seguidor uuid not null references auth.users on delete cascade,
  seguido uuid not null references auth.users on delete cascade,
  status text not null default 'pendente' check (status in ('pendente', 'aceito')),
  created_at timestamptz default now(),
  primary key (seguidor, seguido),
  check (seguidor <> seguido)
);
create index if not exists seguidores_seguido on colecao.seguidores (seguido, status);
alter table colecao.seguidores enable row level security;
drop policy if exists participa on colecao.seguidores;
create policy participa on colecao.seguidores for select to authenticated using ((select auth.uid()) in (seguidor, seguido));
grant select on colecao.seguidores to authenticated;

create table if not exists colecao.flags (nome text primary key, ligado boolean not null default false);
create table if not exists colecao.beta_amigos (email text primary key);
alter table colecao.flags enable row level security;
alter table colecao.beta_amigos enable row level security;

create or replace function colecao.amigos_liberado() returns boolean
language sql stable security definer set search_path = '' as $f$
  select colecao.sou_admin()
      or exists (select 1 from colecao.flags where nome = 'amigos' and ligado)
      or exists (select 1 from colecao.beta_amigos b where lower(b.email) = lower(coalesce(auth.jwt()->>'email', '')));
$f$;

create or replace function colecao._mini(p uuid) returns jsonb
language sql stable security definer set search_path = '' as $f$
  select jsonb_build_object('id', p, 'handle', s.handle, 'nome', coalesce(nullif(pf.settings->>'nome', ''), s.handle), 'avatar', pf.settings->>'avatar')
  from colecao.perfil_social s left join colecao.perfis pf on pf.id = s.user_id where s.user_id = p;
$f$;
revoke all on function colecao._mini(uuid) from public, anon, authenticated;

create or replace function colecao.amigos_meu() returns jsonb
language plpgsql stable security definer set search_path = '' as $f$
declare r jsonb;
begin
  if not colecao.amigos_liberado() then raise exception 'indisponivel'; end if;
  select to_jsonb(s) - 'user_id' into r from colecao.perfil_social s where s.user_id = auth.uid();
  return coalesce(r, jsonb_build_object('handle', null, 'publico', false, 'ver_wishlist', false, 'ver_troco', false, 'ver_colecao', false, 'ver_binders', false));
end $f$;

create or replace function colecao.amigos_salvar_perfil(p_handle text, p_publico boolean, p_wl boolean, p_troco boolean, p_col boolean, p_bind boolean) returns jsonb
language plpgsql security definer set search_path = '' as $f$
declare h text := lower(btrim(regexp_replace(coalesce(p_handle, ''), '^@', '')));
begin
  if not colecao.amigos_liberado() then raise exception 'indisponivel'; end if;
  if h = '' then h := null; end if;
  if h is not null and h !~ '^[a-z0-9._]{3,20}$' then raise exception 'handle_invalido'; end if;
  if h is not null and exists (select 1 from colecao.perfil_social where handle = h and user_id <> auth.uid()) then raise exception 'handle_em_uso'; end if;
  insert into colecao.perfil_social (user_id, handle, publico, ver_wishlist, ver_troco, ver_colecao, ver_binders, atualizado)
  values (auth.uid(), h, coalesce(p_publico, false) and h is not null, coalesce(p_wl, false), coalesce(p_troco, false), coalesce(p_col, false), coalesce(p_bind, false), now())
  on conflict (user_id) do update set handle = excluded.handle, publico = excluded.publico, ver_wishlist = excluded.ver_wishlist, ver_troco = excluded.ver_troco,
    ver_colecao = excluded.ver_colecao, ver_binders = excluded.ver_binders, atualizado = now();
  return colecao.amigos_meu();
end $f$;

create or replace function colecao.amigos_pedir(p_handle text) returns text
language plpgsql security definer set search_path = '' as $f$
declare h text := lower(btrim(regexp_replace(coalesce(p_handle, ''), '^@', ''))); alvo uuid; eu text; st text;
begin
  if not colecao.amigos_liberado() then raise exception 'indisponivel'; end if;
  select handle into eu from colecao.perfil_social where user_id = auth.uid();
  if eu is null then raise exception 'sem_handle'; end if;
  select user_id into alvo from colecao.perfil_social where handle = h and publico;
  if alvo is null then raise exception 'nao_encontrado'; end if;
  if alvo = auth.uid() then raise exception 'voce_mesmo'; end if;
  select status into st from colecao.seguidores where seguidor = auth.uid() and seguido = alvo;
  if st is not null then return st; end if;
  insert into colecao.seguidores (seguidor, seguido) values (auth.uid(), alvo);
  insert into colecao.avisos (user_id, titulo, texto) values (alvo, 'Novo pedido para seguir 👥', '@' || eu || ' quer te seguir. Abra Amigos → Pedidos para aceitar ou recusar.');
  return 'pendente';
end $f$;

create or replace function colecao.amigos_responder(p_seguidor uuid, p_aceitar boolean) returns void
language plpgsql security definer set search_path = '' as $f$
declare eu text;
begin
  if not colecao.amigos_liberado() then raise exception 'indisponivel'; end if;
  if p_aceitar then
    update colecao.seguidores set status = 'aceito' where seguidor = p_seguidor and seguido = auth.uid() and status = 'pendente';
    if found then
      select handle into eu from colecao.perfil_social where user_id = auth.uid();
      insert into colecao.avisos (user_id, titulo, texto) values (p_seguidor, 'Pedido aceito 💜', '@' || coalesce(eu, '') || ' aceitou seu pedido. Agora você pode ver o perfil em Amigos.');
    end if;
  else
    delete from colecao.seguidores where seguidor = p_seguidor and seguido = auth.uid();
  end if;
end $f$;

-- p_modo: 'deixar' (eu paro de seguir) ou 'remover' (tiro alguém que me segue)
create or replace function colecao.amigos_remover(p_outro uuid, p_modo text) returns void
language plpgsql security definer set search_path = '' as $f$
begin
  if p_modo = 'remover' then delete from colecao.seguidores where seguidor = p_outro and seguido = auth.uid();
  else delete from colecao.seguidores where seguidor = auth.uid() and seguido = p_outro; end if;
end $f$;

create or replace function colecao.amigos_lista() returns jsonb
language plpgsql stable security definer set search_path = '' as $f$
begin
  if not colecao.amigos_liberado() then raise exception 'indisponivel'; end if;
  return jsonb_build_object(
    'seguindo', coalesce((select jsonb_agg(colecao._mini(f.seguido) || jsonb_build_object('status', f.status) order by f.created_at desc) from colecao.seguidores f where f.seguidor = auth.uid()), '[]'::jsonb),
    'seguidores', coalesce((select jsonb_agg(colecao._mini(f.seguidor) || jsonb_build_object('status', f.status, 'sigo', exists (select 1 from colecao.seguidores g where g.seguidor = auth.uid() and g.seguido = f.seguidor)) order by f.created_at desc) from colecao.seguidores f where f.seguido = auth.uid() and f.status = 'aceito'), '[]'::jsonb),
    'pedidos', coalesce((select jsonb_agg(colecao._mini(f.seguidor) order by f.created_at desc) from colecao.seguidores f where f.seguido = auth.uid() and f.status = 'pendente'), '[]'::jsonb)
  );
end $f$;

create or replace function colecao.amigos_perfil(p_handle text) returns jsonb
language plpgsql stable security definer set search_path = '' as $f$
declare h text := lower(btrim(regexp_replace(coalesce(p_handle, ''), '^@', ''))); s colecao.perfil_social; st text; r jsonb;
begin
  if not colecao.amigos_liberado() then raise exception 'indisponivel'; end if;
  select * into s from colecao.perfil_social where handle = h;
  if s.user_id is null or (not s.publico and s.user_id <> auth.uid()) then return null; end if;
  if s.user_id = auth.uid() then st := 'eu'; else select status into st from colecao.seguidores where seguidor = auth.uid() and seguido = s.user_id; end if;
  r := colecao._mini(s.user_id) || jsonb_build_object('status', coalesce(st, 'nenhum'),
    'n_colecao', (select count(*) from colecao.cards c where c.user_id = s.user_id and c.estado = 'tenho'),
    'n_wishlist', (select count(*) from colecao.cards c where c.user_id = s.user_id and c.estado = 'quero'),
    'n_troco', (select count(*) from colecao.cards c where c.user_id = s.user_id and c.estado <> 'quero' and (c.troca or c.venda is not null)),
    'ver', jsonb_build_object('wishlist', s.ver_wishlist, 'troco', s.ver_troco, 'colecao', s.ver_colecao, 'binders', s.ver_binders));
  if st not in ('eu', 'aceito') then return r; end if;
  if s.ver_wishlist then r := r || jsonb_build_object('wishlist', coalesce((select jsonb_agg(jsonb_build_object('id', c.id, 'membro', c.membro, 'album', c.album, 'versao', c.versao, 'pob', c.pob, 'img', c.img, 'cat', c.cat, 'tipo', c.tipo) order by c.created_at desc) from colecao.cards c where c.user_id = s.user_id and c.estado = 'quero'), '[]'::jsonb)); end if;
  if s.ver_troco then r := r || jsonb_build_object('troco', coalesce((select jsonb_agg(jsonb_build_object('id', c.id, 'membro', c.membro, 'album', c.album, 'versao', c.versao, 'pob', c.pob, 'img', c.img, 'cat', c.cat, 'tipo', c.tipo, 'troca', c.troca, 'venda', c.venda) order by c.created_at desc) from colecao.cards c where c.user_id = s.user_id and c.estado <> 'quero' and (c.troca or c.venda is not null)), '[]'::jsonb)); end if;
  if s.ver_colecao then r := r || jsonb_build_object('colecao', coalesce((select jsonb_agg(jsonb_build_object('id', c.id, 'membro', c.membro, 'album', c.album, 'versao', c.versao, 'pob', c.pob, 'img', c.img, 'cat', c.cat, 'tipo', c.tipo) order by c.created_at desc) from colecao.cards c where c.user_id = s.user_id and c.estado = 'tenho'), '[]'::jsonb)); end if;
  if s.ver_binders then r := r || jsonb_build_object('binders', coalesce((select jsonb_agg(jsonb_build_object('id', b.id, 'nome', b.nome, 'bolsos', b.bolsos, 'paginas', b.paginas, 'cor', b.cor, 'capa', b.capa,
      'pcs', coalesce((select jsonb_agg(jsonb_build_object('i', (k.key)::int, 'img', c.img, 'membro', c.membro) order by (k.key)::int) from jsonb_each_text(coalesce(b.slots, '{}'::jsonb)) k join colecao.cards c on c.id::text = k.value and c.user_id = s.user_id where k.key ~ '^\d+$'), '[]'::jsonb)) order by b.created_at) from colecao.binders b where b.user_id = s.user_id), '[]'::jsonb)); end if;
  return r;
end $f$;

-- Aviso de match: quando alguém coloca um PC na wishlist, avisa quem segue essa pessoa e tem esse PC para troca/venda (no máximo 1 aviso por dia por amigo)
create or replace function colecao._amigos_match() returns trigger
language plpgsql security definer set search_path = '' as $f$
declare s colecao.perfil_social; m record;
begin
  if new.estado <> 'quero' then return new; end if;
  select * into s from colecao.perfil_social where user_id = new.user_id;
  if s.user_id is null or not s.publico or not s.ver_wishlist or s.handle is null then return new; end if;
  for m in select f.seguidor from colecao.seguidores f where f.seguido = new.user_id and f.status = 'aceito'
      and exists (select 1 from colecao.cards c where c.user_id = f.seguidor and c.estado <> 'quero' and (c.troca or c.venda is not null)
        and ((new.cat is not null and c.cat = new.cat) or (lower(btrim(c.membro)) = lower(btrim(new.membro)) and coalesce(lower(btrim(c.album)), '') = coalesce(lower(btrim(new.album)), '') and coalesce(lower(btrim(c.versao)), '') = coalesce(lower(btrim(new.versao)), '') and coalesce(btrim(new.membro), '') <> '')))
      and not exists (select 1 from colecao.avisos a where a.user_id = f.seguidor and a.titulo = 'Match de troca 🔁' and a.texto like '@' || s.handle || ' %' and a.created_at > now() - interval '1 day')
  loop
    insert into colecao.avisos (user_id, titulo, texto) values (m.seguidor, 'Match de troca 🔁', '@' || s.handle || ' colocou na wishlist um PC que você tem para troca ou venda. Veja em Amigos.');
  end loop;
  return new;
end $f$;
drop trigger if exists amigos_match on colecao.cards;
create trigger amigos_match after insert or update of estado on colecao.cards for each row execute function colecao._amigos_match();

revoke all on function colecao.amigos_liberado() from public, anon;
revoke all on function colecao.amigos_meu() from public, anon;
revoke all on function colecao.amigos_salvar_perfil(text, boolean, boolean, boolean, boolean, boolean) from public, anon;
revoke all on function colecao.amigos_pedir(text) from public, anon;
revoke all on function colecao.amigos_responder(uuid, boolean) from public, anon;
revoke all on function colecao.amigos_remover(uuid, text) from public, anon;
revoke all on function colecao.amigos_lista() from public, anon;
revoke all on function colecao.amigos_perfil(text) from public, anon;
grant execute on function colecao.amigos_liberado(), colecao.amigos_meu(), colecao.amigos_salvar_perfil(text, boolean, boolean, boolean, boolean, boolean), colecao.amigos_pedir(text),
  colecao.amigos_responder(uuid, boolean), colecao.amigos_remover(uuid, text), colecao.amigos_lista(), colecao.amigos_perfil(text) to authenticated;
revoke all on function colecao._amigos_match() from public, anon, authenticated;
-- amigos_liberado: administradora (sem exigir o código do celular), flag geral ou contas de teste
create or replace function colecao.amigos_liberado() returns boolean
language sql stable security definer set search_path = '' as $f$
  select exists (select 1 from colecao.admins a where lower(a.email) = lower(coalesce(auth.jwt()->>'email', '')))
      or exists (select 1 from colecao.flags where nome = 'amigos' and ligado)
      or exists (select 1 from colecao.beta_amigos b where lower(b.email) = lower(coalesce(auth.jwt()->>'email', '')));
$f$;
-- Amigos: o @ é o mesmo do Perfil (Instagram/X): 2 a 30 letras minúsculas, números, ponto ou _
alter table colecao.perfil_social drop constraint if exists perfil_social_handle_check;
alter table colecao.perfil_social add constraint perfil_social_handle_check check (handle ~ '^[a-z0-9._]{2,30}$');
-- (amigos_salvar_perfil passou a validar com '^[a-z0-9._]{2,30}$')

-- Amigos: "quem eu coleciono" no perfil + mensagens entre amigos
create or replace function colecao._mini(p uuid) returns jsonb
language sql stable security definer set search_path = '' as $f$
  select jsonb_build_object('id', p, 'handle', s.handle, 'nome', coalesce(nullif(pf.settings->>'nome', ''), s.handle), 'avatar', pf.settings->>'avatar', 'coleciono', nullif(left(btrim(pf.settings->>'coleciono'), 80), ''))
  from colecao.perfil_social s left join colecao.perfis pf on pf.id = s.user_id where s.user_id = p;
$f$;
revoke all on function colecao._mini(uuid) from public, anon, authenticated;

create table if not exists colecao.mensagens (
  id bigint generated always as identity primary key,
  de uuid not null references auth.users on delete cascade,
  para uuid not null references auth.users on delete cascade,
  texto text not null check (length(texto) between 1 and 1000),
  lida boolean not null default false,
  created_at timestamptz default now()
);
create index if not exists mensagens_par on colecao.mensagens (least(de, para), greatest(de, para), created_at desc);
create index if not exists mensagens_para on colecao.mensagens (para, lida);
alter table colecao.mensagens enable row level security;
drop policy if exists participa on colecao.mensagens;
create policy participa on colecao.mensagens for select to authenticated using ((select auth.uid()) in (de, para));
grant select on colecao.mensagens to authenticated;

-- pode conversar quem tem um "seguir" aceito em qualquer direção
create or replace function colecao._amigos_ligados(a uuid, b uuid) returns boolean
language sql stable security definer set search_path = '' as $f$
  select exists (select 1 from colecao.seguidores where status = 'aceito' and ((seguidor = a and seguido = b) or (seguidor = b and seguido = a)));
$f$;
revoke all on function colecao._amigos_ligados(uuid, uuid) from public, anon, authenticated;

create or replace function colecao.msg_enviar(p_para uuid, p_texto text) returns void
language plpgsql security definer set search_path = '' as $f$
declare t text := btrim(coalesce(p_texto, '')); eu text;
begin
  if not colecao.amigos_liberado() then raise exception 'indisponivel'; end if;
  if t = '' then raise exception 'vazia'; end if;
  if length(t) > 1000 then t := left(t, 1000); end if;
  if not colecao._amigos_ligados(auth.uid(), p_para) then raise exception 'nao_amigos'; end if;
  if (select count(*) from colecao.mensagens where de = auth.uid() and created_at > now() - interval '1 minute') >= 20 then raise exception 'muitas'; end if;
  insert into colecao.mensagens (de, para, texto) values (auth.uid(), p_para, t);
  select handle into eu from colecao.perfil_social where user_id = auth.uid();
  if not exists (select 1 from colecao.avisos a where a.user_id = p_para and a.titulo = 'Nova mensagem 💬' and a.texto like '@' || coalesce(eu, '') || ' %' and not a.lido and a.created_at > now() - interval '30 minutes') then
    insert into colecao.avisos (user_id, titulo, texto) values (p_para, 'Nova mensagem 💬', '@' || coalesce(eu, '') || ' te mandou uma mensagem. Veja em Amigos → Mensagens.');
  end if;
end $f$;

create or replace function colecao.msg_conversas() returns jsonb
language plpgsql stable security definer set search_path = '' as $f$
begin
  if not colecao.amigos_liberado() then raise exception 'indisponivel'; end if;
  return coalesce((select jsonb_agg(colecao._mini(x.outro) || jsonb_build_object('ultima', x.texto, 'quando', x.created_at, 'minha', x.de = auth.uid(), 'novas', x.novas) order by x.created_at desc)
    from (select distinct on (o.outro) o.outro, m.texto, m.created_at, m.de,
            (select count(*) from colecao.mensagens n where n.de = o.outro and n.para = auth.uid() and not n.lida) novas
          from colecao.mensagens m cross join lateral (select case when m.de = auth.uid() then m.para else m.de end as outro) o
          where auth.uid() in (m.de, m.para) order by o.outro, m.created_at desc) x), '[]'::jsonb);
end $f$;

create or replace function colecao.msg_conversa(p_outro uuid) returns jsonb
language plpgsql security definer set search_path = '' as $f$
declare r jsonb;
begin
  if not colecao.amigos_liberado() then raise exception 'indisponivel'; end if;
  update colecao.mensagens set lida = true where de = p_outro and para = auth.uid() and not lida;
  select coalesce(jsonb_agg(jsonb_build_object('id', m.id, 'minha', m.de = auth.uid(), 'texto', m.texto, 'quando', m.created_at) order by m.created_at), '[]'::jsonb) into r
  from (select * from colecao.mensagens where (de = auth.uid() and para = p_outro) or (de = p_outro and para = auth.uid()) order by created_at desc limit 300) m;
  return jsonb_build_object('outro', colecao._mini(p_outro), 'pode', colecao._amigos_ligados(auth.uid(), p_outro), 'msgs', r);
end $f$;

create or replace function colecao.msg_nao_lidas() returns int
language sql stable security definer set search_path = '' as $f$
  select count(*)::int from colecao.mensagens where para = auth.uid() and not lida;
$f$;

revoke all on function colecao.msg_enviar(uuid, text), colecao.msg_conversas(), colecao.msg_conversa(uuid), colecao.msg_nao_lidas() from public, anon;
grant execute on function colecao.msg_enviar(uuid, text), colecao.msg_conversas(), colecao.msg_conversa(uuid), colecao.msg_nao_lidas() to authenticated;

-- Aviso "um amigo tem um PC da sua wishlist": quando alguém coloca um PC para troca/venda, avisa quem segue essa pessoa e quer esse PC (1 aviso por dia por amigo)
create or replace function colecao._amigos_tem() returns trigger
language plpgsql security definer set search_path = '' as $f$
declare s colecao.perfil_social; m record;
begin
  if new.estado = 'quero' or not (coalesce(new.troca, false) or new.venda is not null) then return new; end if;
  if tg_op = 'UPDATE' and (coalesce(old.troca, false) or old.venda is not null) and old.estado <> 'quero' then return new; end if;
  select * into s from colecao.perfil_social where user_id = new.user_id;
  if s.user_id is null or not s.publico or not s.ver_troco or s.handle is null then return new; end if;
  for m in select f.seguidor from colecao.seguidores f where f.seguido = new.user_id and f.status = 'aceito'
      and exists (select 1 from colecao.cards c where c.user_id = f.seguidor and c.estado = 'quero'
        and ((new.cat is not null and c.cat = new.cat) or (lower(btrim(c.membro)) = lower(btrim(new.membro)) and coalesce(lower(btrim(c.album)), '') = coalesce(lower(btrim(new.album)), '') and coalesce(lower(btrim(c.versao)), '') = coalesce(lower(btrim(new.versao)), '') and coalesce(btrim(new.membro), '') <> '')))
      and not exists (select 1 from colecao.avisos a where a.user_id = f.seguidor and a.titulo = 'Achamos um PC da sua wishlist 💗' and a.texto like '@' || s.handle || ' %' and a.created_at > now() - interval '1 day')
  loop
    insert into colecao.avisos (user_id, titulo, texto) values (m.seguidor, 'Achamos um PC da sua wishlist 💗', '@' || s.handle || ' tem para troca ou venda um PC que você quer. Veja em Amigos → Quem tem o que eu quero.');
  end loop;
  return new;
end $f$;
drop trigger if exists amigos_tem on colecao.cards;
create trigger amigos_tem after insert or update of troca, venda, estado on colecao.cards for each row execute function colecao._amigos_tem();
revoke all on function colecao._amigos_tem() from public, anon, authenticated;
-- Amigos: _mini passa a mandar também a música do perfil (só links do Spotify)
create or replace function colecao._mini(p uuid) returns jsonb
language sql stable security definer set search_path = '' as $f$
  select jsonb_build_object('id', p, 'handle', s.handle, 'nome', coalesce(nullif(pf.settings->>'nome', ''), s.handle), 'avatar', pf.settings->>'avatar',
    'coleciono', nullif(left(btrim(pf.settings->>'coleciono'), 80), ''),
    'musica', case when pf.settings->>'musica' ~ '^https?://open\.spotify\.com/' then left(pf.settings->>'musica', 300) end)
  from colecao.perfil_social s left join colecao.perfis pf on pf.id = s.user_id where s.user_id = p;
$f$;
revoke all on function colecao._mini(uuid) from public, anon, authenticated;

-- ===== Amigos: bloquear, denunciar, perfil pelo link, novidades (2026-12-08) =====
-- Amigos: bloquear, denunciar, perfil público pelo link, novidades dos amigos
create table if not exists colecao.bloqueios (
  quem uuid not null references auth.users on delete cascade,
  bloqueado uuid not null references auth.users on delete cascade,
  created_at timestamptz default now(),
  primary key (quem, bloqueado)
);
alter table colecao.bloqueios enable row level security;
drop policy if exists dono on colecao.bloqueios;
create policy dono on colecao.bloqueios for select to authenticated using (quem = (select auth.uid()));
grant select on colecao.bloqueios to authenticated;

create table if not exists colecao.denuncias (
  id bigint generated always as identity primary key,
  de uuid references auth.users on delete set null,
  sobre uuid references auth.users on delete set null,
  de_handle text, sobre_handle text,
  motivo text, texto text check (length(texto) <= 1000),
  conversa jsonb,
  created_at timestamptz default now(),
  resolvida_em timestamptz
);
alter table colecao.denuncias enable row level security;

create or replace function colecao._bloq(a uuid, b uuid) returns boolean
language sql stable security definer set search_path = '' as $f$
  select exists (select 1 from colecao.bloqueios where (quem = a and bloqueado = b) or (quem = b and bloqueado = a));
$f$;
revoke all on function colecao._bloq(uuid, uuid) from public, anon, authenticated;

create or replace function colecao.amigos_bloquear(p_outro uuid) returns void
language plpgsql security definer set search_path = '' as $f$
begin
  if p_outro = auth.uid() then return; end if;
  insert into colecao.bloqueios (quem, bloqueado) values (auth.uid(), p_outro) on conflict do nothing;
  delete from colecao.seguidores where (seguidor = auth.uid() and seguido = p_outro) or (seguidor = p_outro and seguido = auth.uid());
end $f$;

create or replace function colecao.amigos_desbloquear(p_outro uuid) returns void
language sql security definer set search_path = '' as $f$
  delete from colecao.bloqueios where quem = auth.uid() and bloqueado = p_outro;
$f$;

create or replace function colecao.amigos_bloqueados() returns jsonb
language sql stable security definer set search_path = '' as $f$
  select coalesce(jsonb_agg(coalesce(colecao._mini(b.bloqueado), jsonb_build_object('id', b.bloqueado)) order by b.created_at desc), '[]'::jsonb) from colecao.bloqueios b where b.quem = auth.uid();
$f$;

create or replace function colecao.amigos_denunciar(p_outro uuid, p_motivo text, p_texto text) returns void
language plpgsql security definer set search_path = '' as $f$
declare conv jsonb;
begin
  if not colecao.amigos_liberado() then raise exception 'indisponivel'; end if;
  if (select count(*) from colecao.denuncias where de = auth.uid() and created_at > now() - interval '1 hour') >= 10 then raise exception 'muitas'; end if;
  select coalesce(jsonb_agg(jsonb_build_object('de', case when m.de = auth.uid() then 'quem denunciou' else 'denunciado' end, 'texto', m.texto, 'quando', m.created_at) order by m.created_at), '[]'::jsonb) into conv
  from (select * from colecao.mensagens where (de = auth.uid() and para = p_outro) or (de = p_outro and para = auth.uid()) order by created_at desc limit 30) m;
  insert into colecao.denuncias (de, sobre, de_handle, sobre_handle, motivo, texto, conversa)
  values (auth.uid(), p_outro, (select handle from colecao.perfil_social where user_id = auth.uid()), (select handle from colecao.perfil_social where user_id = p_outro), left(coalesce(p_motivo, ''), 60), left(coalesce(p_texto, ''), 1000), conv);
end $f$;

create or replace function colecao.admin_denuncias() returns jsonb
language plpgsql stable security definer set search_path = '' as $f$
begin
  if not colecao.sou_admin() then raise exception 'sem permissao' using errcode = '42501'; end if;
  return coalesce((select jsonb_agg(jsonb_build_object('id', d.id, 'de', d.de_handle, 'sobre', d.sobre_handle, 'sobre_email', (select email from auth.users where id = d.sobre), 'motivo', d.motivo, 'texto', d.texto, 'conversa', d.conversa, 'created_at', d.created_at, 'resolvida_em', d.resolvida_em) order by d.created_at desc) from colecao.denuncias d), '[]'::jsonb);
end $f$;

create or replace function colecao.admin_denuncia_ok(p_id bigint) returns void
language plpgsql security definer set search_path = '' as $f$
begin
  if not colecao.sou_admin() then raise exception 'sem permissao' using errcode = '42501'; end if;
  update colecao.denuncias set resolvida_em = now() where id = p_id;
end $f$;

-- Perfil pelo link (?perfil=@): qualquer pessoa vê só o cartão (nome, @, quem coleciona, música e contagens) se o perfil for público
create or replace function colecao.amigos_publico(p_handle text) returns jsonb
language plpgsql stable security definer set search_path = '' as $f$
declare s colecao.perfil_social; h text := lower(btrim(regexp_replace(coalesce(p_handle, ''), '^@', '')));
begin
  select * into s from colecao.perfil_social where handle = h and publico;
  if s.user_id is null then return null; end if;
  return colecao._mini(s.user_id) - 'id' || jsonb_build_object(
    'n_colecao', (select count(*) from colecao.cards c where c.user_id = s.user_id and c.estado = 'tenho'),
    'n_wishlist', (select count(*) from colecao.cards c where c.user_id = s.user_id and c.estado = 'quero'),
    'accent', (select settings->>'accent' from colecao.perfis where id = s.user_id));
end $f$;

-- Novidades dos amigos: o que quem eu sigo colocou nos últimos 30 dias (só o que a pessoa liberou), agrupado por dia
create or replace function colecao.amigos_novidades() returns jsonb
language plpgsql stable security definer set search_path = '' as $f$
begin
  if not colecao.amigos_liberado() then raise exception 'indisponivel'; end if;
  return coalesce((select jsonb_agg(colecao._mini(y.user_id) || jsonb_build_object('dia', y.dia, 'quando', y.quando, 'tipo', y.tipo, 'n', y.n, 'imgs', to_jsonb(y.imgs)) order by y.quando desc) from (
    select z.user_id, z.dia, z.tipo, count(*) n, max(z.created_at) quando, (array_agg(z.img order by z.created_at desc) filter (where coalesce(z.img, '') <> ''))[1:4] imgs
    from (select c.user_id, c.img, c.created_at, (c.created_at at time zone 'America/Sao_Paulo')::date dia,
            case when c.estado = 'quero' then 'wishlist' when c.troca or c.venda is not null then 'troco' else 'colecao' end tipo
          from colecao.cards c
          join colecao.seguidores f on f.seguido = c.user_id and f.seguidor = auth.uid() and f.status = 'aceito'
          join colecao.perfil_social s on s.user_id = c.user_id and s.publico
          where c.created_at > now() - interval '30 days' and c.estado <> 'vitrine'
            and ((c.estado = 'quero' and s.ver_wishlist) or (c.estado <> 'quero' and (c.troca or c.venda is not null) and s.ver_troco) or (c.estado = 'tenho' and not (coalesce(c.troca, false) or c.venda is not null) and s.ver_colecao))) z
    group by z.user_id, z.dia, z.tipo order by max(z.created_at) desc limit 60) y), '[]'::jsonb);
end $f$;

create or replace function colecao.amigos_pedir(p_handle text) returns text
language plpgsql security definer set search_path = '' as $f$
declare h text := lower(btrim(regexp_replace(coalesce(p_handle, ''), '^@', ''))); alvo uuid; eu text; st text;
begin
  if not colecao.amigos_liberado() then raise exception 'indisponivel'; end if;
  select handle into eu from colecao.perfil_social where user_id = auth.uid();
  if eu is null then raise exception 'sem_handle'; end if;
  select user_id into alvo from colecao.perfil_social where handle = h and publico;
  if alvo is null then raise exception 'nao_encontrado'; end if;
  if alvo = auth.uid() then raise exception 'voce_mesmo'; end if;
  if colecao._bloq(auth.uid(), alvo) then raise exception 'nao_encontrado'; end if;
  select status into st from colecao.seguidores where seguidor = auth.uid() and seguido = alvo;
  if st is not null then return st; end if;
  insert into colecao.seguidores (seguidor, seguido) values (auth.uid(), alvo);
  insert into colecao.avisos (user_id, titulo, texto) values (alvo, 'Novo pedido para seguir 👥', '@' || eu || ' quer te seguir. Abra Amigos → Pedidos para aceitar ou recusar.');
  return 'pendente';
end $f$;

create or replace function colecao.amigos_perfil(p_handle text) returns jsonb
language plpgsql stable security definer set search_path = '' as $f$
declare h text := lower(btrim(regexp_replace(coalesce(p_handle, ''), '^@', ''))); s colecao.perfil_social; st text; r jsonb;
begin
  if not colecao.amigos_liberado() then raise exception 'indisponivel'; end if;
  select * into s from colecao.perfil_social where handle = h;
  if s.user_id is null or (not s.publico and s.user_id <> auth.uid()) or colecao._bloq(auth.uid(), s.user_id) then return null; end if;
  if s.user_id = auth.uid() then st := 'eu'; else select status into st from colecao.seguidores where seguidor = auth.uid() and seguido = s.user_id; end if;
  r := colecao._mini(s.user_id) || jsonb_build_object('status', coalesce(st, 'nenhum'),
    'n_colecao', (select count(*) from colecao.cards c where c.user_id = s.user_id and c.estado = 'tenho'),
    'n_wishlist', (select count(*) from colecao.cards c where c.user_id = s.user_id and c.estado = 'quero'),
    'n_troco', (select count(*) from colecao.cards c where c.user_id = s.user_id and c.estado <> 'quero' and (c.troca or c.venda is not null)),
    'ver', jsonb_build_object('wishlist', s.ver_wishlist, 'troco', s.ver_troco, 'colecao', s.ver_colecao, 'binders', s.ver_binders));
  if st not in ('eu', 'aceito') then return r; end if;
  if s.ver_wishlist then r := r || jsonb_build_object('wishlist', coalesce((select jsonb_agg(jsonb_build_object('id', c.id, 'membro', c.membro, 'album', c.album, 'versao', c.versao, 'pob', c.pob, 'img', c.img, 'cat', c.cat, 'tipo', c.tipo) order by c.created_at desc) from colecao.cards c where c.user_id = s.user_id and c.estado = 'quero'), '[]'::jsonb)); end if;
  if s.ver_troco then r := r || jsonb_build_object('troco', coalesce((select jsonb_agg(jsonb_build_object('id', c.id, 'membro', c.membro, 'album', c.album, 'versao', c.versao, 'pob', c.pob, 'img', c.img, 'cat', c.cat, 'tipo', c.tipo, 'troca', c.troca, 'venda', c.venda) order by c.created_at desc) from colecao.cards c where c.user_id = s.user_id and c.estado <> 'quero' and (c.troca or c.venda is not null)), '[]'::jsonb)); end if;
  if s.ver_colecao then r := r || jsonb_build_object('colecao', coalesce((select jsonb_agg(jsonb_build_object('id', c.id, 'membro', c.membro, 'album', c.album, 'versao', c.versao, 'pob', c.pob, 'img', c.img, 'cat', c.cat, 'tipo', c.tipo) order by c.created_at desc) from colecao.cards c where c.user_id = s.user_id and c.estado = 'tenho'), '[]'::jsonb)); end if;
  if s.ver_binders then r := r || jsonb_build_object('binders', coalesce((select jsonb_agg(jsonb_build_object('id', b.id, 'nome', b.nome, 'bolsos', b.bolsos, 'paginas', b.paginas, 'cor', b.cor, 'capa', b.capa,
      'pcs', coalesce((select jsonb_agg(jsonb_build_object('i', (k.key)::int, 'img', c.img, 'membro', c.membro) order by (k.key)::int) from jsonb_each_text(coalesce(b.slots, '{}'::jsonb)) k join colecao.cards c on c.id::text = k.value and c.user_id = s.user_id where k.key ~ '^\d+$'), '[]'::jsonb)) order by b.created_at) from colecao.binders b where b.user_id = s.user_id), '[]'::jsonb)); end if;
  return r;
end $f$;

create or replace function colecao.msg_enviar(p_para uuid, p_texto text) returns void
language plpgsql security definer set search_path = '' as $f$
declare t text := btrim(coalesce(p_texto, '')); eu text;
begin
  if not colecao.amigos_liberado() then raise exception 'indisponivel'; end if;
  if t = '' then raise exception 'vazia'; end if;
  if length(t) > 1000 then t := left(t, 1000); end if;
  if not colecao._amigos_ligados(auth.uid(), p_para) or colecao._bloq(auth.uid(), p_para) then raise exception 'nao_amigos'; end if;
  if (select count(*) from colecao.mensagens where de = auth.uid() and created_at > now() - interval '1 minute') >= 20 then raise exception 'muitas'; end if;
  insert into colecao.mensagens (de, para, texto) values (auth.uid(), p_para, t);
  select handle into eu from colecao.perfil_social where user_id = auth.uid();
  if not exists (select 1 from colecao.avisos a where a.user_id = p_para and a.titulo = 'Nova mensagem 💬' and a.texto like '@' || coalesce(eu, '') || ' %' and not a.lido and a.created_at > now() - interval '30 minutes') then
    insert into colecao.avisos (user_id, titulo, texto) values (p_para, 'Nova mensagem 💬', '@' || coalesce(eu, '') || ' te mandou uma mensagem. Veja em Amigos → Mensagens.');
  end if;
end $f$;

revoke all on function colecao.amigos_bloquear(uuid), colecao.amigos_desbloquear(uuid), colecao.amigos_bloqueados(), colecao.amigos_denunciar(uuid, text, text), colecao.admin_denuncias(), colecao.admin_denuncia_ok(bigint), colecao.amigos_novidades() from public, anon;
grant execute on function colecao.amigos_bloquear(uuid), colecao.amigos_desbloquear(uuid), colecao.amigos_bloqueados(), colecao.amigos_denunciar(uuid, text, text), colecao.admin_denuncias(), colecao.admin_denuncia_ok(bigint), colecao.amigos_novidades() to authenticated;
revoke all on function colecao.amigos_publico(text) from public;
grant execute on function colecao.amigos_publico(text) to anon, authenticated;
-- Amigos sem troca/venda (o site é só para consulta): avisos e novidades falam só de coleção e wishlist
create or replace function colecao._amigos_match() returns trigger
language plpgsql security definer set search_path = '' as $f$
declare s colecao.perfil_social; m record;
begin
  if new.estado <> 'quero' then return new; end if;
  if tg_op = 'UPDATE' and old.estado = 'quero' then return new; end if;
  select * into s from colecao.perfil_social where user_id = new.user_id;
  if s.user_id is null or not s.publico or not s.ver_wishlist or s.handle is null then return new; end if;
  for m in select f.seguidor from colecao.seguidores f where f.seguido = new.user_id and f.status = 'aceito'
      and exists (select 1 from colecao.cards c where c.user_id = f.seguidor and c.estado in ('tenho', 'caminho')
        and ((new.cat is not null and c.cat = new.cat) or (lower(btrim(c.membro)) = lower(btrim(new.membro)) and coalesce(lower(btrim(c.album)), '') = coalesce(lower(btrim(new.album)), '') and coalesce(lower(btrim(c.versao)), '') = coalesce(lower(btrim(new.versao)), '') and coalesce(btrim(new.membro), '') <> '')))
      and not exists (select 1 from colecao.avisos a where a.user_id = f.seguidor and a.titulo = 'Um amigo procura um PC que você tem 💜' and a.texto like '@' || s.handle || ' %' and a.created_at > now() - interval '1 day')
  loop
    insert into colecao.avisos (user_id, titulo, texto) values (m.seguidor, 'Um amigo procura um PC que você tem 💜', '@' || s.handle || ' colocou na wishlist um PC que você tem. Veja em Amigos.');
  end loop;
  return new;
end $f$;

create or replace function colecao._amigos_tem() returns trigger
language plpgsql security definer set search_path = '' as $f$
declare s colecao.perfil_social; m record;
begin
  if new.estado <> 'tenho' then return new; end if;
  if tg_op = 'UPDATE' and old.estado = 'tenho' then return new; end if;
  select * into s from colecao.perfil_social where user_id = new.user_id;
  if s.user_id is null or not s.publico or not s.ver_colecao or s.handle is null then return new; end if;
  for m in select f.seguidor from colecao.seguidores f where f.seguido = new.user_id and f.status = 'aceito'
      and exists (select 1 from colecao.cards c where c.user_id = f.seguidor and c.estado = 'quero'
        and ((new.cat is not null and c.cat = new.cat) or (lower(btrim(c.membro)) = lower(btrim(new.membro)) and coalesce(lower(btrim(c.album)), '') = coalesce(lower(btrim(new.album)), '') and coalesce(lower(btrim(c.versao)), '') = coalesce(lower(btrim(new.versao)), '') and coalesce(btrim(new.membro), '') <> '')))
      and not exists (select 1 from colecao.avisos a where a.user_id = f.seguidor and a.titulo = 'Achamos um PC da sua wishlist 💗' and a.texto like '@' || s.handle || ' %' and a.created_at > now() - interval '1 day')
  loop
    insert into colecao.avisos (user_id, titulo, texto) values (m.seguidor, 'Achamos um PC da sua wishlist 💗', '@' || s.handle || ' tem um PC da sua wishlist. Veja em Amigos → Quem tem o que eu quero.');
  end loop;
  return new;
end $f$;
drop trigger if exists amigos_tem on colecao.cards;
create trigger amigos_tem after insert or update of estado on colecao.cards for each row execute function colecao._amigos_tem();
revoke all on function colecao._amigos_tem(), colecao._amigos_match() from public, anon, authenticated;

create or replace function colecao.amigos_novidades() returns jsonb
language plpgsql stable security definer set search_path = '' as $f$
begin
  if not colecao.amigos_liberado() then raise exception 'indisponivel'; end if;
  return coalesce((select jsonb_agg(colecao._mini(y.user_id) || jsonb_build_object('dia', y.dia, 'quando', y.quando, 'tipo', y.tipo, 'n', y.n, 'imgs', to_jsonb(y.imgs)) order by y.quando desc) from (
    select z.user_id, z.dia, z.tipo, count(*) n, max(z.created_at) quando, (array_agg(z.img order by z.created_at desc) filter (where coalesce(z.img, '') <> ''))[1:4] imgs
    from (select c.user_id, c.img, c.created_at, (c.created_at at time zone 'America/Sao_Paulo')::date dia,
            case when c.estado = 'quero' then 'wishlist' else 'colecao' end tipo
          from colecao.cards c
          join colecao.seguidores f on f.seguido = c.user_id and f.seguidor = auth.uid() and f.status = 'aceito'
          join colecao.perfil_social s on s.user_id = c.user_id and s.publico
          where c.created_at > now() - interval '30 days'
            and ((c.estado = 'quero' and s.ver_wishlist) or (c.estado = 'tenho' and s.ver_colecao))) z
    group by z.user_id, z.dia, z.tipo order by max(z.created_at) desc limit 60) y), '[]'::jsonb);
end $f$;

update colecao.avisos set titulo = 'Um amigo procura um PC que você tem 💜', texto = replace(texto, ' que você tem para troca ou venda.', ' que você tem.') where titulo = 'Match de troca 🔁';
update colecao.avisos set texto = replace(texto, ' tem para troca ou venda um PC que você quer.', ' tem um PC da sua wishlist.') where titulo = 'Achamos um PC da sua wishlist 💗';

-- Admin: idiomas em uso (settings.idiomaUso é gravado quando a pessoa abre o site, a partir de 08/12/2026)
create or replace function colecao.admin_idiomas() returns table(idioma text, n int)
language plpgsql stable security definer set search_path = '' as $f$
begin
  if not colecao.sou_admin_email() then raise exception 'sem permissao' using errcode = '42501'; end if;
  return query select coalesce(p.settings->>'idiomaUso', p.settings->>'idioma') i, count(*)::int from colecao.perfis p
    where coalesce(p.settings->>'idiomaUso', p.settings->>'idioma') is not null group by 1 order by 2 desc;
end $f$;
revoke all on function colecao.admin_idiomas() from public, anon;
grant execute on function colecao.admin_idiomas() to authenticated;

-- Admin: números de uso de Amigos + lista dos @ criados
create or replace function colecao.admin_amigos() returns jsonb
language plpgsql stable security definer set search_path = '' as $f$
begin
  if not colecao.sou_admin_email() then raise exception 'sem permissao' using errcode = '42501'; end if;
  return jsonb_build_object(
    'viram_anuncio', (select count(*) from colecao.perfis where settings->>'amigosIntroV1' = 'true'),
    'com_arroba', (select count(*) from colecao.perfil_social where handle is not null),
    'publicos', (select count(*) from colecao.perfil_social where handle is not null and publico),
    'seguem_alguem', (select count(distinct seguidor) from colecao.seguidores where status = 'aceito'),
    'conexoes', (select count(*) from colecao.seguidores where status = 'aceito'),
    'pedidos_pendentes', (select count(*) from colecao.seguidores where status = 'pendente'),
    'mensagens', (select count(*) from colecao.mensagens),
    'conversando', (select count(distinct de) from colecao.mensagens),
    'novos_hoje', (select count(*) from colecao.perfil_social where handle is not null and atualizado > (now() at time zone 'America/Sao_Paulo')::date at time zone 'America/Sao_Paulo'),
    'lista', coalesce((select jsonb_agg(jsonb_build_object('handle', s.handle, 'publico', s.publico, 'quando', s.atualizado,
        'seguidores', (select count(*) from colecao.seguidores f where f.seguido = s.user_id and f.status = 'aceito'),
        'seguindo', (select count(*) from colecao.seguidores f where f.seguidor = s.user_id and f.status = 'aceito')) order by s.atualizado desc)
      from (select * from colecao.perfil_social where handle is not null order by atualizado desc limit 500) s), '[]'::jsonb));
end $f$;
revoke all on function colecao.admin_amigos() from public, anon;
grant execute on function colecao.admin_amigos() to authenticated;

-- IA: limite novo (10/mês, 600 pessoas). Quem já tinha usado em dez/2026 continua com o limite antigo (15, apoiadora 25) só nesse mês
alter table colecao.ia_uso add column if not exists limite_antigo boolean not null default false;
update colecao.ia_uso set limite_antigo = true where dia = '2026-12-01';

-- ===== Stories (Amigos): foto ou texto que some em 24h, só para quem segue (pedido aceito) =====
create table if not exists colecao.stories (
  id bigint generated always as identity primary key,
  user_id uuid not null default auth.uid() references auth.users on delete cascade,
  img text, img_path text, texto text, cor text,
  created_at timestamptz not null default now()
);
create index if not exists stories_user_idx on colecao.stories (user_id, created_at desc);
create table if not exists colecao.stories_vistos (
  story_id bigint not null references colecao.stories on delete cascade,
  user_id uuid not null references auth.users on delete cascade,
  visto_em timestamptz not null default now(),
  primary key (story_id, user_id)
);
alter table colecao.stories enable row level security;
alter table colecao.stories_vistos enable row level security;

-- quem eu posso ver: eu mesma + quem eu sigo com pedido aceito, sem bloqueio entre nós
create or replace function colecao._story_pode(p_dono uuid) returns boolean
language sql stable security definer set search_path = '' as $f$
  select p_dono = auth.uid() or (exists (select 1 from colecao.seguidores f where f.seguidor = auth.uid() and f.seguido = p_dono and f.status = 'aceito')
    and not colecao._bloq(auth.uid(), p_dono));
$f$;

create or replace function colecao.story_postar(p_img text, p_path text, p_texto text, p_cor text) returns bigint
language plpgsql security definer set search_path = '' as $f$
declare novo bigint;
begin
  if not colecao.amigos_liberado() then raise exception 'indisponivel'; end if;
  if not exists (select 1 from colecao.perfil_social where user_id = auth.uid() and handle is not null) then raise exception 'sem_handle'; end if;
  if coalesce(btrim(p_img), '') = '' and coalesce(btrim(p_texto), '') = '' then raise exception 'vazio'; end if;
  if p_path is not null and (storage.foldername(p_path))[1] <> auth.uid()::text then raise exception 'entrada'; end if;
  if (select count(*) from colecao.stories where user_id = auth.uid() and created_at > now() - interval '24 hours') >= 20 then raise exception 'muitos'; end if;
  insert into colecao.stories (user_id, img, img_path, texto, cor) values (auth.uid(), nullif(btrim(p_img), ''), p_path, left(nullif(btrim(p_texto), ''), 150), left(p_cor, 20)) returning id into novo;
  return novo;
end $f$;

create or replace function colecao.story_apagar(p_id bigint) returns text
language plpgsql security definer set search_path = '' as $f$
declare p text;
begin
  delete from colecao.stories where id = p_id and user_id = auth.uid() returning img_path into p;
  return p;
end $f$;

-- devolve os arquivos das minhas stories vencidas e apaga os registros (o site apaga os arquivos)
create or replace function colecao.story_limpar() returns text[]
language plpgsql security definer set search_path = '' as $f$
declare ps text[];
begin
  with d as (delete from colecao.stories where user_id = auth.uid() and created_at < now() - interval '24 hours' returning img_path)
  select coalesce(array_agg(img_path) filter (where img_path is not null), '{}') into ps from d;
  return ps;
end $f$;

create or replace function colecao.stories_feed() returns jsonb
language plpgsql stable security definer set search_path = '' as $f$
begin
  if not colecao.amigos_liberado() then raise exception 'indisponivel'; end if;
  return coalesce((select jsonb_agg(colecao._mini(z.user_id) || jsonb_build_object('eu', z.user_id = auth.uid(), 'ultimo', z.ultimo, 'tudo_visto', z.tudo_visto, 'itens', z.itens)
      order by (z.user_id = auth.uid()) desc, z.tudo_visto, z.ultimo desc) from (
    select s.user_id, max(s.created_at) ultimo,
      bool_and(s.user_id = auth.uid() or exists (select 1 from colecao.stories_vistos v where v.story_id = s.id and v.user_id = auth.uid())) tudo_visto,
      jsonb_agg(jsonb_build_object('id', s.id, 'img', s.img, 'texto', s.texto, 'cor', s.cor, 'quando', s.created_at,
        'visto', exists (select 1 from colecao.stories_vistos v where v.story_id = s.id and v.user_id = auth.uid()),
        'n_vistos', case when s.user_id = auth.uid() then (select count(*) from colecao.stories_vistos v where v.story_id = s.id) end) order by s.created_at) itens
    from colecao.stories s
    where s.created_at > now() - interval '24 hours' and colecao._story_pode(s.user_id)
    group by s.user_id) z), '[]'::jsonb);
end $f$;

create or replace function colecao.story_ver(p_id bigint) returns void
language plpgsql security definer set search_path = '' as $f$
declare dono uuid;
begin
  select user_id into dono from colecao.stories where id = p_id and created_at > now() - interval '24 hours';
  if dono is null or dono = auth.uid() or not colecao._story_pode(dono) then return; end if;
  insert into colecao.stories_vistos (story_id, user_id) values (p_id, auth.uid()) on conflict do nothing;
end $f$;

create or replace function colecao.story_vistos(p_id bigint) returns jsonb
language plpgsql stable security definer set search_path = '' as $f$
begin
  if not exists (select 1 from colecao.stories where id = p_id and user_id = auth.uid()) then return '[]'::jsonb; end if;
  return coalesce((select jsonb_agg(colecao._mini(v.user_id) || jsonb_build_object('visto_em', v.visto_em) order by v.visto_em desc)
    from colecao.stories_vistos v where v.story_id = p_id), '[]'::jsonb);
end $f$;

revoke all on function colecao._story_pode(uuid), colecao.story_postar(text, text, text, text), colecao.story_apagar(bigint), colecao.story_limpar(), colecao.stories_feed(), colecao.story_ver(bigint), colecao.story_vistos(bigint) from public, anon;
grant execute on function colecao.story_postar(text, text, text, text), colecao.story_apagar(bigint), colecao.story_limpar(), colecao.stories_feed(), colecao.story_ver(bigint), colecao.story_vistos(bigint) to authenticated;
-- Perfil fechado: quem já me segue pode receber pedido para seguir de volta e ter o perfil aberto por mim
create or replace function colecao.amigos_pedir(p_handle text) returns text
language plpgsql security definer set search_path = '' as $f$
declare h text := lower(btrim(regexp_replace(coalesce(p_handle, ''), '^@', ''))); alvo uuid; eu text; st text;
begin
  if not colecao.amigos_liberado() then raise exception 'indisponivel'; end if;
  select handle into eu from colecao.perfil_social where user_id = auth.uid();
  if eu is null then raise exception 'sem_handle'; end if;
  select s.user_id into alvo from colecao.perfil_social s where s.handle = h
    and (s.publico or exists (select 1 from colecao.seguidores f where f.seguidor = s.user_id and f.seguido = auth.uid()));
  if alvo is null then raise exception 'nao_encontrado'; end if;
  if alvo = auth.uid() then raise exception 'voce_mesmo'; end if;
  if colecao._bloq(auth.uid(), alvo) then raise exception 'nao_encontrado'; end if;
  select status into st from colecao.seguidores where seguidor = auth.uid() and seguido = alvo;
  if st is not null then return st; end if;
  insert into colecao.seguidores (seguidor, seguido) values (auth.uid(), alvo);
  insert into colecao.avisos (user_id, titulo, texto) values (alvo, 'Novo pedido para seguir 👥', '@' || eu || ' quer te seguir. Abra Amigos → Pedidos para aceitar ou recusar.');
  return 'pendente';
end $f$;

create or replace function colecao.amigos_perfil(p_handle text) returns jsonb
language plpgsql stable security definer set search_path = '' as $f$
declare h text := lower(btrim(regexp_replace(coalesce(p_handle, ''), '^@', ''))); s colecao.perfil_social; st text; r jsonb;
begin
  if not colecao.amigos_liberado() then raise exception 'indisponivel'; end if;
  select * into s from colecao.perfil_social where handle = h;
  if s.user_id is null or colecao._bloq(auth.uid(), s.user_id) then return null; end if;
  -- perfil fechado: só aparece para quem já tem ligação (ela me segue, ou eu sigo/pedi para seguir ela)
  if not s.publico and s.user_id <> auth.uid() and not exists (select 1 from colecao.seguidores f where (f.seguidor = s.user_id and f.seguido = auth.uid()) or (f.seguidor = auth.uid() and f.seguido = s.user_id)) then return null; end if;
  if s.user_id = auth.uid() then st := 'eu'; else select status into st from colecao.seguidores where seguidor = auth.uid() and seguido = s.user_id; end if;
  r := colecao._mini(s.user_id) || jsonb_build_object('status', coalesce(st, 'nenhum'),
    'n_colecao', (select count(*) from colecao.cards c where c.user_id = s.user_id and c.estado = 'tenho'),
    'n_wishlist', (select count(*) from colecao.cards c where c.user_id = s.user_id and c.estado = 'quero'),
    'n_troco', (select count(*) from colecao.cards c where c.user_id = s.user_id and c.estado <> 'quero' and (c.troca or c.venda is not null)),
    'ver', jsonb_build_object('wishlist', s.ver_wishlist, 'troco', s.ver_troco, 'colecao', s.ver_colecao, 'binders', s.ver_binders));
  if st not in ('eu', 'aceito') then return r; end if;
  if s.ver_wishlist then r := r || jsonb_build_object('wishlist', coalesce((select jsonb_agg(jsonb_build_object('id', c.id, 'membro', c.membro, 'album', c.album, 'versao', c.versao, 'pob', c.pob, 'img', c.img, 'cat', c.cat, 'tipo', c.tipo) order by c.created_at desc) from colecao.cards c where c.user_id = s.user_id and c.estado = 'quero'), '[]'::jsonb)); end if;
  if s.ver_troco then r := r || jsonb_build_object('troco', coalesce((select jsonb_agg(jsonb_build_object('id', c.id, 'membro', c.membro, 'album', c.album, 'versao', c.versao, 'pob', c.pob, 'img', c.img, 'cat', c.cat, 'tipo', c.tipo, 'troca', c.troca, 'venda', c.venda) order by c.created_at desc) from colecao.cards c where c.user_id = s.user_id and c.estado <> 'quero' and (c.troca or c.venda is not null)), '[]'::jsonb)); end if;
  if s.ver_colecao then r := r || jsonb_build_object('colecao', coalesce((select jsonb_agg(jsonb_build_object('id', c.id, 'membro', c.membro, 'album', c.album, 'versao', c.versao, 'pob', c.pob, 'img', c.img, 'cat', c.cat, 'tipo', c.tipo) order by c.created_at desc) from colecao.cards c where c.user_id = s.user_id and c.estado = 'tenho'), '[]'::jsonb)); end if;
  if s.ver_binders then r := r || jsonb_build_object('binders', coalesce((select jsonb_agg(jsonb_build_object('id', b.id, 'nome', b.nome, 'bolsos', b.bolsos, 'paginas', b.paginas, 'cor', b.cor, 'capa', b.capa,
      'pcs', coalesce((select jsonb_agg(jsonb_build_object('i', (k.key)::int, 'img', c.img, 'membro', c.membro) order by (k.key)::int) from jsonb_each_text(coalesce(b.slots, '{}'::jsonb)) k join colecao.cards c on c.id::text = k.value and c.user_id = s.user_id where k.key ~ '^\d+$'), '[]'::jsonb)) order by b.created_at) from colecao.binders b where b.user_id = s.user_id), '[]'::jsonb)); end if;
  return r;
end $f$;

-- Perfil fechado aparece na busca pelo @ (só @, nome e foto) e pode receber pedido; o perfil em si só depois de aceitar
create or replace function colecao.amigos_pedir(p_handle text) returns text
language plpgsql security definer set search_path = '' as $f$
declare h text := lower(btrim(regexp_replace(coalesce(p_handle, ''), '^@', ''))); alvo uuid; eu text; st text;
begin
  if not colecao.amigos_liberado() then raise exception 'indisponivel'; end if;
  select handle into eu from colecao.perfil_social where user_id = auth.uid();
  if eu is null then raise exception 'sem_handle'; end if;
  select s.user_id into alvo from colecao.perfil_social s where s.handle = h;
  if alvo is null then raise exception 'nao_encontrado'; end if;
  if alvo = auth.uid() then raise exception 'voce_mesmo'; end if;
  if colecao._bloq(auth.uid(), alvo) then raise exception 'nao_encontrado'; end if;
  select status into st from colecao.seguidores where seguidor = auth.uid() and seguido = alvo;
  if st is not null then return st; end if;
  insert into colecao.seguidores (seguidor, seguido) values (auth.uid(), alvo);
  insert into colecao.avisos (user_id, titulo, texto) values (alvo, 'Novo pedido para seguir 👥', '@' || eu || ' quer te seguir. Abra Amigos → Pedidos para aceitar ou recusar.');
  return 'pendente';
end $f$;

create or replace function colecao.amigos_perfil(p_handle text) returns jsonb
language plpgsql stable security definer set search_path = '' as $f$
declare h text := lower(btrim(regexp_replace(coalesce(p_handle, ''), '^@', ''))); s colecao.perfil_social; st text; r jsonb;
begin
  if not colecao.amigos_liberado() then raise exception 'indisponivel'; end if;
  select * into s from colecao.perfil_social where handle = h;
  if s.user_id is null or colecao._bloq(auth.uid(), s.user_id) then return null; end if;
  if s.user_id = auth.uid() then st := 'eu'; else select status into st from colecao.seguidores where seguidor = auth.uid() and seguido = s.user_id; end if;
  -- perfil fechado: na busca aparece só o @, o nome e a foto; o resto depois que a pessoa aceitar
  if not s.publico and coalesce(st, 'nenhum') not in ('eu', 'aceito') then
    return (select jsonb_build_object('id', m->'id', 'handle', m->'handle', 'nome', m->'nome', 'avatar', m->'avatar') from colecao._mini(s.user_id) m) || jsonb_build_object('status', coalesce(st, 'nenhum'), 'fechado', true, 'ver', '{}'::jsonb);
  end if;
  r := colecao._mini(s.user_id) || jsonb_build_object('status', coalesce(st, 'nenhum'),
    'n_colecao', (select count(*) from colecao.cards c where c.user_id = s.user_id and c.estado = 'tenho'),
    'n_wishlist', (select count(*) from colecao.cards c where c.user_id = s.user_id and c.estado = 'quero'),
    'n_troco', (select count(*) from colecao.cards c where c.user_id = s.user_id and c.estado <> 'quero' and (c.troca or c.venda is not null)),
    'ver', jsonb_build_object('wishlist', s.ver_wishlist, 'troco', s.ver_troco, 'colecao', s.ver_colecao, 'binders', s.ver_binders));
  if st not in ('eu', 'aceito') then return r; end if;
  if s.ver_wishlist then r := r || jsonb_build_object('wishlist', coalesce((select jsonb_agg(jsonb_build_object('id', c.id, 'membro', c.membro, 'album', c.album, 'versao', c.versao, 'pob', c.pob, 'img', c.img, 'cat', c.cat, 'tipo', c.tipo) order by c.created_at desc) from colecao.cards c where c.user_id = s.user_id and c.estado = 'quero'), '[]'::jsonb)); end if;
  if s.ver_troco then r := r || jsonb_build_object('troco', coalesce((select jsonb_agg(jsonb_build_object('id', c.id, 'membro', c.membro, 'album', c.album, 'versao', c.versao, 'pob', c.pob, 'img', c.img, 'cat', c.cat, 'tipo', c.tipo, 'troca', c.troca, 'venda', c.venda) order by c.created_at desc) from colecao.cards c where c.user_id = s.user_id and c.estado <> 'quero' and (c.troca or c.venda is not null)), '[]'::jsonb)); end if;
  if s.ver_colecao then r := r || jsonb_build_object('colecao', coalesce((select jsonb_agg(jsonb_build_object('id', c.id, 'membro', c.membro, 'album', c.album, 'versao', c.versao, 'pob', c.pob, 'img', c.img, 'cat', c.cat, 'tipo', c.tipo) order by c.created_at desc) from colecao.cards c where c.user_id = s.user_id and c.estado = 'tenho'), '[]'::jsonb)); end if;
  if s.ver_binders then r := r || jsonb_build_object('binders', coalesce((select jsonb_agg(jsonb_build_object('id', b.id, 'nome', b.nome, 'bolsos', b.bolsos, 'paginas', b.paginas, 'cor', b.cor, 'capa', b.capa,
      'pcs', coalesce((select jsonb_agg(jsonb_build_object('i', (k.key)::int, 'img', c.img, 'membro', c.membro) order by (k.key)::int) from jsonb_each_text(coalesce(b.slots, '{}'::jsonb)) k join colecao.cards c on c.id::text = k.value and c.user_id = s.user_id where k.key ~ '^\d+$'), '[]'::jsonb)) order by b.created_at) from colecao.binders b where b.user_id = s.user_id), '[]'::jsonb)); end if;
  return r;
end $f$;
-- ===== Avaliação do site (cada aba do menu), aberta até 11/12/2026 23h (Brasília) =====
create table if not exists colecao.avaliacoes (
  user_id uuid not null default auth.uid() references auth.users on delete cascade,
  aba text not null,
  nota smallint check (nota between 1 and 3),
  comentario text,
  created_at timestamptz not null default now(),
  primary key (user_id, aba)
);
alter table colecao.avaliacoes enable row level security;

create or replace function colecao.avaliar(p_itens jsonb) returns int
language plpgsql security definer set search_path = '' as $f$
declare x jsonb; n int := 0;
begin
  if auth.uid() is null then raise exception 'login'; end if;
  if now() > '2026-12-11 23:00:00-03'::timestamptz then raise exception 'encerrada'; end if;
  for x in select * from jsonb_array_elements(coalesce(p_itens, '[]'::jsonb)) limit 20 loop
    if coalesce(x->>'aba', '') !~ '^[a-z]{2,20}$' then continue; end if;
    insert into colecao.avaliacoes (user_id, aba, nota, comentario) values (auth.uid(), x->>'aba', nullif(x->>'nota', '')::smallint, left(nullif(btrim(x->>'comentario'), ''), 1000))
      on conflict (user_id, aba) do update set nota = excluded.nota, comentario = excluded.comentario, created_at = now();
    n := n + 1;
  end loop;
  return n;
end $f$;

create or replace function colecao.admin_avaliacoes() returns jsonb
language plpgsql stable security definer set search_path = '' as $f$
begin
  if not colecao.sou_admin_email() then raise exception 'sem permissao' using errcode = '42501'; end if;
  return jsonb_build_object('pessoas', (select count(distinct user_id) from colecao.avaliacoes),
    'fecha', '2026-12-11 23:00:00-03'::timestamptz,
    'abas', coalesce((select jsonb_agg(z order by (z->>'media')::numeric nulls last) from (
      select jsonb_build_object('aba', a.aba, 'media', round(avg(a.nota)::numeric, 2), 'n', count(a.nota), 'naouso', count(*) filter (where a.nota is null),
        'dist', jsonb_build_array(count(*) filter (where a.nota = 1), count(*) filter (where a.nota = 2), count(*) filter (where a.nota = 3)),
        'comentarios', coalesce(jsonb_agg(jsonb_build_object('nota', a.nota, 'texto', a.comentario) order by a.created_at desc) filter (where a.comentario is not null), '[]'::jsonb)) z
      from colecao.avaliacoes a group by a.aba) q), '[]'::jsonb));
end $f$;

revoke all on function colecao.avaliar(jsonb), colecao.admin_avaliacoes() from public, anon;
grant execute on function colecao.avaliar(jsonb), colecao.admin_avaliacoes() to authenticated;
-- ordem manual dos PCs na coleção (12/12/2026)
alter table colecao.cards add column if not exists ordem double precision;
-- ===== Catálogo da comunidade: grupos → membros → PCs, com votação (12/12/2026) =====
create table if not exists colecao.cat_grupos (
  id uuid primary key default gen_random_uuid(), nome text not null check (length(btrim(nome)) between 1 and 40),
  criado_por uuid default auth.uid() references auth.users on delete set null, created_at timestamptz default now());
create unique index if not exists cat_grupos_nome on colecao.cat_grupos (lower(btrim(nome)));
create table if not exists colecao.cat_membros (
  id uuid primary key default gen_random_uuid(), grupo_id uuid not null references colecao.cat_grupos on delete cascade,
  nome text not null check (length(btrim(nome)) between 1 and 40), criado_por uuid default auth.uid() references auth.users on delete set null, created_at timestamptz default now());
create unique index if not exists cat_membros_nome on colecao.cat_membros (grupo_id, lower(btrim(nome)));
create table if not exists colecao.cat_itens (
  id uuid primary key default gen_random_uuid(), grupo_id uuid not null references colecao.cat_grupos on delete cascade,
  membro_id uuid references colecao.cat_membros on delete cascade, album text not null default '', versao text not null default '', pob text not null default '',
  img text not null, img_path text, criado_por uuid default auth.uid() references auth.users on delete set null,
  oculto boolean not null default false, created_at timestamptz default now());
create index if not exists cat_itens_grupo on colecao.cat_itens (grupo_id) where not oculto;
create table if not exists colecao.cat_votos (
  item_id uuid not null references colecao.cat_itens on delete cascade, user_id uuid not null default auth.uid() references auth.users on delete cascade,
  certo boolean not null, created_at timestamptz default now(), primary key (item_id, user_id));
alter table colecao.cat_grupos enable row level security; alter table colecao.cat_membros enable row level security;
alter table colecao.cat_itens enable row level security; alter table colecao.cat_votos enable row level security;
-- tudo passa pelas funções abaixo

create or replace function colecao.cat_grupos_lista() returns jsonb language sql stable security definer set search_path = '' as $f$
  select coalesce(jsonb_agg(jsonb_build_object('id', g.id, 'nome', g.nome,
    'pcs', (select count(*) from colecao.cat_itens i where i.grupo_id = g.id and not i.oculto),
    'membros', (select count(*) from colecao.cat_membros m where m.grupo_id = g.id),
    'capa', (select i.img from colecao.cat_itens i where i.grupo_id = g.id and not i.oculto order by i.created_at desc limit 1)) order by lower(g.nome)), '[]'::jsonb)
  from colecao.cat_grupos g where auth.uid() is not null;
$f$;

create or replace function colecao.cat_grupo(p_grupo uuid) returns jsonb language sql stable security definer set search_path = '' as $f$
  select case when auth.uid() is null then null else jsonb_build_object(
    'id', g.id, 'nome', g.nome,
    'membros', coalesce((select jsonb_agg(jsonb_build_object('id', m.id, 'nome', m.nome) order by lower(m.nome)) from colecao.cat_membros m where m.grupo_id = g.id), '[]'::jsonb),
    'itens', coalesce((select jsonb_agg(jsonb_build_object('id', i.id, 'membro_id', i.membro_id, 'album', i.album, 'versao', i.versao, 'pob', i.pob, 'img', i.img,
        'meu', i.criado_por = auth.uid(),
        'sim', (select count(*) from colecao.cat_votos v where v.item_id = i.id and v.certo),
        'nao', (select count(*) from colecao.cat_votos v where v.item_id = i.id and not v.certo),
        'voto', (select v.certo from colecao.cat_votos v where v.item_id = i.id and v.user_id = auth.uid())) order by i.album, i.versao, i.created_at)
      from colecao.cat_itens i where i.grupo_id = g.id and not i.oculto), '[]'::jsonb)) end
  from colecao.cat_grupos g where g.id = p_grupo;
$f$;

create or replace function colecao.cat_grupo_add(p_nome text) returns uuid language plpgsql security definer set search_path = '' as $f$
declare r uuid;
begin
  if auth.uid() is null then raise exception 'login'; end if;
  select id into r from colecao.cat_grupos where lower(btrim(nome)) = lower(btrim(p_nome));
  if r is null then insert into colecao.cat_grupos (nome) values (left(btrim(p_nome), 40)) returning id into r; end if;
  return r;
end $f$;

create or replace function colecao.cat_membro_add(p_grupo uuid, p_nome text) returns uuid language plpgsql security definer set search_path = '' as $f$
declare r uuid;
begin
  if auth.uid() is null then raise exception 'login'; end if;
  select id into r from colecao.cat_membros where grupo_id = p_grupo and lower(btrim(nome)) = lower(btrim(p_nome));
  if r is null then insert into colecao.cat_membros (grupo_id, nome) values (p_grupo, left(btrim(p_nome), 40)) returning id into r; end if;
  return r;
end $f$;

create or replace function colecao.cat_item_add(p_grupo uuid, p_membro uuid, p_album text, p_versao text, p_pob text, p_img text, p_path text) returns uuid
language plpgsql security definer set search_path = '' as $f$
declare r uuid;
begin
  if auth.uid() is null then raise exception 'login'; end if;
  if coalesce(p_img, '') !~ '^https://' then raise exception 'foto'; end if;
  if p_path is not null and (storage.foldername(p_path))[1] <> auth.uid()::text then raise exception 'foto'; end if;
  if p_membro is not null and not exists (select 1 from colecao.cat_membros where id = p_membro and grupo_id = p_grupo) then raise exception 'membro'; end if;
  if (select count(*) from colecao.cat_itens where criado_por = auth.uid() and created_at > now() - interval '1 day') >= 300 then raise exception 'limite'; end if;
  insert into colecao.cat_itens (grupo_id, membro_id, album, versao, pob, img, img_path)
    values (p_grupo, p_membro, left(btrim(coalesce(p_album, '')), 80), left(btrim(coalesce(p_versao, '')), 80), left(btrim(coalesce(p_pob, '')), 80), p_img, p_path) returning id into r;
  return r;
end $f$;

-- votar: quem enviou não vota no próprio; sai do catálogo com 3 ou mais "errado" e mais "errado" que "certo"
create or replace function colecao.cat_votar(p_item uuid, p_certo boolean) returns jsonb language plpgsql security definer set search_path = '' as $f$
declare s int; n int;
begin
  if auth.uid() is null then raise exception 'login'; end if;
  if exists (select 1 from colecao.cat_itens where id = p_item and criado_por = auth.uid()) then raise exception 'proprio'; end if;
  if p_certo is null then delete from colecao.cat_votos where item_id = p_item and user_id = auth.uid();
  else insert into colecao.cat_votos (item_id, certo) values (p_item, p_certo) on conflict (item_id, user_id) do update set certo = excluded.certo, created_at = now(); end if;
  select count(*) filter (where certo), count(*) filter (where not certo) into s, n from colecao.cat_votos where item_id = p_item;
  if n >= 3 and n > s then update colecao.cat_itens set oculto = true where id = p_item; end if;
  return jsonb_build_object('sim', s, 'nao', n, 'saiu', n >= 3 and n > s);
end $f$;

create or replace function colecao.cat_item_apagar(p_item uuid) returns void language plpgsql security definer set search_path = '' as $f$
begin
  if auth.uid() is null then raise exception 'login'; end if;
  delete from colecao.cat_itens where id = p_item and (criado_por = auth.uid() or colecao.sou_admin_email());
end $f$;

create or replace function colecao.admin_catalogo() returns jsonb language plpgsql stable security definer set search_path = '' as $f$
begin
  if not colecao.sou_admin_email() then raise exception 'sem permissao' using errcode = '42501'; end if;
  return jsonb_build_object('grupos', (select count(*) from colecao.cat_grupos), 'membros', (select count(*) from colecao.cat_membros),
    'pcs', (select count(*) from colecao.cat_itens where not oculto), 'pessoas', (select count(distinct criado_por) from colecao.cat_itens),
    'votos', (select count(*) from colecao.cat_votos),
    'removidos', coalesce((select jsonb_agg(jsonb_build_object('id', i.id, 'img', i.img, 'grupo', g.nome, 'membro', m.nome, 'album', i.album, 'versao', i.versao,
        'sim', (select count(*) from colecao.cat_votos v where v.item_id = i.id and v.certo), 'nao', (select count(*) from colecao.cat_votos v where v.item_id = i.id and not v.certo)) order by i.created_at desc)
      from colecao.cat_itens i join colecao.cat_grupos g on g.id = i.grupo_id left join colecao.cat_membros m on m.id = i.membro_id where i.oculto), '[]'::jsonb));
end $f$;

create or replace function colecao.admin_cat_devolver(p_item uuid) returns void language plpgsql security definer set search_path = '' as $f$
begin
  if not colecao.sou_admin_email() then raise exception 'sem permissao' using errcode = '42501'; end if;
  delete from colecao.cat_votos where item_id = p_item and not certo; update colecao.cat_itens set oculto = false where id = p_item;
end $f$;

revoke all on function colecao.cat_grupos_lista(), colecao.cat_grupo(uuid), colecao.cat_grupo_add(text), colecao.cat_membro_add(uuid, text),
  colecao.cat_item_add(uuid, uuid, text, text, text, text, text), colecao.cat_votar(uuid, boolean), colecao.cat_item_apagar(uuid),
  colecao.admin_catalogo(), colecao.admin_cat_devolver(uuid) from public, anon;
grant execute on function colecao.cat_grupos_lista(), colecao.cat_grupo(uuid), colecao.cat_grupo_add(text), colecao.cat_membro_add(uuid, text),
  colecao.cat_item_add(uuid, uuid, text, text, text, text, text), colecao.cat_votar(uuid, boolean), colecao.cat_item_apagar(uuid),
  colecao.admin_catalogo(), colecao.admin_cat_devolver(uuid) to authenticated;

-- busca no catálogo (caixinha "Em catálogo" ao adicionar PC)
create or replace function colecao.cat_buscar(p_q text) returns jsonb language sql stable security definer set search_path = '' as $f$
  select coalesce(jsonb_agg(x), '[]'::jsonb) from (
    select jsonb_build_object('id', i.id, 'grupo', g.nome, 'membro', m.nome, 'album', i.album, 'versao', i.versao, 'pob', i.pob, 'img', i.img) x
    from colecao.cat_itens i join colecao.cat_grupos g on g.id = i.grupo_id left join colecao.cat_membros m on m.id = i.membro_id
    where auth.uid() is not null and not i.oculto
      and (select coalesce(bool_and(lower(g.nome || ' ' || coalesce(m.nome, '') || ' ' || i.album || ' ' || i.versao || ' ' || i.pob) like '%' || w || '%'), false)
           from unnest(string_to_array(lower(btrim(p_q)), ' ')) w where w <> '')
    order by g.nome, m.nome, i.album limit 40) q;
$f$;
revoke all on function colecao.cat_buscar(text) from public, anon;
grant execute on function colecao.cat_buscar(text) to authenticated;
-- 15/12/2026: grupo nos PCs e binders de 12 (4x3) e 16 (4x4) bolsos
alter table colecao.cards add column if not exists grupo text;
alter table colecao.binders drop constraint if exists binders_bolsos_check;
alter table colecao.binders add constraint binders_bolsos_check check (bolsos in (2, 4, 6, 9, 12, 16));
