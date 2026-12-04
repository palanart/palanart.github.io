-- ============================================================
-- PALANART — ТЕСТ резервного копирования и восстановления
-- политик RLS (ревизия 3, П. 1-5):
--   * ALL          (for all)
--   * PUBLIC       (без TO-списка)
--   * RESTRICTIVE  (AS RESTRICTIVE — настоящая ограничительная)
--   * PERMISSIVE   (AS PERMISSIVE — явная)
--
-- Ключевое отличие от ревизии 2: восстановление выполняется
-- РЕАЛЬНЫМ rollback.sql — секция 5 извлекается из файла
-- supabase/rollback.sql через lo_import() и исполняется как есть.
-- Логика дублирования в тестовом файле убрана.
--
-- Запуск (из корня репозитория ИЛИ из каталога supabase/):
--   psql -U postgres -h localhost -d palanart_23 -v ON_ERROR_STOP=1 \
--     -f supabase/test-policy-backup.sql
-- Файл rollback.sql копируется в /tmp — сервер (OS-пользователь postgres)
-- не имеет доступа к /home/user (drwx------), а lo_import читает файл
-- на стороне сервера. psql 17: \! не подставляет переменные — путь
-- определяется в shell (корень репо или supabase/).
-- Ожидание: 12 x PASSED (PB0a..PB8b) и "POLICY BACKUP TEST: ALL PASSED".
-- ============================================================
\set ON_ERROR_STOP on

\! ( [ -f supabase/rollback.sql ] && cp supabase/rollback.sql /tmp/palanart_rollback_test.sql || cp rollback.sql /tmp/palanart_rollback_test.sql ) && chmod 644 /tmp/palanart_rollback_test.sql < /dev/null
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
-- Табличные права как у palanart_* (иначе anon получит
-- 'permission denied for table' до того, как сработает RLS)
grant all on public.palanart_policy_btest to anon, authenticated, service_role;

-- 4 политики всех типов:
create policy btest_all       on public.palanart_policy_btest for all;
create policy btest_public    on public.palanart_policy_btest for select using (true);
create policy btest_restrict  on public.palanart_policy_btest
  as restrictive for update to authenticated using (true) with check (val is not null);
create policy btest_perm      on public.palanart_policy_btest
  as permissive for delete to authenticated using (true);

-- ---------- 0. ФИКСАЦИЯ ИСХОДНОГО СОСТОЯНИЯ (polpermissive ДО отката) ----------
do $$
declare n int;
begin
  -- btest_restrict должна быть restrictive (polpermissive=false)
  select count(*) into n from pg_policy p
  join pg_class c on c.oid = p.polrelid
  where c.relname = 'palanart_policy_btest'
    and p.polname = 'btest_restrict'
    and p.polpermissive = false;
  if n = 1 then
    raise notice 'PASSED PB0a: btest_restrict создана как AS RESTRICTIVE (polpermissive=false)';
  else
    raise exception 'FAILED PB0a: btest_restrict не restrictive (n=%)', n;
  end if;
  -- остальные три — permissive
  select count(*) into n from pg_policy p
  join pg_class c on c.oid = p.polrelid
  where c.relname = 'palanart_policy_btest'
    and p.polname in ('btest_all','btest_public','btest_perm')
    and p.polpermissive = true;
  if n = 3 then
    raise notice 'PASSED PB0b: остальные 3 политики permissive (polpermissive=true)';
  else
    raise exception 'FAILED PB0b: permissive-политики не все (n=%)', n;
  end if;
end $$;

-- ---------- 1. СНАПШОТ (логика migration-2.3.sql, секция 0.2) ----------
delete from palanart_backup._mig21_policies_backup
 where table_name = 'public.palanart_policy_btest';

insert into palanart_backup._mig21_policies_backup
  (table_name, policy_name, cmd, roles, qual, with_check, permissive)
select
  n.nspname || '.' || c.relname as table_name,
  p.polname as policy_name,
  p.polcmd::text as cmd,  -- r=SELECT, a=INSERT, w=UPDATE, d=DELETE, *=ALL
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
  and c.relname = 'palanart_policy_btest';

do $$
declare n int;
begin
  select count(*) into n from palanart_backup._mig21_policies_backup
   where table_name = 'public.palanart_policy_btest';
  if n = 4 then
    raise notice 'PASSED PB1: снапшот сохранил все 4 политики (ALL/PUBLIC/RESTRICTIVE/PERMISSIVE)';
  else
    raise exception 'FAILED PB1: в снапшоте % политик вместо 4', n;
  end if;
end $$;

