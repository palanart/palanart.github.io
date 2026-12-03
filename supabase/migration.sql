-- ============================================================================
-- PALANART — MIGRATION 2.0 → 2.1 (боевая база Supabase)
-- ============================================================================
-- Применяется в: Supabase Dashboard → SQL Editor (весь скрипт одной транзакцией).
-- НЕ применяется до независимой проверки.
--
-- СОДЕРЖИМОЕ (по порядку):
--   0. Резервная копия (snapshot) всех существующих таблиц и метаданных
--      политик/триггеров/функций/ограничений — для плана отката.
--   1. Миграция привязки профилей к auth.users (по id, не по email).
--   2. Применение новой схемы (schema.sql) — идемпотентно.
--   3. Создание администратора (заменить <ADMIN_USER_UUID>).
--   4. Контрольные проверки (SELECT) — вывод в лог SQL Editor.
--
-- ВАЖНО:
--   * Скрипт идемпотентен: повторное выполнение безопасно.
--   * Не отключает подтверждение e-mail (настройки Auth не трогаются).
--   * Все изменения не-деструктивны: CREATE TABLE IF NOT EXISTS +
--     ADD COLUMN IF NOT EXISTS + DROP POLICY IF EXISTS + CREATE POLICY.
--   * Существующие PK/FK (id, token_hash, provider+subject) НЕ заменяются.
--
-- ПЛАН ОТКАТА: см. rollback.sql (восстанавливает политики, функции,
-- триггеры, ограничения и данные из snapshot-таблиц).
-- ============================================================================

\set ON_ERROR_STOP on
begin;

-- ----------------------------------------------------------------------------
-- 0.0. ЗАКРЫТАЯ СХЕМА ДЛЯ SNAPSHOT-ТАБЛИЦ (P4)
--      PostgREST (публичный API) отдаёт только схемы из search_path (public),
--      поэтому palanart_backup НЕ видна клиентам. Доступ: postgres и
--      service_role (для Edge Functions при необходимости).
-- ----------------------------------------------------------------------------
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

-- 0.1. Данные существующих таблиц
create table if not exists palanart_backup._mig21_profiles_backup as
select * from public.palanart_profiles;

create table if not exists palanart_backup._mig21_auth_flows_backup as
select * from public.palanart_auth_flows;

create table if not exists palanart_backup._mig21_ext_identities_backup as
select * from public.palanart_external_identities;

-- 0.2. Метаданные: политики RLS (для восстановления)
create table if not exists palanart_backup._mig21_policies_backup (
  table_name text not null,
  policy_name text not null,
  cmd text not null,           -- SELECT/INSERT/UPDATE/DELETE
  roles text not null,
  qual text,                   -- USING (...)
  with_check text,             -- WITH CHECK (...)
  primary key (table_name, policy_name)
);

insert into palanart_backup._mig21_policies_backup
  (table_name, policy_name, cmd, roles, qual, with_check)
select
  n.nspname || '.' || c.relname as table_name,
  p.polname as policy_name,
  case p.polcmd
    when 'r' then 'SELECT'
    when 'a' then 'INSERT'
    when 'w' then 'UPDATE'
    when 'd' then 'DELETE'
    else 'UNKNOWN'
  end as cmd,
  (select string_agg(r.rolname, ',' order by r.rolname)
     from pg_roles r
    where r.oid = any(p.polroles)) as roles,
  pg_get_expr(p.polqual, p.polrelid) as qual,
  pg_get_expr(p.polwithcheck, p.polrelid) as with_check
from pg_policy p
join pg_class c on c.oid = p.polrelid
join pg_namespace n on n.oid = c.relnamespace
where n.nspname = 'public'
  and c.relname like 'palanart_%'
on conflict (table_name, policy_name) do update set
  cmd = excluded.cmd,
  roles = excluded.roles,
  qual = excluded.qual,
  with_check = excluded.with_check;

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
  and not t.tgisinternal
on conflict (table_name, trigger_name) do update set
  definition = excluded.definition;

-- 0.4. Метаданные: функции (для восстановления)
create table if not exists palanart_backup._mig21_functions_backup (
  function_name text not null primary key,
  definition text not null
);

insert into palanart_backup._mig21_functions_backup (function_name, definition)
select
  n.nspname || '.' || p.proname || '(' || pg_get_function_identity_arguments(p.oid) || ')' as function_name,
  pg_get_functiondef(p.oid) as definition
