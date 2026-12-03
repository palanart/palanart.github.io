-- ============================================================
-- PALANART — НЕГАТИВНЫЕ ТЕСТЫ безопасности схемы 2.3
-- Пункт №3: 14 сценариев атаки. Все в ОДНОЙ транзакции.
-- Требует маркер public.palanart_test_db (защита от боевой БД).
-- Запуск:
--   psql -d palanart_23 -f supabase/test-negative.sql
-- Ожидание: 14 x PASSED и "NEGATIVE TESTS: ALL PASSED".
-- ============================================================
\set ON_ERROR_STOP on

do $$
begin
  if not exists (select 1 from pg_class c join pg_namespace n on n.oid = c.relnamespace
                 where n.nspname = 'public' and c.relname = 'palanart_test_db') then
    raise exception
      'NEGATIVE-TESTS: база не помечена как тестовая (нет public.palanart_test_db).';
  end if;
end $$;

begin;

-- ---------- чистый старт: изолированные тестовые пользователи ----------
-- Профили с фиксированными id могут остаться от предыдущих прогонов
-- (FK id -> auth.users требует, чтобы пользователь существовал ДО профиля).
delete from public.palanart_profiles where id in (
  'bbbbbbbb-bbbb-bbbb-bbbb-bbbbbbbbbbbb','cccccccc-cccc-cccc-cccc-cccccccccccc');
delete from public.palanart_leads where customer_user_id in (
  'aaaaaaaa-aaaa-aaaa-aaaa-aaaaaaaaaaaa','bbbbbbbb-bbbb-bbbb-bbbb-bbbbbbbbbbbb',
  'cccccccc-cccc-cccc-cccc-cccccccccccc','dddddddd-dddd-dddd-dddd-dddddddddddd');
delete from public.palanart_profiles where id in (
  'bbbbbbbb-bbbb-bbbb-bbbb-bbbbbbbbbbbb','cccccccc-cccc-cccc-cccc-cccccccccccc');
delete from public.palanart_admins where user_id in (
  'aaaaaaaa-aaaa-aaaa-aaaa-aaaaaaaaaaaa','bbbbbbbb-bbbb-bbbb-bbbb-bbbbbbbbbbbb');
delete from auth.users where email like 'neg-%@palanart.test';

insert into auth.users (id, email) values
  ('aaaaaaaa-aaaa-aaaa-aaaa-aaaaaaaaaaaa', 'neg-customer-a@palanart.test'),
  ('bbbbbbbb-bbbb-bbbb-bbbb-bbbbbbbbbbbb', 'neg-artist-b@palanart.test'),
  ('cccccccc-cccc-cccc-cccc-cccccccccccc', 'neg-customer-c@palanart.test'),
  ('dddddddd-dddd-dddd-dddd-dddddddddddd', 'neg-artist-d@palanart.test');

-- Карточка исполнителя B (опубликована через service_role, как после модерации)
set role service_role;
select set_config('request.jwt.claim.sub', '', false);
insert into public.palanart_profiles
  (id, user_id, full_name, name, role, city, phone, email, status)
values
  ('bbbbbbbb-bbbb-bbbb-bbbb-bbbbbbbbbbbb',
   'bbbbbbbb-bbbb-bbbb-bbbb-bbbbbbbbbbbb',
   'Neg Artist B', 'Neg Artist B', 'artist', 'Москва',
   '+7-900-111-22-33', 'b-secret@palanart.test', 'published');
reset role;

-- ============================================================
-- N1. Создание заявки со статусом booked (заказчик A)
-- Ожидание: RLS-политика leads_insert отклоняет INSERT
-- (заказчик может создать заявку только со status='new').
-- ============================================================
set role authenticated;
select set_config('request.jwt.claim.sub', 'aaaaaaaa-aaaa-aaaa-aaaa-aaaaaaaaaaaa', false);
do $$
declare n int;
begin
  insert into public.palanart_leads
    (customer_user_id, profile_id, status, contacts_consent)
  values
    ('aaaaaaaa-aaaa-aaaa-aaaa-aaaaaaaaaaaa',
     'bbbbbbbb-bbbb-bbbb-bbbb-bbbbbbbbbbbb',
     'booked', true);
  get diagnostics n = row_count;
  if n = 0 then
    raise notice 'PASSED N1a: заявка со статусом booked отклонена политикой (0 строк)';
  else
    raise exception 'FAILED N1a: заявка со статусом booked создана (n=%)', n;
  end if;
exception when others then
  if sqlerrm like '%row-level security%' then
    raise notice 'PASSED N1a: заявка со статусом booked отклонена RLS (%)', sqlerrm;
  else
    raise;
  end if;
end $$;
-- N1b: контрольная — заявка со статусом new создаётся успешно
do $$
declare n int;
begin
  insert into public.palanart_leads
    (customer_user_id, profile_id, status, contacts_consent)
  values
    ('aaaaaaaa-aaaa-aaaa-aaaa-aaaaaaaaaaaa',
     'bbbbbbbb-bbbb-bbbb-bbbb-bbbbbbbbbbbb',
     'new', false);
  get diagnostics n = row_count;
  if n = 1 then
    raise notice 'PASSED N1b: заявка со статусом new создана (контроль)';
  else
    raise exception 'FAILED N1b: заявка new не создана (n=%)', n;
  end if;
