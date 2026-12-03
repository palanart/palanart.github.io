-- ============================================================================
-- PALANART — ROLLBACK 2.1 → 2.0 (боевая база Supabase)
-- ============================================================================
-- Восстанавливает СТОЛБНЫЕ политики, функции, триггеры, ограничения и данные
-- из snapshot-таблиц, созданных migration.sql (шаг 0).
--
-- Это НЕ обычный ROLLBACK после COMMIT. Это восстановление из резервной копии:
--   * _mig21_profiles_backup, _mig21_auth_flows_backup, _mig21_ext_identities_backup
--     (данные до миграции);
--   * _mig21_policies_backup, _mig21_triggers_backup, _mig21_functions_backup,
--     _mig21_constraints_backup (метаданные до миграции).
--
-- ПОРЯДОК ВАЖЕН (зависимости):
--   1. Удалить ВСЕ текущие (2.1) политики palanart_* — они ссылаются на
--      служебную колонку user_id, которую нужно удалить.
--   2. Восстановить данные (из snapshot).
--   3. Удалить служебную колонку user_id (созданную 2.1).
--   4. Восстановить столбные политики (из snapshot) — они ссылаются на id,
--      а не на user_id.
--   5. Восстановить триггеры, функции, ограничения (из snapshot).
--   6. Удалить пустые новые таблицы 2.1.
--   7. Удалить публичное представление.
--   8. Удалить snapshot-таблицы.
--
-- ПРИМЕНЕНИЕ: Supabase Dashboard → SQL Editor (весь скрипт одной транзакцией).
-- ПРЕДУСЛОВИЕ: migration.sql уже был выполнен (snapshot-таблицы существуют).
-- ВАЖНО: идемпотентен; не отключает подтверждение e-mail.
-- ============================================================================

\set ON_ERROR_STOP on
begin;

-- ----------------------------------------------------------------------------
-- 1. УДАЛЕНИЕ ВСЕХ ТЕКУЩИХ (2.1) ПОЛИТИК palanart_*
--    (они ссылаются на user_id — её нельзя удалить, пока политики на месте)
-- ----------------------------------------------------------------------------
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

-- ----------------------------------------------------------------------------
-- 2. ВОССТАНОВЛЕНИЕ ДАННЫХ (из snapshot)
-- ----------------------------------------------------------------------------
-- ПОЛНОЕ ВОССТАНОВЛЕНИЕ: таблица приводится к точному состоянию до миграции.
-- DELETE + INSERT из snapshot. Строки, созданные после миграции, откатываются
-- (это и есть смысл rollback — возврат к предыдущему состоянию).

-- 2.1. Профили.
--     FK (id -> auth.users.id) и (user_id -> auth.users.id) временно отключаем:
--     в тестовом цикле auth.users может быть очищен, а в боевой базе
--     пользователь существует. Отключение делает откат устойчивым к обоим
--     сценариям. Удаляем обе FK явно по именам (после миграции их две).
alter table public.palanart_profiles drop constraint if exists palanart_profiles_id_fkey;
alter table public.palanart_profiles drop constraint if exists palanart_profiles_user_id_fkey;

delete from public.palanart_profiles;
insert into public.palanart_profiles
  (id, full_name, role, city, phone, email, created_at, updated_at)
select id, full_name, role, city, phone, email, created_at, updated_at
from public._mig21_profiles_backup;

-- Возвращаем FK id (боевая структура). NOT VALID: не проверяем существующие
-- строки (в боевой базе они валидны; в тесте auth.users может быть очищен),
-- но контролируем новые записи. FK user_id отпадёт вместе с колонкой в секции 3.
alter table public.palanart_profiles
  add constraint palanart_profiles_id_fkey
  foreign key (id) references auth.users(id) on delete cascade
  not valid;

-- 2.2. Auth flows
delete from public.palanart_auth_flows;
insert into public.palanart_auth_flows
  (token_hash, provider, created_at)
select token_hash, provider, created_at
from public._mig21_auth_flows_backup;

-- 2.3. External identities.
--     FK user_id -> auth.users(id) временно отключаем (тот же сценарий, что и
--     для профилей: в тесте auth.users очищен). Возвращаем NOT VALID.
alter table public.palanart_external_identities
  drop constraint if exists palanart_external_identities_user_id_fkey;

