-- ============================================================================
-- PALANART — МИГРАЦИЯ 2.4: подключение локальных разделов к Supabase
--
-- Версия 2.4 (2026-12-05): добавляет 8 таблиц для разделов, которые до этого
-- хранились ТОЛЬКО в localStorage браузера администратора:
--   чаты, релизы, роялти-отчёты, операции счёта, заявки на выплату,
--   бронирования студии, документы, технические обращения.
--
-- АРХИТЕКТУРА (совпадает с 2.3):
--   * Каждая таблица: id (uuid PK), local_id (text, unique), data (jsonb),
--     created_at, updated_at. Полное содержимое записи — в data (jsonb);
--     плоских колонок нет — синхронизация универсальная (toRow/fromRow).
--   * upsert идёт по local_id (on_conflict=local_id).
--   * RLS: доступ только администратору (public.is_admin()).
--
-- ПРИМЕНЕНИЕ: Supabase Dashboard → SQL Editor → вставить ВЕСЬ этот файл → Run.
-- Скрипт идемпотентен: повторное выполнение безопасно.
-- НЕ трогает существующие таблицы 2.3 (аддитивная миграция).
--
-- ВАЖНО:
--   * Не изменяет и не переустанавливает миграцию 2.3.
--   * Не удаляет существующие данные.
--   * После применения фронтенд сам обнаружит таблицы (проба palanart_chats)
--     и включит синхронизацию этих разделов — без перезапуска и без кода.
-- ============================================================================

begin;

-- ----------------------------------------------------------------------------
-- palanart_chats — Чаты (переписка заказчик-исполнитель)
-- ----------------------------------------------------------------------------
create table if not exists public.palanart_chats (
  id uuid primary key default gen_random_uuid(),
  local_id text,
  data jsonb not null default '{}'::jsonb,
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now()
);

create unique index if not exists uq_palanart_chats_local_id on public.palanart_chats (local_id) where local_id is not null;
create index if not exists idx_palanart_chats_updated on public.palanart_chats (updated_at desc);

drop trigger if exists trg_palanart_chats_touch on public.palanart_chats;
create trigger trg_palanart_chats_touch
  before update on public.palanart_chats
  for each row execute function public.touch_updated_at();

alter table public.palanart_chats enable row level security;

-- Внутренние данные: доступ только администратору (is_admin()).
drop policy if exists "chats_select" on public.palanart_chats;
create policy "chats_select" on public.palanart_chats
  for select to authenticated
  using (public.is_admin());

drop policy if exists "chats_insert" on public.palanart_chats;
create policy "chats_insert" on public.palanart_chats
  for insert to authenticated
  with check (public.is_admin());

drop policy if exists "chats_update" on public.palanart_chats;
create policy "chats_update" on public.palanart_chats
  for update to authenticated
  using (public.is_admin())
  with check (public.is_admin());

drop policy if exists "chats_delete" on public.palanart_chats;
create policy "chats_delete" on public.palanart_chats
  for delete to authenticated
  using (public.is_admin());

grant select, insert, update, delete on public.palanart_chats to authenticated;

-- ----------------------------------------------------------------------------
-- palanart_releases — Релизы / публикации
-- ----------------------------------------------------------------------------
create table if not exists public.palanart_releases (
  id uuid primary key default gen_random_uuid(),
  local_id text,
  data jsonb not null default '{}'::jsonb,
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now()
);

create unique index if not exists uq_palanart_releases_local_id on public.palanart_releases (local_id) where local_id is not null;
create index if not exists idx_palanart_releases_updated on public.palanart_releases (updated_at desc);

drop trigger if exists trg_palanart_releases_touch on public.palanart_releases;
create trigger trg_palanart_releases_touch
  before update on public.palanart_releases
  for each row execute function public.touch_updated_at();

alter table public.palanart_releases enable row level security;

-- Внутренние данные: доступ только администратору (is_admin()).
drop policy if exists "releases_select" on public.palanart_releases;
create policy "releases_select" on public.palanart_releases
  for select to authenticated
  using (public.is_admin());

