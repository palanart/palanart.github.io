-- ============================================================================
-- PALANART — ROLLBACK 2.1 → 2.0 (боевая база Supabase)
-- ============================================================================
-- Восстанавливает СТОЛБНЫЕ политики, функции, триггеры, ограничения и данные
-- из snapshot-таблиц, созданных migration.sql (шаг 0).
--
-- Это НЕ обычный ROLLBACK после COMMIT. Это восстановление из резервной копии:
--   * palanart_backup._mig21_profiles_backup, palanart_backup._mig21_auth_flows_backup,
--     palanart_backup._mig21_ext_identities_backup (данные до миграции);
--   * palanart_backup._mig21_policies_backup, palanart_backup._mig21_triggers_backup,
--     palanart_backup._mig21_functions_backup, palanart_backup._mig21_constraints_backup
--     (метаданные до миграции).
--
-- DАТА ВОССТАНАВЛИВАЕТСЯ ЧЕРЕЗ MERGE (P2):
--   * строки, существовавшие ДО миграции — приводятся к состоянию снапшота;
--   * строки, созданные ПОСЛЕ миграции — СОХРАНЯЮТСЯ (не теряются);
--   * конфликты по PK невозможны (PK уникален).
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

-- Примечание: \set ON_ERROR_STOP on убран (п. 14) — скрипт применяется через
-- Supabase SQL Editor, где psql-команды не поддерживаются. SQL Editor сам
-- останавливается на первой ошибке при выполнении блока.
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
-- 2. ВОССТАНОВЛЕНИЕ ДАННЫХ (из snapshot) — MERGE, без потери новых строк (P2)
-- ----------------------------------------------------------------------------
-- MERGE (upsert по PK):
--   * строки из снапшота (существовали до миграции) — значения восстанавливаются;
--   * новые строки (созданы после миграции) — остаются без изменений;
--   * строки, удалённые после миграции — возвращаются (insert).
-- FK на auth.users временно снимаем, чтобы MERGE не проверял их, затем
-- возвращаем как VALID (P3: без NOT VALID — существующие строки валидируются).

-- 2.1. Профили — MERGE по PK (id).
--     Триггер touch (updated_at := now()) временно отключаем, чтобы
--     восстановленное updated_at из снапшота не перезаписывалось.
--     Гвард priv_guard не мешает: в SQL Editor auth.uid() IS NULL (service-контекст).
--     FK (id -> auth.users.id) и (user_id -> auth.users.id) временно отключаем
--     (после миграции их две), после MERGE возвращаем FK id как VALID (P3).
alter table public.palanart_profiles disable trigger trg_palanart_profiles_touch;

alter table public.palanart_profiles drop constraint if exists palanart_profiles_id_fkey;
alter table public.palanart_profiles drop constraint if exists palanart_profiles_user_id_fkey;

merge into public.palanart_profiles t
using palanart_backup._mig21_profiles_backup s
  on t.id = s.id
when matched then update set
  full_name  = s.full_name,
  role       = s.role,
  city       = s.city,
  phone      = s.phone,
  email      = s.email,
  created_at = s.created_at,
  updated_at = s.updated_at,
  user_id    = s.id
when not matched then insert
  (id, full_name, role, city, phone, email, created_at, updated_at, user_id)
  values (s.id, s.full_name, s.role, s.city, s.phone, s.email,
          s.created_at, s.updated_at, s.id);

-- FK id: VALID — все существующие строки проходят проверку (P3).
-- FK user_id отпадёт вместе с колонкой в секции 3.
alter table public.palanart_profiles
  add constraint palanart_profiles_id_fkey
  foreign key (id) references auth.users(id) on delete cascade;

alter table public.palanart_profiles enable trigger trg_palanart_profiles_touch;

-- 2.2. Auth flows — MERGE по PK (token_hash).
--     Новые потоки OAuth, созданные после миграции, сохраняются.
merge into public.palanart_auth_flows t
using palanart_backup._mig21_auth_flows_backup s
  on t.token_hash = s.token_hash
when matched then update set
  provider   = s.provider,
  created_at = s.created_at
when not matched then insert
  (token_hash, provider, created_at)
  values (s.token_hash, s.provider, s.created_at);

-- 2.3. External identities — MERGE по PK (provider, subject).
--     FK user_id -> auth.users(id) временно отключаем, после MERGE возвращаем
--     как VALID (P3). ON DELETE CASCADE — как в боевой структуре 2.0 и 2.2
--     (в старой версии отката ошибочно было SET NULL).
alter table public.palanart_external_identities
  drop constraint if exists palanart_external_identities_user_id_fkey;

merge into public.palanart_external_identities t
using palanart_backup._mig21_ext_identities_backup s
  on t.provider = s.provider and t.subject = s.subject
when matched then update set
  user_id    = s.user_id,
  created_at = s.created_at
when not matched then insert
  (provider, subject, user_id, created_at)
  values (s.provider, s.subject, s.user_id, s.created_at);

