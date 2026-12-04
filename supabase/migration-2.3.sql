-- ============================================================================
-- PALANART — ОБЪЕДИНЁННАЯ МИГРАЦИЯ 2.0 → 2.3 (боевая база Supabase)
-- Версия 2.3 (2026-12-03): миграция + новая схема в ОДНОЙ атомарной транзакции.
-- ============================================================================
-- ИСПРАВЛЕНИЯ ОТНОСИТЕЛЬНО 2.2 (по независимой проверке, п. 12–14):
--   * п. 12/13: старая migration.sql дропала ВСЕ RLS-политики palanart_* и делала
--     COMMIT, а новую схему (schema.sql) требовалось запускать ОТДЕЛЬНО — между
--     DROP и CREATE новых политик было окно без политик, и это ДВЕ транзакции.
--     Теперь: snapshot → DROP старых политик → ПОЛНАЯ новая схема (таблицы,
--     функции, политики, триггеры, GRANT, storage) → проверки — всё в ОДНОЙ
--     транзакции (BEGIN ... COMMIT). Либо всё применено, либо ничего.
--   * п. 14: убраны psql-команды (\set ON_ERROR_STOP on) — скрипт чистый SQL,
--     совместим с Supabase SQL Editor.
--
-- ПРИМЕНЕНИЕ: Supabase Dashboard → SQL Editor → вставить ВЕСЬ этот файл → Run.
-- Скрипт идемпотентен: повторное выполнение безопасно.
-- Откат: supabase/rollback.sql (восстанавливает из palanart_backup._mig21_*_backup).
--
-- ВАЖНО:
--   * Не отключает подтверждение e-mail (настройки Auth не трогаются).
--   * Существующие PK/FK (id, token_hash, provider+subject) НЕ заменяются.
--   * Существующие пользователи auth.users НЕ удаляются.
-- ============================================================================

begin;

create schema if not exists palanart_backup;
revoke all on schema palanart_backup from public, anon, authenticated;
grant usage on schema palanart_backup to postgres, service_role;

-- Совместимость: если старые snapshot-таблицы остались в public
-- (предыдущий незавершённый прогон), переносим их в palanart_backup.
do $$
declare
  r text;
begin
  foreach r in array array[
    '_mig21_profiles_backup','_mig21_auth_flows_backup',
    '_mig21_ext_identities_backup','_mig21_policies_backup',
    '_mig21_triggers_backup','_mig21_functions_backup',
    '_mig21_constraints_backup'
  ] loop
    if exists (
      select 1 from pg_class c
      join pg_namespace n on n.oid = c.relnamespace
      where n.nspname = 'public' and c.relname = r
    ) then
      execute format('alter table public.%I set schema palanart_backup', r);
      raise notice 'moved % to palanart_backup', r;
    end if;
  end loop;
end $$;

-- ----------------------------------------------------------------------------
-- 0. РЕЗЕРВНАЯ КОПИЯ (snapshot) перед миграцией
-- ----------------------------------------------------------------------------
-- Создаём таблицы-снапшоты с текущими данными и метаданными.
-- Это основа плана отката (не обычный ROLLBACK после COMMIT).

-- 0.0. Маркер первого запуска (п. 8).
-- Создаётся один раз. Повторный запуск видит маркер и пропускает бэкап метаданных.
create table if not exists palanart_backup._mig21_migration_done (
  step text primary key,
  done_at timestamptz not null default now()
);
insert into palanart_backup._mig21_migration_done (step)
values ('snapshot') on conflict (step) do nothing;

-- 0.1. Данные существующих таблиц
create table if not exists palanart_backup._mig21_profiles_backup as
select * from public.palanart_profiles;

create table if not exists palanart_backup._mig21_auth_flows_backup as
select * from public.palanart_auth_flows;

create table if not exists palanart_backup._mig21_ext_identities_backup as
select * from public.palanart_external_identities;

-- 0.2. Метаданные: политики RLS (для восстановления)
-- П. 5: roles — NULL означает политику для PUBLIC (без TO-списка).
-- NOT NULL запрещал хранить PUBLIC-политики — исправлено.
create table if not exists palanart_backup._mig21_policies_backup (
  table_name text not null,
  policy_name text not null,
  cmd text not null,           -- pg_policy.polcmd: r=SELECT, a=INSERT, w=UPDATE, d=DELETE, *=ALL
  roles text,
  qual text,                   -- USING (...)
  with_check text,             -- WITH CHECK (...)
  permissive boolean,          -- pg_policy.polpermissive: t=AS PERMISSIVE, f=AS RESTRICTIVE
  primary key (table_name, policy_name)
);
-- Для БД, где таблица уже существовала со старым NOT NULL / без колонки permissive:
alter table palanart_backup._mig21_policies_backup
  alter column roles drop not null;
alter table palanart_backup._mig21_policies_backup
  add column if not exists permissive boolean;

do $$
begin
  -- П. 8: бэкап только при ПЕРВОМ запуске (маркер не создан до этого).
  if not exists (select 1 from palanart_backup._mig21_migration_done where step = 'snapshot_policies') then
    insert into palanart_backup._mig21_migration_done (step) values ('snapshot_policies');
    insert into palanart_backup._mig21_policies_backup
      (table_name, policy_name, cmd, roles, qual, with_check, permissive)
    select
      n.nspname || '.' || c.relname as table_name,
      p.polname as policy_name,
      -- cmd хранит ТОЧНОЕ значение pg_policy.polcmd без потерь:
      --   'r'=SELECT, 'a'=INSERT, 'w'=UPDATE, 'd'=DELETE, '*'=ALL.
      --   Откат (rollback.sql секция 5) преобразует в SQL-команду.
      p.polcmd::text as cmd,
      (select string_agg(r.rolname, ',' order by r.rolname)
         from pg_roles r
        where r.oid = any(p.polroles)) as roles,
      pg_get_expr(p.polqual, p.polrelid) as qual,
      pg_get_expr(p.polwithcheck, p.polrelid) as with_check,
      p.polpermissive as permissive
    from pg_policy p
    join pg_class c on c.oid = p.polrelid
    join pg_namespace n on n.oid = c.relnamespace
    where n.nspname = 'public'
      and c.relname like 'palanart_%';
    raise notice 'snapshot: политики 2.0 сохранены (% строк)',
      (select count(*) from palanart_backup._mig21_policies_backup);
  else
    raise notice 'snapshot: политики уже сохранены ранее (% строк) — пропускаю',
      (select count(*) from palanart_backup._mig21_policies_backup);
  end if;