do $$
declare n int;
begin
  -- PUBLIC-политика: roles = NULL; ALL: cmd='*'
  select count(*) into n from palanart_backup._mig21_policies_backup
   where table_name = 'public.palanart_policy_btest'
     and policy_name = 'btest_public'
     and roles is null;
  if n = 1 then
    raise notice 'PASSED PB2a: PUBLIC-политика сохранена с roles=NULL';
  else
    raise exception 'FAILED PB2a: PUBLIC-политика не сохранена с roles=NULL (n=%)', n;
  end if;
  select count(*) into n from palanart_backup._mig21_policies_backup
   where table_name = 'public.palanart_policy_btest'
     and policy_name = 'btest_all'
     and cmd = '*';
  if n = 1 then
    raise notice 'PASSED PB2b: ALL-политика сохранена с cmd=* (FOR ALL)';
  else
    raise exception 'FAILED PB2b: ALL-политика не сохранена с cmd=* (n=%)', n;
  end if;
end $$;

do $$
declare n int;
begin
  -- RESTRICTIVE: роли + qual + with_check + permissive=false
  select count(*) into n from palanart_backup._mig21_policies_backup
   where table_name = 'public.palanart_policy_btest'
     and policy_name = 'btest_restrict'
     and roles = 'authenticated'
     and qual = 'true'
     and with_check = '(val IS NOT NULL)'
     and permissive = false;
  if n = 1 then
    raise notice 'PASSED PB3: RESTRICTIVE-политика сохранена (роль+using+with check+permissive=false)';
  else
    raise exception 'FAILED PB3: RESTRICTIVE-политика сохранена неверно (n=%)', n;
  end if;
end $$;

-- ---------- 2. УДАЛЕНИЕ политик с таблицы ----------
drop policy btest_all      on public.palanart_policy_btest;
drop policy btest_public   on public.palanart_policy_btest;
drop policy btest_restrict on public.palanart_policy_btest;
drop policy btest_perm     on public.palanart_policy_btest;

do $$
declare n int;
begin
  select count(*) into n from pg_policy p
  join pg_class c on c.oid = p.polrelid
  where c.relname = 'palanart_policy_btest';
  if n = 0 then
    raise notice 'PASSED PB4: перед восстановлением на таблице 0 политик';
  else
    raise exception 'FAILED PB4: перед восстановлением % политик вместо 0', n;
  end if;
end $$;

-- ---------- 3. ВОССТАНОВЛЕНИЕ РЕАЛЬНЫМ rollback.sql ----------
-- Секция 5 извлекается из файла supabase/rollback.sql (lo_import)
-- и исполняется как есть — без дублирования логики в тесте.
-- Изоляция: секция 5 прогоняет ВСЮ таблицу снапшота. Чтобы не создавать
-- политики 2.0 на чужих таблицах (palanart_profiles и др.), строки, не
-- относящиеся к btest, временно откладываются в временную таблицу.
do $$
declare n int;
begin
  create temporary table _pb_other_policies on commit drop as
    select * from palanart_backup._mig21_policies_backup
    where table_name <> 'public.palanart_policy_btest';
  delete from palanart_backup._mig21_policies_backup
   where table_name <> 'public.palanart_policy_btest';
  select count(*) into n from _pb_other_policies;
  raise notice 'PB-isolation: % чужих политик отложено в _pb_other_policies', n;
end $$;

-- Внешний тег $pb$: внутри блока есть строки 'do $$'/'end $$;',
-- а $$ в обычной строке закрыло бы внешний блок.
do $pb$
declare
  v_oid oid;
  v_content text;
  v_hdr int;
  v_next int;
  v_do int;
  v_end int;
  v_section text;
begin
  v_oid := lo_import('/tmp/palanart_rollback_test.sql');
  select data into v_content from (
    select convert_from(lo_get(v_oid, 0, 1048576), 'UTF8') as data
  ) t;
  perform lo_unlink(v_oid);

  v_hdr  := position('-- 5. ВОССТАНОВЛЕНИЕ' in v_content);
  v_next := position('-- 6. ВОССТАНОВЛЕНИЕ ТРИГГЕРОВ' in v_content);
  if v_hdr = 0 or v_next = 0 or v_next <= v_hdr then
    raise exception 'PB5: не найдена секция 5 в rollback.sql (hdr=%, next=%)', v_hdr, v_next;
  end if;
  v_section := substring(v_content from v_hdr for v_next - v_hdr);

  v_do  := position('do $$' in v_section);
  v_end := position('end $$;' in v_section);
  if v_do = 0 or v_end = 0 or v_end <= v_do then
    raise exception 'PB5: не найден DO-блок в секции 5 rollback.sql';
  end if;
  v_section := substring(v_section from v_do for (v_end + length('end $$;')) - v_do);

  execute v_section;
  raise notice 'PASSED PB5: секция 5 реального rollback.sql выполнена (lo_import)';