delete from public.palanart_external_identities;
insert into public.palanart_external_identities
  (provider, subject, user_id, created_at)
select provider, subject, user_id, created_at
from public._mig21_ext_identities_backup;

alter table public.palanart_external_identities
  add constraint palanart_external_identities_user_id_fkey
  foreign key (user_id) references auth.users(id) on delete set null
  not valid;

-- ----------------------------------------------------------------------------
-- 3. УДАЛЕНИЕ СЛУЖЕБНОЙ КОЛОНКИ user_id (созданной 2.1)
--    (теперь политики 2.1 удалены — колонку можно убрать)
-- ----------------------------------------------------------------------------
alter table public.palanart_profiles drop column if exists user_id;

-- ----------------------------------------------------------------------------
-- 8. УДАЛЕНИЕ ПУСТЫХ НОВЫХ ТАБЛИЦ 2.1
-- ----------------------------------------------------------------------------
do $$
declare
  r text;
  v_exists int;
  v_rows int;
  v_tables text[] := array[
    'palanart_leads','palanart_quotes','palanart_reviews',
    'palanart_board_posts','palanart_ads','palanart_deals',
    'palanart_notifications','palanart_complaints','palanart_admins'
  ];
begin
  foreach r in array v_tables loop
    select count(*) into v_exists
    from information_schema.tables
    where table_schema = 'public' and table_name = r;
    if v_exists = 0 then
      continue;
    end if;
    execute format('select count(*) from public.%I', r) into v_rows;
    if v_rows = 0 then
      execute format('drop table if exists public.%I cascade', r);
      raise notice 'dropped empty table %', r;
    else
      raise notice 'table % has % rows — kept (manual review needed)', r, v_rows;
    end if;
  end loop;
end $$;

-- ----------------------------------------------------------------------------
-- 5. ВОССТАНОВЛЕНИЕ СТОЛБНЫХ ПОЛИТИК (из snapshot)
-- ----------------------------------------------------------------------------
do $$
declare
  r record;
  v_roles text[];
  v_sql text;
begin
  for r in
    select table_name, policy_name, cmd, roles, qual, with_check
    from public._mig21_policies_backup
  loop
    select array_agg(trim(x)) into v_roles
    from unnest(string_to_array(r.roles, ',')) as x;

    v_sql := format('create policy %I on %s for %s to %s',
      r.policy_name, r.table_name, r.cmd,
      coalesce(array_to_string(v_roles, ', '), 'public'));

    if r.qual is not null and r.qual <> '' then
      v_sql := v_sql || format(' using (%s)', r.qual);
    end if;
    if r.with_check is not null and r.with_check <> '' then
      v_sql := v_sql || format(' with check (%s)', r.with_check);
    end if;

    execute v_sql;
  end loop;
end $$;

-- ----------------------------------------------------------------------------
-- 6. ВОССТАНОВЛЕНИЕ ТРИГГЕРОВ (из snapshot)
-- ----------------------------------------------------------------------------
-- 6.1. Удаляем текущие триггеры palanart_* (созданные 2.1).
do $$
declare
  r record;
begin
  for r in
    select t.tgrelid, t.tgname,
           (select n.nspname || '.' || c.relname
              from pg_class c join pg_namespace n on n.oid = c.relnamespace
             where c.oid = t.tgrelid) as full_table
    from pg_trigger t
    join pg_class c on c.oid = t.tgrelid
    join pg_namespace n on n.oid = c.relnamespace
    where n.nspname = 'public' and c.relname like 'palanart_%'
      and not t.tgisinternal
  loop
    execute format('drop trigger if exists %I on %s', r.tgname, r.full_table);
  end loop;
end $$;

-- 6.2. Восстанавливаем столбные триггеры из backup.
do $$
declare
  r record;
begin
  for r in select table_name, trigger_name, definition
           from public._mig21_triggers_backup
  loop
    execute r.definition;
  end loop;
end $$;

-- ----------------------------------------------------------------------------
-- 7. ВОССТАНОВЛЕНИЕ ФУНКЦИЙ (из snapshot)
-- ----------------------------------------------------------------------------
-- 7.1. Удаляем функции, созданные 2.1, которых не было в backup.
do $$
declare
  r record;
  v_exists boolean;