end $$;

-- 0.2b. УДАЛЕНИЕ ВСЕХ СУЩЕСТВУЮЩИХ политик palanart_* (п. 6/7).
-- Старые политики (v2.0 и ранее) имеют другие имена и НЕ дропаются схемой 2.1
-- (она дропает только свои имена). RLS объединяет политики по OR, поэтому
-- оставшаяся старая политика (напр. "select using (true)") открывает таблицу.
-- Снапшот политик уже сделан выше (0.2) — откат их восстановит.
do $$
declare
  r record;
begin
  for r in
    select p.polrelid, p.polname,
           (select n.nspname || '.' || c.relname
              from pg_class c join pg_namespace n on n.oid = c.relnamespace
             where c.oid = p.polrelid) as full_table
    from pg_policy p
    join pg_class c on c.oid = p.polrelid
    join pg_namespace n on n.oid = c.relnamespace
    where n.nspname = 'public' and c.relname like 'palanart_%'
  loop
    execute format('drop policy if exists %I on %s', r.polname, r.full_table);
  end loop;
end $$;

-- 0.3. Метаданные: триггеры (для восстановления)
create table if not exists palanart_backup._mig21_triggers_backup (
  table_name text not null,
  trigger_name text not null,
  definition text not null,
  primary key (table_name, trigger_name)
);

do $$
begin
  if not exists (select 1 from palanart_backup._mig21_migration_done where step = 'snapshot_triggers') then
    insert into palanart_backup._mig21_migration_done (step) values ('snapshot_triggers');
    insert into palanart_backup._mig21_triggers_backup (table_name, trigger_name, definition)
    select
      n.nspname || '.' || c.relname as table_name,
      t.tgname as trigger_name,
      pg_get_triggerdef(t.oid) as definition
    from pg_trigger t
    join pg_class c on c.oid = t.tgrelid
    join pg_namespace n on n.oid = c.relnamespace
    where n.nspname = 'public'
      and c.relname like 'palanart_%'
      and not t.tgisinternal;
    raise notice 'snapshot: триггеры 2.0 сохранены (% строк)',
      (select count(*) from palanart_backup._mig21_triggers_backup);
  else
    raise notice 'snapshot: триггеры уже сохранены ранее — пропускаю';
  end if;
end $$;

-- 0.4. Метаданные: функции (для восстановления)
create table if not exists palanart_backup._mig21_functions_backup (
  function_name text not null primary key,
  definition text not null
);

do $$
begin
  if not exists (select 1 from palanart_backup._mig21_migration_done where step = 'snapshot_functions') then
    insert into palanart_backup._mig21_migration_done (step) values ('snapshot_functions');
    insert into palanart_backup._mig21_functions_backup (function_name, definition)
    select
      n.nspname || '.' || p.proname || '(' || pg_get_function_identity_arguments(p.oid) || ')' as function_name,
      pg_get_functiondef(p.oid) as definition
    from pg_proc p
    join pg_namespace n on n.oid = p.pronamespace
    where n.nspname = 'public'
      and (p.proname like '%palanart%' or p.proname in ('is_admin','has_lead_to_profile','is_profile_owner','current_user_id','touch_updated_at','guard_vip_fields','guard_profile_privileged'));
    raise notice 'snapshot: функции 2.0 сохранены (% строк)',
      (select count(*) from palanart_backup._mig21_functions_backup);
  else
    raise notice 'snapshot: функции уже сохранены ранее — пропускаю';
  end if;
end $$;

-- 0.5. Метаданные: ограничения (для восстановления)
create table if not exists palanart_backup._mig21_constraints_backup (
  table_name text not null,
  constraint_name text not null,
  constraint_type text not null,
  definition text not null,
  primary key (table_name, constraint_name)
);

do $$
begin
  if not exists (select 1 from palanart_backup._mig21_migration_done where step = 'snapshot_constraints') then
    insert into palanart_backup._mig21_migration_done (step) values ('snapshot_constraints');
    insert into palanart_backup._mig21_constraints_backup (table_name, constraint_name, constraint_type, definition)
    select
      n.nspname || '.' || c.relname as table_name,
      con.conname as constraint_name,
      con.contype as constraint_type,
      pg_get_constraintdef(con.oid) as definition
    from pg_constraint con
    join pg_class c on c.oid = con.conrelid
    join pg_namespace n on n.oid = c.relnamespace
    where n.nspname = 'public'
      and c.relname like 'palanart_%';
    raise notice 'snapshot: ограничения 2.0 сохранены (% строк)',
      (select count(*) from palanart_backup._mig21_constraints_backup);
  else
    raise notice 'snapshot: ограничения уже сохранены ранее — пропускаю';
  end if;
end $$;

-- ----------------------------------------------------------------------------
-- 1. МИГРАЦИЯ ПРИВЯЗКИ ПРОФИЛЕЙ К auth.users (по id, не по email)
-- ----------------------------------------------------------------------------
-- palanart_profiles: PK (id), FK (id) REFERENCES auth.users(id).
-- Заполняем служебную колонку user_id = id для строк, где id совпадает
-- с существующим auth.users.id. Идемпотентно (где user_id IS NULL).
alter table public.palanart_profiles add column if not exists user_id uuid
  references auth.users (id) on delete cascade;

update public.palanart_profiles as p
set user_id = p.id
where p.user_id is null
  and exists (select 1 from auth.users as u where u.id = p.id);

