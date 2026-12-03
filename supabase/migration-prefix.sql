-- ============================================================================
-- PALANART — MIGRATION 2.0 → 2.2 (atomic source) (боевая база Supabase)
-- ============================================================================
-- Применяется в: Supabase Dashboard → SQL Editor (весь скрипт одной транзакцией).
-- НЕ применяется до независимой проверки.
--
-- СОДЕРЖИМОЕ (по порядку):
--   0. Резервная копия (snapshot) всех существующих таблиц и метаданных
--      политик/триггеров/функций/ограничений — для плана отката.
--   1. Миграция привязки профилей к auth.users (по id, не по email).
--   2. Применение новой схемы (schema.sql) — идемпотентно.
--   3. Контрольные проверки перед единственным COMMIT.
-- Администратор назначается отдельно после проверки UUID владельца.
--
-- ВАЖНО:
--   * Повторный запуск этой версии блокируется: снимок нельзя перезаписывать.
--   * Не отключает подтверждение e-mail (настройки Auth не трогаются).
--   * Все изменения не-деструктивны: CREATE TABLE IF NOT EXISTS +
--     ADD COLUMN IF NOT EXISTS + DROP POLICY IF EXISTS + CREATE POLICY.
--   * Существующие PK/FK (id, token_hash, provider+subject) НЕ заменяются.
--
-- ПЛАН ОТКАТА: rollback.sql восстанавливает контроль доступа и триггеры,
-- сохраняя все текущие строки, новые столбцы и ограничения. Данные из
-- снимков не перезаписывают новые изменения. См. ROLLBACK-PLAN.md.
-- ============================================================================



-- ----------------------------------------------------------------------------
-- 0.0. ЗАКРЫТАЯ СХЕМА ДЛЯ SNAPSHOT-ТАБЛИЦ (P4)
--      Не добавлять palanart_backup в Exposed Schemas Data API.
--      Дополнительно USAGE и права на таблицы отозваны у клиентов.
-- ----------------------------------------------------------------------------
create schema if not exists palanart_backup;
revoke all on schema palanart_backup from public, anon, authenticated;
grant usage on schema palanart_backup to postgres, service_role;

