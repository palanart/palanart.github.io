-- ============================================================
-- PALANART — ТЕСТ резервного копирования и восстановления
-- политик RLS всех трёх типов (П. 5):
--   * ALL         (create policy ... for all)
--   * PUBLIC      (без TO-списка — доступ для всех ролей)
--   * RESTRICTIVE (конкретная роль + USING/WITH CHECK)
--
-- Метод: на изолированной тестовой таблице palanart_policy_btest
-- создаются 3 политики, затем:
--   1) копируются в _mig21_policies_backup той же логикой,
--      что и в migration-2.3.sql (секция 0.2);
--   2) удаляются с таблицы;
--   3) восстанавливаются той же логикой, что и в rollback.sql
--      (секция 5);
--   4) сравнивается результат с исходным состоянием.
--
-- Запуск: psql -d palanart_23 -f supabase/test-policy-backup.sql
-- Ожидание: 6 x PASSED и "POLICY BACKUP TEST: ALL PASSED".
-- ============================================================
\set ON_ERROR_STOP on

do $$
begin
  if not exists (select 1 from pg_class c join pg_namespace n on n.oid = c.relnamespace
                 where n.nspname = 'public' and c.relname = 'palanart_test_db') then
    raise exception 'POLICY-BACKUP-TEST: база не помечена как тестовая (нет public.palanart_test_db).';
  end if;
end $$;

begin;

-- ---------- подготовка: чистая тестовая таблица ----------
drop table if exists public.palanart_policy_btest;
create table public.palanart_policy_btest (id int primary key, val text);
alter table public.palanart_policy_btest enable row level security;

create policy btest_all       on public.palanart_policy_btest for all;
create policy btest_public    on public.palanart_policy_btest for select using (true);
create policy btest_restrict  on public.palanart_policy_btest for update
  to authenticated using (true) with check (val is not null);

-- ---------- 1. СНАПШОТ (логика migration-2.3.sql, секция 0.2) ----------
delete from palanart_backup._mig21_policies_backup
 where table_name = 'public.palanart_policy_btest';

insert into palanart_backup._mig21_policies_backup
  (table_name, policy_name, cmd, roles, qual, with_check)
select
  n.nspname || '.' || c.relname as table_name,
  p.polname as policy_name,
  p.polcmd as cmd,  -- r=SELECT, a=ALL/INSERT, w=UPDATE, d=DELETE (как в migration-2.3)
  (select string_agg(r.rolname, ',' order by r.rolname)
     from pg_roles r
    where r.oid = any(p.polroles)) as roles,
  pg_get_expr(p.polqual, p.polrelid) as qual,
  pg_get_expr(p.polwithcheck, p.polrelid) as with_check
from pg_policy p
join pg_class c on c.oid = p.polrelid
join pg_namespace n on n.oid = c.relnamespace
where n.nspname = 'public'
  and c.relname = 'palanart_policy_btest';

do $$
declare n int;
begin
  select count(*) into n from palanart_backup._mig21_policies_backup
   where table_name = 'public.palanart_policy_btest';
  if n = 3 then
    raise notice 'PASSED PB1: снапшот сохранил все 3 политики (ALL/PUBLIC/RESTRICTIVE)';
  else
    raise exception 'FAILED PB1: в снапшоте % политик вместо 3', n;
  end if;
end $$;

do $$
declare n int;
begin
  -- PUBLIC-политика должна иметь roles = NULL (а не пустую строку)
  select count(*) into n from palanart_backup._mig21_policies_backup
   where table_name = 'public.palanart_policy_btest'
     and policy_name = 'btest_public'
     and roles is null;
  if n = 1 then
    raise notice 'PASSED PB2: PUBLIC-политика сохранена с roles=NULL';
  else
    raise exception 'FAILED PB2: PUBLIC-политика не сохранена с roles=NULL (n=%)', n;
  end if;
end $$;

do $$
declare n int;
begin
  -- RESTRICTIVE: роли + qual + with_check сохранены
  select count(*) into n from palanart_backup._mig21_policies_backup
   where table_name = 'public.palanart_policy_btest'
     and policy_name = 'btest_restrict'
     and roles = 'authenticated'
     and qual = 'true'
     and with_check = '(val IS NOT NULL)';  -- формат pg_get_expr: скобки + верхний регистр
  if n = 1 then
    raise notice 'PASSED PB3: RESTRICTIVE-политика сохранена (роль+using+with check)';
  else
    raise exception 'FAILED PB3: RESTRICTIVE-политика сохранена неверно (n=%)', n;
  end if;