-- Контрольный вывод: сколько профилей привязано
select
  count(*) as total_profiles,
  count(user_id) as linked_profiles,
  count(*) filter (where user_id is null) as unlinked_profiles
from public.palanart_profiles;

-- ----------------------------------------------------------------------------
-- ----------------------------------------------------------------------------
-- 2. ПОЛНАЯ НОВАЯ СХЕМА 2.2 (встроена в ту же транзакцию, п. 13)
--    Таблицы + функции + политики RLS + триггеры + GRANT + storage.
--    Идемпотентна: CREATE TABLE IF NOT EXISTS / ADD COLUMN IF NOT EXISTS /
--    DROP POLICY IF EXISTS + CREATE POLICY / CREATE OR REPLACE FUNCTION.
-- ----------------------------------------------------------------------------
-- 0. Базовые функции
-- ----------------------------------------------------------------------------

-- Серверная проверка прав администратора. SECURITY DEFINER: читает таблицу
-- админов от имени owner, чтобы запрос не блокировался RLS. Обычный пользователь
-- не может стать админом, пока владелец не добавит его user_id в palanart_admins.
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

-- Есть ли у текущего пользователя заявку на данную карточку (нужно, чтобы
-- заказчик видел контакты исполнителя, которому он писал).
-- Заказчик видит контакты исполнителя (телефон/почта) ТОЛЬКО когда заявка
-- уже «живая»: исполнитель ответил/прислал цитату/принял/бронь подтверждена.
-- Свежая заявка со статусом 'new' (только что подана) контакты НЕ раскрывает
-- (п. 6: не раскрывать телефон и почту исполнителя автоматически после
-- подачи заявки). Мёртвые статусы (declined/cancelled) тоже не раскрывают.
create or replace function public.has_lead_to_profile(p_profile_id uuid)
returns boolean
language plpgsql
security definer
set search_path = public, pg_temp
stable
as $$
begin
  -- Контакты исполнителя раскрываются заказчику ТОЛЬКО когда:
  --   a) заявка в статусе booked/completed/done И
  --   b) исполнитель явно дал согласие (contacts_consent = true).
  -- Статусы booked/completed/done заказчик сам себе поставить не может
  -- (триггер guard_lead_status) — их выставляет исполнитель или админ.
  return exists (
    select 1 from public.palanart_leads l
    where l.profile_id = p_profile_id
      and l.customer_user_id = auth.uid()
      and l.status in ('booked','completed','done')
      and l.contacts_consent = true
  );
end;
$$;

-- Является ли текущий пользователь владельцем карточки.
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

-- Защита статусов заявки (п. 6): заказчик НЕ может сам перевести заявку в
-- booked/completed/done (ради получения контактов исполнителя). Эти статусы
-- выставляет исполнитель (по своей карточке) или админ. При переходе в
-- booked/completed/done согласие на раскрытие контактов ставится автоматически
-- (это и есть действие исполнителя); при уходе из этих статусов — сбрасывается.
-- Заказчику разрешены: new -> contacted (уточнение), new -> cancelled (отмена).
create or replace function public.guard_lead_status()
returns trigger
language plpgsql
security definer
set search_path = public, pg_temp
as $$
declare
  v_is_admin boolean;
  v_is_customer boolean;
  v_is_performer boolean;
  v_was_booked boolean;
  v_now_booked boolean;
begin
  -- ============================================================
  -- INSERT (п. 2, 3): заказчик создаёт заявку ТОЛЬКО со статусом
  -- 'new' и contacts_consent = false. Любое другое значение
  -- (booked/completed/... или согласие=true) сбрасывается/отклоняется.
  -- service_role (auth.uid() IS NULL) и админ — свободно.
  -- ============================================================
  if tg_op = 'INSERT' then
    if auth.uid() is null then
      -- Серверный контекст: согласовываем consent со статусом.
      if new.status in ('booked','completed','done') then
        new.contacts_consent := true;
      end if;
      return new;
    end if;
    if not public.is_admin() then
      -- Заказчик: только status='new', consent=false.
      -- Ревизия: отклоняем явно (raise) — тихий сброс маскировал атаку.
      if new.status <> 'new' then
        raise exception 'guard_lead_status: заказчик создаёт заявку со статусом % (допустим только new)', new.status;
      end if;
      if new.contacts_consent then
        raise exception 'guard_lead_status: заказчик создаёт заявку с contacts_consent=true (допустим только false)';
      end if;
    end if;
    return new;
  end if;

  -- ============================================================
  -- UPDATE (п. 4, 5, 6): принадлежность проверяется по OLD,
  -- а не NEW — иначе заказчик мог бы подменить customer_user_id
  -- на чужой uuid и получить доступ к чужой заявке.
  -- ============================================================
  v_was_booked := old.status in ('booked','completed','done');
  v_now_booked := new.status in ('booked','completed','done');

  -- Серверный контекст: service_role (Edge Functions, админ-панель через
  -- service key) и postgres (SQL Editor, миграции). JWT service_role не несёт
  -- sub-claim, поэтому auth.uid() IS NULL — надёжный признак (подтверждено в
  -- боевом Supabase). Внутри SECURITY DEFINER current_user всегда = владелец
  -- (postgres), поэтому по нему ориентироваться нельзя.
  -- Проверка прав не нужна, но согласие синхронизируется со статусом.
  if auth.uid() is null then
    if v_now_booked and not v_was_booked then
      new.contacts_consent := true;
    end if;
    if v_was_booked and not v_now_booked then
      new.contacts_consent := false;
    end if;
    return new;
  end if;

  v_is_admin := public.is_admin();
  -- П. 6: права определяются по OLD (состоянию ДО изменения), а не по NEW.
  -- Если бы мы смотрели на new.customer_user_id, заказчик мог бы сначала
  -- подменить customer_user_id на свой и получить право на любую заявку.
  v_is_customer := (old.customer_user_id = auth.uid());
  v_is_performer := exists (
    select 1 from public.palanart_profiles p
    where p.id = old.profile_id
      and p.user_id = auth.uid()
  );

  if v_is_admin then
    return new;
  end if;

  if not (v_is_customer or v_is_performer) then
    raise exception 'guard_lead_status: нет прав на изменение заявки (проверка по OLD)';
  end if;

  -- П. 4: запрет неавторизованного изменения customer_user_id и profile_id.
  -- Только админ может переназначить заявку (редкий кейс).
  if not v_is_admin then
    if new.customer_user_id is distinct from old.customer_user_id then
      raise exception 'guard_lead_status: изменение customer_user_id запрещено (только админ)';
    end if;
    if new.profile_id is distinct from old.profile_id then
      raise exception 'guard_lead_status: изменение profile_id запрещено (только админ)';
    end if;
  end if;

  if v_is_performer then
    -- Исполнитель: любые переходы; согласие = факт перехода в booked-статусы.
    if v_now_booked and not v_was_booked then
      new.contacts_consent := true;
    end if;
    if v_was_booked and not v_now_booked then
      new.contacts_consent := false;
    end if;
    return new;
  end if;

  -- Заказчик: только new -> contacted / new -> cancelled.
  if new.status = old.status then
    -- П. 5: заказчик НЕ может сам менять contacts_consent.
    -- Согласие ставит исполнитель (при переходе в booked) или админ.
    new.contacts_consent := old.contacts_consent;
    return new;
  end if;
  if old.status = 'new' and new.status in ('contacted','cancelled') then
    -- При переходе в contacted/cancelled согласие тоже не меняется.
    new.contacts_consent := old.contacts_consent;
    return new;
  end if;
  raise exception 'guard_lead_status: заказчик не может перевести заявку в статус %', new.status;
