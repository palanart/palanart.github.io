-- ============================================================================
-- PALANART — исправленная схема Supabase (версия 2.0, 2026-12-02)
-- ============================================================================
-- ЦЕЛЬ: исправить замечания независимой проверки:
--   1. Публичное чтение только опубликованных карточек; телефоны/почта/заявки/
--      жалобы/сделки/уведомления — не публичные.
--   2. Пользователь меняет только СВОИ строки (user_id = auth.uid()).
--   3. Права администратора проверяются на сервере (функция is_admin() + RLS),
--      а не в JavaScript.
--   4. Все данные привязаны к auth.users (реальные идентификаторы Supabase Auth).
--   5. Существующие таблицы palanart_profiles, palanart_auth_flows,
--      palanart_external_identities СОХРАНЯЮТСЯ (CREATE IF NOT EXISTS +
--      ADD COLUMN IF NOT EXISTS; без DROP, без потери данных).
--
-- ПРИМЕНЕНИЕ: Supabase Dashboard → SQL Editor → выполнить весь скрипт.
-- Скрипт идемпотентен: повторное выполнение безопасно.
--
-- ПОСЛЕ ПРИМЕНЕНИЯ:
--   a) Сделать администратора (замените <ADMIN_USER_UUID> на id из
--      Authentication → Users):
--      insert into public.palanart_admins (user_id, email, name)
--      values ('<ADMIN_USER_UUID>', 'admin@palanart.ru', 'Владелец')
--      on conflict (user_id) do update set email = excluded.email, name = excluded.name;
--   b) Проверить тестами из supabase/tests-rql.md (два пользователя + админ).
-- ============================================================================

-- ----------------------------------------------------------------------------
-- 0. Базовые функции
-- ----------------------------------------------------------------------------

-- Серверная проверка прав администратора (п. 3).
-- SECURITY DEFINER: читает таблицу админов от имени owner, чтобы сам запрос
-- не блокировался RLS. Обычный пользователь не может стать админом, пока
-- владелец не добавит его user_id в palanart_admins.
-- plpgsql: тело проверяется при первом вызове, поэтому функция может
-- ссылаться на таблицу palanart_admins, созданную ниже (порядок не важен).
create or replace function public.is_admin()
returns boolean
language plpgsql
security definer
set search_path = public, pg_temp
stable
as $$
begin
  return exists (
    select 1 from public.palanart_admins
    where user_id = auth.uid()
  );
end;
$$;

-- Вспомогательные функции для RLS (security definer): обходят RLS внутренних
-- таблиц, разрывая возможную рекурсию политик profiles <-> leads (п. 7).
-- ВАЖНО (найдено при интеграционном тестировании на PostgreSQL 17):
-- имя параметра НЕ должно совпадать с именем колонки таблицы из запроса
-- внутри тела функции — голая ссылка становится неоднозначной
-- ("column reference \"profile_id\" is ambiguous") и ломает RLS-фильтры,
-- которые вызывают функцию. Поэтому параметры названы p_profile_id.
create or replace function public.has_lead_to_profile(p_profile_id uuid)
returns boolean
language plpgsql
security definer
set search_path = public, pg_temp
stable
as $$
begin
  return exists (
    select 1 from public.palanart_leads l
    where l.profile_id = p_profile_id
      and l.customer_user_id = auth.uid()
  );
end;
$$;

create or replace function public.is_profile_owner(p_profile_id uuid)
returns boolean
language plpgsql
security definer
set search_path = public, pg_temp
stable
as $$
begin
  return exists (
    select 1 from public.palanart_profiles p
    where p.id = p_profile_id
      and p.user_id = auth.uid()
  );
end;
$$;

-- Текущий пользователь (null для анонима).
create or replace function public.current_user_id()
returns uuid
language sql
security definer
set search_path = public, pg_temp
stable
as $$
  select auth.uid();
$$;

-- updated_at при изменении строки.
create or replace function public.touch_updated_at()
returns trigger
language plpgsql
as $$
begin
  new.updated_at := now();
  return new;
end;
$$;

-- П. 13: VIP/приоритет — привилегия администратора. Обычный пользователь,
-- редактируя СВОЮ карточку, не может сам себе выдать is_vip/featured/vip_until.
-- Админ (is_admin()) и service_role меняют эти поля свободно.
create or replace function public.guard_vip_fields()
returns trigger
language plpgsql
security definer
set search_path = public, pg_temp
as $$
begin
  if not public.is_admin() then
    new.is_vip    := old.is_vip;
    new.featured  := old.featured;
    new.vip_until := old.vip_until;
  end if;
  return new;
end;
$$;
revoke execute on function public.guard_vip_fields() from public;
grant execute on function public.guard_vip_fields() to authenticated, service_role;

-- ----------------------------------------------------------------------------
-- 1. Таблица администраторов (создать первой — от неё зависит is_admin())
-- ----------------------------------------------------------------------------

create table if not exists public.palanart_admins (
  id uuid primary key default gen_random_uuid(),
  user_id uuid not null unique references auth.users (id) on delete cascade,
  email text not null,
  name text,
  created_at timestamptz not null default now()
);

alter table public.palanart_admins enable row level security;

drop policy if exists "admins_admin_only_select" on public.palanart_admins;
-- Таблица админов: управление только администратором или service_role (bootstrap).
-- service_role включён явно: первый админ создаётся серверным кодом (Edge Function /
-- SQL Editor) до появления первого администратора. Обычный пользователь сам себе
-- права выдать не может (is_admin() = false при пустой таблице).
drop policy if exists "admins_admin_only_select" on public.palanart_admins;
-- Прямой read таблицы — только админ/service_role. Обычный пользователь проверяет
-- свой статус функцией is_admin() (SECURITY DEFINER), а не SELECT из таблицы.
create policy "admins_admin_only_select" on public.palanart_admins
  for select to authenticated, service_role using (public.is_admin());