drop policy if exists "releases_insert" on public.palanart_releases;
create policy "releases_insert" on public.palanart_releases
  for insert to authenticated
  with check (public.is_admin());

drop policy if exists "releases_update" on public.palanart_releases;
create policy "releases_update" on public.palanart_releases
  for update to authenticated
  using (public.is_admin())
  with check (public.is_admin());

drop policy if exists "releases_delete" on public.palanart_releases;
create policy "releases_delete" on public.palanart_releases
  for delete to authenticated
  using (public.is_admin());

grant select, insert, update, delete on public.palanart_releases to authenticated;

-- ----------------------------------------------------------------------------
-- palanart_royalty_reports — Финансовые отчёты (роялти)
-- ----------------------------------------------------------------------------
create table if not exists public.palanart_royalty_reports (
  id uuid primary key default gen_random_uuid(),
  local_id text,
  data jsonb not null default '{}'::jsonb,
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now()
);

create unique index if not exists uq_palanart_royalty_reports_local_id on public.palanart_royalty_reports (local_id) where local_id is not null;
create index if not exists idx_palanart_royalty_reports_updated on public.palanart_royalty_reports (updated_at desc);

drop trigger if exists trg_palanart_royalty_reports_touch on public.palanart_royalty_reports;
create trigger trg_palanart_royalty_reports_touch
  before update on public.palanart_royalty_reports
  for each row execute function public.touch_updated_at();

alter table public.palanart_royalty_reports enable row level security;

-- Внутренние данные: доступ только администратору (is_admin()).
drop policy if exists "royalty_reports_select" on public.palanart_royalty_reports;
create policy "royalty_reports_select" on public.palanart_royalty_reports
  for select to authenticated
  using (public.is_admin());

drop policy if exists "royalty_reports_insert" on public.palanart_royalty_reports;
create policy "royalty_reports_insert" on public.palanart_royalty_reports
  for insert to authenticated
  with check (public.is_admin());

drop policy if exists "royalty_reports_update" on public.palanart_royalty_reports;
create policy "royalty_reports_update" on public.palanart_royalty_reports
  for update to authenticated
  using (public.is_admin())
  with check (public.is_admin());

drop policy if exists "royalty_reports_delete" on public.palanart_royalty_reports;
create policy "royalty_reports_delete" on public.palanart_royalty_reports
  for delete to authenticated
  using (public.is_admin());

grant select, insert, update, delete on public.palanart_royalty_reports to authenticated;

-- ----------------------------------------------------------------------------
-- palanart_ledger_entries — Операции счёта (ledger)
-- ----------------------------------------------------------------------------
create table if not exists public.palanart_ledger_entries (
  id uuid primary key default gen_random_uuid(),
  local_id text,
  data jsonb not null default '{}'::jsonb,
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now()
);

create unique index if not exists uq_palanart_ledger_entries_local_id on public.palanart_ledger_entries (local_id) where local_id is not null;
create index if not exists idx_palanart_ledger_entries_updated on public.palanart_ledger_entries (updated_at desc);

drop trigger if exists trg_palanart_ledger_entries_touch on public.palanart_ledger_entries;
create trigger trg_palanart_ledger_entries_touch
  before update on public.palanart_ledger_entries
  for each row execute function public.touch_updated_at();

alter table public.palanart_ledger_entries enable row level security;

-- Внутренние данные: доступ только администратору (is_admin()).
drop policy if exists "ledger_entries_select" on public.palanart_ledger_entries;
create policy "ledger_entries_select" on public.palanart_ledger_entries
  for select to authenticated
  using (public.is_admin());

drop policy if exists "ledger_entries_insert" on public.palanart_ledger_entries;
create policy "ledger_entries_insert" on public.palanart_ledger_entries
  for insert to authenticated
  with check (public.is_admin());

drop policy if exists "ledger_entries_update" on public.palanart_ledger_entries;
create policy "ledger_entries_update" on public.palanart_ledger_entries
  for update to authenticated
  using (public.is_admin())
  with check (public.is_admin());

drop policy if exists "ledger_entries_delete" on public.palanart_ledger_entries;
create policy "ledger_entries_delete" on public.palanart_ledger_entries
  for delete to authenticated
  using (public.is_admin());

