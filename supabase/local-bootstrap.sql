-- ============================================================
-- PALANART — локальный бутстрап для независимой проверки схемы
-- В реальном Supabase схема auth, роли anon/authenticated/
-- service_role и таблица auth.users создаются платформой.
-- Этот файл воспроизводит их в чистом PostgreSQL, чтобы схему
-- supabase/schema.sql можно было проверить локально:
--
--   createdb palanart_review
--   psql -d palanart_review -f supabase/local-bootstrap.sql
--   psql -d palanart_review -f supabase/schema.sql
--   psql -d palanart_review -f supabase/test-rls.sql   -- RLS TEST: ALL PASSED
--
-- Файл идемпотентен. Не применяется к боевому Supabase.
-- ============================================================

create schema if not exists auth;

-- Маркер тестовой базы: test-rls.sql отказывается работать в БД без него
-- (защита от случайного запуска в боевой базе, п. 1).
create table if not exists public.palanart_test_db (
  marker text not null default 'palanart-local-test',
  created_at timestamptz not null default now()
);

create table if not exists auth.users (
  id uuid primary key,
  email text unique,
  email_confirmed_at timestamptz default now(),
  raw_user_meta_data jsonb not null default '{}'::jsonb,
  created_at timestamptz not null default now()
);

-- auth.uid(): точная копия боевой функции Supabase. Читает только sub-claim.
-- PostgREST при запросе service_role НЕ ставит request.jwt.claim.sub
-- (JWT service_role без sub) -> auth.uid() IS NULL. При запросе authenticated
-- ставит sub = uuid пользователя. Тесты эмулируют это через set_config.
create or replace function auth.uid()
returns uuid
language sql
stable
as $$
  select nullif(current_setting('request.jwt.claim.sub', true), '')::uuid
$$;

create schema if not exists storage;
-- В Supabase есть helper storage.foldername(); он возвращает text[] (части пути).
-- Воспроизводим точно так, чтобы (storage.foldername(name))[1] работал локально.
create or replace function storage.foldername(name text)
returns text[]
language sql
immutable
as $$
  select string_to_array(name, '/')
$$;

do $$
begin
  if not exists (select 1 from pg_roles where rolname = 'anon') then
    create role anon nologin;
  end if;
  if not exists (select 1 from pg_roles where rolname = 'authenticated') then
    create role authenticated nologin;
  end if;
  if not exists (select 1 from pg_roles where rolname = 'service_role') then
    create role service_role nologin bypassrls;
  end if;
end $$;

-- В боевом Supabase service_role обходит RLS (bypassrls). Приводим локальную
-- эмуляцию в соответствие, иначе тесты будут ложно падать на RLS при работе
-- от имени service_role.
do $$
begin
  if exists (select 1 from pg_roles where rolname = 'service_role' and not rolsuper)
     and not exists (select 1 from pg_roles where rolname='service_role' and rolbypassrls) then
    execute 'alter role service_role bypassrls';
  end if;
end $$;

grant usage on schema auth to anon, authenticated, service_role;
grant select on auth.users to anon, authenticated, service_role;
grant usage on schema public to anon, authenticated, service_role;

-- Минимальная эмуляция Supabase Storage (в боевом Supabase схема storage
-- создаётся платформой). Достаточно для применения supabase/schema.sql.
create table if not exists storage.buckets (
  id text primary key,
  name text not null,
  public boolean not null default false,
  created_at timestamptz not null default now()
);
create table if not exists storage.objects (
  id uuid primary key default gen_random_uuid(),
  bucket_id text not null references storage.buckets(id),
  name text not null,
  owner uuid,
  updated_at timestamptz not null default now(),
  unique (bucket_id, name)
);
alter table storage.objects enable row level security;
grant usage on schema storage to anon, authenticated, service_role;
grant select, insert, update, delete on storage.objects to authenticated, service_role;
grant select on storage.objects to anon;
grant select, insert on storage.buckets to service_role;