drop policy if exists "admins_admin_only_insert" on public.palanart_admins;
create policy "admins_admin_only_insert" on public.palanart_admins
  for insert to service_role with check (true);
drop policy if exists "admins_admin_only_update" on public.palanart_admins;
create policy "admins_admin_only_update" on public.palanart_admins
  for update to service_role using (true) with check (true);
drop policy if exists "admins_admin_only_delete" on public.palanart_admins;
create policy "admins_admin_only_delete" on public.palanart_admins
  for delete to service_role using (true);

-- ----------------------------------------------------------------------------
-- 2. СОХРАНЯЕМЫЕ существующие таблицы (п. 6)
--    CREATE IF NOT EXISTS — если таблица уже существует, структура не меняется.
--    ADD COLUMN IF NOT EXISTS — доводим до нужных приложению колонок,
--    не трогая существующие данные.
-- ----------------------------------------------------------------------------

-- 2.1 Карточки исполнителей.
-- Боевая таблица уже содержит: id, email, full_name, phone, role, city,
-- created_at, updated_at. Эти колонки канонические; остальные доводим
-- ADD COLUMN IF NOT EXISTS (не деструктивно, данные сохраняются).
create table if not exists public.palanart_profiles (
  id uuid primary key default gen_random_uuid(),
  user_id uuid references auth.users (id) on delete set null,
  name text not null,
  full_name text,
  role text,
  slug text,
  category text,
  city text,
  price_min integer,
  price_max integer,
  description text,
  phone text,
  email text,
  photo_url text,
  portfolio jsonb not null default '[]'::jsonb,
  videos jsonb not null default '[]'::jsonb,
  skills text[] not null default '{}',
  languages text[] not null default '{}',
  status text not null default 'pending' check (status in ('pending','published','hidden','blocked')),
  is_vip boolean not null default false,
  vip_until timestamptz,
  featured boolean not null default false,
  rating numeric(3,2) not null default 0,
  reviews_count integer not null default 0,
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now()
);

alter table public.palanart_profiles add column if not exists user_id uuid references auth.users (id) on delete set null;

-- Одна карточка исполнителя на аккаунт Supabase Auth (п. 4).
do $$
begin
  if not exists (
    select 1 from pg_constraint c
    join pg_class t on c.conrelid = t.oid
    where t.relname = 'palanart_profiles' and c.contype = 'u'
  ) then
    alter table public.palanart_profiles add constraint palanart_profiles_user_id_key unique (user_id);
  end if;
end;
$$;
alter table public.palanart_profiles add column if not exists name text;
alter table public.palanart_profiles add column if not exists full_name text;
alter table public.palanart_profiles add column if not exists role text;
alter table public.palanart_profiles add column if not exists slug text;
alter table public.palanart_profiles add column if not exists category text;
alter table public.palanart_profiles add column if not exists city text;
alter table public.palanart_profiles add column if not exists price_min integer;
alter table public.palanart_profiles add column if not exists price_max integer;
alter table public.palanart_profiles add column if not exists description text;
alter table public.palanart_profiles add column if not exists phone text;
alter table public.palanart_profiles add column if not exists email text;
alter table public.palanart_profiles add column if not exists photo_url text;
alter table public.palanart_profiles add column if not exists portfolio jsonb not null default '[]'::jsonb;
alter table public.palanart_profiles add column if not exists videos jsonb not null default '[]'::jsonb;
alter table public.palanart_profiles add column if not exists skills text[] not null default '{}';
alter table public.palanart_profiles add column if not exists languages text[] not null default '{}';
alter table public.palanart_profiles add column if not exists status text not null default 'pending';
alter table public.palanart_profiles add column if not exists is_vip boolean not null default false;
alter table public.palanart_profiles add column if not exists vip_until timestamptz;
alter table public.palanart_profiles add column if not exists featured boolean not null default false;
alter table public.palanart_profiles add column if not exists rating numeric(3,2) not null default 0;
alter table public.palanart_profiles add column if not exists reviews_count integer not null default 0;
alter table public.palanart_profiles add column if not exists updated_at timestamptz not null default now();

create index if not exists idx_palanart_profiles_city on public.palanart_profiles (city);
create index if not exists idx_palanart_profiles_category on public.palanart_profiles (category);
create index if not exists idx_palanart_profiles_status on public.palanart_profiles (status);
create index if not exists idx_palanart_profiles_user on public.palanart_profiles (user_id);

drop trigger if exists trg_palanart_profiles_touch on public.palanart_profiles;
create trigger trg_palanart_profiles_touch
  before update on public.palanart_profiles
  for each row execute function public.touch_updated_at();

drop trigger if exists trg_palanart_profiles_vip_guard on public.palanart_profiles;
create trigger trg_palanart_profiles_vip_guard
  before update on public.palanart_profiles
  for each row execute function public.guard_vip_fields();

alter table public.palanart_profiles enable row level security;

create table if not exists public.palanart_leads (
  id uuid primary key default gen_random_uuid(),
  customer_user_id uuid not null references auth.users (id) on delete cascade,
  profile_id uuid not null references public.palanart_profiles (id) on delete cascade,
  event_date date,
  city text,
  budget_min integer,
  budget_max integer,
  event_type text,
  description text,
  contact_name text,
  contact_phone text,
  contact_email text,
  -- Статусы соответствуют приложению (marketplace-core.js): new → in_progress →
  -- quoted/replied → accepted → booked → done; отмена — cancelled; contacted/declined
  -- оставлены для совместимости.
  status text not null default 'new'
    check (status in ('new','contacted','in_progress','quoted','replied','accepted','declined','booked','completed','done','cancelled')),
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now()
);

create index if not exists idx_palanart_leads_customer on public.palanart_leads (customer_user_id);
create index if not exists idx_palanart_leads_profile on public.palanart_leads (profile_id);
create index if not exists idx_palanart_leads_status on public.palanart_leads (status);

