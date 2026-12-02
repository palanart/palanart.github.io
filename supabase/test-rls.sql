-- ============================================================
-- PALANART — интеграционный тест RLS (п. 1,2,3,4,5,6,7,9,13)
-- Сценарий: аноним + 2 заказчика (A, C) + 3 исполнителя (B, D, E) + админ.
--   B, D — опубликованные карточки; E — черновик (pending).
--   A создаёт заявки на карточки B и D.
-- Эмуляция Supabase: роль (anon/authenticated/service_role)
-- + request.jwt.claim.sub (как PostgREST по JWT).
-- Запуск: psql -d palanart_review -f supabase/test-rls.sql
-- Ожидание: все PASSED и в конце "RLS TEST: ALL PASSED".
-- ============================================================
\set ON_ERROR_STOP on

-- ---------- сброс тестовых данных ----------
delete from public.palanart_notifications;
delete from public.palanart_complaints;
delete from public.palanart_reviews;
delete from public.palanart_quotes;
delete from public.palanart_deals;
delete from public.palanart_leads;
delete from public.palanart_board_posts;
delete from public.palanart_ads;
delete from public.palanart_profiles;
delete from public.palanart_admins;
delete from auth.users;

-- ---------- 6 аккаунтов ----------
insert into auth.users (id, email) values
  ('11111111-1111-1111-1111-111111111111', 'client-a@palanart.test'),
  ('44444444-4444-4444-4444-444444444444', 'client-c@palanart.test'),
  ('22222222-2222-2222-2222-222222222222', 'artist-b@palanart.test'),
  ('55555555-5555-5555-5555-555555555555', 'artist-d@palanart.test'),
  ('66666666-6666-6666-6666-666666666666', 'artist-e@palanart.test'),
  ('33333333-3333-3333-3333-333333333333', 'admin@palanart.test');

-- ============================================================
-- ИСПОЛНИТЕЛЬ B — публикует карточку (с телефоном/почтой)
-- ============================================================
set role authenticated;
select set_config('request.jwt.claim.sub', '22222222-2222-2222-2222-222222222222', false);
insert into public.palanart_profiles (user_id, name, full_name, role, city, phone, email, status, data)
values ('22222222-2222-2222-2222-222222222222', 'Артист Б', 'Артист Б', 'Ведущие',
        'Чебоксары', '+79000000001', 'artist-b@palanart.test', 'published',
        '{"name":"Артист Б","city":"Чебоксары"}'::jsonb);

-- ============================================================
-- ИСПОЛНИТЕЛЬ D — публикует карточку
-- ============================================================
set role authenticated;
select set_config('request.jwt.claim.sub', '55555555-5555-5555-5555-555555555555', false);
insert into public.palanart_profiles (user_id, name, full_name, role, city, phone, email, status, data)
values ('55555555-5555-5555-5555-555555555555', 'Артист Д', 'Артист Д', 'DJ',
        'Москва', '+79000000002', 'artist-d@palanart.test', 'published',
        '{"name":"Артист Д","city":"Москва"}'::jsonb);

-- ============================================================
-- ИСПОЛНИТЕЛЬ E — черновик (pending, не опубликован)
-- ============================================================
set role authenticated;
select set_config('request.jwt.claim.sub', '66666666-6666-6666-6666-666666666666', false);
insert into public.palanart_profiles (user_id, name, full_name, role, city, phone, email, status, data)
values ('66666666-6666-6666-6666-666666666666', 'Артист Е', 'Артист Е', 'Музыканты',
        'Казань', '+79000000003', 'artist-e@palanart.test', 'pending',
        '{"name":"Артист Е","city":"Казань"}'::jsonb);

-- ============================================================
-- ЗАКАЗЧИК A — заявки на карточки B и D
-- ============================================================
set role authenticated;
select set_config('request.jwt.claim.sub', '11111111-1111-1111-1111-111111111111', false);

insert into public.palanart_leads (customer_user_id, profile_id, city, event_date, status, data)
values ('11111111-1111-1111-1111-111111111111',
        (select p.id from public.palanart_profiles p where p.user_id = '22222222-2222-2222-2222-222222222222'),
        'Чебоксары', '2026-12-31', 'new', '{"city":"Чебоксары","status":"new"}'::jsonb);

insert into public.palanart_leads (customer_user_id, profile_id, city, event_date, status, data)
values ('11111111-1111-1111-1111-111111111111',
        (select p.id from public.palanart_profiles p where p.user_id = '55555555-5555-5555-5555-555555555555'),
        'Москва', '2027-01-15', 'new', '{"city":"Москва","status":"new"}'::jsonb);

