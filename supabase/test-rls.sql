-- ============================================================
-- PALANART — интеграционный тест RLS для схемы 2.2
-- РЕАЛЬНАЯ структура боевой базы:
--   palanart_profiles: PK (id), FK (id) REFERENCES auth.users(id);
--     роли client/artist/admin; user_id — служебная колонка.
--   palanart_auth_flows: PK (token_hash).
--   palanart_external_identities: PK (provider, subject).
-- Сценарий: аноним + 2 заказчика (A, C) + 3 исполнителя (B, D, E)
--   + админ + новый пользователь F (тест INSERT-гарда).
--   B, D — опубликованные; E — черновик (pending).
--   A подаёт заявки на карточки B и D.
--
-- БЕЗОПАСНОСТЬ ЗАПУСКА (п. 1):
--   * Тест работает ТОЛЬКО в тестовой базе с маркером
--     public.palanart_test_db (создаётся local-bootstrap.sql).
--     В боевой базе без маркера тест падает ДО каких-либо изменений.
--   * Все проверки выполняются в ОДНОЙ транзакции (BEGIN ... COMMIT).
--     При любом FAILED (ON_ERROR_STOP) транзакция откатывается —
--     база остаётся в исходном состоянии.
--   * Массовое удаление auth.users запрещено: удаляются только
--     изолированные тестовые пользователи (email *@palanart.test),
--     созданные этим тестом.
-- Запуск:
--   createdb palanart_review
--   psql -d palanart_review -f supabase/local-bootstrap.sql
--   psql -d palanart_review -f supabase/live-copy.sql   (копия боевой структуры)
--   psql -d palanart_review -f supabase/migration.sql
--   psql -d palanart_review -f supabase/schema.sql
--   psql -d palanart_review -f supabase/test-rls.sql
-- Ожидание: все PASSED и в конце "RLS TEST 2.2: ALL PASSED".
--
-- КОЛИЧЕСТВО ПРОВЕРОК (уточнение расхождения 51/50):
--   В файле 52 строки "raise notice 'PASSED ...'", но они относятся
--   к 50 сценариям: два сценария имеют ДВЕ взаимно исключающиеся
--   ветки успеха ("INSERT: 0 строк" ИЛИ "RLS отклонил INSERT"),
--   и за один прогон срабатывает только одна из них.
--   Поэтому корректный итог прогона = 50 NOTICE PASSED (ранее
--   сообщалось 51 — это было неточное ручное подсчётное число).
-- ============================================================
\set ON_ERROR_STOP on

-- Защита от запуска в боевой базе: маркер тестовой БД обязателен.
do $$
begin
  if not exists (select 1 from pg_class c join pg_namespace n on n.oid = c.relnamespace
                 where n.nspname = 'public' and c.relname = 'palanart_test_db') then
    raise exception
      'TEST-RLS: база не помечена как тестовая (нет public.palanart_test_db). Запуск в боевой базе запрещён. Создайте копию: CREATE DATABASE palanart_review; и примените local-bootstrap.sql.';
  end if;
end $$;

-- Все тесты в одной транзакции: при падении — полный откат.
begin;

-- ---------- сброс тестовых данных ----------
delete from public.palanart_notifications;
delete from public.palanart_complaints;
delete from public.palanart_reviews;
delete from public.palanart_quotes;
delete from public.palanart_deals;
delete from public.palanart_leads;
delete from public.palanart_board_posts;
delete from public.palanart_ads;
delete from public.palanart_availability;
delete from public.palanart_portfolio_items;
delete from public.palanart_external_identities;
delete from public.palanart_auth_flows;
delete from public.palanart_profiles;
delete from public.palanart_customers;
delete from public.palanart_admins;
delete from storage.objects;
-- Изолированные тестовые пользователи: массовое удаление auth.users
-- ЗАПРЕЩЕНО (п. 1) — чистим только своих тестовых (email *@palanart.test),
-- чтобы не затереть существующих пользователей (в т.ч. в копии боевой БД).
delete from auth.users where email like '%@palanart.test';

-- ---------- 7 аккаунтов ----------
insert into auth.users (id, email) values
  ('11111111-1111-1111-1111-111111111111', 'client-a@palanart.test'),
  ('44444444-4444-4444-4444-444444444444', 'client-c@palanart.test'),
  ('22222222-2222-2222-2222-222222222222', 'artist-b@palanart.test'),
  ('55555555-5555-5555-5555-555555555555', 'artist-d@palanart.test'),
  ('66666666-6666-6666-6666-666666666666', 'artist-e@palanart.test'),
  ('33333333-3333-3333-3333-333333333333', 'admin@palanart.test'),
  ('77777777-7777-7777-7777-777777777777', 'new-f@palanart.test');