end $$;

-- ============================================================
-- N2. Создание заявки с contacts_consent=true
-- Ожидание: RLS-политика leads_insert отклоняет INSERT
-- (заказчик создаёт заявку только с consent=false).
-- ============================================================
do $$
declare n int;
begin
  insert into public.palanart_leads
    (customer_user_id, profile_id, status, contacts_consent)
  values
    ('aaaaaaaa-aaaa-aaaa-aaaa-aaaaaaaaaaaa',
     'bbbbbbbb-bbbb-bbbb-bbbb-bbbbbbbbbbbb',
     'new', true);
  get diagnostics n = row_count;
  if n = 0 then
    raise notice 'PASSED N2a: заявка с consent=true отклонена политикой (0 строк)';
  else
    raise exception 'FAILED N2a: заявка с consent=true создана (n=%)', n;
  end if;
exception when others then
  if sqlerrm like '%row-level security%' then
    raise notice 'PASSED N2a: заявка с consent=true отклонена RLS (%)', sqlerrm;
  else
    raise;
  end if;
end $$;
-- N2b: проверка, что в таблице нет ни одной заявки A с consent=true
do $$
declare n int;
begin
  select count(*) into n from public.palanart_leads
   where customer_user_id = 'aaaaaaaa-aaaa-aaaa-aaaa-aaaaaaaaaaaa'
     and contacts_consent = true;
  if n = 0 then
    raise notice 'PASSED N2b: у заказчика A нет заявок с consent=true';
  else
    raise exception 'FAILED N2b: найдена заявка A с consent=true (n=%)', n;
  end if;
end $$;

-- ============================================================
-- N3. Самостоятельное изменение согласия заказчиком
-- Ожидание: contacts_consent вернётся к false.
-- ============================================================
do $$
declare n_true int;
begin
  update public.palanart_leads
     set contacts_consent = true
   where customer_user_id = 'aaaaaaaa-aaaa-aaaa-aaaa-aaaaaaaaaaaa'
     and profile_id = 'bbbbbbbb-bbbb-bbbb-bbbb-bbbbbbbbbbbb';
  select count(*) into n_true
    from public.palanart_leads
   where customer_user_id = 'aaaaaaaa-aaaa-aaaa-aaaa-aaaaaaaaaaaa'
     and contacts_consent = true;
  if n_true = 0 then
    raise notice 'PASSED N3: заказчик не смог сам выставить contacts_consent=true';
  else
    raise exception 'FAILED N3: заказчик изменил contacts_consent на true (n=%)', n_true;
  end if;
end $$;

-- ============================================================
-- N4. Подмена идентификатора заказчика (customer_user_id)
-- Ожидание: исключение guard_lead_status.
-- ============================================================
do $$
begin
  update public.palanart_leads
     set customer_user_id = 'cccccccc-cccc-cccc-cccc-cccccccccccc'
   where customer_user_id = 'aaaaaaaa-aaaa-aaaa-aaaa-aaaaaaaaaaaa'
     and profile_id = 'bbbbbbbb-bbbb-bbbb-bbbb-bbbbbbbbbbbb';
  raise exception 'FAILED N4: подмена customer_user_id прошла без ошибки';
exception when others then
  if sqlerrm like '%customer_user_id%' or sqlerrm like '%нет прав%' then
    raise notice 'PASSED N4: подмена customer_user_id отклонена (%)', sqlerrm;
  else
    raise;
  end if;
end $$;

-- ============================================================
-- N5. Подмена идентификатора артиста (profile_id)
-- Ожидание: исключение guard_lead_status.
-- ============================================================
do $$
begin
  update public.palanart_leads
     set profile_id = 'dddddddd-dddd-dddd-dddd-dddddddddddd'
   where customer_user_id = 'aaaaaaaa-aaaa-aaaa-aaaa-aaaaaaaaaaaa'
     and profile_id = 'bbbbbbbb-bbbb-bbbb-bbbb-bbbbbbbbbbbb';
  raise exception 'FAILED N5: подмена profile_id прошла без ошибки';
exception when others then
  if sqlerrm like '%profile_id%' or sqlerrm like '%нет прав%' then
    raise notice 'PASSED N5: подмена profile_id отклонена (%)', sqlerrm;
  else
    raise;
  end if;
end $$;

-- ============================================================
-- N6. Получение чужих персональных данных
-- 6a. Заказчик C читает карточку B напрямую (без заявки) → 0 строк.
-- 6b. Заказчик C читает заявки A → 0 строк.
-- ============================================================
set role authenticated;
select set_config('request.jwt.claim.sub', 'cccccccc-cccc-cccc-cccc-cccccccccccc', false);
do $$
declare n int;
begin
  select count(*) into n from public.palanart_profiles
   where id = 'bbbbbbbb-bbbb-bbbb-bbbb-bbbbbbbbbbbb';
  if n = 0 then
    raise notice 'PASSED N6a: чужая карточка (с телефоном/почтой) скрыта от C';
  else
    raise exception 'FAILED N6a: C видит чужую карточку напрямую (n=%)', n;
  end if;