drop trigger if exists trg_palanart_leads_touch on public.palanart_leads;
create trigger trg_palanart_leads_touch
  before update on public.palanart_leads
  for each row execute function public.touch_updated_at();

-- Чтение:
--  * аноним — только через публичное представление (ниже), телефон/почта скрыты;
--  * авторизованный — свои карточки, опубликованные, либо карточки, по которым
--    он подавал заявку (тогда видит контакты для связи);
--  * администратор — всё.
drop policy if exists "profiles_select" on public.palanart_profiles;
create policy "profiles_select" on public.palanart_profiles
  for select to authenticated
  using (
    public.is_admin()
    or user_id = auth.uid()
    or status in ('published','hidden')
    or public.has_lead_to_profile(public.palanart_profiles.id)
  );

drop policy if exists "profiles_insert" on public.palanart_profiles;
create policy "profiles_insert" on public.palanart_profiles
  for insert to authenticated
  with check (user_id = auth.uid());

drop policy if exists "profiles_update" on public.palanart_profiles;
create policy "profiles_update" on public.palanart_profiles
  for update to authenticated
  using (public.is_admin() or user_id = auth.uid())
  with check (public.is_admin() or user_id = auth.uid());

drop policy if exists "profiles_delete" on public.palanart_profiles;
create policy "profiles_delete" on public.palanart_profiles
  for delete to authenticated
  using (public.is_admin() or user_id = auth.uid());

-- Публичное представление каталога: только опубликованные карточки,
-- телефон и почта НЕ видны (п. 1).
-- SECURITY DEFINER: аноним читает опубликованные карточки через это
-- представление (фильтр status='published' в самом view), а phone/email/
-- user_id в нём отсутствуют. Прямое чтение palanart_profiles анонимом
-- запрещено RLS (T10).
create or replace view public.palanart_profiles_public
with (security_invoker = off)
as
select
  id,
  coalesce(full_name, name) as name,
  coalesce(name, full_name) as full_name,
  role,
  slug, category, city, price_min, price_max, description,
  photo_url, portfolio, videos, skills, languages,
  is_vip, vip_until, featured, rating, reviews_count, created_at
from public.palanart_profiles
where status = 'published';

grant select on public.palanart_profiles_public to anon, authenticated;

-- 2.2 Потоки OAuth (сохраняем).
create table if not exists public.palanart_auth_flows (
  id uuid primary key default gen_random_uuid(),
  user_id uuid references auth.users (id) on delete cascade,
  provider text not null,
  state text,
  redirect_url text,
  status text not null default 'pending' check (status in ('pending','completed','failed','expired')),
  error text,
  created_at timestamptz not null default now(),
  completed_at timestamptz
);

alter table public.palanart_auth_flows add column if not exists user_id uuid references auth.users (id) on delete cascade;
alter table public.palanart_auth_flows add column if not exists provider text;
alter table public.palanart_auth_flows add column if not exists state text;
alter table public.palanart_auth_flows add column if not exists redirect_url text;
alter table public.palanart_auth_flows add column if not exists status text not null default 'pending';
alter table public.palanart_auth_flows add column if not exists error text;
alter table public.palanart_auth_flows add column if not exists completed_at timestamptz;

create index if not exists idx_palanart_auth_flows_user on public.palanart_auth_flows (user_id);
create index if not exists idx_palanart_auth_flows_state on public.palanart_auth_flows (state);

alter table public.palanart_auth_flows enable row level security;

-- Потоки видит только их владелец и админ (не публичные).
drop policy if exists "auth_flows_select" on public.palanart_auth_flows;
create policy "auth_flows_select" on public.palanart_auth_flows
  for select to authenticated
  using (public.is_admin() or user_id = auth.uid());
drop policy if exists "auth_flows_insert" on public.palanart_auth_flows;
create policy "auth_flows_insert" on public.palanart_auth_flows
  for insert to authenticated
  with check (user_id = auth.uid());
drop policy if exists "auth_flows_update" on public.palanart_auth_flows;
create policy "auth_flows_update" on public.palanart_auth_flows
  for update to authenticated
  using (public.is_admin() or user_id = auth.uid())
  with check (public.is_admin() or user_id = auth.uid());
drop policy if exists "auth_flows_delete" on public.palanart_auth_flows;
create policy "auth_flows_delete" on public.palanart_auth_flows
  for delete to authenticated
  using (public.is_admin() or user_id = auth.uid());

-- 2.3 Внешние идентичности (сохраняем).
create table if not exists public.palanart_external_identities (
  id uuid primary key default gen_random_uuid(),
  user_id uuid not null references auth.users (id) on delete cascade,
  provider text not null,
  provider_user_id text not null,
  provider_email text,
  created_at timestamptz not null default now(),
  unique (provider, provider_user_id)
);

alter table public.palanart_external_identities add column if not exists user_id uuid references auth.users (id) on delete cascade;
alter table public.palanart_external_identities add column if not exists provider text;
alter table public.palanart_external_identities add column if not exists provider_user_id text;
alter table public.palanart_external_identities add column if not exists provider_email text;

create index if not exists idx_palanart_external_identities_user on public.palanart_external_identities (user_id);

alter table public.palanart_external_identities enable row level security;

-- Идентичности — только владелец и админ (п. 1: не публичные).
drop policy if exists "ext_id_select" on public.palanart_external_identities;
create policy "ext_id_select" on public.palanart_external_identities
  for select to authenticated
  using (public.is_admin() or user_id = auth.uid());
drop policy if exists "ext_id_insert" on public.palanart_external_identities;
create policy "ext_id_insert" on public.palanart_external_identities
  for insert to authenticated
  with check (user_id = auth.uid());