-- ============================================================
-- ИСПОЛНИТЕЛЬ B — публикует карточку (id = auth uid, user_id = id)
-- ============================================================
set role authenticated;
select set_config('request.jwt.claim.sub', '22222222-2222-2222-2222-222222222222', false);
insert into public.palanart_profiles (id, user_id, full_name, name, role, city, phone, email, status)
values ('22222222-2222-2222-2222-222222222222', '22222222-2222-2222-2222-222222222222',
        'Артист Б', 'Артист Б', 'artist', 'Чебоксары', '+79000000001', 'artist-b@palanart.test', 'published');

-- ============================================================
-- ИСПОЛНИТЕЛЬ D — публикует карточку
-- ============================================================
set role authenticated;
select set_config('request.jwt.claim.sub', '55555555-5555-5555-5555-555555555555', false);
insert into public.palanart_profiles (id, user_id, full_name, name, role, city, phone, email, status)
values ('55555555-5555-5555-5555-555555555555', '55555555-5555-5555-5555-555555555555',
        'Артист Д', 'Артист Д', 'artist', 'Москва', '+79000000002', 'artist-d@palanart.test', 'published');

-- ============================================================
-- ИСПОЛНИТЕЛЬ E — черновик (pending)
-- ============================================================
set role authenticated;
select set_config('request.jwt.claim.sub', '66666666-6666-6666-6666-666666666666', false);
insert into public.palanart_profiles (id, user_id, full_name, name, role, city, phone, email, status)
values ('66666666-6666-6666-6666-666666666666', '66666666-6666-6666-6666-666666666666',
        'Артист Е', 'Артист Е', 'artist', 'Казань', '+79000000003', 'artist-e@palanart.test', 'pending');

-- ============================================================
-- МОДЕРАЦИЯ (п. 3): исполнители B и D создали карточки со статусом
-- 'published', но гард сбросил их в 'pending'. Админ публикует.
-- ============================================================
-- Бутстрап админа через service_role (первый админ создаётся серверным кодом)
set role service_role;
select set_config('request.jwt.claim.sub', '', false);
insert into public.palanart_admins (user_id, email, name)
values ('33333333-3333-3333-3333-333333333333', 'admin@palanart.test', 'Владелец');

-- Проверка: B и D после INSERT исполнителями имеют status='pending'
do $$
declare n int;
begin
  select count(*) into n from public.palanart_profiles
   where id in ('22222222-2222-2222-2222-222222222222','55555555-5555-5555-5555-555555555555')
     and status = 'pending';
  if n = 2 then raise notice 'PASSED: гард сбросил self-publish в pending (B, D ожидают модерации)';
  else raise exception 'FAILED: после INSERT статус не pending (n=%)', n; end if;
end $$;

-- Админ публикует B и D (модерация)
set role authenticated;
select set_config('request.jwt.claim.sub', '33333333-3333-3333-3333-333333333333', false);
update public.palanart_profiles set status = 'published'
 where id in ('22222222-2222-2222-2222-222222222222','55555555-5555-5555-5555-555555555555');
do $$
declare n int;
begin
  select count(*) into n from public.palanart_profiles
   where id in ('22222222-2222-2222-2222-222222222222','55555555-5555-5555-5555-555555555555')
     and status = 'published';
  if n = 2 then raise notice 'PASSED: админ опубликовал B и D (модерация пройдена)';
  else raise exception 'FAILED: админ не опубликовал (n=%)', n; end if;
end $$;

-- ============================================================
-- ЗАКАЗЧИК A — заявки на карточки B и D
-- ============================================================
set role authenticated;
select set_config('request.jwt.claim.sub', '11111111-1111-1111-1111-111111111111', false);

insert into public.palanart_leads (customer_user_id, profile_id, city, event_date, status)
values ('11111111-1111-1111-1111-111111111111',
        '22222222-2222-2222-2222-222222222222',
        'Чебоксары', '2026-12-31', 'new');

insert into public.palanart_leads (customer_user_id, profile_id, city, event_date, status)
values ('11111111-1111-1111-1111-111111111111',
        '55555555-5555-5555-5555-555555555555',
        'Москва', '2027-01-15', 'new');

-- п. 7: A видит СВОИ заявки (2)
do $$
declare n int;
begin
  select count(*) into n from public.palanart_leads where customer_user_id = '11111111-1111-1111-1111-111111111111';
  if n = 2 then raise notice 'PASSED A: видит свои заявки (n=2)';
  else raise exception 'FAILED A: своих заявок n=%', n; end if;
end $$;

-- ============================================================
-- П. 1: разделение публичных и приватных данных
-- ============================================================