grant select, insert, update, delete on public.palanart_ledger_entries to authenticated;

-- ----------------------------------------------------------------------------
-- palanart_payout_requests — Заявки на выплату
-- ----------------------------------------------------------------------------
create table if not exists public.palanart_payout_requests (
  id uuid primary key default gen_random_uuid(),
  local_id text,
  data jsonb not null default '{}'::jsonb,
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now()
);

create unique index if not exists uq_palanart_payout_requests_local_id on public.palanart_payout_requests (local_id) where local_id is not null;
create index if not exists idx_palanart_payout_requests_updated on public.palanart_payout_requests (updated_at desc);

drop trigger if exists trg_palanart_payout_requests_touch on public.palanart_payout_requests;
create trigger trg_palanart_payout_requests_touch
  before update on public.palanart_payout_requests
  for each row execute function public.touch_updated_at();

alter table public.palanart_payout_requests enable row level security;

-- Внутренние данные: доступ только администратору (is_admin()).
drop policy if exists "payout_requests_select" on public.palanart_payout_requests;
create policy "payout_requests_select" on public.palanart_payout_requests
  for select to authenticated
  using (public.is_admin());

drop policy if exists "payout_requests_insert" on public.palanart_payout_requests;
create policy "payout_requests_insert" on public.palanart_payout_requests
  for insert to authenticated
  with check (public.is_admin());

drop policy if exists "payout_requests_update" on public.palanart_payout_requests;
create policy "payout_requests_update" on public.palanart_payout_requests
  for update to authenticated
  using (public.is_admin())
  with check (public.is_admin());

drop policy if exists "payout_requests_delete" on public.palanart_payout_requests;
create policy "payout_requests_delete" on public.palanart_payout_requests
  for delete to authenticated
  using (public.is_admin());

grant select, insert, update, delete on public.palanart_payout_requests to authenticated;

-- ----------------------------------------------------------------------------
-- palanart_studio_bookings — Бронирования студии
-- ----------------------------------------------------------------------------
create table if not exists public.palanart_studio_bookings (
  id uuid primary key default gen_random_uuid(),
  local_id text,
  data jsonb not null default '{}'::jsonb,
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now()
);

create unique index if not exists uq_palanart_studio_bookings_local_id on public.palanart_studio_bookings (local_id) where local_id is not null;
create index if not exists idx_palanart_studio_bookings_updated on public.palanart_studio_bookings (updated_at desc);

drop trigger if exists trg_palanart_studio_bookings_touch on public.palanart_studio_bookings;
create trigger trg_palanart_studio_bookings_touch
  before update on public.palanart_studio_bookings
  for each row execute function public.touch_updated_at();

alter table public.palanart_studio_bookings enable row level security;

-- Внутренние данные: доступ только администратору (is_admin()).
drop policy if exists "studio_bookings_select" on public.palanart_studio_bookings;
create policy "studio_bookings_select" on public.palanart_studio_bookings
  for select to authenticated
  using (public.is_admin());

drop policy if exists "studio_bookings_insert" on public.palanart_studio_bookings;
create policy "studio_bookings_insert" on public.palanart_studio_bookings
  for insert to authenticated
  with check (public.is_admin());

drop policy if exists "studio_bookings_update" on public.palanart_studio_bookings;
create policy "studio_bookings_update" on public.palanart_studio_bookings
  for update to authenticated
  using (public.is_admin())
  with check (public.is_admin());

drop policy if exists "studio_bookings_delete" on public.palanart_studio_bookings;
create policy "studio_bookings_delete" on public.palanart_studio_bookings
  for delete to authenticated
  using (public.is_admin());

grant select, insert, update, delete on public.palanart_studio_bookings to authenticated;

-- ----------------------------------------------------------------------------
-- palanart_documents — Документы
-- ----------------------------------------------------------------------------
create table if not exists public.palanart_documents (
  id uuid primary key default gen_random_uuid(),
  local_id text,
  data jsonb not null default '{}'::jsonb,
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now()
);