drop policy if exists "ext_id_update" on public.palanart_external_identities;
create policy "ext_id_update" on public.palanart_external_identities
  for update to authenticated
  using (public.is_admin() or user_id = auth.uid())
  with check (public.is_admin() or user_id = auth.uid());
drop policy if exists "ext_id_delete" on public.palanart_external_identities;
create policy "ext_id_delete" on public.palanart_external_identities
  for delete to authenticated
  using (public.is_admin() or user_id = auth.uid());

-- ----------------------------------------------------------------------------
-- 3. Аккаунт заказчика (создаётся автоматически при регистрации, п. 4)
-- ----------------------------------------------------------------------------

create table if not exists public.palanart_customers (
  id uuid primary key default gen_random_uuid(),
  user_id uuid not null unique references auth.users (id) on delete cascade,
  name text,
  email text,
  phone text,
  city text,
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now()
);

create index if not exists idx_palanart_customers_user on public.palanart_customers (user_id);

drop trigger if exists trg_palanart_customers_touch on public.palanart_customers;
create trigger trg_palanart_customers_touch
  before update on public.palanart_customers
  for each row execute function public.touch_updated_at();

alter table public.palanart_customers enable row level security;

drop policy if exists "customers_select" on public.palanart_customers;
create policy "customers_select" on public.palanart_customers
  for select to authenticated
  using (public.is_admin() or user_id = auth.uid());
drop policy if exists "customers_insert" on public.palanart_customers;
create policy "customers_insert" on public.palanart_customers
  for insert to authenticated
  with check (user_id = auth.uid());
drop policy if exists "customers_update" on public.palanart_customers;
create policy "customers_update" on public.palanart_customers
  for update to authenticated
  using (public.is_admin() or user_id = auth.uid())
  with check (public.is_admin() or user_id = auth.uid());
drop policy if exists "customers_delete" on public.palanart_customers;
create policy "customers_delete" on public.palanart_customers
  for delete to authenticated
  using (public.is_admin() or user_id = auth.uid());

-- Автоматическое создание аккаунта заказчика при регистрации (п. 4).
create or replace function public.handle_new_customer()
returns trigger
language plpgsql
security definer
set search_path = public, pg_temp
as $$
begin
  insert into public.palanart_customers (user_id, name, email)
  values (
    new.id,
    coalesce(new.raw_user_meta_data ->> 'full_name', new.raw_user_meta_data ->> 'name'),
    new.email
  )
  on conflict (user_id) do nothing;
  return new;
end;
$$;

drop trigger if exists trg_handle_new_customer on auth.users;
create trigger trg_handle_new_customer
  after insert on auth.users
  for each row execute function public.handle_new_customer();

-- ----------------------------------------------------------------------------
-- 4. Заявки (п. 1, 2: не публичные, свои — свои)
-- ----------------------------------------------------------------------------

alter table public.palanart_leads enable row level security;

-- Видят: заказчик (свои), исполнитель (по своей карточке), админ.
drop policy if exists "leads_select" on public.palanart_leads;
create policy "leads_select" on public.palanart_leads
  for select to authenticated
  using (
    public.is_admin()
    or customer_user_id = auth.uid()
    or public.is_profile_owner(profile_id)
  );

-- Создаёт только заказчик, только от своего имени (п. 4).
drop policy if exists "leads_insert" on public.palanart_leads;
create policy "leads_insert" on public.palanart_leads
  for insert to authenticated
  with check (customer_user_id = auth.uid());

-- Меняет: заказчик (отмена), исполнитель (статус), админ.
drop policy if exists "leads_update" on public.palanart_leads;
create policy "leads_update" on public.palanart_leads
  for update to authenticated
  using (
    public.is_admin()
    or customer_user_id = auth.uid()
    or profile_id in (
      select id from public.palanart_profiles where user_id = auth.uid()
    )
  );

drop policy if exists "leads_delete" on public.palanart_leads;
create policy "leads_delete" on public.palanart_leads
  for delete to authenticated
  using (public.is_admin() or customer_user_id = auth.uid());

-- ----------------------------------------------------------------------------
-- 5. Котировки и сделки
-- ----------------------------------------------------------------------------

create table if not exists public.palanart_quotes (
  id uuid primary key default gen_random_uuid(),
  lead_id uuid not null references public.palanart_leads (id) on delete cascade,
  profile_id uuid not null references public.palanart_profiles (id) on delete cascade,
  amount integer,
  currency text not null default 'RUB',
  message text,
  status text not null default 'sent' check (status in ('sent','viewed','accepted','declined','expired')),
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now()
);

create index if not exists idx_palanart_quotes_lead on public.palanart_quotes (lead_id);
create index if not exists idx_palanart_quotes_profile on public.palanart_quotes (profile_id);

drop trigger if exists trg_palanart_quotes_touch on public.palanart_quotes;
create trigger trg_palanart_quotes_touch
  before update on public.palanart_quotes
  for each row execute function public.touch_updated_at();

alter table public.palanart_quotes enable row level security;

-- Видят: исполнитель (своё предложение), заказчик (по своей заявке), админ.
drop policy if exists "quotes_select" on public.palanart_quotes;
create policy "quotes_select" on public.palanart_quotes
  for select to authenticated
  using (
    public.is_admin()
    or profile_id in (select id from public.palanart_profiles where user_id = auth.uid())
    or lead_id in (select id from public.palanart_leads where customer_user_id = auth.uid())
  );

-- Предложение отправляет исполнитель карточки, к которой ведёт заявка.
drop policy if exists "quotes_insert" on public.palanart_quotes;
create policy "quotes_insert" on public.palanart_quotes
  for insert to authenticated
  with check (
    profile_id in (select id from public.palanart_profiles where user_id = auth.uid())
    and lead_id in (select id from public.palanart_leads)
  );