end;
$$;

-- ============================================================
-- ЕДИНЫЙ ГВАРД привилегированных полей карточки (п. 2,3,4).
-- Работает на INSERT и UPDATE. Обычный пользователь (не админ) не может:
--   * выдать себе is_vip / featured / vip_until (INSERT: false, UPDATE: как было);
--   * изменить rating / reviews_count (INSERT: 0, UPDATE: как было);
--   * самостоятельно опубликоваться (INSERT: pending, UPDATE: published→pending);
--   * назначить себе роль admin (INSERT: artist, UPDATE: admin→artist).
-- Админ (is_admin()) и service_role меняют эти поля свободно.
-- ============================================================
create or replace function public.guard_profile_privileged()
returns trigger
language plpgsql
security definer
set search_path = public, pg_temp
as $$
begin
  -- Гард действует только для обычных пользователей (есть sub в JWT).
  -- service_role (Edge Functions, auth.uid() IS NULL) и админ проходят свободно.
  if auth.uid() is not null and not public.is_admin() then
    if tg_op = 'INSERT' then
      new.is_vip        := false;
      new.featured      := false;
      new.vip_until     := null;
      new.rating        := 0;
      new.reviews_count := 0;
      -- Запрет самостоятельной публикации без модерации (п. 3).
      if new.status = 'published' then
        new.status := 'pending';
      end if;
      -- Запрет самостоятельного назначения роли admin (п. 3).
      if new.role = 'admin' then
        new.role := 'artist';
      end if;
    else -- UPDATE
      new.is_vip        := old.is_vip;
      new.featured      := old.featured;
      new.vip_until     := old.vip_until;
      new.rating        := old.rating;
      new.reviews_count := old.reviews_count;
      -- Самопубликация: published → pending (п. 3).
      if new.status = 'published' and old.status <> 'published' then
        new.status := 'pending';
      end if;
      -- Самоадминистрирование: admin → artist (п. 3).
      if new.role = 'admin' and old.role <> 'admin' then
        new.role := old.role;
      end if;
    end if;
  end if;
  return new;
end;
$$;
revoke execute on function public.guard_profile_privileged() from public;
grant execute on function public.guard_profile_privileged() to authenticated, service_role;
grant execute on function public.guard_lead_status() to authenticated, service_role;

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

-- Таблица админов: управление только service_role (bootstrap). Первый админ
-- создаётся серверным кодом (Edge Function / SQL Editor) до появления первого
-- администратора. Прямой read — только админ/service_role; обычный пользователь
-- проверяет свой статус функцией is_admin() (SECURITY DEFINER), а не SELECT.
drop policy if exists "admins_admin_only_select" on public.palanart_admins;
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
-- 2. СОХРАНЯЕМЫЕ существующие таблицы (не-деструктивно)
--    CREATE TABLE IF NOT EXISTS — если таблица уже существует, структура не
--    меняется (реальные PK/FK боевой базы сохранены). ADD COLUMN IF NOT EXISTS
--    доводит до нужных приложению колонок, не трогая существующие данные.
-- ----------------------------------------------------------------------------

-- 2.1 Карточки исполнителей.
-- РЕАЛЬНАЯ боевая структура: PK (id), FK (id) REFERENCES auth.users(id);
-- колонки id, full_name, role, city, phone, email, created_at, updated_at.
create table if not exists public.palanart_profiles (
  id uuid primary key references auth.users (id) on delete cascade,
  full_name text,
  role text check (role is null or role in ('client','artist','admin')),
  city text,
  phone text,
  email text,
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now()
);

-- Привязка к auth.users: user_id = id (существующий первичный ключ), а не email.
-- user_id — служебная колонка для единообразия RLS (user_id = auth.uid()).
alter table public.palanart_profiles add column if not exists user_id uuid references auth.users (id) on delete cascade;

-- ИДЕМПОТЕНТНАЯ миграция привязки (п. 7): заполняем user_id = id для строк,
-- где id совпадает с существующим auth.users.id. Через id, не через email.
update public.palanart_profiles as p
set user_id = p.id
where p.user_id is null
  and exists (select 1 from auth.users as u where u.id = p.id);

