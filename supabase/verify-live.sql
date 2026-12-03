-- ============================================================================
-- PALANART — БЕЗОПАСНАЯ ПРОВЕРКА БОЕВОЙ БАЗЫ (read-only)
-- ============================================================================
-- Назначение: проверить состояние боевой базы Supabase ДО/ПОСЛЕ миграции
--             БЕЗ каких-либо изменений (все запросы — SELECT).
-- Запуск: SQL Editor Supabase -> вставить целиком -> Run.
--         Никаких INSERT/UPDATE/DELETE/DROP/ALTER в этом файле.
-- Результат: NOTICE-строки «ПРОВЕРКА | ОК/ПРОВАЛ/- | детали».
-- Работает и на схеме 2.0 (до миграции), и на 2.1/2.2 (после).
-- ============================================================================

do $$
declare
  r record;
  v_ok int;
  v_detail text;
  v_reg regclass;
begin
  -- 1. Текущая версия схемы (по маркерным объектам)
  select case
    when exists (select 1 from pg_proc p join pg_namespace n on n.oid=p.pronamespace
                 where n.nspname='public' and p.proname='guard_lead_status') then '2.2'
    when exists (select 1 from pg_class where relname='palanart_profiles_public') then '2.1'
    else '2.0'
  end into v_detail;
  if to_regclass('palanart_backup._mig22_checkpoint') is not null then
    execute $q$select case when rolled_back_at is not null then '2.2 compatibility rollback'
      when applied_at is not null then '2.2 atomic applied' else '2.2 incomplete checkpoint' end
      from palanart_backup._mig22_checkpoint where id=1$q$ into v_detail;
  end if;
  raise notice 'ПРОВЕРКА | - | Версия схемы: %', v_detail;

  -- 2. Колонка contacts_consent (2.2)
  v_reg := to_regclass('public.palanart_leads');
  if v_reg is not null then
    select count(*) into v_ok from information_schema.columns
      where table_schema='public' and table_name='palanart_leads' and column_name='contacts_consent';
    raise notice 'ПРОВЕРКА | % | palanart_leads.contacts_consent (2.2)',
      case when v_ok > 0 then 'ОК' else 'ПРОВАЛ' end;
  else
    raise notice 'ПРОВЕРКА | - | palanart_leads отсутствует (схема 2.0 — до миграции)';
  end if;

  -- 3. Триггер guard_lead_status (2.2)
  select count(*) into v_ok from pg_trigger t
    join pg_class c on c.oid=t.tgrelid
    where c.relname='palanart_leads' and t.tgname='trg_palanart_leads_guard';
  if v_ok > 0 then
    raise notice 'ПРОВЕРКА | ОК | Триггер guard_lead_status на palanart_leads';
  elsif v_reg is not null then
    raise notice 'ПРОВЕРКА | ПРОВАЛ | Триггер guard_lead_status не найден';
  else
    raise notice 'ПРОВЕРКА | - | guard_lead_status: таблица palanart_leads отсутствует';
  end if;

  -- 4. OAuth-таблицы: клиент НЕ должен иметь SELECT (REVOKE, 2.2)
  select
    (not has_table_privilege('authenticated','public.palanart_auth_flows','SELECT'))::int +
    (not has_table_privilege('authenticated','public.palanart_external_identities','SELECT'))::int
  into v_ok;
  raise notice 'ПРОВЕРКА | % | OAuth-таблицы закрыты от authenticated (REVOKE)',
    case when v_ok = 2 then 'ОК' else 'ПРОВАЛ' end;

  -- 5. Публичное представление: нет phone/email/user_id/data
  if exists (select 1 from pg_class where relname='palanart_profiles_public') then
    select count(*) into v_ok from information_schema.columns
      where table_schema='public' and table_name='palanart_profiles_public'
        and column_name in ('phone','email','user_id','data');
    raise notice 'ПРОВЕРКА | % | palanart_profiles_public без чувствительных полей',
      case when v_ok = 0 then 'ОК' else 'ПРОВАЛ' end;
  else
    raise notice 'ПРОВЕРКА | - | palanart_profiles_public отсутствует (схема 2.0)';
  end if;

  -- 6. Snapshot-схема palanart_backup (2.2) и права
  if exists (select 1 from pg_namespace where nspname='palanart_backup') then
    select (not has_schema_privilege('authenticated','palanart_backup','USAGE'))::int into v_ok;
    raise notice 'ПРОВЕРКА | % | Схема palanart_backup закрыта от клиентов',
      case when v_ok = 1 then 'ОК' else 'ПРОВАЛ' end;
  else
    raise notice 'ПРОВЕРКА | - | Схема palanart_backup отсутствует (создаётся миграцией)';
  end if;

  -- 7. RLS включён на всех palanart_* таблицах
  select count(*) into v_ok from pg_class c
    join pg_namespace n on n.oid=c.relnamespace
    where n.nspname='public' and c.relname like 'palanart_%'
      and c.relname <> 'palanart_test_db'
      and c.relkind='r' and not c.relrowsecurity;
  raise notice 'ПРОВЕРКА | % | RLS включён на всех palanart_* (без исключений: %)',
    case when v_ok = 0 then 'ОК' else 'ПРОВАЛ' end, v_ok;

  -- 8. Счётчики данных (информация; только существующие таблицы)
  for r in
    select t.relname
    from pg_class t
    join pg_namespace n on n.oid=t.relnamespace
    where n.nspname='public' and t.relname in
      ('palanart_profiles','palanart_leads','palanart_auth_flows',
       'palanart_external_identities','palanart_admins')
      and t.relkind='r'
  loop
    execute format('select count(*) from %s', r.relname) into v_ok;
    raise notice 'ПРОВЕРКА | - | % = % строк', r.relname, v_ok;
  end loop;
  execute 'select count(*) from auth.users' into v_ok;
  raise notice 'ПРОВЕРКА | - | auth.users = % строк', v_ok;

  -- 9. Заявки с согласием на контакты (2.2)
  if v_reg is not null then
    execute 'select count(*) from public.palanart_leads where contacts_consent' into v_ok;
    raise notice 'ПРОВЕРКА | - | Заявок с contacts_consent=true: %', v_ok;
  end if;

  -- 10. Администраторы (кто имеет доступ к панели)
  if to_regclass('public.palanart_admins') is not null then
    for r in select u.email from public.palanart_admins a
             join auth.users u on u.id = a.user_id
    loop
      raise notice 'ПРОВЕРКА | - | Админ: %', r.email;
    end loop;
  else
    raise notice 'ПРОВЕРКА | - | palanart_admins отсутствует (создаётся миграцией)';
  end if;

  -- 11. VIP-карточки (согласованные условия — не должны теряться)
  if to_regclass('public.palanart_profiles') is not null then
    if exists (select 1 from information_schema.columns
               where table_schema='public' and table_name='palanart_profiles'
                 and column_name='is_vip') then
      execute 'select count(*) from public.palanart_profiles where is_vip' into v_ok;
      raise notice 'ПРОВЕРКА | - | VIP-профилей: %', v_ok;
    else
      raise notice 'ПРОВЕРКА | - | Колонка is_vip отсутствует (схема 2.0)';
    end if;
  end if;

  -- 12. Функция is_admin существует и security definer
  select count(*) into v_ok from pg_proc p
    join pg_namespace n on n.oid=p.pronamespace
    where n.nspname='public' and p.proname='is_admin' and p.prosecdef;
  if v_ok > 0 then
    raise notice 'ПРОВЕРКА | ОК | is_admin() security definer';
  else
    raise notice 'ПРОВЕРКА | - | is_admin() отсутствует (создаётся миграцией)';
  end if;

  -- Candidate role module: counts only, never email/token/password material.
  if to_regclass('palanart_roles_private.account_roles') is not null then
    execute 'select count(*) from palanart_roles_private.account_roles' into v_ok;
    raise notice 'ПРОВЕРКА | - | Серверных назначений роли: %',v_ok;
    execute 'select count(*) from auth.users u left join palanart_roles_private.account_roles r on r.user_id=u.id where r.user_id is null' into v_ok;
    raise notice 'ПРОВЕРКА | - | Аккаунтов без завершённого выбора роли: %',v_ok;
    execute 'select count(*) from palanart_roles_private.account_roles r join public.palanart_profiles p on p.id=r.user_id where p.role is distinct from r.role' into v_ok;
    raise notice 'ПРОВЕРКА | % | Несовпадений публичной/серверной роли: %',case when v_ok=0 then 'ОК' else 'ПРОВАЛ' end,v_ok;
    raise notice 'ПРОВЕРКА | - | RPC роли доступен authenticated: %',
      has_function_privilege('authenticated','public.palanart_enroll_account(text)','EXECUTE');
  else
    raise notice 'ПРОВЕРКА | - | Серверный модуль ролей не установлен';
  end if;
  raise notice 'ВСЕ ПРОВЕРКИ ВЫПОЛНЕНЫ (read-only, данные не менялись)';
end $$;