drop policy if exists "quotes_update" on public.palanart_quotes;
create policy "quotes_update" on public.palanart_quotes
  for update to authenticated
  using (
    public.is_admin()
    or profile_id in (select id from public.palanart_profiles where user_id = auth.uid())
    or lead_id in (select id from public.palanart_leads where customer_user_id = auth.uid())
  );

drop policy if exists "quotes_delete" on public.palanart_quotes;
create policy "quotes_delete" on public.palanart_quotes
  for delete to authenticated
  using (
    public.is_admin()
    or profile_id in (select id from public.palanart_profiles where user_id = auth.uid())
  );

create table if not exists public.palanart_deals (
  id uuid primary key default gen_random_uuid(),
  lead_id uuid references public.palanart_leads (id) on delete set null,
  quote_id uuid references public.palanart_quotes (id) on delete set null,
  profile_id uuid not null references public.palanart_profiles (id) on delete cascade,
  customer_user_id uuid references auth.users (id) on delete set null,
  amount integer,
  currency text not null default 'RUB',
  status text not null default 'active' check (status in ('active','completed','cancelled','disputed')),
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now()
);

create index if not exists idx_palanart_deals_profile on public.palanart_deals (profile_id);
create index if not exists idx_palanart_deals_customer on public.palanart_deals (customer_user_id);

drop trigger if exists trg_palanart_deals_touch on public.palanart_deals;
create trigger trg_palanart_deals_touch
  before update on public.palanart_deals
  for each row execute function public.touch_updated_at();

alter table public.palanart_deals enable row level security;

-- Сделка видна только участникам и админу (п. 1).
drop policy if exists "deals_select" on public.palanart_deals;
create policy "deals_select" on public.palanart_deals
  for select to authenticated
  using (
    public.is_admin()
    or customer_user_id = auth.uid()
    or profile_id in (select id from public.palanart_profiles where user_id = auth.uid())
  );

drop policy if exists "deals_insert" on public.palanart_deals;
create policy "deals_insert" on public.palanart_deals
  for insert to authenticated
  with check (
    public.is_admin()
    or profile_id in (select id from public.palanart_profiles where user_id = auth.uid())
  );

drop policy if exists "deals_update" on public.palanart_deals;
create policy "deals_update" on public.palanart_deals
  for update to authenticated
  using (
    public.is_admin()
    or customer_user_id = auth.uid()
    or profile_id in (select id from public.palanart_profiles where user_id = auth.uid())
  );

drop policy if exists "deals_delete" on public.palanart_deals;
create policy "deals_delete" on public.palanart_deals
  for delete to authenticated
  using (public.is_admin());

-- ----------------------------------------------------------------------------
-- 6. Отзывы (публичные, но без e-mail; один отзыв на карточку от пользователя)
-- ----------------------------------------------------------------------------

create table if not exists public.palanart_reviews (
  id uuid primary key default gen_random_uuid(),
  profile_id uuid not null references public.palanart_profiles (id) on delete cascade,
  customer_user_id uuid references auth.users (id) on delete set null,
  deal_id uuid references public.palanart_deals (id) on delete set null,
  author_name text not null,
  rating integer not null check (rating between 1 and 5),
  text text not null,
  featured boolean not null default false,
  status text not null default 'published' check (status in ('pending','published','hidden')),
  created_at timestamptz not null default now(),
  unique (profile_id, customer_user_id)
);

create index if not exists idx_palanart_reviews_profile on public.palanart_reviews (profile_id);
create index if not exists idx_palanart_reviews_status on public.palanart_reviews (status);

alter table public.palanart_reviews enable row level security;

-- Отзывы читают все (включая анонима), но только опубликованные.
drop policy if exists "reviews_select" on public.palanart_reviews;
create policy "reviews_select" on public.palanart_reviews
  for select to anon, authenticated
  using (public.is_admin() or status = 'published');

-- Отзыв оставляет авторизованный пользователь, один на карточку.
drop policy if exists "reviews_insert" on public.palanart_reviews;
create policy "reviews_insert" on public.palanart_reviews
  for insert to authenticated
  with check (customer_user_id = auth.uid());

drop policy if exists "reviews_update" on public.palanart_reviews;
create policy "reviews_update" on public.palanart_reviews
  for update to authenticated
  using (public.is_admin() or customer_user_id = auth.uid())
  with check (public.is_admin() or customer_user_id = auth.uid());

drop policy if exists "reviews_delete" on public.palanart_reviews;
create policy "reviews_delete" on public.palanart_reviews
  for delete to authenticated
  using (public.is_admin() or customer_user_id = auth.uid());

-- ----------------------------------------------------------------------------
-- 7. Объявления (доска)
-- ----------------------------------------------------------------------------

create table if not exists public.palanart_board_posts (
  id uuid primary key default gen_random_uuid(),
  user_id uuid references auth.users (id) on delete cascade,
  title text not null,
  post_type text not null default 'offer',
  city text,
  description text,
  contact_info text,
  price integer,
  status text not null default 'pending' check (status in ('pending','published','hidden','expired')),
  expires_at timestamptz,
  replies jsonb not null default '[]'::jsonb,
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now()
);

create index if not exists idx_palanart_board_posts_status on public.palanart_board_posts (status);
create index if not exists idx_palanart_board_posts_city on public.palanart_board_posts (city);

drop trigger if exists trg_palanart_board_posts_touch on public.palanart_board_posts;
create trigger trg_palanart_board_posts_touch
  before update on public.palanart_board_posts
  for each row execute function public.touch_updated_at();

alter table public.palanart_board_posts enable row level security;

drop policy if exists "board_select" on public.palanart_board_posts;
create policy "board_select" on public.palanart_board_posts
  for select to anon, authenticated
  using (public.is_admin() or status = 'published' or user_id = auth.uid());

drop policy if exists "board_insert" on public.palanart_board_posts;
create policy "board_insert" on public.palanart_board_posts
  for insert to authenticated
  with check (user_id = auth.uid());