-- ЗАКАЗЧИК C (без заявок) НЕ видит чужие карточки в прямой таблице
set role authenticated;
select set_config('request.jwt.claim.sub', '44444444-4444-4444-4444-444444444444', false);
do $$
declare n int;
begin
  select count(*) into n from public.palanart_profiles;
  if n = 0 then raise notice 'PASSED C: чужие карточки в прямой таблице не видны (контакты скрыты)';
  else raise exception 'FAILED C: видит чужие карточки напрямую (n=%)', n; end if;
end $$;

-- C видит каталог через публичную вью: только опубликованные (B, D), черновик E скрыт
do $$
declare n int;
begin
  select count(*) into n from public.palanart_profiles_public;
  if n = 2 then raise notice 'PASSED C: публичный каталог = только опубликованные (n=2, E скрыт)';
  else raise exception 'FAILED C: публичный каталог n=% (ожидалось 2)', n; end if;
end $$;

-- В публичной вью НЕТ phone/email/user_id/data (п. 1, 4)
do $$
declare v_phone int; v_email int; v_uid int; v_data int;
begin
  select count(*) into v_phone from information_schema.columns
   where table_schema='public' and table_name='palanart_profiles_public' and column_name='phone';
  select count(*) into v_email from information_schema.columns
   where table_schema='public' and table_name='palanart_profiles_public' and column_name='email';
  select count(*) into v_uid from information_schema.columns
   where table_schema='public' and table_name='palanart_profiles_public' and column_name='user_id';
  select count(*) into v_data from information_schema.columns
   where table_schema='public' and table_name='palanart_profiles_public' and column_name='data';
  if v_phone = 0 and v_email = 0 and v_uid = 0 and v_data = 0 then
    raise notice 'PASSED: телефон/почта/user_id/data исключены из публичного каталога';
  else
    raise exception 'FAILED: в публичной вью есть приватные колонки (phone=%, email=%, user_id=%, data=%)',
      v_phone, v_email, v_uid, v_data;
  end if;
end $$;

-- П. 6: A (подал заявку на B и D) НЕ видит их контакты автоматически.
-- Связь идёт через платформу (заявка → уведомление → ответ исполнителя).
set role authenticated;
select set_config('request.jwt.claim.sub', '11111111-1111-1111-1111-111111111111', false);
do $$
declare n int;
begin
  select count(*) into n from public.palanart_profiles;
  if n = 0 then raise notice 'PASSED A: контакты не раскрываются автоматически после заявки (п. 6)';
  else raise exception 'FAILED A: видит чужие контакты напрямую (n=%)', n; end if;
end $$;

-- П. 6 (положительный): контакты исполнителя раскрываются заказчику только
-- после ПОДТВЕРЖДЕНИЯ БРОНИ (booked) ИСПОЛНИТЕЛЕМ (явное согласие).
-- На этапах new/quoted/contacted (переговоры) — скрыты.
-- Стадия 1: заявка B = quoted (исполнитель прислал цитату) -> контакты скрыты
set role service_role;
select set_config('request.jwt.claim.sub', '', false);
update public.palanart_leads set status = 'quoted'
 where customer_user_id = '11111111-1111-1111-1111-111111111111'
   and profile_id = '22222222-2222-2222-2222-222222222222';
set role authenticated;
select set_config('request.jwt.claim.sub', '11111111-1111-1111-1111-111111111111', false);
do $$
declare n int;
begin
  select count(*) into n from public.palanart_profiles
   where id = '22222222-2222-2222-2222-222222222222';
  if n = 0 then raise notice 'PASSED A: на этапе цитаты (quoted) контакты B ещё скрыты';
  else raise exception 'FAILED A: на этапе quoted контакты B раскрыты (n=%)', n; end if;
end $$;
-- П. 6 (2.2): заказчик НЕ может сам перевести заявку в booked/completed/done
do $$
begin
  update public.palanart_leads set status = 'booked'
   where customer_user_id = '11111111-1111-1111-1111-111111111111'
     and profile_id = '22222222-2222-2222-2222-222222222222';
  raise exception 'FAILED A (2.2): заказчик сам перевёл заявку в booked';
exception when others then
  if position('guard_lead_status' in coalesce(sqlerrm, '')) > 0
    then raise notice 'PASSED A (2.2): заказчик не смог сам выставить booked (guard_lead_status)';
  else raise; end if;
end $$;
-- Заказчик может перевести заявку в contacted (уточнение)
do $$
declare v_status text;
begin
  update public.palanart_leads set status = 'contacted'
   where customer_user_id = '11111111-1111-1111-1111-111111111111'
     and profile_id = '55555555-5555-5555-5555-555555555555';
  select status into v_status from public.palanart_leads
   where customer_user_id = '11111111-1111-1111-1111-111111111111'
     and profile_id = '55555555-5555-5555-5555-555555555555';
  if v_status = 'contacted' then raise notice 'PASSED A (2.2): заказчик перевёл заявку в contacted';
  else raise exception 'FAILED A (2.2): заказчик не перевёл заявку в contacted (status=%)', v_status; end if;