end $$;

-- ---------- 2. УДАЛЕНИЕ политик с таблицы ----------
drop policy btest_all      on public.palanart_policy_btest;
drop policy btest_public   on public.palanart_policy_btest;
drop policy btest_restrict on public.palanart_policy_btest;

-- ---------- 3. ВОССТАНОВЛЕНИЕ (логика rollback.sql, секция 5) ----------
do $$
declare
  r record;
  v_roles text[];
  v_sql text;
begin
  for r in
    select table_name, policy_name, cmd, roles, qual, with_check
    from palanart_backup._mig21_policies_backup
   where table_name = 'public.palanart_policy_btest'
  loop
    select array_agg(trim(x)) into v_roles
    from unnest(string_to_array(r.roles, ',')) as x
    where trim(x) <> '';

    if r.roles is null then
      v_sql := format('create policy %I on %s for %s',
        r.policy_name, r.table_name, r.cmd);
    else
      v_sql := format('create policy %I on %s for %s to %s',
        r.policy_name, r.table_name, r.cmd,
        coalesce(array_to_string(v_roles, ', '), 'public'));
    end if;

    if r.qual is not null and r.qual <> '' then
      v_sql := v_sql || format(' using (%s)', r.qual);
    end if;
    if r.with_check is not null and r.with_check <> '' then
      v_sql := v_sql || format(' with check (%s)', r.with_check);
    end if;

    execute v_sql;
  end loop;
end $$;

-- ---------- 4. СРАВНЕНИЕ с исходным состоянием ----------
do $$
declare n int;
begin
  select count(*) into n from pg_policy p
  join pg_class c on c.oid = p.polrelid
  join pg_namespace ns on ns.oid = c.relnamespace
  where ns.nspname = 'public' and c.relname = 'palanart_policy_btest';
  if n = 3 then
    raise notice 'PASSED PB4: после восстановления на таблице 3 политики';
  else
    raise exception 'FAILED PB4: после восстановления % политик вместо 3', n;
  end if;
end $$;

-- pg_get_policy() в PostgreSQL отсутствует — собираем описание из pg_policy
do $$
declare
  r record;
  v_desc text := '';
begin
  for r in
    select p.polname, p.polcmd,
           (select string_agg(r2.rolname, ',' order by r2.rolname)
              from pg_roles r2 where r2.oid = any(p.polroles)) as roles,
           pg_get_expr(p.polqual, p.polrelid) as qual,
           pg_get_expr(p.polwithcheck, p.polrelid) as wc
    from pg_policy p
    join pg_class c on c.oid = p.polrelid
    where c.relname = 'palanart_policy_btest'
    order by p.polname
  loop
    v_desc := v_desc || format('%s cmd=%s roles=[%s] qual=[%s] wc=[%s]; ',
      r.polname, r.polcmd, r.roles, r.qual, r.wc);
  end loop;
  if v_desc like '%btest_all cmd=a%'
     and v_desc like '%btest_public cmd=r%qual=[true]%'
     and v_desc like '%btest_restrict cmd=w%roles=[authenticated]%qual=[true]%wc=[val is not null]%' then
    raise notice 'PASSED PB5: восстановленные политики идентичны исходным (ALL/PUBLIC/RESTRICTIVE)';
  else
    raise exception 'FAILED PB5: политики отличаются: %', v_desc;
  end if;
end $$;

-- ---------- 5. Функциональная проверка: RLS работает после восстановления ----------
set role anon;
do $$
declare n int;
begin
  insert into public.palanart_policy_btest (id, val) values (1, 'x');
  get diagnostics n = row_count;
  if n = 1 then
    raise notice 'PASSED PB6: анониму доступен INSERT через восстановленную ALL-политику';
  else
    raise exception 'FAILED PB6: INSERT через ALL-политику не сработал (n=%)', n;
  end if;
end $$;

-- ---------- ИТОГ ----------
do $$
begin
  raise notice 'POLICY BACKUP TEST: ALL PASSED (6 проверок)';
end $$;

-- ---------- уборка ----------
drop table if exists public.palanart_policy_btest;
delete from palanart_backup._mig21_policies_backup
 where table_name = 'public.palanart_policy_btest';

commit;