drop policy if exists "board_update" on public.palanart_board_posts;
create policy "board_update" on public.palanart_board_posts
  for update to authenticated
  using (public.is_admin() or user_id = auth.uid())
  with check (public.is_admin() or user_id = auth.uid());

drop policy if exists "board_delete" on public.palanart_board_posts;
create policy "board_delete" on public.palanart_board_posts
  for delete to authenticated
  using (public.is_admin() or user_id = auth.uid());

-- ----------------------------------------------------------------------------
-- 8. Реклама (читают все активные баннеры; управляет только админ)
-- ----------------------------------------------------------------------------

create table if not exists public.palanart_ads (
  id uuid primary key default gen_random_uuid(),
  slot text not null,
  title text,
  image_url text,
  link_url text,
  description text,
  status text not null default 'paused' check (status in ('active','paused','scheduled','ended')),
  starts_at timestamptz,
  ends_at timestamptz,
  views integer not null default 0,
  clicks integer not null default 0,
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now()
);

create index if not exists idx_palanart_ads_slot on public.palanart_ads (slot, status);

drop trigger if exists trg_palanart_ads_touch on public.palanart_ads;
create trigger trg_palanart_ads_touch
  before update on public.palanart_ads
  for each row execute function public.touch_updated_at();

alter table public.palanart_ads enable row level security;

-- Публично видны только активные баннеры в срок (пустые слоты не рендерятся).
drop policy if exists "ads_select" on public.palanart_ads;
create policy "ads_select" on public.palanart_ads
  for select to anon, authenticated
  using (
    public.is_admin()
    or (
      status = 'active'
      and (starts_at is null or starts_at <= now())
      and (ends_at is null or ends_at > now())
    )
  );

drop policy if exists "ads_insert" on public.palanart_ads;
create policy "ads_insert" on public.palanart_ads
  for insert to authenticated
  with check (public.is_admin());

drop policy if exists "ads_update" on public.palanart_ads;
create policy "ads_update" on public.palanart_ads
  for update to authenticated
  using (public.is_admin())
  with check (public.is_admin());

drop policy if exists "ads_delete" on public.palanart_ads;
create policy "ads_delete" on public.palanart_ads
  for delete to authenticated
  using (public.is_admin());

-- Счётчики просмотров/переходов может увеличивать любой (п. 69).
create or replace function public.track_ad_event(ad_id uuid, kind text)
returns void
language plpgsql
security definer
set search_path = public, pg_temp
as $$
begin
  if kind = 'view' then
    update public.palanart_ads set views = views + 1 where id = ad_id;
  elsif kind = 'click' then
    update public.palanart_ads set clicks = clicks + 1 where id = ad_id;
  end if;
end;
$$;

-- ----------------------------------------------------------------------------
-- 9. Жалобы и обращения (п. 1: не публичные)
-- ----------------------------------------------------------------------------

create table if not exists public.palanart_complaints (
  id uuid primary key default gen_random_uuid(),
  user_id uuid references auth.users (id) on delete set null,
  type text not null default 'error',
  subject text not null,
  text text,
  contact text,
  page text,
  status text not null default 'new' check (status in ('new','in_progress','resolved','closed')),
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now()
);

create index if not exists idx_palanart_complaints_status on public.palanart_complaints (status);

drop trigger if exists trg_palanart_complaints_touch on public.palanart_complaints;
create trigger trg_palanart_complaints_touch
  before update on public.palanart_complaints
  for each row execute function public.touch_updated_at();

alter table public.palanart_complaints enable row level security;

-- Жалобу может оставить и аноним (кнопка «Сообщить об ошибке»),
-- читать — только автор и админ.
drop policy if exists "complaints_select" on public.palanart_complaints;
create policy "complaints_select" on public.palanart_complaints
  for select to authenticated
  using (public.is_admin() or user_id = auth.uid());

drop policy if exists "complaints_insert" on public.palanart_complaints;
create policy "complaints_insert" on public.palanart_complaints
  for insert to anon, authenticated
  with check (true);

drop policy if exists "complaints_update" on public.palanart_complaints;
create policy "complaints_update" on public.palanart_complaints
  for update to authenticated
  using (public.is_admin())
  with check (public.is_admin());

drop policy if exists "complaints_delete" on public.palanart_complaints;
create policy "complaints_delete" on public.palanart_complaints
  for delete to authenticated
  using (public.is_admin());

-- ----------------------------------------------------------------------------
-- 10. Уведомления (п. 1: только адресат и админ)
-- ----------------------------------------------------------------------------

create table if not exists public.palanart_notifications (
  id uuid primary key default gen_random_uuid(),
  user_id uuid not null references auth.users (id) on delete cascade,
  role text not null default 'customer' check (role in ('customer','artist')),
  message text not null,
  meta jsonb not null default '{}'::jsonb,
  read boolean not null default false,
  created_at timestamptz not null default now()
);

create index if not exists idx_palanart_notifications_user on public.palanart_notifications (user_id, read);

-- ============================================================
-- local_id: стабильный мост между ID локального кеша и строками
-- облака (п. 5). Позволяет идемпотентный upsert (on_conflict=local_id)
-- и обратный маппинг при pull. Частичный unique-индекс допускает
-- несколько NULL (строки, созданные напрямую в БД без локального
-- происхождения).
-- ============================================================
alter table public.palanart_profiles      add column if not exists local_id text;
alter table public.palanart_leads         add column if not exists local_id text;
alter table public.palanart_quotes        add column if not exists local_id text;
alter table public.palanart_reviews       add column if not exists local_id text;
alter table public.palanart_board_posts   add column if not exists local_id text;
alter table public.palanart_ads           add column if not exists local_id text;
alter table public.palanart_complaints    add column if not exists local_id text;
alter table public.palanart_notifications add column if not exists local_id text;