-- п. 6: A видит СВОИ заявки (2)
do $$
declare n int;
begin
  select count(*) into n from public.palanart_leads where customer_user_id = '11111111-1111-1111-1111-111111111111';
  if n = 2 then raise notice 'PASSED A: видит свои заявки (n=2)';
  else raise exception 'FAILED A: своих заявок n=%', n; end if;
end $$;

-- п. 2: A НЕ может изменить чужую карточку B
do $$
declare n int;
begin
  update public.palanart_profiles set name = 'Взлом A'
   where user_id = '22222222-2222-2222-2222-222222222222';
  get diagnostics n = row_count;
  if n = 0 then raise notice 'PASSED A: чужую карточку не изменил (RLS)';
  else raise exception 'FAILED A: изменил чужую карточку (n=%)', n; end if;
end $$;

-- п. 2: A НЕ может удалить чужую карточку B
do $$
declare n int;
begin
  delete from public.palanart_profiles
   where user_id = '22222222-2222-2222-2222-222222222222';
  get diagnostics n = row_count;
  if n = 0 then raise notice 'PASSED A: чужую карточку не удалил (RLS)';
  else raise exception 'FAILED A: удалил чужую карточку (n=%)', n; end if;
end $$;

-- ============================================================
-- ЗАКАЗЧИК C — изоляция от A (п. 6)
-- ============================================================
set role authenticated;
select set_config('request.jwt.claim.sub', '44444444-4444-4444-4444-444444444444', false);

-- C НЕ видит заявки A
do $$
declare n int;
begin
  select count(*) into n from public.palanart_leads;
  if n = 0 then raise notice 'PASSED C: чужие заявки A не видны';
  else raise exception 'FAILED C: видит чужие заявки (n=%)', n; end if;
end $$;

-- C НЕ видит уведомления A (пока пусто)
do $$
declare n int;
begin
  select count(*) into n from public.palanart_notifications;
  if n = 0 then raise notice 'PASSED C: чужие уведомления не видны (пусто)';
  else raise exception 'FAILED C: видит чужие уведомления (n=%)', n; end if;
end $$;

-- C создаёт СВОЮ жалобу (кнопка «Сообщить об ошибке»)
insert into public.palanart_complaints (user_id, type, subject, text)
values ('44444444-4444-4444-4444-444444444444', 'error', 'Тест', 'текст жалобы C');

-- C видит СВОЮ жалобу
do $$
declare n int;
begin
  select count(*) into n from public.palanart_complaints where user_id = '44444444-4444-4444-4444-444444444444';
  if n = 1 then raise notice 'PASSED C: видит свою жалобу';
  else raise exception 'FAILED C: своих жалоб n=%', n; end if;
end $$;

-- ============================================================
-- ЗАКАЗЧИК A — личное уведомление + изоляция жалоб
-- ============================================================
set role authenticated;
select set_config('request.jwt.claim.sub', '11111111-1111-1111-1111-111111111111', false);

insert into public.palanart_notifications (user_id, role, message)
values ('11111111-1111-1111-1111-111111111111', 'customer', 'Ваша заявка принята');

-- A видит СВОЁ уведомление
do $$
declare n int;
begin
  select count(*) into n from public.palanart_notifications where user_id = '11111111-1111-1111-1111-111111111111';
  if n = 1 then raise notice 'PASSED A: видит своё уведомление';
  else raise exception 'FAILED A: своих уведомлений n=%', n; end if;
end $$;

-- A НЕ видит чужую жалобу C
do $$
declare n int;
begin
  select count(*) into n from public.palanart_complaints where user_id = '44444444-4444-4444-4444-444444444444';
  if n = 0 then raise notice 'PASSED A: чужая жалоба C не видна';
  else raise exception 'FAILED A: видит чужую жалобу C (n=%)', n; end if;
end $$;

-- ============================================================
-- ИСПОЛНИТЕЛЬ B — видит заявки ТОЛЬКО по своей карточке (п. 6)
-- ============================================================
set role authenticated;
select set_config('request.jwt.claim.sub', '22222222-2222-2222-2222-222222222222', false);

-- B видит заявку на СВОЮ карточку (1)
do $$
declare n int;
begin
  select count(*) into n from public.palanart_leads l
   where l.profile_id = (select p.id from public.palanart_profiles p where p.user_id = '22222222-2222-2222-2222-222222222222');
  if n = 1 then raise notice 'PASSED B: видит заявку по своей карточке (n=1)';
  else raise exception 'FAILED B: заявок по своей карточке n=%', n; end if;