-- Доводим до нужных приложению колонок (не-деструктивно).
alter table public.palanart_profiles add column if not exists name text;
alter table public.palanart_profiles add column if not exists slug text;
alter table public.palanart_profiles add column if not exists category text;
alter table public.palanart_profiles add column if not exists price_min integer;
alter table public.palanart_profiles add column if not exists price_max integer;
alter table public.palanart_profiles add column if not exists description text;
alter table public.palanart_profiles add column if not exists photo_url text;
alter table public.palanart_profiles add column if not exists portfolio jsonb not null default '[]'::jsonb;
alter table public.palanart_profiles add column if not exists videos jsonb not null default '[]'::jsonb;
alter table public.palanart_profiles add column if not exists skills text[] not null default '{}';
alter table public.palanart_profiles add column if not exists languages text[] not null default '{}';
alter table public.palanart_profiles add column if not exists status text not null default 'pending' check (status in ('pending','published','hidden','blocked'));
alter table public.palanart_profiles add column if not exists is_vip boolean not null default false;
alter table public.palanart_profiles add column if not exists vip_until timestamptz;
alter table public.palanart_profiles add column if not exists featured boolean not null default false;
alter table public.palanart_profiles add column if not exists rating numeric(3,2) not null default 0;
alter table public.palanart_profiles add column if not exists reviews_count integer not null default 0;

-- Роль: фиксируем допустимые значения (client/artist/admin + null).
-- Заменяем предыдущий одноимённый constraint, если он был.
alter table public.palanart_profiles drop constraint if exists chk_palanart_profiles_role;
alter table public.palanart_profiles add constraint chk_palanart_profiles_role
  check (role is null or role in ('client','artist','admin'));

create index if not exists idx_palanart_profiles_city on public.palanart_profiles (city);
create index if not exists idx_palanart_profiles_category on public.palanart_profiles (category);
create index if not exists idx_palanart_profiles_status on public.palanart_profiles (status);
create index if not exists idx_palanart_profiles_user on public.palanart_profiles (user_id);

drop trigger if exists trg_palanart_profiles_touch on public.palanart_profiles;
create trigger trg_palanart_profiles_touch
  before update on public.palanart_profiles
  for each row execute function public.touch_updated_at();

-- ГВАРД привилегированных полей на INSERT и UPDATE (п. 2,3,4).
drop trigger if exists trg_palanart_profiles_priv_guard on public.palanart_profiles;
create trigger trg_palanart_profiles_priv_guard
  before insert or update on public.palanart_profiles
  for each row execute function public.guard_profile_privileged();

alter table public.palanart_profiles enable row level security;

-- Чтение таблицы напрямую (с контактами) — только:
--   * админ — всё;
--   * владелец — свои карточки (user_id = auth.uid());
--   * заказчик — карточки исполнителей, по которым он уже ПОДТВЕРДИЛ БРОНЬ
--     (статус заявки booked/completed/done). Тогда он видит телефон/почту для
--     связи с исполнителем (как в кабинете: if lead.status === "booked").
-- П. 6: контакты НЕ раскрываются автоматически после подачи заявки (new) и
-- не раскрываются на этапе цитаты/переговоров (quoted/replied/accepted).
-- До подтверждения брони заказчик видит карточку через публичное представление
-- (без phone/email); связь идёт через платформу (заявка → уведомление → ответ).
-- Остальные пользователи читают каталог через palanart_profiles_public (ниже),
-- где нет phone/email/user_id/data. Это закрывает утечку контактов чужих
-- опубликованных/скрытых профилей (п. 1).
drop policy if exists "profiles_select" on public.palanart_profiles;
create policy "profiles_select" on public.palanart_profiles
  for select to authenticated
  using (
    public.is_admin()
    or user_id = auth.uid()
    or public.has_lead_to_profile(public.palanart_profiles.id)
  );

-- Создаёт только владелец, только от своего имени (user_id = auth.uid()).
drop policy if exists "profiles_insert" on public.palanart_profiles;
create policy "profiles_insert" on public.palanart_profiles
  for insert to authenticated
  with check (user_id = auth.uid());

-- Меняет: владелец (свою) или админ (любую).
drop policy if exists "profiles_update" on public.palanart_profiles;
create policy "profiles_update" on public.palanart_profiles
  for update to authenticated
  using (public.is_admin() or user_id = auth.uid())
  with check (public.is_admin() or user_id = auth.uid());

-- Удаляет: владелец (свою) или админ (любую).
drop policy if exists "profiles_delete" on public.palanart_profiles;
create policy "profiles_delete" on public.palanart_profiles
  for delete to authenticated
  using (public.is_admin() or user_id = auth.uid());


-- 2.2 Потоки OAuth (сохраняем). РЕАЛЬНАЯ боевая структура:
-- PK (token_hash), колонки token_hash, provider, created_at.
create table if not exists public.palanart_auth_flows (
  token_hash text primary key,
  provider text not null,
  created_at timestamptz not null default now()
);

-- Доводим до нужных приложению колонок (не-деструктивно).
alter table public.palanart_auth_flows add column if not exists user_id uuid references auth.users (id) on delete cascade;
alter table public.palanart_auth_flows add column if not exists state text;
alter table public.palanart_auth_flows add column if not exists redirect_url text;
alter table public.palanart_auth_flows add column if not exists status text not null default 'pending' check (status in ('pending','completed','failed','expired'));
alter table public.palanart_auth_flows add column if not exists error text;
alter table public.palanart_auth_flows add column if not exists completed_at timestamptz;

create index if not exists idx_palanart_auth_flows_user on public.palanart_auth_flows (user_id);
create index if not exists idx_palanart_auth_flows_provider on public.palanart_auth_flows (provider);

alter table public.palanart_auth_flows enable row level security;

-- Чувствительная OAuth-таблица: прямой клиентский доступ ЗАКРЫТ (п. 5/7).
-- CRUD только service_role (Edge Functions: генерация state, обмен кода на
-- токен, запись результата). Клиент (anon/authenticated) таблицу не видит
-- и не пишет — token_hash/state/status недоступны через REST API.
-- Защита в глубину: даже если RLS отключат, DML-права у клиента отсутствуют.
revoke select, insert, update, delete on public.palanart_auth_flows from anon, authenticated;
grant select, insert, update, delete on public.palanart_auth_flows to service_role;
drop policy if exists "auth_flows_select" on public.palanart_auth_flows;
create policy "auth_flows_select" on public.palanart_auth_flows
  for select to service_role using (true);