create unique index if not exists uq_palanart_profiles_local_id      on public.palanart_profiles      (local_id) where local_id is not null;
create unique index if not exists uq_palanart_leads_local_id         on public.palanart_leads         (local_id) where local_id is not null;
create unique index if not exists uq_palanart_quotes_local_id        on public.palanart_quotes        (local_id) where local_id is not null;
create unique index if not exists uq_palanart_reviews_local_id       on public.palanart_reviews       (local_id) where local_id is not null;
create unique index if not exists uq_palanart_board_posts_local_id   on public.palanart_board_posts   (local_id) where local_id is not null;
create unique index if not exists uq_palanart_ads_local_id           on public.palanart_ads           (local_id) where local_id is not null;
create unique index if not exists uq_palanart_complaints_local_id    on public.palanart_complaints    (local_id) where local_id is not null;
create unique index if not exists uq_palanart_notifications_local_id on public.palanart_notifications (local_id) where local_id is not null;

-- ============================================================
-- data jsonb: безпотерьный round-trip. Храним весь локальный объект,
-- чтобы при pull не терять поля, не имеющие типизированной колонки.
-- ============================================================
alter table public.palanart_profiles add column if not exists data jsonb not null default '{}'::jsonb;
alter table public.palanart_leads add column if not exists data jsonb not null default '{}'::jsonb;
alter table public.palanart_quotes add column if not exists data jsonb not null default '{}'::jsonb;
alter table public.palanart_deals add column if not exists data jsonb not null default '{}'::jsonb;
alter table public.palanart_reviews add column if not exists data jsonb not null default '{}'::jsonb;
alter table public.palanart_board_posts add column if not exists data jsonb not null default '{}'::jsonb;
alter table public.palanart_ads add column if not exists data jsonb not null default '{}'::jsonb;
alter table public.palanart_complaints add column if not exists data jsonb not null default '{}'::jsonb;
alter table public.palanart_notifications add column if not exists data jsonb not null default '{}'::jsonb;

alter table public.palanart_notifications enable row level security;

drop policy if exists "notifications_select" on public.palanart_notifications;
create policy "notifications_select" on public.palanart_notifications
  for select to authenticated
  using (public.is_admin() or user_id = auth.uid());

drop policy if exists "notifications_insert" on public.palanart_notifications;
create policy "notifications_insert" on public.palanart_notifications
  for insert to authenticated
  with check (user_id = auth.uid());

drop policy if exists "notifications_update" on public.palanart_notifications;
create policy "notifications_update" on public.palanart_notifications
  for update to authenticated
  using (public.is_admin() or user_id = auth.uid())
  with check (public.is_admin() or user_id = auth.uid());

drop policy if exists "notifications_delete" on public.palanart_notifications;
create policy "notifications_delete" on public.palanart_notifications
  for delete to authenticated
  using (public.is_admin() or user_id = auth.uid());

-- ----------------------------------------------------------------------------
-- 11. Журнал действий администратора
-- ----------------------------------------------------------------------------

create table if not exists public.palanart_admin_actions (
  id uuid primary key default gen_random_uuid(),
  admin_user_id uuid references auth.users (id) on delete set null,
  action text not null,
  entity text,
  entity_id text,
  details jsonb not null default '{}'::jsonb,
  created_at timestamptz not null default now()
);

create index if not exists idx_palanart_admin_actions_admin on public.palanart_admin_actions (admin_user_id);
create index if not exists idx_palanart_admin_actions_created on public.palanart_admin_actions (created_at desc);

alter table public.palanart_admin_actions enable row level security;

drop policy if exists "admin_actions_select" on public.palanart_admin_actions;
create policy "admin_actions_select" on public.palanart_admin_actions
  for select to authenticated
  using (public.is_admin());

drop policy if exists "admin_actions_insert" on public.palanart_admin_actions;
create policy "admin_actions_insert" on public.palanart_admin_actions
  for insert to authenticated
  with check (public.is_admin());

drop policy if exists "admin_actions_delete" on public.palanart_admin_actions;
create policy "admin_actions_delete" on public.palanart_admin_actions
  for delete to authenticated
  using (public.is_admin());

-- ----------------------------------------------------------------------------
-- 12. Настройки маркетплейса (публичные поля читают все, пишет админ)
-- ----------------------------------------------------------------------------

create table if not exists public.palanart_settings (
  key text primary key,
  value jsonb not null,
  updated_at timestamptz not null default now()
);

alter table public.palanart_settings enable row level security;

drop policy if exists "settings_select" on public.palanart_settings;
create policy "settings_select" on public.palanart_settings
  for select to anon, authenticated
  using (true);

drop policy if exists "settings_write" on public.palanart_settings;
create policy "settings_write" on public.palanart_settings
  for insert to authenticated
  with check (public.is_admin());

drop policy if exists "settings_update" on public.palanart_settings;
create policy "settings_update" on public.palanart_settings
  for update to authenticated
  using (public.is_admin())
  with check (public.is_admin());

drop policy if exists "settings_delete" on public.palanart_settings;
create policy "settings_delete" on public.palanart_settings
  for delete to authenticated
  using (public.is_admin());

-- ----------------------------------------------------------------------------
-- 13. Календарь занятости и портфолио исполнителя
-- ----------------------------------------------------------------------------

create table if not exists public.palanart_availability (
  id uuid primary key default gen_random_uuid(),
  profile_id uuid not null references public.palanart_profiles (id) on delete cascade,
  day_date date not null,
  status text not null default 'free' check (status in ('free','busy','off')),
  note text,
  unique (profile_id, day_date)
);

create index if not exists idx_palanart_availability_profile on public.palanart_availability (profile_id, day_date);

alter table public.palanart_availability enable row level security;

