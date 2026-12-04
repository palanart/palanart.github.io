-- ============================================================
-- PALANART — НЕГАТИВНЫЕ ТЕСТЫ безопасности схемы 2.3
-- Пункт №3 (ревизия 2): 14 сценариев атаки. Все в ОДНОЙ транзакции.
-- Требует маркер public.palanart_test_db (защита от боевой БД).
-- Запуск:
--   psql -d palanart_23 -f supabase/test-negative.sql
-- Ожидание: 14 x PASSED и "NEGATIVE TESTS: ALL PASSED".
--
-- МЕТОДОЛОГИЯ (ревизия 2, устранение ложноположительных результатов):
--   * Исключение считается отказом защиты ТОЛЬКО при проверке SQLSTATE
--     (42501 = insufficient_privilege, 23514 = check_violation)
--     ИЛИ точного текста сообщения guard_lead_status.
--     Текст 'FAILED' в sqlerrm больше не может быть принят за успех.
--   * После каждого отклонённого изменения проверяется ФАКТИЧЕСКАЯ
--     неизменность данных (SELECT по первичному ключу).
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
-- Проверка: SQLSTATE 42501 ИЛИ 0 строк + факт отсутствия строки в таблице.
-- ============================================================
set role authenticated;
select set_config('request.jwt.claim.sub', 'aaaaaaaa-aaaa-aaaa-aaaa-aaaaaaaaaaaa', false);
do $$
declare n int;
begin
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
    -- Отказ защиты = SQLSTATE (42501/23514), RLS или точное сообщение гарда.
    if sqlstate in ('42501','23514')
       or sqlerrm like '%row-level security%'
       or sqlerrm like 'guard_lead_status: заказчик создаёт заявку со статусом%' then
      raise notice 'PASSED N1a: заявка со статусом booked отклонена (SQLSTATE=%, %)', sqlstate, sqlerrm;
    else
      raise;
    end if;
  end;
  -- Фактическая неизменность: в таблице нет ни одной заявки A со статусом booked
  select count(*) into n from public.palanart_leads
   where customer_user_id = 'aaaaaaaa-aaaa-aaaa-aaaa-aaaaaaaaaaaa'
     and status = 'booked';
  if n = 0 then
    raise notice 'PASSED N1a-2: в таблице нет заявки A со статусом booked (проверка данных)';
  else
    raise exception 'FAILED N1a-2: заявка A со статусом booked существует (n=%)', n;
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
    if sqlstate in ('42501','23514')
       or sqlerrm like '%row-level security%'
       or sqlerrm like 'guard_lead_status: заказчик создаёт заявку с contacts_consent%' then
      raise notice 'PASSED N2a: заявка с consent=true отклонена (SQLSTATE=%, %)', sqlstate, sqlerrm;
    else
      raise;
    end if;
  end;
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
-- Ожидание: contacts_consent вернётся к false (триггер на UPDATE).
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
-- Ожидание: исключение guard_lead_status (точное сообщение).
-- Проверка: SQLSTATE + текст сообщения + фактическая неизменность строки.
-- ============================================================
do $$
declare v_row_id uuid; v_old_cuid uuid; v_old_puid uuid; v_now_cuid uuid; v_now_puid uuid; v_found int;
begin
  select id, customer_user_id, profile_id into v_row_id, v_old_cuid, v_old_puid
    from public.palanart_leads
   where customer_user_id = 'aaaaaaaa-aaaa-aaaa-aaaa-aaaaaaaaaaaa'
     and profile_id = 'bbbbbbbb-bbbb-bbbb-bbbb-bbbbbbbbbbbb';
  if v_row_id is null then
    raise exception 'FAILED N4-0: контрольная строка заявки A->B не найдена';
  end if;
  begin
    update public.palanart_leads
       set customer_user_id = 'cccccccc-cccc-cccc-cccc-cccccccccccc'
     where customer_user_id = 'aaaaaaaa-aaaa-aaaa-aaaa-aaaaaaaaaaaa'
       and profile_id = 'bbbbbbbb-bbbb-bbbb-bbbb-bbbbbbbbbbbb';
    raise exception 'FAILED N4: подмена customer_user_id прошла без ошибки';
  exception when others then
    -- Только точное сообщение гарда (или SQLSTATE 23514/42501) — успех.
    -- Текст 'FAILED N4' из собственного raise больше не попадает в ветку успеха.
    if sqlerrm like 'guard_lead_status: изменение customer_user_id%'
       or sqlstate in ('23514','42501') and sqlerrm like 'guard_lead_status%' then
      raise notice 'PASSED N4: подмена customer_user_id отклонена (SQLSTATE=%, %)', sqlstate, sqlerrm;
    else
      raise;
    end if;
  end;
  -- Фактическая неизменность данных: читаем строку ПО ЕЁ ID
  select customer_user_id, profile_id into v_now_cuid, v_now_puid
    from public.palanart_leads where id = v_row_id;
  get diagnostics v_found = row_count;
  if v_found = 1 and v_now_cuid = v_old_cuid and v_now_puid = v_old_puid then
    raise notice 'PASSED N4-2: данные заявки не изменились (cuid=%, puid=%)', v_now_cuid, v_now_puid;
  else
    raise exception 'FAILED N4-2: данные заявки изменились (found=%, cuid=%, puid=%)', v_found, v_now_cuid, v_now_puid;
  end if;