drop policy if exists "auth_flows_insert" on public.palanart_auth_flows;
create policy "auth_flows_insert" on public.palanart_auth_flows
  for insert to service_role with check (true);
drop policy if exists "auth_flows_update" on public.palanart_auth_flows;
create policy "auth_flows_update" on public.palanart_auth_flows
  for update to service_role using (true) with check (true);
drop policy if exists "auth_flows_delete" on public.palanart_auth_flows;
create policy "auth_flows_delete" on public.palanart_auth_flows
  for delete to service_role using (true);

-- 2.3 Внешние идентичности (сохраняем). РЕАЛЬНАЯ боевая структура:
-- PK (provider, subject), колонки provider, subject, user_id, created_at.
create table if not exists public.palanart_external_identities (
  provider text not null,
  subject text not null,
  user_id uuid references auth.users (id) on delete cascade,
  created_at timestamptz not null default now(),
  primary key (provider, subject)
);

-- Доводим до нужных приложению колонок (не-деструктивно).
alter table public.palanart_external_identities add column if not exists provider_email text;

create index if not exists idx_palanart_external_identities_user on public.palanart_external_identities (user_id);

alter table public.palanart_external_identities enable row level security;

-- Чувствительная OAuth-таблица: прямой клиентский доступ ЗАКРЫТ (п. 5).
-- CRUD только service_role (Edge Function). subject (внешний ID провайдера)
-- не виден другим пользователям через REST API.
-- Защита в глубину: даже если RLS отключат, DML-права у клиента отсутствуют.
revoke select, insert, update, delete on public.palanart_external_identities from anon, authenticated;
grant select, insert, update, delete on public.palanart_external_identities to service_role;
drop policy if exists "ext_id_select" on public.palanart_external_identities;
create policy "ext_id_select" on public.palanart_external_identities
  for select to service_role using (true);
drop policy if exists "ext_id_insert" on public.palanart_external_identities;
create policy "ext_id_insert" on public.palanart_external_identities
  for insert to service_role with check (true);
drop policy if exists "ext_id_update" on public.palanart_external_identities;
create policy "ext_id_update" on public.palanart_external_identities
  for update to service_role using (true) with check (true);
drop policy if exists "ext_id_delete" on public.palanart_external_identities;
create policy "ext_id_delete" on public.palanart_external_identities
  for delete to service_role using (true);

-- ----------------------------------------------------------------------------
-- 3. Аккаунт заказчика (создаётся автоматически при регистрации)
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

-- Автоматическое создание аккаунта заказчика при регистрации.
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
-- 4. Заявки (не публичные, свои — свои)
-- ----------------------------------------------------------------------------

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
  status text not null default 'new'
    check (status in ('new','contacted','in_progress','quoted','replied','accepted','declined','booked','completed','done','cancelled')),
  contacts_consent boolean not null default false,
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now()
);

-- Доводим до нужных приложению колонок (не-деструктивно).
alter table public.palanart_leads add column if not exists contacts_consent boolean not null default false;

-- Бэкап-заполнение: заявки, уже в booked/completed/done до 2.2, считаются
-- согласованными (статус мог выставить только исполнитель/админ).
update public.palanart_leads
set contacts_consent = true
where status in ('booked','completed','done')
  and coalesce(contacts_consent, false) = false;

create index if not exists idx_palanart_leads_customer on public.palanart_leads (customer_user_id);
create index if not exists idx_palanart_leads_profile on public.palanart_leads (profile_id);
create index if not exists idx_palanart_leads_status on public.palanart_leads (status);

drop trigger if exists trg_palanart_leads_touch on public.palanart_leads;
create trigger trg_palanart_leads_touch
  before update on public.palanart_leads
  for each row execute function public.touch_updated_at();

drop trigger if exists trg_palanart_leads_guard on public.palanart_leads;
-- Ревизия: BEFORE INSERT OR UPDATE — гард работает и на создании заявки
-- (заказчик может создать только status='new' + consent=false).
create trigger trg_palanart_leads_guard
  before insert or update on public.palanart_leads
  for each row execute function public.guard_lead_status();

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

-- Создаёт только заказчик, только от своего имени.
-- П. 7: не-админ создаёт заявку ТОЛЬКО со status='new' и contacts_consent=false.
-- Защита в глубину: даже если триггер guard_lead_status не сработал бы,
-- политика сама отклоняет заявку с чужим статусом/согласием.
drop policy if exists "leads_insert" on public.palanart_leads;
create policy "leads_insert" on public.palanart_leads
  for insert to authenticated
  with check (
    customer_user_id = auth.uid()
    and (
      public.is_admin()
      or (status = 'new' and coalesce(contacts_consent, false) = false)
    )
  );