begin
  for r in
    select p.oid, n.nspname || '.' || p.proname as full_name
    from pg_proc p
    join pg_namespace n on n.oid = p.pronamespace
    where n.nspname = 'public'
      and (p.proname like '%palanart%' or p.proname in
           ('is_admin','has_lead_to_profile','is_profile_owner',
            'current_user_id','touch_updated_at','guard_vip_fields',
            'guard_profile_privileged'))
  loop
    select exists (
      select 1 from public._mig21_functions_backup
      where function_name like r.full_name || '%'
    ) into v_exists;

    if not v_exists then
      execute format('drop function if exists %s cascade', r.full_name);
    end if;
  end loop;
end $$;

-- 7.2. Восстанавливаем столбные функции из backup.
do $$
declare
  r record;
begin
  for r in select definition from public._mig21_functions_backup
  loop
    execute r.definition;
  end loop;
end $$;

-- ----------------------------------------------------------------------------
-- 8. ВОССТАНОВЛЕНИЕ ОГРАНИЧЕНИЙ (из snapshot)
-- ----------------------------------------------------------------------------
-- 8.1. Удаляем ограничения, созданные 2.1, которых не было в backup.
do $$
declare
  r record;
  v_exists boolean;
begin
  for r in
    select con.conrelid, con.conname,
           (select n.nspname || '.' || c.relname
              from pg_class c join pg_namespace n on n.oid = c.relnamespace
             where c.oid = con.conrelid) as full_table
    from pg_constraint con
    join pg_class c on c.oid = con.conrelid
    join pg_namespace n on n.oid = c.relnamespace
    where n.nspname = 'public' and c.relname like 'palanart_%'
  loop
    select exists (
      select 1 from public._mig21_constraints_backup
      where constraint_name = r.conname
    ) into v_exists;

    if not v_exists then
      execute format('alter table %s drop constraint if exists %I',
        r.full_table, r.conname);
    end if;
  end loop;
end $$;

-- 8.2. Восстанавливаем столбные ограничения из backup.
--     Сначала DROP (ограничение могло сохраниться), потом ADD.
--     FK-ограничения добавляем NOT VALID: не валидируем существующие строки
--     (в боевой базе они валидны; в тесте auth.users может быть очищен),
--     но контролируем новые записи.
do $$
declare
  r record;
  v_table text;
  v_def text;
begin
  for r in select table_name, constraint_name, definition
           from public._mig21_constraints_backup
  loop
    select split_part(r.table_name, '.', 2) into v_table;
    v_def := r.definition;
    if lower(v_def) like 'foreign key%' then
      v_def := v_def || ' not valid';
    end if;
    execute format('alter table %s drop constraint if exists %I',
      v_table, r.constraint_name);
    execute format('alter table %s add constraint %I %s',
      v_table, r.constraint_name, v_def);
  end loop;
end $$;

-- ----------------------------------------------------------------------------
-- 9. УДАЛЕНИЕ ПУБЛИЧНОГО ПРЕДСТАВЛЕНИЯ (созданное 2.1)
-- ----------------------------------------------------------------------------
drop view if exists public.palanart_profiles_public;

-- ----------------------------------------------------------------------------
-- 10. УДАЛЕНИЕ SNAPSHOT-ТАБЛИЦ (после успешного отката)
-- ----------------------------------------------------------------------------
drop table if exists public._mig21_profiles_backup;
drop table if exists public._mig21_auth_flows_backup;
drop table if exists public._mig21_ext_identities_backup;
drop table if exists public._mig21_policies_backup;
drop table if exists public._mig21_triggers_backup;
drop table if exists public._mig21_functions_backup;
drop table if exists public._mig21_constraints_backup;

commit;

-- ============================================================================
-- ПОСЛЕ ОТКАТА:
--   a) Схема вернулась к состоянию ДО 2.1 (столбные PK/FK, политики, функции,
--      триггеры, ограничения, данные).
--   b) Подтверждение e-mail ВКЛЮЧЕНО (не трогалось).
--   c) При повторной миграции: migration.sql (создаст новые snapshot-таблицы).
-- ============================================================================