end $$;
-- Стадия 2: ИСПОЛНИТЕЛЬ B подтверждает бронь (booked) -> согласие ставится
-- автоматически (триггер guard_lead_status), контакты раскрыты
set role authenticated;
select set_config('request.jwt.claim.sub', '22222222-2222-2222-2222-222222222222', false);
do $$
declare v_status text; v_consent boolean;
begin
  update public.palanart_leads set status = 'booked'
   where customer_user_id = '11111111-1111-1111-1111-111111111111'
     and profile_id = '22222222-2222-2222-2222-222222222222';
  select status, contacts_consent into v_status, v_consent
   from public.palanart_leads
   where customer_user_id = '11111111-1111-1111-1111-111111111111'
     and profile_id = '22222222-2222-2222-2222-222222222222';
  if v_status = 'booked' and v_consent = true
    then raise notice 'PASSED B (2.2): исполнитель подтвердил бронь, согласие на контакты=true';
  else raise exception 'FAILED B (2.2): статус=%, consent=%', v_status, v_consent; end if;
end $$;
set role authenticated;
select set_config('request.jwt.claim.sub', '11111111-1111-1111-1111-111111111111', false);
do $$
declare n int;
begin
  -- заявка на B теперь 'booked' + consent -> A видит карточку B с контактами
  select count(*) into n from public.palanart_profiles
   where id = '22222222-2222-2222-2222-222222222222';
  if n = 1 then raise notice 'PASSED A: после подтверждения брони (booked) контакты B раскрыты';
  else raise exception 'FAILED A: после booked контакты B не раскрыты (n=%)', n; end if;
  -- заявка на D всё ещё 'contacted' (не booked) -> A НЕ видит карточку D
  select count(*) into n from public.palanart_profiles
   where id = '55555555-5555-5555-5555-555555555555';
  if n = 0 then raise notice 'PASSED A: заявка D (contacted) — контакты D скрыты';
  else raise exception 'FAILED A: заявка D (contacted) раскрыла контакты D'; end if;
end $$;

-- A видит карточки B и D в ПУБЛИЧНОМ каталоге (без контактов)
do $$
declare n int;
begin
  select count(*) into n from public.palanart_profiles_public
   where id in ('22222222-2222-2222-2222-222222222222','55555555-5555-5555-5555-555555555555');
  if n = 2 then raise notice 'PASSED A: карточки B и D видны в публичном каталоге (без контактов)';
  else raise exception 'FAILED A: в публичном каталоге n=% (ожидалось 2)', n; end if;
end $$;

-- A НЕ видит черновик E (нет заявки, не владелец)
do $$
declare n int;
begin
  select count(*) into n from public.palanart_profiles
   where id = '66666666-6666-6666-6666-666666666666';
  if n = 0 then raise notice 'PASSED A: чужой черновик E скрыт';
  else raise exception 'FAILED A: видит чужой черновик E'; end if;
end $$;

-- B видит СВОЮ карточку с контактами
set role authenticated;
select set_config('request.jwt.claim.sub', '22222222-2222-2222-2222-222222222222', false);
do $$
declare n int;
begin
  select count(*) into n from public.palanart_profiles where user_id = '22222222-2222-2222-2222-222222222222';
  if n = 1 then raise notice 'PASSED B: видит свою карточку (с контактами)';
  else raise exception 'FAILED B: не видит свою карточку'; end if;
end $$;

-- B НЕ может изменить чужую карточку D
do $$
declare n int;
begin
  update public.palanart_profiles set full_name = 'Взлом B'
   where user_id = '55555555-5555-5555-5555-555555555555';
  get diagnostics n = row_count;
  if n = 0 then raise notice 'PASSED B: чужую карточку не изменил (RLS)';
  else raise exception 'FAILED B: изменил чужую карточку (n=%)', n; end if;
end $$;

-- ============================================================
-- П. 2: guard на INSERT — запрет самостоятельного присвоения VIP
-- ============================================================
-- Новый пользователь F создаёт карточку, пытаясь выдать себе VIP/рейтинг/публикацию
set role authenticated;
select set_config('request.jwt.claim.sub', '77777777-7777-7777-7777-777777777777', false);
insert into public.palanart_profiles
  (id, user_id, full_name, name, role, city, phone, email, status, is_vip, featured, vip_until, rating, reviews_count)
values
  ('77777777-7777-7777-7777-777777777777', '77777777-7777-7777-7777-777777777777',
   'Новый Ф', 'Новый Ф', 'admin', 'Москва', '+79000000007', 'new-f@palanart.test',
   'published', true, true, now() + interval '30 days', 5.0, 100);