end $$;

-- B НЕ видит заявку на карточку D
do $$
declare n int;
begin
  select count(*) into n from public.palanart_leads l
   where l.profile_id = (select p.id from public.palanart_profiles p where p.user_id = '55555555-5555-5555-5555-555555555555');
  if n = 0 then raise notice 'PASSED B: чужую заявку (на карточку D) не видит';
  else raise exception 'FAILED B: видит чужую заявку (n=%)', n; end if;
end $$;

-- B НЕ может удалить заявку заказчика A
do $$
declare n int;
begin
  delete from public.palanart_leads
   where customer_user_id = '11111111-1111-1111-1111-111111111111';
  get diagnostics n = row_count;
  if n = 0 then raise notice 'PASSED B: чужую заявку не удалил (RLS)';
  else raise exception 'FAILED B: удалил чужую заявку (n=%)', n; end if;
end $$;

-- ============================================================
-- ИСПОЛНИТЕЛЬ D — видит заявки ТОЛЬКО по своей карточке (п. 6)
-- ============================================================
set role authenticated;
select set_config('request.jwt.claim.sub', '55555555-5555-5555-5555-555555555555', false);

-- D видит заявку на СВОЮ карточку (1)
do $$
declare n int;
begin
  select count(*) into n from public.palanart_leads l
   where l.profile_id = (select p.id from public.palanart_profiles p where p.user_id = '55555555-5555-5555-5555-555555555555');
  if n = 1 then raise notice 'PASSED D: видит заявку по своей карточке (n=1)';
  else raise exception 'FAILED D: заявок по своей карточке n=%', n; end if;
end $$;

-- D НЕ видит заявку на карточку B
do $$
declare n int;
begin
  select count(*) into n from public.palanart_leads l
   where l.profile_id = (select p.id from public.palanart_profiles p where p.user_id = '22222222-2222-2222-2222-222222222222');
  if n = 0 then raise notice 'PASSED D: чужую заявку (на карточку B) не видит';
  else raise exception 'FAILED D: видит чужую заявку (n=%)', n; end if;
end $$;

-- ============================================================
-- ИСПОЛНИТЕЛЬ E — черновик, заявок нет
-- ============================================================
set role authenticated;
select set_config('request.jwt.claim.sub', '66666666-6666-6666-6666-666666666666', false);

-- E видит СВОЮ карточку (черновик)
do $$
declare n int;
begin
  select count(*) into n from public.palanart_profiles where user_id = '66666666-6666-6666-6666-666666666666';
  if n = 1 then raise notice 'PASSED E: видит свою карточку (черновик)';
  else raise exception 'FAILED E: не видит свою карточку'; end if;
end $$;

-- E НЕ видит заявки по чужим карточкам
do $$
declare n int;
begin
  select count(*) into n from public.palanart_leads;
  if n = 0 then raise notice 'PASSED E: чужие заявки не видит';
  else raise exception 'FAILED E: видит чужие заявки (n=%)', n; end if;
end $$;

-- ============================================================
-- П. 13: самовыдача VIP обычным пользователем запрещена
-- ============================================================
set role authenticated;
select set_config('request.jwt.claim.sub', '22222222-2222-2222-2222-222222222222', false);

-- B пытается сам себе выдать VIP
update public.palanart_profiles
   set is_vip = true, featured = true, vip_until = now() + interval '30 days'
 where user_id = '22222222-2222-2222-2222-222222222222';

do $$
declare v_vip boolean; v_feat boolean;
begin
  select is_vip, featured into v_vip, v_feat
   from public.palanart_profiles where user_id = '22222222-2222-2222-2222-222222222222';
  if v_vip = false and v_feat = false then
    raise notice 'PASSED B: сам себе VIP не выдал (триггер guard_vip_fields)';
  else
    raise exception 'FAILED B: сам себе VIP выдал (vip=%, feat=%)', v_vip, v_feat;
  end if;
end $$;

-- ============================================================
-- АНОНИМ (п. 1, 6)
-- ============================================================
set role anon;
select set_config('request.jwt.claim.sub', '', false);

-- аноним НЕ видит заявки
do $$
declare n int;
begin
  select count(*) into n from public.palanart_leads;
  if n = 0 then raise notice 'PASSED anon: заявки скрыты';
  else raise exception 'FAILED anon: заявки видны (n=%)', n; end if;