-- Immutable baseline. A repeated run must fail before changing policies or data.
select pg_advisory_xact_lock(72222026);
do $$ begin
  if to_regclass('palanart_roles_private.account_roles') is not null then
    raise exception 'PALANART: role baseline already exists; preserve and review it before this release';
  end if;
  if exists(select 1 from pg_class c join pg_namespace n on n.oid=c.relnamespace
    where n.nspname in ('public','palanart_backup') and c.relname like '\_mig21\_%' escape '\') then
    raise exception 'PALANART: older snapshot exists; preserve and review it before this release';
  end if;
end $$;
create table if not exists palanart_backup._mig22_checkpoint (
  id integer primary key check (id=1), captured_at timestamptz not null default now(),
  applied_at timestamptz, rolled_back_at timestamptz
);
do $$ begin
  if exists(select 1 from palanart_backup._mig22_checkpoint) then
    raise exception 'PALANART: baseline already exists; do not overwrite backups or rerun this release';
  end if;
end $$;
insert into palanart_backup._mig22_checkpoint(id) values(1);
-- Lock Auth first: an in-flight Auth insert may itself write a profile.
-- Taking profile locks first could deadlock against CREATE TRIGGER on Auth.
lock table auth.users in share row exclusive mode;
lock table public.palanart_profiles, public.palanart_auth_flows,
  public.palanart_external_identities in share row exclusive mode;
do $$ declare r record; begin
  for r in select c.oid::regclass::text as table_name
    from pg_class c join pg_namespace n on n.oid=c.relnamespace
    where n.nspname='public' and c.relname like 'palanart\_%' escape '\'
      and c.relkind='r' order by c.oid
  loop execute format('lock table %s in share row exclusive mode',r.table_name); end loop;
end $$;

-- All PALANART rows, not just a subset of OAuth columns. Retained after rollback.
create table palanart_backup._mig22_relations as
select c.oid::regclass::text as table_name, c.relkind, c.relrowsecurity, c.relforcerowsecurity
from pg_class c join pg_namespace n on n.oid=c.relnamespace
where n.nspname='public' and c.relname like 'palanart\_%' escape '\'
  and c.relkind in ('r','v');
create table palanart_backup._mig22_rows (table_name text primary key, rows jsonb not null);
do $$ declare r record; begin
  for r in select table_name from palanart_backup._mig22_relations where relkind='r' loop
    execute format('insert into palanart_backup._mig22_rows select %L, coalesce(jsonb_agg(to_jsonb(t)),''[]''::jsonb) from %s t',r.table_name,r.table_name);
  end loop;
end $$;
create table palanart_backup._mig22_acl as
select c.oid::regclass::text as table_name,
  case when a.grantee=0 then 'PUBLIC' else quote_ident(pg_get_userbyid(a.grantee)) end as grantee,
  a.privilege_type, a.is_grantable
from pg_class c join pg_namespace n on n.oid=c.relnamespace
cross join lateral aclexplode(coalesce(c.relacl,acldefault('r',c.relowner))) a
where ((n.nspname='public' and c.relname like 'palanart\_%' escape '\')
  or (n.nspname='storage' and c.relname='objects')) and c.relkind in ('r','v')
  and (a.grantee=0 or pg_get_userbyid(a.grantee) in ('anon','authenticated','service_role'));
-- Storage policies unrelated to PALANART are never replaced.
create table palanart_backup._mig22_storage_policies as
select * from pg_policies where schemaname='storage' and tablename='objects'
  and policyname in ('media_public_read','media_owner_write','media_owner_update','media_owner_delete');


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
  permissive boolean not null default true,
  cmd text not null,           -- SELECT/INSERT/UPDATE/DELETE
  roles text not null,
  qual text,                   -- USING (...)
  with_check text,             -- WITH CHECK (...)
  primary key (table_name, policy_name)
);

insert into palanart_backup._mig21_policies_backup
  (table_name, policy_name, permissive, cmd, roles, qual, with_check)
select
  n.nspname || '.' || c.relname as table_name,
  p.polname as policy_name,
  p.polpermissive,
  case p.polcmd
    when 'r' then 'SELECT'
    when 'a' then 'INSERT'
    when 'w' then 'UPDATE'
    when 'd' then 'DELETE'
    when '*' then 'ALL'
    else 'UNKNOWN'
  end as cmd,
  (select string_agg(case when x=0 then 'public' else quote_ident(pg_get_userbyid(x)) end, ',') from unnest(p.polroles) x) as roles,
  pg_get_expr(p.polqual, p.polrelid) as qual,
  pg_get_expr(p.polwithcheck, p.polrelid) as with_check
from pg_policy p
join pg_class c on c.oid = p.polrelid
join pg_namespace n on n.oid = c.relnamespace
where n.nspname = 'public'
  and c.relname like 'palanart\_%' escape '\'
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
    where n.nspname = 'public' and c.relname like 'palanart\_%' escape '\'
  loop
    execute format('drop policy if exists %I on %s', r.polname, r.full_table);
  end loop;
end $$;

-- 0.3. Метаданные: триггеры (для восстановления)
create table if not exists palanart_backup._mig21_triggers_backup (
  table_name text not null,
  trigger_name text not null,
  definition text not null,
  enabled char not null default 'O',
  primary key (table_name, trigger_name)
);

insert into palanart_backup._mig21_triggers_backup (table_name, trigger_name, definition, enabled)
select
  n.nspname || '.' || c.relname as table_name,
  t.tgname as trigger_name,
  pg_get_triggerdef(t.oid) as definition, t.tgenabled
from pg_trigger t
join pg_class c on c.oid = t.tgrelid
join pg_namespace n on n.oid = c.relnamespace
where not t.tgisinternal and ((n.nspname = 'public' and c.relname like 'palanart\_%' escape '\') or (n.nspname='auth' and (t.tgname='trg_handle_new_customer' or t.tgfoid in (select f.oid from pg_proc f join pg_namespace fn on fn.oid=f.pronamespace where fn.nspname='palanart_private'))))
on conflict (table_name, trigger_name) do update set
  definition = excluded.definition;

-- 0.4. Метаданные: функции (для восстановления)
create table if not exists palanart_backup._mig21_functions_backup (
  function_name text not null primary key,
  definition text not null
);

insert into palanart_backup._mig21_functions_backup (function_name, definition)
select
  format('%I.%I(%s)',n.nspname,p.proname,oidvectortypes(p.proargtypes)) as function_name,
  pg_get_functiondef(p.oid) as definition
from pg_proc p
join pg_namespace n on n.oid = p.pronamespace
where n.nspname = 'public'
  and (p.proname like '%palanart%' or p.proname in ('is_admin','has_lead_to_profile','is_profile_owner','current_user_id','touch_updated_at','guard_vip_fields','guard_profile_privileged','guard_lead_status','handle_new_customer','track_ad_event'))
on conflict (function_name) do update set
  definition = excluded.definition;

create table palanart_backup._mig22_function_acl as
select format('%I.%I(%s)',n.nspname,p.proname,oidvectortypes(p.proargtypes)) as function_name,
  case when a.grantee=0 then 'PUBLIC' else quote_ident(pg_get_userbyid(a.grantee)) end as grantee,
  a.is_grantable
from pg_proc p join pg_namespace n on n.oid=p.pronamespace
cross join lateral aclexplode(coalesce(p.proacl,acldefault('f',p.proowner))) a
where format('%I.%I(%s)',n.nspname,p.proname,oidvectortypes(p.proargtypes))
  in (select function_name from palanart_backup._mig21_functions_backup)
  and (a.grantee=0 or pg_get_userbyid(a.grantee) in ('anon','authenticated','service_role'));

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
  and c.relname like 'palanart\_%' escape '\'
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


revoke all on all tables in schema palanart_backup from public, anon, authenticated;