-- Меняет: заказчик (отмена), исполнитель (статус), админ.
drop policy if exists "leads_update" on public.palanart_leads;
create policy "leads_update" on public.palanart_leads
  for update to authenticated
  using (
    public.is_admin()
    or customer_user_id = auth.uid()
    or profile_id in (select id from public.palanart_profiles where user_id = auth.uid())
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

drop policy if exists "quotes_select" on public.palanart_quotes;
create policy "quotes_select" on public.palanart_quotes
  for select to authenticated
  using (
    public.is_admin()
    or profile_id in (select id from public.palanart_profiles where user_id = auth.uid())
    or lead_id in (select id from public.palanart_leads where customer_user_id = auth.uid())
  );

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
-- 9. Жалобы и обращения (не публичные)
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
-- 10. Уведомления (только адресат и админ)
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

-- local_id: стабильный мост между ID локального кеша и строками облака.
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

-- data jsonb: безпотерьный round-trip.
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

-- Публичное представление каталога: только опубликованные карточки,
-- БЕЗ phone/email/user_id/data/status (п. 1, 4). local_id включён, чтобы
-- sync-слой мог маппить строки облака в локальный кеш.
-- SECURITY INVOKER OFF: аноним читает опубликованные карточки через view
-- (фильтр status='published' в самом view). Прямое чтение palanart_profiles
-- анонимом запрещено RLS.
-- ПУБЛИЧНОЕ ПРЕДСТАВЛЕНИЕ КАТАЛОГА (п. 7, аудит 2.2):
--   * security_invoker = off — запрос выполняется от имени владельца
--     представления (postgres), а не вызывающего. Это НАМЕРЕННО: каталог
--     должен отдавать опубликованные карточки анонимам, чьи прямые
--     SELECT-права на palanart_profiles отсутствуют (RLS).
--   * Владелец: postgres (создаётся DDL-ролью Supabase). Проверка:
--     select pg_get_userbyid(c.relowner) from pg_class c
--      where c.relname = 'palanart_profiles_public';
--   * Возвращаемые поля (только публичные): id, local_id, name, full_name,
--     role, slug, category, city, price_min, price_max, description,
--     photo_url, portfolio, videos, skills, languages, is_vip, vip_until,
--     featured, rating, reviews_count, created_at.
--     НЕ возвращаются: phone, email, user_id, data, status, contacts_*.
--   * Фильтр status = 'published' зашит в само представление.
--   * GRANT: select только anon + authenticated (ниже).
create or replace view public.palanart_profiles_public
with (security_invoker = off)
as
select
  id,
  local_id,
  coalesce(full_name, name) as name,
  coalesce(name, full_name) as full_name,
  role,
  slug, category, city, price_min, price_max, description,
  photo_url, portfolio, videos, skills, languages,
  is_vip, vip_until, featured, rating, reviews_count, created_at
from public.palanart_profiles
where status = 'published';

grant select on public.palanart_profiles_public to anon, authenticated;
revoke all on public.palanart_profiles_public from public;

-- ----------------------------------------------------------------------------
-- 14. Права доступа (GRANT) — без них PostgREST отвечает 401 (code 42501)
-- ----------------------------------------------------------------------------

grant usage on schema public to anon, authenticated, service_role;

-- OAuth-таблицы (palanart_auth_flows, palanart_external_identities) НЕ входят
-- в общий GRANT: их права задаются точечно в секции 12 (REVOKE от клиента +
-- GRANT только service_role), чтобы защита в глубину не затиралась.
grant select, insert, update, delete on
  public.palanart_profiles,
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

-- Явные EXECUTE: сужаем до нужных ролей.
grant execute on function public.is_admin() to anon, authenticated, service_role;
grant execute on function public.current_user_id() to anon, authenticated, service_role;
grant execute on function public.has_lead_to_profile(uuid) to anon, authenticated, service_role;
grant execute on function public.is_profile_owner(uuid) to anon, authenticated, service_role;
grant execute on function public.track_ad_event(uuid, text) to anon, authenticated, service_role;
grant execute on function public.touch_updated_at() to authenticated, service_role;
grant execute on function public.handle_new_customer() to authenticated, service_role;
grant execute on function public.guard_profile_privileged() to authenticated, service_role;
grant execute on function public.guard_lead_status() to authenticated, service_role;

-- П. 10/11: явный REVOKE FROM PUBLIC. В Supabase по умолчанию EXECUTE на
-- функции схемы public открыт роли PUBLIC (включая anon) — это позволяет
-- любому клиенту вызывать SECURITY DEFINER функции через RPC. Сужаем доступ
-- строго до ролей, перечисленных в GRANT выше.
revoke execute on function public.is_admin() from public;
revoke execute on function public.current_user_id() from public;
revoke execute on function public.has_lead_to_profile(uuid) from public;
revoke execute on function public.is_profile_owner(uuid) from public;
revoke execute on function public.track_ad_event(uuid, text) from public;
revoke execute on function public.touch_updated_at() from public;
revoke execute on function public.handle_new_customer() from public;
revoke execute on function public.guard_profile_privileged() from public;
revoke execute on function public.guard_lead_status() from public;

-- ----------------------------------------------------------------------------
-- 15. Storage: медиафайлы (фото/видео портфолио)
--     ЕДИНЫЙ путь: uploads/{uuid_owner}/... (п. 5). Клиент формирует путь
--     как uploads/<auth.uid()>/<kind>/<ts>-<rand>.<ext>.
-- ----------------------------------------------------------------------------

insert into storage.buckets (id, name, public)
values ('palanart-media', 'palanart-media', true)
on conflict (id) do nothing;

-- Чтение: публичное (карточки в каталоге).
drop policy if exists "media_public_read" on storage.objects;
create policy "media_public_read" on storage.objects
  for select to anon, authenticated
  using (bucket_id = 'palanart-media');

-- Запись: только авторизованные, только в СВОЙ каталог uploads/{uid}/... (п. 5).
drop policy if exists "media_owner_write" on storage.objects;
create policy "media_owner_write" on storage.objects
  for insert to authenticated
  with check (
    bucket_id = 'palanart-media'
    and (storage.foldername(name))[1] = 'uploads'
    and (storage.foldername(name))[2] = auth.uid()::text
  );

-- Изменение: только владелец файла (uploads/{uid}/...).
drop policy if exists "media_owner_update" on storage.objects;
create policy "media_owner_update" on storage.objects
  for update to authenticated
  using (
    bucket_id = 'palanart-media'
    and (storage.foldername(name))[1] = 'uploads'
    and (storage.foldername(name))[2] = auth.uid()::text
  );

-- Удаление: только владелец файла (uploads/{uid}/...).
drop policy if exists "media_owner_delete" on storage.objects;
create policy "media_owner_delete" on storage.objects
  for delete to authenticated
  using (
    bucket_id = 'palanart-media'
    and (storage.foldername(name))[1] = 'uploads'
    and (storage.foldername(name))[2] = auth.uid()::text
  );

-- Тестовая таблица-маркер из 2.0: включаем RLS для единообразия.
-- IF EXISTS: в боевой базе Supabase таблицы palanart_test_db НЕТ (она
-- создаётся только local-bootstrap.sql для локальной проверки) — без IF EXISTS
-- миграция падала бы на этой строке (п. 1).
do $$
begin
  if exists (
    select 1 from pg_class c
    join pg_namespace n on n.oid = c.relnamespace
    where n.nspname = 'public' and c.relname = 'palanart_test_db'
  ) then
    execute 'alter table public.palanart_test_db enable row level security';
    raise notice 'palanart_test_db: RLS включён (таблица-маркер найдена)';
  else
    raise notice 'palanart_test_db отсутствует в этой базе — RLS пропущен (нормально для боевой БД)';
  end if;
end $$;

-- ----------------------------------------------------------------------------
-- 4. АВТОМАТИЧЕСКИЕ ПРОВЕРКИ БЕЗОПАСНОСТИ (останавливают транзакцию при сбое)
--    Если любая проверка не пройдена → RAISE EXCEPTION → ROLLBACK → ничего не изменено.
-- ----------------------------------------------------------------------------
do $$
declare
  v_tables int;
  v_policies int;
  v_triggers int;
  v_view_exists bool;
  v_auth_flows_sel bool;
  v_ext_id_sel bool;
begin
  -- 4.1. Критические таблицы созданы
  select count(*) into v_tables from information_schema.tables
   where table_schema = 'public' and table_name in (
     'palanart_profiles','palanart_auth_flows','palanart_external_identities',
     'palanart_leads','palanart_quotes','palanart_reviews','palanart_deals',
     'palanart_admins','palanart_ads','palanart_board_posts','palanart_settings',
     'palanart_availability','palanart_portfolio_items','palanart_customers',
     'palanart_admin_actions'
   );
  if v_tables < 15 then
    raise exception 'MIGRATION CHECK FAILED: найдено только % из 15 критических таблиц (ожидалось 15)', v_tables;
  end if;

  -- 4.2. Публичное представление существует
  select exists(
    select 1 from information_schema.views
    where table_schema = 'public' and table_name = 'palanart_profiles_public'
  ) into v_view_exists;
  if not v_view_exists then
    raise exception 'MIGRATION CHECK FAILED: представление palanart_profiles_public не создано';
  end if;

  -- 4.3. RLS-политики активны (минимум 40 политик для 15+ таблиц)
  select count(*) into v_policies from pg_policy p
  join pg_class c on c.oid = p.polrelid
  join pg_namespace n on n.oid = c.relnamespace
  where n.nspname = 'public' and c.relname like 'palanart_%';
  if v_policies < 40 then
    raise exception 'MIGRATION CHECK FAILED: активных RLS-политик только % (ожидалось >= 40)', v_policies;
  end if;

  -- 4.4. Триггеры активны (минимум 8)
  select count(*) into v_triggers from pg_trigger t
  join pg_class c on c.oid = t.tgrelid
  join pg_namespace n on n.oid = c.relnamespace
  where n.nspname = 'public' and c.relname like 'palanart_%' and not t.tgisinternal;
  if v_triggers < 8 then
    raise exception 'MIGRATION CHECK FAILED: активных триггеров только % (ожидалось >= 8)', v_triggers;
  end if;

  -- 4.5. OAuth-таблицы закрыты от authenticated (REVOKE SELECT)
  select has_table_privilege('authenticated', 'public.palanart_auth_flows', 'SELECT') into v_auth_flows_sel;
  select has_table_privilege('authenticated', 'public.palanart_external_identities', 'SELECT') into v_ext_id_sel;
  if v_auth_flows_sel then
    raise exception 'MIGRATION CHECK FAILED: authenticated всё ещё имеет SELECT на palanart_auth_flows (REVOKE не применён)';
  end if;
  if v_ext_id_sel then
    raise exception 'MIGRATION CHECK FAILED: authenticated всё ещё имеет SELECT на palanart_external_identities (REVOKE не применён)';
  end if;

  -- 4.6. RLS включён на всех palanart_* таблицах
  declare
    v_unprotected int;
  begin
    select count(*) into v_unprotected from pg_class c
    join pg_namespace n on n.oid = c.relnamespace
    where n.nspname = 'public' and c.relname like 'palanart_%'
      and c.relkind = 'r' and not c.relrowsecurity;
    if v_unprotected > 0 then
      raise exception 'MIGRATION CHECK FAILED: % таблиц(а) palanart_* без RLS', v_unprotected;
    end if;
  end;

  raise notice 'MIGRATION CHECKS PASSED: % таблиц, % RLS-политик, % триггеров, view OK, OAuth REVOKE OK, RLS on all tables',
    v_tables, v_policies, v_triggers;
end;
$$;

-- ----------------------------------------------------------------------------
-- 5. ИНФОРМАЦИОННЫЙ ВЫВОД (лог SQL Editor)
-- ----------------------------------------------------------------------------
select table_name from information_schema.tables
 where table_schema = 'public' and table_name like 'palanart_%'
 order by table_name;

select
  count(*) as total_profiles,
  count(user_id) as linked,
  count(*) filter (where user_id is null) as unlinked
from public.palanart_profiles;

select has_table_privilege('authenticated', 'public.palanart_auth_flows', 'SELECT') as auth_flows_select,
       has_table_privilege('authenticated', 'public.palanart_external_identities', 'SELECT') as ext_id_select;

commit;

-- ============================================================================
-- ПОСЛЕ МИГРАЦИИ (в SQL Editor, отдельными запросами):
--   a) Сделать администратора (замените <ADMIN_USER_UUID> на id из
--      Authentication → Users):
--      insert into public.palanart_admins (user_id, email, name)
--      values ('<ADMIN_USER_UUID>', 'admin@palanart.ru', 'Владелец')
--      on conflict (user_id) do update set email = excluded.email, name = excluded.name;
--   b) Проверить: supabase/verify-live.sql (read-only, без удаления пользователей).
--   c) Откат при необходимости: supabase/rollback.sql.
-- ============================================================================