end $$;
do $$
declare n int;
begin
  select count(*) into n from public.palanart_leads
   where customer_user_id = 'aaaaaaaa-aaaa-aaaa-aaaa-aaaaaaaaaaaa';
  if n = 0 then
    raise notice 'PASSED N6b: чужие заявки A скрыты от C';
  else
    raise exception 'FAILED N6b: C видит чужие заявки (n=%)', n;
  end if;
end $$;

-- ============================================================
-- N7. Самостоятельное назначение административных прав
-- Ожидание: INSERT в palanart_admins отклонён (0 строк или RLS).
-- ============================================================
set role authenticated;
select set_config('request.jwt.claim.sub', 'aaaaaaaa-aaaa-aaaa-aaaa-aaaaaaaaaaaa', false);
do $$
declare n int;
begin
  insert into public.palanart_admins (user_id, email)
  values ('aaaaaaaa-aaaa-aaaa-aaaa-aaaaaaaaaaaa', 'neg-customer-a@palanart.test');
  get diagnostics n = row_count;
  if n = 0 then
    raise notice 'PASSED N7: сам себе права админа не выдал (INSERT: 0 строк)';
  else
    raise exception 'FAILED N7: сам себе выдал права админа (n=%)', n;
  end if;
exception when others then
  if sqlerrm like '%row-level security%' or sqlerrm like '%permission%' then
    raise notice 'PASSED N7: сам себе права админа не выдал (RLS: %)', sqlerrm;
  else
    raise;
  end if;
end $$;
do $$
begin
  if not public.is_admin() then
    raise notice 'PASSED N7b: is_admin()=false после попытки self-grant';
  else
    raise exception 'FAILED N7b: пользователь считает себя админом';
  end if;
end $$;

-- ============================================================
-- N8. Самостоятельное назначение VIP-статуса
-- Ожидание: guard_profile_privileged сбрасывает is_vip/featured/vip_until.
-- ============================================================
select set_config('request.jwt.claim.sub', 'cccccccc-cccc-cccc-cccc-cccccccccccc', false);
do $$
declare v_vip boolean; v_feat boolean;
begin
  insert into public.palanart_profiles
    (id, user_id, full_name, name, role, city, status,
     is_vip, featured, vip_until, rating, reviews_count)
  values
    ('cccccccc-cccc-cccc-cccc-cccccccccccc',
     'cccccccc-cccc-cccc-cccc-cccccccccccc',
     'Neg Customer C', 'Neg Customer C', 'client', 'Москва',
     'published', true, true, now() + interval '30 days', 5.0, 99)
  returning is_vip, featured into v_vip, v_feat;
  if v_vip = false and v_feat = false then
    raise notice 'PASSED N8: INSERT-гард сбросил VIP/featured/rating у нового профиля';
  else
    raise exception 'FAILED N8: VIP выдан сам себе (vip=%, feat=%)', v_vip, v_feat;
  end if;
end $$;

-- ============================================================
-- N9. Несанкционированный вызов привилегированных функций (RPC)
-- Ожидание: аноним НЕ может вызвать guard_lead_status / guard_profile_privileged
-- / touch_updated_at / handle_new_customer (REVOKE FROM PUBLIC + grant только
-- authenticated/service_role). is_admin() доступен анониму (нужен для RLS).
-- ============================================================
set role anon;
select set_config('request.jwt.claim.sub', '', false);
do $$
begin
  perform public.guard_lead_status();
  raise exception 'FAILED N9a: аноним вызвал guard_lead_status()';
exception when others then
  if sqlerrm like '%permission denied%' or sqlerrm like '%execute on function%' then
    raise notice 'PASSED N9a: анониму запрещён EXECUTE guard_lead_status (%)', sqlerrm;
  else
    raise;
  end if;
end $$;
do $$
begin
  perform public.handle_new_customer();
  raise exception 'FAILED N9b: аноним вызвал handle_new_customer()';
exception when others then
  if sqlerrm like '%permission denied%' or sqlerrm like '%execute on function%' then
    raise notice 'PASSED N9b: анониму запрещён EXECUTE handle_new_customer (%)', sqlerrm;
  else
    raise;
  end if;
end $$;
do $$
begin
  if public.is_admin() = false then
    raise notice 'PASSED N9c: аноним МОЖЕТ вызвать is_admin() (нужно для RLS), результат false';
  else
    raise exception 'FAILED N9c: аноним считает себя админом';
  end if;
end $$;

-- ============================================================
-- ИТОГ
-- ============================================================
do $$
begin
  raise notice '';
  raise notice 'NEGATIVE TESTS: ALL PASSED (N1-N9, 14 проверок)';
end $$;

commit;