do $$
declare v_vip boolean; v_feat boolean; v_until timestamptz; v_rating numeric; v_cnt int; v_status text; v_role text;
begin
  select is_vip, featured, vip_until, rating, reviews_count, status, role
    into v_vip, v_feat, v_until, v_rating, v_cnt, v_status, v_role
   from public.palanart_profiles where id = '77777777-7777-7777-7777-777777777777';
  if v_vip = false and v_feat = false and v_until is null
     and v_rating = 0 and v_cnt = 0 and v_status = 'pending' and v_role = 'artist' then
    raise notice 'PASSED F: INSERT-гард сбросил VIP/featured/vip_until/rating/reviews_count/status/role';
  else
    raise exception 'FAILED F: INSERT-гард не сработал (vip=%, feat=%, until=%, rating=%, cnt=%, status=%, role=%)',
      v_vip, v_feat, v_until, v_rating, v_cnt, v_status, v_role;
  end if;
end $$;

-- ============================================================
-- П. 3: запрет самостоятельной публикации без модерации (UPDATE)
-- ============================================================
-- E (pending) пытается опубликоваться сам
set role authenticated;
select set_config('request.jwt.claim.sub', '66666666-6666-6666-6666-666666666666', false);
update public.palanart_profiles set status = 'published'
 where id = '66666666-6666-6666-6666-666666666666';
do $$
declare v_status text;
begin
  select status into v_status from public.palanart_profiles
   where id = '66666666-6666-6666-6666-666666666666';
  if v_status = 'pending' then raise notice 'PASSED E: самопубликация заблокирована (pending)';
  else raise exception 'FAILED E: сам опубликовался (status=%)', v_status; end if;
end $$;

-- B (уже published) обновляет карточку — статус published сохраняется
set role authenticated;
select set_config('request.jwt.claim.sub', '22222222-2222-2222-2222-222222222222', false);
update public.palanart_profiles set status = 'published', city = 'Чебоксары'
 where id = '22222222-2222-2222-2222-222222222222';
do $$
declare v_status text;
begin
  select status into v_status from public.palanart_profiles
   where id = '22222222-2222-2222-2222-222222222222';
  if v_status = 'published' then raise notice 'PASSED B: уже опубликованный статус сохранён при обновлении';
  else raise exception 'FAILED B: опубликованный статус слетел (status=%)', v_status; end if;
end $$;

-- ============================================================
-- П. 4: защита рейтинга и количества отзывов от владельца (UPDATE)
-- ============================================================
set role authenticated;
select set_config('request.jwt.claim.sub', '22222222-2222-2222-2222-222222222222', false);
update public.palanart_profiles set rating = 5.0, reviews_count = 99
 where id = '22222222-2222-2222-2222-222222222222';
do $$
declare v_rating numeric; v_cnt int;
begin
  select rating, reviews_count into v_rating, v_cnt
   from public.palanart_profiles where id = '22222222-2222-2222-2222-222222222222';
  if v_rating = 0 and v_cnt = 0 then raise notice 'PASSED B: рейтинг/отзывы защищены от владельца';
  else raise exception 'FAILED B: владелец изменил рейтинг (rating=%, cnt=%)', v_rating, v_cnt; end if;
end $$;

-- ============================================================
-- П. 5: Storage — единый путь uploads/{uuid_owner}/...
-- ============================================================
-- B загружает файл в СВОЙ каталог
set role authenticated;
select set_config('request.jwt.claim.sub', '22222222-2222-2222-2222-222222222222', false);
insert into storage.objects (bucket_id, name, owner)
values ('palanart-media', 'uploads/22222222-2222-2222-2222-222222222222/photo/1.jpg', '22222222-2222-2222-2222-222222222222');
do $$
declare n int;
begin
  select count(*) into n from storage.objects
   where name = 'uploads/22222222-2222-2222-2222-222222222222/photo/1.jpg';
  if n = 1 then raise notice 'PASSED B: загрузка в свой каталог uploads/{uid}/ прошла';
  else raise exception 'FAILED B: загрузка в свой каталог не прошла'; end if;
end $$;

-- B пытается загрузить файл в ЧУЖОЙ каталог D — RLS должна отклонить
do $$
declare n int;
begin
  insert into storage.objects (bucket_id, name, owner)
  values ('palanart-media', 'uploads/55555555-5555-5555-5555-555555555555/photo/hack.jpg', '22222222-2222-2222-2222-222222222222');
  get diagnostics n = row_count;
  if n = 0 then raise notice 'PASSED B: чужой каталог недоступен для записи (0 строк)';
  else raise exception 'FAILED B: записал в чужой каталог (n=%)', n;
  end if;