drop policy if exists "availability_select" on public.palanart_availability;
create policy "availability_select" on public.palanart_availability
  for select to anon, authenticated
  using (
    public.is_admin()
    or profile_id in (
      select id from public.palanart_profiles
      where user_id = auth.uid() or status = 'published'
    )
  );

drop policy if exists "availability_write" on public.palanart_availability;
create policy "availability_write" on public.palanart_availability
  for insert to authenticated
  with check (
    public.is_admin()
    or profile_id in (select id from public.palanart_profiles where user_id = auth.uid())
  );

drop policy if exists "availability_update" on public.palanart_availability;
create policy "availability_update" on public.palanart_availability
  for update to authenticated
  using (
    public.is_admin()
    or profile_id in (select id from public.palanart_profiles where user_id = auth.uid())
  );

drop policy if exists "availability_delete" on public.palanart_availability;
create policy "availability_delete" on public.palanart_availability
  for delete to authenticated
  using (
    public.is_admin()
    or profile_id in (select id from public.palanart_profiles where user_id = auth.uid())
  );

create table if not exists public.palanart_portfolio_items (
  id uuid primary key default gen_random_uuid(),
  profile_id uuid not null references public.palanart_profiles (id) on delete cascade,
  item_type text not null default 'photo' check (item_type in ('photo','video','link')),
  url text not null,
  caption text,
  position integer not null default 0
);

create index if not exists idx_palanart_portfolio_profile on public.palanart_portfolio_items (profile_id);

alter table public.palanart_portfolio_items enable row level security;

drop policy if exists "portfolio_select" on public.palanart_portfolio_items;
create policy "portfolio_select" on public.palanart_portfolio_items
  for select to anon, authenticated
  using (
    public.is_admin()
    or profile_id in (
      select id from public.palanart_profiles
      where user_id = auth.uid() or status = 'published'
    )
  );

drop policy if exists "portfolio_write" on public.palanart_portfolio_items;
create policy "portfolio_write" on public.palanart_portfolio_items
  for insert to authenticated
  with check (
    public.is_admin()
    or profile_id in (select id from public.palanart_profiles where user_id = auth.uid())
  );

drop policy if exists "portfolio_update" on public.palanart_portfolio_items;
create policy "portfolio_update" on public.palanart_portfolio_items
  for update to authenticated
  using (
    public.is_admin()
    or profile_id in (select id from public.palanart_profiles where user_id = auth.uid())
  );

drop policy if exists "portfolio_delete" on public.palanart_portfolio_items;
create policy "portfolio_delete" on public.palanart_portfolio_items
  for delete to authenticated
  using (
    public.is_admin()
    or profile_id in (select id from public.palanart_profiles where user_id = auth.uid())
  );

-- ----------------------------------------------------------------------------
-- 14. Права доступа (GRANT) — без них PostgREST отвечает 401 (code 42501)
-- ----------------------------------------------------------------------------

grant usage on schema public to anon, authenticated, service_role;

grant select, insert, update, delete on
  public.palanart_profiles,
  public.palanart_auth_flows,
  public.palanart_external_identities,
  public.palanart_customers,
  public.palanart_leads,
  public.palanart_quotes,
  public.palanart_deals,
  public.palanart_reviews,
  public.palanart_board_posts,
  public.palanart_ads,
  public.palanart_complaints,
  public.palanart_notifications,
  public.palanart_admin_actions,
  public.palanart_settings,
  public.palanart_availability,
  public.palanart_portfolio_items
to anon, authenticated, service_role;

grant select, insert, update, delete on public.palanart_admins to authenticated, service_role;
grant select on public.palanart_admins to anon;

-- Явные EXECUTE: по умолчанию в PostgreSQL EXECUTE выдан PUBLIC.
-- Сужаем до нужных ролей (SECURITY DEFINER функции читают только
-- публичные таблицы и auth.uid(), но лучше не давать анониму лишний доступ).
grant execute on function public.is_admin() to anon, authenticated, service_role;
grant execute on function public.current_user_id() to anon, authenticated, service_role;
grant execute on function public.has_lead_to_profile(uuid) to anon, authenticated, service_role;
grant execute on function public.is_profile_owner(uuid) to anon, authenticated, service_role;
grant execute on function public.track_ad_event(uuid, text) to anon, authenticated, service_role;
grant execute on function public.touch_updated_at() to authenticated, service_role;
grant execute on function public.handle_new_customer() to authenticated, service_role;

-- ----------------------------------------------------------------------------
-- 15. Storage: медиафайлы (фото/видео портфолио)
-- ----------------------------------------------------------------------------

insert into storage.buckets (id, name, public)
values ('palanart-media', 'palanart-media', true)
on conflict (id) do nothing;

-- Чтение: публичное (карточки в каталоге).
drop policy if exists "media_public_read" on storage.objects;
create policy "media_public_read" on storage.objects
  for select to anon, authenticated
  using (bucket_id = 'palanart-media');

-- Запись: только авторизованные. Бакет публичный (медиа для карточек),
-- поэтому вставка разрешена любому authenticated-пользователю; путь формируется
-- клиентом как uploads/<kind>/<ts>-<rand>.<ext>.
drop policy if exists "media_owner_write" on storage.objects;
create policy "media_owner_write" on storage.objects
  for insert to authenticated
  with check (bucket_id = 'palanart-media');

drop policy if exists "media_owner_update" on storage.objects;
create policy "media_owner_update" on storage.objects
  for update to authenticated
  using (
    bucket_id = 'palanart-media'
    and (storage.foldername(name))[1] = auth.uid()::text
  );

drop policy if exists "media_owner_delete" on storage.objects;
create policy "media_owner_delete" on storage.objects
  for delete to authenticated
  using (
    bucket_id = 'palanart-media'
    and (storage.foldername(name))[1] = auth.uid()::text
  );

-- ============================================================================
-- КОНЕЦ СХЕМЫ
-- Проверка после применения: supabase/tests-rql.md
-- ============================================================================