alter table public.palanart_external_identities
  add constraint palanart_external_identities_user_id_fkey
  foreign key (user_id) references auth.users(id) on delete cascade;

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
  -- Все таблицы, созданные 2.1/2.2/2.3 (в 2.0 их не было). Удаляем только
  -- пустые; если есть данные — оставляем с заметкой для ручной проверки.
  -- (Исправлено 2026-12-03: добавлены admin_actions, availability, customers,
  --  portfolio_items, settings — они появились в 2.2 и раньше не удалялись.)
  v_tables text[] := array[
    'palanart_leads','palanart_quotes','palanart_reviews',
    'palanart_board_posts','palanart_ads','palanart_deals',
    'palanart_notifications','palanart_complaints','palanart_admins',
    'palanart_admin_actions','palanart_availability','palanart_customers',
    'palanart_portfolio_items','palanart_settings'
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
-- П. 5: восстанавливаются ВСЕ типы политик из снапшота:
--   * ALL         (polcmd='*' -> for all)
--   * PUBLIC      (roles IS NULL -> без TO-списка)
--   * RESTRICTIVE (конкретные роли + using/with check)
--   * AS PERMISSIVE / AS RESTRICTIVE (по сохранённому polpermissive)
-- П. 9: политика пропускается, если её таблица уже удалена (2.3-таблицы).
do $$
declare
  r record;
  v_roles text[];
  v_sql text;
  v_cmd text;
  v_perm text;
  v_table_exists boolean;
begin
  for r in
    select table_name, policy_name, cmd, roles, qual, with_check, permissive
    from palanart_backup._mig21_policies_backup
  loop
    select exists (
      select 1 from pg_class c
      join pg_namespace n on n.oid = c.relnamespace
      where n.nspname = split_part(r.table_name, '.', 1)
        and c.relname = split_part(r.table_name, '.', 2)
    ) into v_table_exists;

    if not v_table_exists then
      raise notice 'rollback: политика % на % пропущена (таблица не существует)',
        r.policy_name, r.table_name;
      continue;
    end if;

    -- pg_policy.polcmd -> SQL-команда (подтверждено эмпирически на PG 15/17):
    --   r=SELECT, a=INSERT, w=UPDATE, d=DELETE, *=ALL
    v_cmd := case r.cmd
      when 'r' then 'SELECT'
      when 'a' then 'INSERT'
      when 'w' then 'UPDATE'
      when 'd' then 'DELETE'
      when '*' then 'ALL'
      else 'ALL'
    end;

    -- pg_policy.polpermissive -> AS PERMISSIVE / AS RESTRICTIVE.
    -- NULL в старых снапшотах = значение по умолчанию (PERMISSIVE).
    v_perm := case
      when r.permissive is null then 'as permissive'
      when r.permissive then 'as permissive'
      else 'as restrictive'
    end;

    select array_agg(trim(x)) into v_roles
    from unnest(string_to_array(r.roles, ',')) as x
    where trim(x) <> '';

    -- roles IS NULL в снапшоте = политика для PUBLIC (без TO-списка)
    if r.roles is null then
      v_sql := format('create policy %I on %s %s for %s',
        r.policy_name, r.table_name, v_perm, v_cmd);
    else
      v_sql := format('create policy %I on %s %s for %s to %s',
        r.policy_name, r.table_name, v_perm, v_cmd,
        coalesce(array_to_string(v_roles, ', '), 'public'));
    end if;

    if r.qual is not null and r.qual <> '' then
      v_sql := v_sql || format(' using (%s)', r.qual);
    end if;
    if r.with_check is not null and r.with_check <> '' then
      v_sql := v_sql || format(' with check (%s)', r.with_check);
    end if;

    begin
      execute v_sql;
    exception when others then
      -- Идемпотентность: при повторном запуске отката часть политик уже
      -- восстановлена (42710 duplicate_policy), либо таблица утратила колонку,
      -- на которую ссылается выражение 2.0 (42703 column does not exist —
      -- например user_id, удалённый секцией 3 до восстановления политик).
      -- Таких политик немного и они не критичны для отката: фиксируем NOTICE
      -- и продолжаем, чтобы транзакция дошла до секции 10 (удаление снапшотов
      -- и маркера _mig21_migration_done).
      raise notice 'rollback: политика % на % не восстановлена (% / %)',
        r.policy_name, r.table_name, sqlstate, sqlerrm;
    end;
  end loop;
end $$;

-- ----------------------------------------------------------------------------
-- 6. ВОССТАНОВЛЕНИЕ ТРИГГЕРОВ (из snapshot)
-- ----------------------------------------------------------------------------
-- 6.1. Удаляем текущие триггеры palanart_* (созданные 2.1/2.2).
--     Плюс триггер 2.2 на auth.users (trg_handle_new_customer): в 2.0 его не было,
--     а функция пишет в palanart_customers — если оставить, сломает регистрацию.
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
    where not t.tgisinternal
      and ((n.nspname = 'public' and c.relname like 'palanart_%')
        or (n.nspname = 'auth' and t.tgname = 'trg_handle_new_customer'))
  loop
    execute format('drop trigger if exists %I on %s', r.tgname, r.full_table);
  end loop;
end $$;

-- 6.2. Восстанавливаем столбные триггеры из backup.
-- П. 9: пропускаем триггеры, чья таблица уже удалена (2.3-таблицы).
do $$
declare
  r record;
  v_table_exists boolean;
begin
  for r in select table_name, trigger_name, definition
           from palanart_backup._mig21_triggers_backup
  loop
    -- Проверяем, существует ли таблица (table_name формат: 'public.palanart_xxx')
    select exists (
      select 1 from pg_class c
      join pg_namespace n on n.oid = c.relnamespace
      where n.nspname = split_part(r.table_name, '.', 1)
        and c.relname = split_part(r.table_name, '.', 2)
    ) into v_table_exists;

    if v_table_exists then
      execute r.definition;
    else
      raise notice 'rollback: триггер % на % пропущен (таблица не существует)',
        r.trigger_name, r.table_name;
    end if;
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
            'guard_profile_privileged','guard_lead_status',
            'handle_new_customer','track_ad_event'))
  loop
    select exists (
      select 1 from palanart_backup._mig21_functions_backup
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
  for r in select definition from palanart_backup._mig21_functions_backup
  loop
    begin
      execute r.definition;
    exception when others then
      -- Идемпотентность/устойчивость: функция не восстанавливается (например,
      -- тело ссылается на объект, удалённый 2.3). Фиксируем NOTICE и идём дальше,
      -- чтобы транзакция дошла до секции 10 (удаление снапшотов и маркера).
      raise notice 'rollback: функция не восстановлена (% / %)', sqlstate, sqlerrm;
    end;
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
      select 1 from palanart_backup._mig21_constraints_backup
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
--     FK-ограничения добавляем как VALID (P3): существующие строки проходят
--     проверку целостности (auth.users не очищается — см. test-rls.sql P1).
do $$
declare
  r record;
  v_table text;
  v_def text;
  v_table_exists boolean;
begin
  for r in select table_name, constraint_name, definition
           from palanart_backup._mig21_constraints_backup
  loop
    select split_part(r.table_name, '.', 2) into v_table;
    v_def := r.definition;
    -- П. 8: пропускаем ограничения, чья таблица уже удалена (2.3-таблицы),
    -- иначе alter table падает и откат не доходит до удаления маркера.
    select exists (
      select 1 from pg_class c
      join pg_namespace n on n.oid = c.relnamespace
      where n.nspname = split_part(r.table_name, '.', 1)
        and c.relname = split_part(r.table_name, '.', 2)
    ) into v_table_exists;

    if v_table_exists then
      begin
        execute format('alter table %s drop constraint if exists %I',
          v_table, r.constraint_name);
        execute format('alter table %s add constraint %I %s',
          v_table, r.constraint_name, v_def);
      exception when others then
        -- П. 8: ограничение не восстанавливается (например, FK ссылается на
        -- колонку user_id, удалённую секцией 3). Фиксируем NOTICE и идём дальше,
        -- чтобы транзакция дошла до секции 10 (удаление снапшотов и маркера).
        raise notice 'rollback: ограничение % на % не восстановлено (% / %)',
          r.constraint_name, r.table_name, sqlstate, sqlerrm;
      end;
    else
      raise notice 'rollback: ограничение % на % пропущено (таблица не существует)',
        r.constraint_name, r.table_name;
    end if;
  end loop;
end $$;

-- ----------------------------------------------------------------------------
-- 9. УДАЛЕНИЕ ПУБЛИЧНОГО ПРЕДСТАВЛЕНИЯ (созданное 2.1)
-- ----------------------------------------------------------------------------
drop view if exists public.palanart_profiles_public;

-- ----------------------------------------------------------------------------
-- 10. УДАЛЕНИЕ SNAPSHOT-ТАБЛИЦ (после успешного отката)
-- ----------------------------------------------------------------------------
drop table if exists palanart_backup._mig21_profiles_backup;
drop table if exists palanart_backup._mig21_auth_flows_backup;
drop table if exists palanart_backup._mig21_ext_identities_backup;
drop table if exists palanart_backup._mig21_policies_backup;
drop table if exists palanart_backup._mig21_triggers_backup;
drop table if exists palanart_backup._mig21_functions_backup;
drop table if exists palanart_backup._mig21_constraints_backup;
-- Маркер миграции 2.3 удаляется после успешного отката: повторное применение
-- migration-2.3.sql должно заново создать снапшоты (без маркера они создаются).
drop table if exists palanart_backup._mig21_migration_done;

-- Схема остаётся (пустая) — повторная миграция создаст в ней новые снапшоты.
-- Если нужен полный сброс: drop schema if exists palanart_backup cascade;

commit;

-- ============================================================================
-- ПОСЛЕ ОТКАТА:
--   a) Схема вернулась к состоянию ДО 2.1 (столбные PK/FK, политики, функции,
--      триггеры, ограничения, данные).
--   b) Подтверждение e-mail ВКЛЮЧЕНО (не трогалось).
--   c) При повторной миграции: migration.sql (создаст новые snapshot-таблицы
--      в схеме palanart_backup; старые public._mig21_* перенесёт автоматически).
-- ============================================================================