end $pb$;

-- ---------- 4. СРАВНЕНИЕ с исходным состоянием ----------
do $$
declare n int;
begin
  select count(*) into n from pg_policy p
  join pg_class c on c.oid = p.polrelid
  where c.relname = 'palanart_policy_btest';
  if n = 4 then
    raise notice 'PASSED PB6: после реального rollback на таблице 4 политики';
  else
    raise exception 'FAILED PB6: после восстановления % политик вместо 4', n;
  end if;
end $$;

do $$
declare
  r record;
  v_desc text := '';
begin
  for r in
    select p.polname, p.polcmd::text as cmd, p.polpermissive,
           (select string_agg(r2.rolname, ',' order by r2.rolname)
              from pg_roles r2 where r2.oid = any(p.polroles)) as roles,
           pg_get_expr(p.polqual, p.polrelid) as qual,
           pg_get_expr(p.polwithcheck, p.polrelid) as wc
    from pg_policy p
    join pg_class c on c.oid = p.polrelid
    where c.relname = 'palanart_policy_btest'
    order by p.polname
  loop
    v_desc := v_desc || format('%s cmd=%s perm=%s roles=[%s] qual=[%s] wc=[%s]; ',
      r.polname, r.cmd, r.polpermissive, r.roles, r.qual, r.wc);
  end loop;
  -- cmd: btest_all='*', btest_public='r', btest_restrict='w', btest_perm='d'
  -- perm: btest_restrict=false, остальные true
  if v_desc like '%btest_all cmd=* perm=t%'
     and v_desc like '%btest_perm cmd=d perm=t%roles=[authenticated]%'
     and v_desc like '%btest_public cmd=r perm=t%qual=[true]%'
     and v_desc like '%btest_restrict cmd=w perm=f%roles=[authenticated]%qual=[true]%wc=[(val IS NOT NULL)]%' then
    raise notice 'PASSED PB7: восстановленные политики идентичны исходным (cmd+roles+qual+wc+perm)';
  else
    raise exception 'FAILED PB7: политики отличаются: %', v_desc;
  end if;
end $$;

-- Возврат отложенных чужих политик в снапшот (до commit — temp-таблица жива)
do $$
declare n int;
begin
  insert into palanart_backup._mig21_policies_backup
    select * from _pb_other_policies;
  get diagnostics n = row_count;
  if n >= 0 then
    raise notice 'PB-isolation: % чужих политик возвращено в снапшот', n;
  end if;
end $$;

-- ---------- 5. Функциональная проверка RLS после восстановления ----------
-- PG 17: политика без USING/WITH CHECK хранит NULL и ограничительна.
-- btest_all (for all, без with check) НЕ пускает INSERT; btest_public
-- (for select using true) пускает SELECT. Проверяем оба направления.
-- 5a. Владелец (postgres) вставляет строку (обходит RLS как владелец).
insert into public.palanart_policy_btest (id, val) values (1, 'x');
-- 5b. Аноним читает — работает восстановленная btest_public.
set role anon;
do $$
declare n int;
begin
  select count(*) into n from public.palanart_policy_btest;
  if n = 1 then
    raise notice 'PASSED PB8a: аноним читает строку через восстановленную btest_public (SELECT using true)';
  else
    raise exception 'FAILED PB8a: аноним не прочитал строку (n=%)', n;
  end if;
end $$;
-- 5c. Аноним вставляет — должен блокироваться (btest_all без with check).
do $$
begin
  begin
    insert into public.palanart_policy_btest (id, val) values (2, 'y');
    raise exception 'FAILED PB8b: анониму удалось INSERT — RLS не действует (btest_all без with check должна блокировать)';
  exception when others then
    if sqlerrm like '%row-level security%' then
      raise notice 'PASSED PB8b: анонимный INSERT заблокирован RLS (политики активны, не обходятся)';
    else
      raise;
    end if;
  end;
end $$;
reset role;

commit;

-- ---------- уборка ----------
drop table if exists public.palanart_policy_btest;
delete from palanart_backup._mig21_policies_backup
 where table_name = 'public.palanart_policy_btest';

do $$
begin
  raise notice 'POLICY BACKUP TEST: ALL PASSED (12 проверок, реальный rollback.sql)';
end $$;