from pg_proc p
join pg_namespace n on n.oid = p.pronamespace
where n.nspname = 'public'
  and (p.proname like '%palanart%' or p.proname in ('is_admin','has_lead_to_profile','is_profile_owner','current_user_id','touch_updated_at','guard_vip_fields','guard_profile_privileged'))
on conflict (function_name) do update set
  definition = excluded.definition;

-- 0.5. Метаданные: ограничения (для восстановления)
create table if not exists palanart_backup._mig21_constraints_backup (
  table_name text not null,
  constraint_name text not null,
  constraint_type text not null,
  definition text not null,
  primary key (table_name, constraint_name)
);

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
  and c.relname like 'palanart_%'
on conflict (table_name, constraint_name) do update set
  constraint_type = excluded.constraint_type,
  definition = excluded.definition;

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
-- 2. ПРИМЕНЕНИЕ НОВОЙ СХЕМЫ (schema.sql)
-- ----------------------------------------------------------------------------
-- Выполняется как отдельный шаг в SQL Editor (файл supabase/schema.sql).
-- Здесь — только явные шаги миграции. schema.sql идемпотентен и содержит:
--   * CREATE TABLE IF NOT EXISTS (сохраняет существующие PK/FK);
--   * ADD COLUMN IF NOT EXISTS (доводит до нужных колонок);
--   * DROP POLICY IF EXISTS + CREATE POLICY (заменяет старые политики);
--   * CREATE OR REPLACE FUNCTION (обновляет функции);
--   * DROP TRIGGER IF EXISTS + CREATE TRIGGER (обновляет триггеры);
--   * GRANT (исправляет 401 code 42501).
--
-- ВАЖНО: выполните supabase/schema.sql ПОСЛЕ этого блока (шаг 1 уже создал
-- колонку user_id, схема её использует).

-- ----------------------------------------------------------------------------
-- 3. СОЗДАНИЕ АДМИНИСТРАТОРА
-- ----------------------------------------------------------------------------
-- Замените <ADMIN_USER_UUID> на id из Authentication → Users (ваш аккаунт).
-- Первый админ создаётся service_role (обход RLS).
-- insert into public.palanart_admins (user_id, email, name)
-- values ('<ADMIN_USER_UUID>', 'admin@palanart.ru', 'Владелец')
-- on conflict (user_id) do update set email = excluded.email, name = excluded.name;

-- ----------------------------------------------------------------------------
-- 4. КОНТРОЛЬНЫЕ ПРОВЕРКИ (вывод в лог SQL Editor)
-- ----------------------------------------------------------------------------
-- 4.1. Таблицы созданы
select table_name from information_schema.tables
 where table_schema = 'public' and table_name like 'palanart_%'
 order by table_name;

-- 4.2. Публичное представление создано (после применения schema.sql)
select table_name as view_name from information_schema.views
 where table_schema = 'public' and table_name = 'palanart_profiles_public';

-- 4.3. Политики RLS активны
select count(*) as active_rls_policies
from pg_policy p
join pg_class c on c.oid = p.polrelid
join pg_namespace n on n.oid = c.relnamespace
where n.nspname = 'public' and c.relname like 'palanart_%';

-- 4.4. Триггеры активны
select count(*) as active_triggers
from pg_trigger t
join pg_class c on c.oid = t.tgrelid
join pg_namespace n on n.oid = c.relnamespace
where n.nspname = 'public' and c.relname like 'palanart_%' and not t.tgisinternal;

-- 4.5. Привязка профилей
select
  count(*) as total,
  count(user_id) as linked,
  count(*) filter (where user_id is null) as unlinked
from public.palanart_profiles;

commit;

-- ============================================================================
-- ПОСЛЕ МИГРАЦИИ:
--   a) Проверьте тесты: supabase/test-rls.sql (локально) или
--      supabase/tests-rql.md (в боевой базе через REST API).
--   b) Убедитесь, что подтверждение e-mail ВКЛЮЧЕНО (Authentication → Providers).
--   c) Подключите SMTP (Authentication → SMTP Settings) — отдельно.
--   d) При откате: supabase/rollback.sql (восстанавливает из _mig21_*_backup).
-- ============================================================================