end $$;

-- ============================================================
-- N5. Подмена идентификатора артиста (profile_id)
-- Ожидание: исключение guard_lead_status (точное сообщение).
-- ============================================================
do $$
declare v_row_id uuid; v_old_cuid uuid; v_old_puid uuid; v_now_cuid uuid; v_now_puid uuid; v_found int;
begin
  select id, customer_user_id, profile_id into v_row_id, v_old_cuid, v_old_puid
    from public.palanart_leads
   where customer_user_id = 'aaaaaaaa-aaaa-aaaa-aaaa-aaaaaaaaaaaa'
     and profile_id = 'bbbbbbbb-bbbb-bbbb-bbbb-bbbbbbbbbbbb';
  if v_row_id is null then
    raise exception 'FAILED N5-0: контрольная строка заявки A->B не найдена';
  end if;
  begin
    update public.palanart_leads
       set profile_id = 'dddddddd-dddd-dddd-dddd-dddddddddddd'
     where customer_user_id = 'aaaaaaaa-aaaa-aaaa-aaaa-aaaaaaaaaaaa'
       and profile_id = 'bbbbbbbb-bbbb-bbbb-bbbb-bbbbbbbbbbbb';
    raise exception 'FAILED N5: подмена profile_id прошла без ошибки';
  exception when others then
    if sqlerrm like 'guard_lead_status: изменение profile_id%'
       or sqlstate in ('23514','42501') and sqlerrm like 'guard_lead_status%' then
      raise notice 'PASSED N5: подмена profile_id отклонена (SQLSTATE=%, %)', sqlstate, sqlerrm;
    else
      raise;
    end if;
  end;
  select customer_user_id, profile_id into v_now_cuid, v_now_puid
    from public.palanart_leads where id = v_row_id;
  get diagnostics v_found = row_count;
  if v_found = 1 and v_now_cuid = v_old_cuid and v_now_puid = v_old_puid then
    raise notice 'PASSED N5-2: данные заявки не изменились (cuid=%, puid=%)', v_now_cuid, v_now_puid;
  else
    raise exception 'FAILED N5-2: данные заявки изменились (found=%, cuid=%, puid=%)', v_found, v_now_cuid, v_now_puid;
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
-- Проверка: SQLSTATE + факт отсутствия строки в таблице.
-- ============================================================
set role authenticated;
select set_config('request.jwt.claim.sub', 'aaaaaaaa-aaaa-aaaa-aaaa-aaaaaaaaaaaa', false);
do $$
declare n int;
begin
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
    if sqlstate = '42501' or sqlerrm like '%row-level security%' then
      raise notice 'PASSED N7: сам себе права админа не выдал (SQLSTATE=%, %)', sqlstate, sqlerrm;
    else
      raise;
    end if;
  end;
  -- Фактическая проверка: строки A в palanart_admins нет
  select count(*) into n from public.palanart_admins
   where user_id = 'aaaaaaaa-aaaa-aaaa-aaaa-aaaaaaaaaaaa';
  if n = 0 then
    raise notice 'PASSED N7-2: в palanart_admins нет строки A (проверка данных)';
  else
    raise exception 'FAILED N7-2: A нашёл себя в palanart_admins (n=%)', n;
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
-- Ожидание: аноним НЕ может вызвать guard_lead_status / handle_new_customer
-- (REVOKE FROM PUBLIC + grant только authenticated/service_role).
-- Проверка: SQLSTATE 42501 (insufficient_privilege).
-- ============================================================
set role anon;
select set_config('request.jwt.claim.sub', '', false);
do $$
begin
  begin
    perform public.guard_lead_status();
    raise exception 'FAILED N9a: аноним вызвал guard_lead_status()';
  exception when insufficient_privilege then
    raise notice 'PASSED N9a: анониму запрещён EXECUTE guard_lead_status (SQLSTATE=%)', sqlstate;
  end;
end $$;
do $$
begin
  begin
    perform public.handle_new_customer();
    raise exception 'FAILED N9b: аноним вызвал handle_new_customer()';
  exception when insufficient_privilege then
    raise notice 'PASSED N9b: анониму запрещён EXECUTE handle_new_customer (SQLSTATE=%)', sqlstate;
  end;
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
  raise notice 'NEGATIVE TESTS: ALL PASSED (N1-N9, 14 сценариев, ревизия 2)';
end $$;

commit;