end $$;

-- аноним НЕ видит жалобы
do $$
declare n int;
begin
  select count(*) into n from public.palanart_complaints;
  if n = 0 then raise notice 'PASSED anon: жалобы скрыты';
  else raise exception 'FAILED anon: жалобы видны (n=%)', n; end if;
end $$;

-- аноним НЕ видит уведомления
do $$
declare n int;
begin
  select count(*) into n from public.palanart_notifications;
  if n = 0 then raise notice 'PASSED anon: уведомления скрыты';
  else raise exception 'FAILED anon: уведомления видны (n=%)', n; end if;
end $$;

-- аноним НЕ видит сделки
do $$
declare n int;
begin
  select count(*) into n from public.palanart_deals;
  if n = 0 then raise notice 'PASSED anon: сделки скрыты';
  else raise exception 'FAILED anon: сделки видны (n=%)', n; end if;
end $$;

-- аноним НЕ видит прямую таблицу профилей
do $$
declare n int;
begin
  select count(*) into n from public.palanart_profiles;
  if n = 0 then raise notice 'PASSED anon: прямая таблица профилей скрыта';
  else raise exception 'FAILED anon: прямая таблица профилей видна (n=%)', n; end if;
end $$;

-- п. 1: аноним через публичную вью видит ТОЛЬКО опубликованные (B, D),
-- черновик E скрыт; телефон/почта исключены из схемы вью
do $$
declare
  n int;
  v_phone int;
  v_email int;
begin
  select count(*) into n from public.palanart_profiles_public;
  if n = 2 then
    raise notice 'PASSED anon: публичный каталог отдаёт только опубликованные (n=2, черновик E скрыт)';
  else
    raise exception 'FAILED anon: публичный каталог n=% (ожидалось 2)', n;
  end if;
  select count(*) into v_phone from information_schema.columns
   where table_schema='public' and table_name='palanart_profiles_public' and column_name='phone';
  select count(*) into v_email from information_schema.columns
   where table_schema='public' and table_name='palanart_profiles_public' and column_name='email';
  if v_phone = 0 and v_email = 0 then
    raise notice 'PASSED anon: телефон и почта исключены из публичного каталога';
  else
    raise exception 'FAILED anon: телефон/почта в публичной вью (phone=%, email=%)', v_phone, v_email;
  end if;
end $$;

-- ============================================================
-- АДМИН (п. 3 — серверная проверка прав)
-- ============================================================
-- первый админ создаётся через service_role (обход RLS, как при бутстрапе)
set role service_role;
insert into public.palanart_admins (user_id, email) values ('33333333-3333-3333-3333-333333333333', 'admin@palanart.test');
-- теперь входим как этот админ
set role authenticated;
select set_config('request.jwt.claim.sub', '33333333-3333-3333-3333-333333333333', false);

-- п. 3: is_admin() = true для админа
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

-- админ видит ВСЕ жалобы (1)
do $$
declare n int;
begin
  select count(*) into n from public.palanart_complaints;
  if n = 1 then raise notice 'PASSED admin: видит все жалобы';
  else raise exception 'FAILED admin: жалоб n=%', n; end if;
end $$;

-- п. 3: админ может изменить чужую карточку
do $$
declare n int;
begin
  update public.palanart_profiles set name = 'Артист Б (адм)' where user_id = '22222222-2222-2222-2222-222222222222';
  get diagnostics n = row_count;
  if n = 1 then raise notice 'PASSED admin: изменил чужую карточку';
  else raise exception 'FAILED admin: не изменил карточку'; end if;
end $$;

-- п. 13: админ МОЖЕТ выдать VIP
do $$
declare v_vip boolean;
begin
  update public.palanart_profiles set is_vip = true where user_id = '22222222-2222-2222-2222-222222222222';
  select is_vip into v_vip from public.palanart_profiles where user_id = '22222222-2222-2222-2222-222222222222';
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
-- П. 3: обычный пользователь НЕ может сам себе выдать права админа
-- ============================================================
set role authenticated;
select set_config('request.jwt.claim.sub', '11111111-1111-1111-1111-111111111111', false);

-- A пытается вставить себя в palanart_admins (нет политики INSERT для authenticated).
-- INSERT, нарушающий RLS, бросает "new row violates row-level security policy" —
-- это и есть защита. Ловим исключение как PASSED.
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
-- ИТОГ
-- ============================================================
do $$
begin
  raise notice '';
  raise notice 'RLS TEST: ALL PASSED';
end $$;