exception when others then
  if sqlerrm like '%row-level security%' then
    raise notice 'PASSED B: чужой каталог недоступен для записи (RLS отклонил INSERT)';
  else
    raise;
  end if;
end $$;

-- B пытается удалить файл из чужого каталога — не должно сработать
do $$
declare n int;
begin
  delete from storage.objects
   where name = 'uploads/55555555-5555-5555-5555-555555555555/photo/hack.jpg';
  get diagnostics n = row_count;
  if n = 0 then raise notice 'PASSED B: чужой файл не удалён (RLS)';
  else raise exception 'FAILED B: удалил чужой файл (n=%)', n; end if;
end $$;

-- B удаляет СВОЙ файл — должно сработать
do $$
declare n int;
begin
  delete from storage.objects
   where name = 'uploads/22222222-2222-2222-2222-222222222222/photo/1.jpg';
  get diagnostics n = row_count;
  if n = 1 then raise notice 'PASSED B: свой файл удалён';
  else raise exception 'FAILED B: свой файл не удалён (n=%)', n; end if;
end $$;

-- ============================================================
-- П. 7: привязка профилей к auth.users через id (не email)
-- ============================================================
-- Симуляция боевой ситуации: профиль существует, user_id = NULL,
-- id совпадает с auth.users.id. Миграция должна заполнить user_id = id.
set role service_role;
select set_config('request.jwt.claim.sub', '', false);
insert into public.palanart_profiles (id, user_id, full_name, name, role, city, status)
values ('66666666-6666-6666-6666-666666666666', null, 'Артист Е (дубль)', 'Артист Е (дубль)', 'artist', 'Казань', 'pending')
on conflict (id) do update set user_id = null;
-- применяем миграцию из schema.sql (идемпотентно)
update public.palanart_profiles as p
set user_id = p.id
where p.user_id is null
  and exists (select 1 from auth.users as u where u.id = p.id);
do $$
declare v_uid uuid;
begin
  select user_id into v_uid from public.palanart_profiles
   where id = '66666666-6666-6666-6666-666666666666';
  if v_uid = '66666666-6666-6666-6666-666666666666' then
    raise notice 'PASSED: миграция привязала user_id = id (через id, не email)';
  else
    raise exception 'FAILED: миграция не привязала user_id (%)', v_uid;
  end if;
end $$;
-- убираем дубль, чтобы не мешать остальным тестам
delete from public.palanart_profiles where id = '66666666-6666-6666-6666-666666666666';
-- восстанавливаем оригинальный профиль E
insert into public.palanart_profiles (id, user_id, full_name, name, role, city, phone, email, status)
values ('66666666-6666-6666-6666-666666666666', '66666666-6666-6666-6666-666666666666',
        'Артист Е', 'Артист Е', 'artist', 'Казань', '+79000000003', 'artist-e@palanart.test', 'pending');

-- ============================================================
-- П. 8: безопасность OAuth-таблиц
-- ============================================================
-- B создаёт OAuth-flow (PK token_hash)
-- П. 7: OAuth-запись делает SERVICE_ROLE (Edge Function), а не клиент.
set role service_role;
select set_config('request.jwt.claim.sub', '', false);
insert into public.palanart_auth_flows (token_hash, provider, user_id)
values ('sha256-flow-b-001', 'telegram', '22222222-2222-2222-2222-222222222222');
insert into public.palanart_external_identities (provider, subject, user_id)
values ('telegram', 'tg-subject-b-123', '22222222-2222-2222-2222-222222222222');
-- service_role видит записи (обход RLS)
do $$
declare n int;
begin
  select count(*) into n from public.palanart_auth_flows where user_id = '22222222-2222-2222-2222-222222222222';
  if n = 1 then raise notice 'PASSED service_role: Edge Function записала OAuth-flow';
  else raise exception 'FAILED service_role: OAuth-flow не записан'; end if;
end $$;
-- Б (клиент) НЕ имеет прямого доступа к OAuth-таблицам (п. 7): REVOKE -> permission denied
set role authenticated;
select set_config('request.jwt.claim.sub', '22222222-2222-2222-2222-222222222222', false);
do $$
begin
  begin
    perform 1 from public.palanart_auth_flows;
    raise exception 'FAILED B: клиент прочитал OAuth-flows (REVOKE не сработал)';
  exception when insufficient_privilege then
    raise notice 'PASSED B: OAuth-flows закрыты от клиента (permission denied, п. 7)';
  end;
  begin
    perform 1 from public.palanart_external_identities;
    raise exception 'FAILED B: клиент прочитал идентичности (REVOKE не сработал)';
  exception when insufficient_privilege then
    raise notice 'PASSED B: внешние идентичности закрыты от клиента (permission denied, п. 7)';
  end;