create unique index if not exists uq_palanart_documents_local_id on public.palanart_documents (local_id) where local_id is not null;
create index if not exists idx_palanart_documents_updated on public.palanart_documents (updated_at desc);

drop trigger if exists trg_palanart_documents_touch on public.palanart_documents;
create trigger trg_palanart_documents_touch
  before update on public.palanart_documents
  for each row execute function public.touch_updated_at();

alter table public.palanart_documents enable row level security;

-- Внутренние данные: доступ только администратору (is_admin()).
drop policy if exists "documents_select" on public.palanart_documents;
create policy "documents_select" on public.palanart_documents
  for select to authenticated
  using (public.is_admin());

drop policy if exists "documents_insert" on public.palanart_documents;
create policy "documents_insert" on public.palanart_documents
  for insert to authenticated
  with check (public.is_admin());

drop policy if exists "documents_update" on public.palanart_documents;
create policy "documents_update" on public.palanart_documents
  for update to authenticated
  using (public.is_admin())
  with check (public.is_admin());

drop policy if exists "documents_delete" on public.palanart_documents;
create policy "documents_delete" on public.palanart_documents
  for delete to authenticated
  using (public.is_admin());

grant select, insert, update, delete on public.palanart_documents to authenticated;

-- ----------------------------------------------------------------------------
-- palanart_tickets — Технические обращения / поддержка
-- ----------------------------------------------------------------------------
create table if not exists public.palanart_tickets (
  id uuid primary key default gen_random_uuid(),
  local_id text,
  data jsonb not null default '{}'::jsonb,
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now()
);

create unique index if not exists uq_palanart_tickets_local_id on public.palanart_tickets (local_id) where local_id is not null;
create index if not exists idx_palanart_tickets_updated on public.palanart_tickets (updated_at desc);

drop trigger if exists trg_palanart_tickets_touch on public.palanart_tickets;
create trigger trg_palanart_tickets_touch
  before update on public.palanart_tickets
  for each row execute function public.touch_updated_at();

alter table public.palanart_tickets enable row level security;

-- Внутренние данные: доступ только администратору (is_admin()).
drop policy if exists "tickets_select" on public.palanart_tickets;
create policy "tickets_select" on public.palanart_tickets
  for select to authenticated
  using (public.is_admin());

drop policy if exists "tickets_insert" on public.palanart_tickets;
create policy "tickets_insert" on public.palanart_tickets
  for insert to authenticated
  with check (public.is_admin());

drop policy if exists "tickets_update" on public.palanart_tickets;
create policy "tickets_update" on public.palanart_tickets
  for update to authenticated
  using (public.is_admin())
  with check (public.is_admin());

drop policy if exists "tickets_delete" on public.palanart_tickets;
create policy "tickets_delete" on public.palanart_tickets
  for delete to authenticated
  using (public.is_admin());

grant select, insert, update, delete on public.palanart_tickets to authenticated;

-- ----------------------------------------------------------------------------
-- Проверка: все 8 таблиц созданы и имеют политики RLS.
-- ----------------------------------------------------------------------------
do $$
declare
  v_count int;
  v_policy_count int;
begin
  select count(*) into v_count from information_schema.tables
   where table_schema = 'public' and table_name in (
     'palanart_chats','palanart_releases','palanart_royalty_reports',
     'palanart_ledger_entries','palanart_payout_requests',
     'palanart_studio_bookings','palanart_documents','palanart_tickets'
   );
  if v_count <> 8 then
    raise exception 'migration-2.4: ожидалось 8 таблиц, найдено %', v_count;
  end if;

  select count(distinct tablename) into v_policy_count from pg_policies
   where schemaname = 'public' and tablename in (
     'palanart_chats','palanart_releases','palanart_royalty_reports',
     'palanart_ledger_entries','palanart_payout_requests',
     'palanart_studio_bookings','palanart_documents','palanart_tickets'
   );
  if v_policy_count <> 8 then
    raise exception 'migration-2.4: RLS-политики отсутствуют у таблиц (найдено % из 8)', v_policy_count;
  end if;

  raise notice 'migration-2.4: OK — 8 таблиц созданы, RLS настроен.';
end
$$;

commit;
