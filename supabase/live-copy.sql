-- ============================================================
-- PALANART — КОПИЯ ФАКТИЧЕСКОЙ СТРУКТУРЫ БОЕВОЙ БАЗЫ (до 2.1)
-- Воспроизводит состояние боевой Supabase ПЕРЕД миграцией:
--   * palanart_profiles: PK (id), FK (id)->auth.users(id);
--     ТОЛЬКО колонки id, full_name, role, city, phone, email,
--     created_at, updated_at (остальные в боевой базе отсутствуют).
--   * palanart_auth_flows: PK (token_hash);
--     ТОЛЬКО token_hash, provider, created_at.
--   * palanart_external_identities: PK (provider, subject);
--     ТОЛЬКО provider, subject, user_id, created_at.
--   * Старые политики RLS (v2.0) — для проверки отката.
-- Применяется ПОСЛЕ local-bootstrap.sql, ДО migration.sql.
-- ============================================================
\set ON_ERROR_STOP on

-- ---------- старая структура palanart_profiles ----------
create table public.palanart_profiles (
  id uuid primary key references auth.users (id) on delete cascade,
  full_name text,
  role text check (role is null or role in ('client','artist','admin')),
  city text,
  phone text,
  email text,
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now()
);
alter table public.palanart_profiles enable row level security;

-- старые политики v2.0 (имена как в старой схеме)
create policy "profiles_select_old" on public.palanart_profiles
  for select to authenticated
  using (id = auth.uid());
create policy "profiles_insert_old" on public.palanart_profiles
  for insert to authenticated
  with check (id = auth.uid());
create policy "profiles_update_old" on public.palanart_profiles
  for update to authenticated
  using (id = auth.uid()) with check (id = auth.uid());
create policy "profiles_delete_old" on public.palanart_profiles
  for delete to authenticated
  using (id = auth.uid());

-- ---------- старая структура palanart_auth_flows ----------
create table public.palanart_auth_flows (
  token_hash text primary key,
  provider text not null,
  created_at timestamptz not null default now()
);
alter table public.palanart_auth_flows enable row level security;
create policy "flows_select_old" on public.palanart_auth_flows
  for select to authenticated using (true);
create policy "flows_insert_old" on public.palanart_auth_flows
  for insert to authenticated with check (true);

-- ---------- старая структура palanart_external_identities ----------
create table public.palanart_external_identities (
  provider text not null,
  subject text not null,
  user_id uuid references auth.users (id) on delete cascade,
  created_at timestamptz not null default now(),
  primary key (provider, subject)
);
alter table public.palanart_external_identities enable row level security;
create policy "ext_select_old" on public.palanart_external_identities
  for select to authenticated using (user_id = auth.uid());
create policy "ext_insert_old" on public.palanart_external_identities
  for insert to authenticated with check (user_id = auth.uid());

-- ---------- тестовые данные (как в боевой базе) ----------
insert into auth.users (id, email) values
  ('aaaa0000-0000-0000-0000-000000000001', 'artist-live@palanart.ru'),
  ('aaaa0000-0000-0000-0000-000000000002', 'client-live@palanart.ru');

insert into public.palanart_profiles (id, full_name, role, city, phone, email) values
  ('aaaa0000-0000-0000-0000-000000000001', 'Живой Артист', 'artist', 'Москва', '+79001112233', 'artist-live@palanart.ru');

insert into public.palanart_auth_flows (token_hash, provider) values
  ('sha256_live_token_001', 'telegram');

insert into public.palanart_external_identities (provider, subject, user_id) values
  ('telegram', 'tg_subject_001', 'aaaa0000-0000-0000-0000-000000000001');

select 'LIVE-COPY READY' as status;