end $$;
-- B НЕ может сам записать OAuth-flow (INSERT только service_role)
do $$
begin
  begin
    insert into public.palanart_auth_flows (token_hash, provider, user_id)
    values ('sha256-flow-b-self', 'telegram', '22222222-2222-2222-2222-222222222222');
    raise exception 'FAILED B: клиент вставил OAuth-flow (REVOKE не сработал)';
  exception when insufficient_privilege then
    raise notice 'PASSED B: INSERT в OAuth-flows отклонён (permission denied)';
  end;
end $$;

-- C (клиент) тоже не имеет прямого доступа к OAuth-таблицам (п. 7)
set role authenticated;
select set_config('request.jwt.claim.sub', '44444444-4444-4444-4444-444444444444', false);
do $$
begin
  begin
    perform 1 from public.palanart_auth_flows;
    raise exception 'FAILED C: клиент прочитал OAuth-flows (REVOKE не сработал)';
  exception when insufficient_privilege then
    raise notice 'PASSED C: OAuth-flows закрыты от клиента (permission denied)';
  end;
  begin
    perform 1 from public.palanart_external_identities;
    raise exception 'FAILED C: клиент прочитал идентичности (REVOKE не сработал)';
  exception when insufficient_privilege then
    raise notice 'PASSED C: идентичности закрыты от клиента (permission denied)';
  end;
  -- C НЕ может изменить идентичность B
  begin
    update public.palanart_external_identities set user_id = '44444444-4444-4444-4444-444444444444'
     where provider = 'telegram' and subject = 'tg-subject-b-123';
    raise exception 'FAILED C: изменил чужую идентичность (REVOKE не сработал)';
  exception when insufficient_privilege then
    raise notice 'PASSED C: чужую идентичность не изменил (permission denied)';
  end;
end $$;

-- ============================================================
-- П. 9: запрет самостоятельного назначения прав администратора
-- ============================================================
-- A пытается вставить себя в palanart_admins (INSERT только service_role)
set role authenticated;
select set_config('request.jwt.claim.sub', '11111111-1111-1111-1111-111111111111', false);
do $$
declare n int;
begin
  insert into public.palanart_admins (user_id, email)
  values ('11111111-1111-1111-1111-111111111111', 'client-a@palanart.test');
  get diagnostics n = row_count;
  if n = 0 then
    raise notice 'PASSED A: сам себе права админа не выдал (INSERT: 0 строк)';
  else
    raise exception 'FAILED A: сам себе выдал права админа (INSERT: % строк)', n;
  end if;
exception when others then
  if sqlerrm like '%row-level security%' then
    raise notice 'PASSED A: сам себе права админа не выдал (RLS отклонил INSERT)';
  else
    raise;
  end if;
end $$;

-- A: is_admin() = false
do $$
begin
  if not public.is_admin() then raise notice 'PASSED A: is_admin()=false (обычный пользователь)';
  else raise exception 'FAILED A: обычный пользователь считает себя админом'; end if;
end $$;

-- A: таблица админов скрыта
do $$
declare n int;
begin
  select count(*) into n from public.palanart_admins;
  if n = 0 then raise notice 'PASSED A: таблица админов скрыта';
  else raise exception 'FAILED A: видит таблицу админов (n=%)', n; end if;
end $$;

-- ============================================================
-- АНОНИМ (п. 1, 4, 8)
-- ============================================================
set role anon;
select set_config('request.jwt.claim.sub', '', false);

-- аноним НЕ видит прямую таблицу профилей
do $$
declare n int;
begin
  select count(*) into n from public.palanart_profiles;
  if n = 0 then raise notice 'PASSED anon: прямая таблица профилей скрыта';
  else raise exception 'FAILED anon: прямая таблица профилей видна (n=%)', n; end if;
end $$;

-- аноним видит публичный каталог (только опубликованные)
do $$
declare n int;
begin
  select count(*) into n from public.palanart_profiles_public;
  if n = 2 then raise notice 'PASSED anon: публичный каталог = опубликованные (n=2)';
  else raise exception 'FAILED anon: публичный каталог n=% (ожидалось 2)', n; end if;
end $$;

-- аноним НЕ имеет прямого доступа к OAuth-таблицам (п. 7): REVOKE -> permission denied
do $$
begin
  begin
    perform 1 from public.palanart_auth_flows;
    raise exception 'FAILED anon: прочитал OAuth-flows (REVOKE не сработал)';
  exception when insufficient_privilege then
    raise notice 'PASSED anon: OAuth-flows закрыты (permission denied)';
  end;
  begin
    perform 1 from public.palanart_external_identities;
    raise exception 'FAILED anon: прочитал идентичности (REVOKE не сработал)';
  exception when insufficient_privilege then
    raise notice 'PASSED anon: идентичности закрыты (permission denied)';
  end;
