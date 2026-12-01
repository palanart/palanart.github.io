-- ============================================================
-- PALANART — схема Supabase (выполнить в SQL Editor проекта
-- https://supabase.com/dashboard/project/oimwiyncaxffcijqtmzf/sql/new)
--
-- Назначение: облачное дублирование данных маркетплейса.
-- localStorage остаётся основным хранилищем сессии браузера;
-- после выполнения этой схемы фронтенд автоматически начнёт
-- синхронизировать данные в облако (MarketplaceStore.initCloudSync).
--
-- ИДЕМПОТЕНТНО: можно выполнять повторно (IF NOT EXISTS / OR REPLACE).
-- ============================================================

-- ---------- ТАБЛИЦЫ ----------

create table if not exists public.profiles (
  id text primary key,
  artist_id text,
  name text,
  category text,
  city text,
  price numeric,
  description text,
  status text default 'published',
  vip boolean default false,
  featured boolean default false,
  blocked boolean default false,
  media jsonb default '[]'::jsonb,
  socials jsonb default '[]'::jsonb,
  availability jsonb default '[]'::jsonb,
  created_at timestamptz default now(),
  updated_at timestamptz default now()
);

create table if not exists public.leads (
  id text primary key,
  user_id text,
  artist_id text,
  profile_id text,
  event_date text,
  city text,
  budget text,
  description text,
  contact_name text,
  contact_phone text,
  contact_email text,
  status text default 'new',
  created_at timestamptz default now(),
  updated_at timestamptz default now()
);

create table if not exists public.quotes (
  id text primary key,
  lead_id text,
  artist_id text,
  user_id text,
  amount numeric,
  message text,
  status text default 'sent',
  created_at timestamptz default now(),
  updated_at timestamptz default now()
);

create table if not exists public.deals (
  id text primary key,
  lead_id text,
  quote_id text,
  user_id text,
  artist_id text,
  amount numeric,
  status text default 'active',
  created_at timestamptz default now(),
  updated_at timestamptz default now()
);

create table if not exists public.reviews (
  id text primary key,
  profile_id text,
  user_id text,
  author text,
  rating int,
  text text,
  featured boolean default false,
  status text default 'published',
  created_at timestamptz default now(),
  updated_at timestamptz default now()
);

create table if not exists public.board_posts (
  id text primary key,
  author_type text,
  author_id text,
  title text,
  text text,
  city text,
  category text,
  status text default 'published',
  replies jsonb default '[]'::jsonb,
  created_at timestamptz default now(),
  updated_at timestamptz default now()
);

create table if not exists public.ads (
  id text primary key,
  title text,
  text text,
  slot text,
  city text,
  image_url text,
  link_url text,
  start_date date,
  end_date date,
  status text default 'active',
  views int default 0,
  clicks int default 0,
  created_by text,
  created_at timestamptz default now(),
  updated_at timestamptz default now()
);

create table if not exists public.complaints (
  id text primary key,
  type text,
  subject text,
  text text,
  contact text,
  page text,
  status text default 'new',
  reply text,
  created_at timestamptz default now(),
  updated_at timestamptz default now()
);

create table if not exists public.notifications (
  id text primary key,
  target_type text,
  target_id text,
  message text,
  meta jsonb default '{}'::jsonb,
  read boolean default false,
  created_at timestamptz default now(),
  updated_at timestamptz default now()
);

-- ---------- ИНДЕКСЫ ----------
create index if not exists idx_profiles_city on public.profiles (city);
create index if not exists idx_profiles_category on public.profiles (category);
create index if not exists idx_leads_artist on public.leads (artist_id);
create index if not exists idx_leads_user on public.leads (user_id);
create index if not exists idx_quotes_lead on public.quotes (lead_id);
create index if not exists idx_deals_user on public.deals (user_id);
create index if not exists idx_deals_artist on public.deals (artist_id);
create index if not exists idx_reviews_profile on public.reviews (profile_id);
create index if not exists idx_ads_slot on public.ads (slot, status);
create index if not exists idx_complaints_status on public.complaints (status);

-- ---------- ROW LEVEL SECURITY ----------
-- Политика: чтение доступно всем (публичный каталог), запись — только авторизованным.
-- Админские операции идут через фронтенд-панель владельца (проверка origin + аккаунт).

alter table public.profiles enable row level security;
alter table public.leads enable row level security;
alter table public.quotes enable row level security;
alter table public.deals enable row level security;
alter table public.reviews enable row level security;
alter table public.board_posts enable row level security;
alter table public.ads enable row level security;
alter table public.complaints enable row level security;
alter table public.notifications enable row level security;

drop policy if exists "profiles_read" on public.profiles;
create policy "profiles_read" on public.profiles for select using (true);
drop policy if exists "profiles_write" on public.profiles;
create policy "profiles_write" on public.profiles for insert to authenticated with check (true);
drop policy if exists "profiles_update" on public.profiles;
create policy "profiles_update" on public.profiles for update to authenticated using (true);

drop policy if exists "leads_read" on public.leads;
create policy "leads_read" on public.leads for select using (true);
drop policy if exists "leads_write" on public.leads;
create policy "leads_write" on public.leads for insert to authenticated with check (true);
drop policy if exists "leads_update" on public.leads;
create policy "leads_update" on public.leads for update to authenticated using (true);

drop policy if exists "quotes_read" on public.quotes;
create policy "quotes_read" on public.quotes for select using (true);
drop policy if exists "quotes_write" on public.quotes;
create policy "quotes_write" on public.quotes for insert to authenticated with check (true);
drop policy if exists "quotes_update" on public.quotes;
create policy "quotes_update" on public.quotes for update to authenticated using (true);

drop policy if exists "deals_read" on public.deals;
create policy "deals_read" on public.deals for select using (true);
drop policy if exists "deals_write" on public.deals;
create policy "deals_write" on public.deals for insert to authenticated with check (true);
drop policy if exists "deals_update" on public.deals;
create policy "deals_update" on public.deals for update to authenticated using (true);

drop policy if exists "reviews_read" on public.reviews;
create policy "reviews_read" on public.reviews for select using (true);
drop policy if exists "reviews_write" on public.reviews;
create policy "reviews_write" on public.reviews for insert to authenticated with check (true);
drop policy if exists "reviews_update" on public.reviews;
create policy "reviews_update" on public.reviews for update to authenticated using (true);

drop policy if exists "board_read" on public.board_posts;
create policy "board_read" on public.board_posts for select using (true);
drop policy if exists "board_write" on public.board_posts;
create policy "board_write" on public.board_posts for insert to authenticated with check (true);
drop policy if exists "board_update" on public.board_posts;
create policy "board_update" on public.board_posts for update to authenticated using (true);

drop policy if exists "ads_read" on public.ads;
create policy "ads_read" on public.ads for select using (true);
drop policy if exists "ads_write" on public.ads;
create policy "ads_write" on public.ads for insert to authenticated with check (true);
drop policy if exists "ads_update" on public.ads;
create policy "ads_update" on public.ads for update to authenticated using (true);

drop policy if exists "complaints_read" on public.complaints;
create policy "complaints_read" on public.complaints for select using (true);
drop policy if exists "complaints_write" on public.complaints;
create policy "complaints_write" on public.complaints for insert with check (true);
drop policy if exists "complaints_update" on public.complaints;
create policy "complaints_update" on public.complaints for update to authenticated using (true);

drop policy if exists "notifications_read" on public.notifications;
create policy "notifications_read" on public.notifications for select using (true);
drop policy if exists "notifications_write" on public.notifications;
create policy "notifications_write" on public.notifications for insert to authenticated with check (true);
drop policy if exists "notifications_update" on public.notifications;
create policy "notifications_update" on public.notifications for update to authenticated using (true);

-- ---------- АВТОМАТИЧЕСКОЕ ОБНОВЛЕНИЕ updated_at ----------
create or replace function public.touch_updated_at()
returns trigger language plpgsql as $$
begin
  new.updated_at = now();
  return new;
end $$;

do $$
declare
  t text;
begin
  foreach t in array array['profiles','leads','quotes','deals','reviews','board_posts','ads','complaints','notifications']
  loop
    execute format('drop trigger if exists trg_%s_touch on public.%I', t, t);
    execute format('create trigger trg_%s_touch before update on public.%I for each row execute function public.touch_updated_at()', t, t);
  end loop;
end $$;

-- Готово. Проверка: SELECT count(*) FROM public.profiles;