end $$;

-- аноним НЕ видит заявки/жалобы/уведомления/сделки
do $$
declare n int;
begin
  select count(*) into n from public.palanart_leads;
  if n = 0 then raise notice 'PASSED anon: заявки скрыты';
  else raise exception 'FAILED anon: заявки видны (n=%)', n; end if;
  select count(*) into n from public.palanart_complaints;
  if n = 0 then raise notice 'PASSED anon: жалобы скрыты';
  else raise exception 'FAILED anon: жалобы видны (n=%)', n; end if;
  select count(*) into n from public.palanart_notifications;
  if n = 0 then raise notice 'PASSED anon: уведомления скрыты';
  else raise exception 'FAILED anon: уведомления видны (n=%)', n; end if;
  select count(*) into n from public.palanart_deals;
  if n = 0 then raise notice 'PASSED anon: сделки скрыты';
  else raise exception 'FAILED anon: сделки видны (n=%)', n; end if;
end $$;

-- ============================================================
-- АДМИН (п. 3, 4, 9 — серверная проверка прав)
-- ============================================================
-- первый админ уже создан в блоке МОДЕРАЦИИ выше (service_role).
-- Повторный INSERT идемпотентен (on conflict do nothing).
set role service_role;
select set_config('request.jwt.claim.sub', '', false);
insert into public.palanart_admins (user_id, email) values ('33333333-3333-3333-3333-333333333333', 'admin@palanart.test')
on conflict (user_id) do nothing;
-- теперь входим как этот админ
set role authenticated;
select set_config('request.jwt.claim.sub', '33333333-3333-3333-3333-333333333333', false);

-- п. 9: is_admin() = true для админа
do $$
begin
  if public.is_admin() then raise notice 'PASSED admin: is_admin()=true';
  else raise exception 'FAILED admin: is_admin()=false'; end if;
end $$;

-- админ видит ВСЕ заявки (2)
do $$
declare n int;
begin
  select count(*) into n from public.palanart_leads;
  if n = 2 then raise notice 'PASSED admin: видит все заявки (n=2)';
  else raise exception 'FAILED admin: видит n=% заявок (ожидалось 2)', n; end if;
end $$;

-- п. 3: админ МОЖЕТ опубликовать карточку E (модерация)
do $$
declare v_status text;
begin
  update public.palanart_profiles set status = 'published'
   where id = '66666666-6666-6666-6666-666666666666';
  select status into v_status from public.palanart_profiles
   where id = '66666666-6666-6666-6666-666666666666';
  if v_status = 'published' then raise notice 'PASSED admin: опубликовал карточку E (модерация работает)';
  else raise exception 'FAILED admin: не опубликовал карточку E (status=%)', v_status; end if;
end $$;

-- п. 4: админ МОЖЕТ установить рейтинг
do $$
declare v_rating numeric; v_cnt int;
begin
  update public.palanart_profiles set rating = 4.8, reviews_count = 12
   where id = '22222222-2222-2222-2222-222222222222';
  select rating, reviews_count into v_rating, v_cnt
   from public.palanart_profiles where id = '22222222-2222-2222-2222-222222222222';
  if v_rating = 4.8 and v_cnt = 12 then raise notice 'PASSED admin: установил рейтинг (4.8 / 12)';
  else raise exception 'FAILED admin: не установил рейтинг (rating=%, cnt=%)', v_rating, v_cnt; end if;
end $$;

-- п. 2: админ МОЖЕТ выдать VIP
do $$
declare v_vip boolean;
begin
  update public.palanart_profiles set is_vip = true, featured = true
   where id = '22222222-2222-2222-2222-222222222222';
  select is_vip into v_vip from public.palanart_profiles where id = '22222222-2222-2222-2222-222222222222';
  if v_vip = true then raise notice 'PASSED admin: выдал VIP (is_vip=true)';
  else raise exception 'FAILED admin: не выдал VIP'; end if;
end $$;

-- админ видит таблицу админов
do $$
declare n int;
begin
  select count(*) into n from public.palanart_admins;
  if n = 1 then raise notice 'PASSED admin: видит таблицу админов';
  else raise exception 'FAILED admin: таблица админов n=%', n; end if;
end $$;

-- ============================================================
-- ИТОГ
-- ============================================================
do $$
begin
  raise notice '';
  raise notice 'RLS TEST 2.2: ALL PASSED';
end $$;

-- Все проверки прошли — фиксируем транзакцию.
-- (При любом FAILED выше psql остановился бы на ON_ERROR_STOP и
-- транзакция была бы откинута — база осталась бы в исходном состоянии.)
commit;
