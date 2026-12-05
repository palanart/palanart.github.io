-- ============================================================
-- PALANART — ПУНКТ 8: ПОЛНЫЙ ЦИКЛ МОДЕРАЦИИ (изолированная БД)
--
-- Точная копия боевого потока фронтенда:
--   1. Исполнитель создаёт анкету (INSERT, toRow: approved->published)
--      -> гард сбрасывает в pending, is_vip/featured=false.
--   2. Аноним НЕ видит pending (публичное представление).
--   3. Админ одобряет (UPDATE status='published').
--   4. Аноним ВИДИТ одобренную (правильные данные, без phone/email).
--   5. Исполнитель правит СВОЮ анкету (цена/город) -> видно в представлении.
--   6. Исполнитель НЕ может править чужую (RLS).
--   7. Админ скрывает (status='hidden') -> аноним не видит.
--   8. Админ блокирует (status='blocked') -> аноним не видит.
--   9. Админ ставит VIP/featured -> видно в представлении.
--   10. Не-админ НЕ может сам опубликоваться (гард).
--
-- Требует маркер public.palanart_test_db (защита от боевой БД).
-- Запуск:
--   psql -d palanart_p8 -f supabase/test-moderation-cycle.sql
-- Ожидание: 10 x PASSED и "MODERATION CYCLE: ALL PASSED".
-- ============================================================
\set ON_ERROR_STOP on

do $$
begin
  if not exists (select 1 from pg_class c join pg_namespace n on n.oid = c.relnamespace
                 where n.nspname = 'public' and c.relname = 'palanart_test_db') then
    raise exception
      'MODERATION-CYCLE: база не помечена как тестовая (нет public.palanart_test_db).';
  end if;
end $$;

-- ---------- Чистим только свои тестовые данные ----------
delete from public.palanart_profiles where id in (
  'aaaaaaaa-aaaa-aaaa-aaaa-aaaaaaaaaaa1',
  'bbbbbbbb-bbbb-bbbb-bbbb-bbbbbbbbbbb2',
  'cccccccc-cccc-cccc-cccc-ccccccccccc3',
  'dddddddd-dddd-dddd-dddd-ddddddddddd4');
delete from public.palanart_admins where user_id in (
  'cccccccc-cccc-cccc-cccc-ccccccccccc3');
delete from auth.users where email like '%@modcycle.test';

-- ---------- Тестовые аккаунты ----------
insert into auth.users (id, email) values
  ('aaaaaaaa-aaaa-aaaa-aaaa-aaaaaaaaaaa1', 'artist-x@modcycle.test'),
  ('bbbbbbbb-bbbb-bbbb-bbbb-bbbbbbbbbbb2', 'artist-y@modcycle.test'),
  ('cccccccc-cccc-cccc-cccc-ccccccccccc3', 'admin@modcycle.test'),
  ('dddddddd-dddd-dddd-dddd-ddddddddddd4', 'client-z@modcycle.test');

-- ============================================================
-- ШАГ 1: Исполнитель X создаёт анкету (как фронтенд: status=published)
-- Гард обязан сбросить в pending и обнулить VIP/featured.
-- ============================================================
set role authenticated;
select set_config('request.jwt.claim.sub', 'aaaaaaaa-aaaa-aaaa-aaaa-aaaaaaaaaaa1', false);
insert into public.palanart_profiles
  (id, user_id, full_name, name, role, city, phone, email, category, price_min, price_max, status)
values
  ('aaaaaaaa-aaaa-aaaa-aaaa-aaaaaaaaaaa1', 'aaaaaaaa-aaaa-aaaa-aaaa-aaaaaaaaaaa1',
   'Исполнитель Х', 'Исполнитель Х', 'artist', 'Москва', '+79000000001',
   'artist-x@modcycle.test', 'Ведущие', 15000, 25000, 'published');

do $$
declare n int; v_vip boolean; v_feat boolean;
begin
  select is_vip, featured into v_vip, v_feat
    from public.palanart_profiles where id = 'aaaaaaaa-aaaa-aaaa-aaaa-aaaaaaaaaaa1' and status = 'pending';
  select count(*) into n from public.palanart_profiles
    where id = 'aaaaaaaa-aaaa-aaaa-aaaa-aaaaaaaaaaa1' and status = 'pending';
  if n = 1 and not v_vip and not v_feat then
    raise notice 'PASSED 1: гард сбросил self-publish в pending, VIP/featured обнулены';
  else
    raise exception 'FAILED 1: после INSERT статус не pending или VIP/featured не обнулены (n=%, vip=%, feat=%)', n, v_vip, v_feat;
  end if;
end $$;

-- ============================================================
-- ШАГ 2: Аноним НЕ видит pending в публичном представлении
-- ============================================================
set role anon;
select set_config('request.jwt.claim.sub', '', false);
do $$
declare n int;
begin
  select count(*) into n from public.palanart_profiles_public
    where id = 'aaaaaaaa-aaaa-aaaa-aaaa-aaaaaaaaaaa1';
  if n = 0 then
    raise notice 'PASSED 2: аноним не видит pending-анкету в публичном каталоге';
  else
    raise exception 'FAILED 2: аноним видит pending-анкету (n=%)', n;
  end if;
end $$;

-- ============================================================
-- ШАГ 3: Админ одобряет (UPDATE status='published')
-- ============================================================
-- Админа назначает владелец через service_role (RLS: admins_admin_only_insert)
set role service_role;
select set_config('request.jwt.claim.sub', '', false);
insert into public.palanart_admins (user_id, email, name)
  values ('cccccccc-cccc-cccc-cccc-ccccccccccc3', 'admin@modcycle.test', 'Тестовый админ');

-- Админ одобряет (authenticated + is_admin()=true)
set role authenticated;
select set_config('request.jwt.claim.sub', 'cccccccc-cccc-cccc-cccc-ccccccccccc3', false);
update public.palanart_profiles set status = 'published'
  where id = 'aaaaaaaa-aaaa-aaaa-aaaa-aaaaaaaaaaa1';

do $$
declare n int;
begin
  select count(*) into n from public.palanart_profiles
    where id = 'aaaaaaaa-aaaa-aaaa-aaaa-aaaaaaaaaaa1' and status = 'published';
  if n = 1 then
    raise notice 'PASSED 3: админ одобрил анкету (status=published)';
  else
    raise exception 'FAILED 3: анкета не опубликована админом (n=%)', n;
  end if;
end $$;

-- ============================================================
-- ШАГ 4: Аноним ВИДИТ одобренную; данные корректны; phone/email скрыты
-- ============================================================
set role anon;
select set_config('request.jwt.claim.sub', '', false);
do $$
declare n int; v_city text; v_price int; v_cat text;
begin
  select city, price_min, category into v_city, v_price, v_cat
    from public.palanart_profiles_public where id = 'aaaaaaaa-aaaa-aaaa-aaaa-aaaaaaaaaaa1';
  select count(*) into n from public.palanart_profiles_public
    where id = 'aaaaaaaa-aaaa-aaaa-aaaa-aaaaaaaaaaa1';
  if n = 1 and v_city = 'Москва' and v_price = 15000 and v_cat = 'Ведущие' then
    raise notice 'PASSED 4: аноним видит одобренную (город/цена/категория корректны)';
  else
    raise exception 'FAILED 4: данные одобренной анкеты неверны (n=%, city=%, price=%, cat=%)', n, v_city, v_price, v_cat;
  end if;
  -- phone/email не должны быть колонками публичного представления
  if exists (select 1 from information_schema.columns
             where table_name = 'palanart_profiles_public'
               and column_name in ('phone','email')) then
    raise exception 'FAILED 4b: в публичном представлении есть phone/email';
  end if;
  raise notice 'PASSED 4b: phone/email скрыты из публичного представления';
end $$;

-- ============================================================
-- ШАГ 5: Исполнитель правит СВОЮ анкету (цена/город) -> видно
-- ============================================================
set role authenticated;
select set_config('request.jwt.claim.sub', 'aaaaaaaa-aaaa-aaaa-aaaa-aaaaaaaaaaa1', false);
update public.palanart_profiles set price_min = 20000, city = 'Санкт-Петербург'
  where id = 'aaaaaaaa-aaaa-aaaa-aaaa-aaaaaaaaaaa1';

set role anon;
select set_config('request.jwt.claim.sub', '', false);
do $$
declare v_city text; v_price int;
begin
  select city, price_min into v_city, v_price
    from public.palanart_profiles_public where id = 'aaaaaaaa-aaaa-aaaa-aaaa-aaaaaaaaaaa1';
  if v_city = 'Санкт-Петербург' and v_price = 20000 then
    raise notice 'PASSED 5: правки исполнителя (город/цена) видны в публичном каталоге';
  else
    raise exception 'FAILED 5: правки не отразились (city=%, price=%)', v_city, v_price;
  end if;
end $$;

-- ============================================================
-- ШАГ 6: Исполнитель Y НЕ может править чужую анкету (RLS)
-- ============================================================
set role authenticated;
select set_config('request.jwt.claim.sub', 'bbbbbbbb-bbbb-bbbb-bbbb-bbbbbbbbbbb2', false);
do $$
declare n int; v_city text;
begin
  begin
    update public.palanart_profiles set city = 'Казань'
      where id = 'aaaaaaaa-aaaa-aaaa-aaaa-aaaaaaaaaaa1';
    get diagnostics n = row_count;
    if n = 0 then
      raise notice 'PASSED 6: RLS скрыла чужую анкету (0 строк обновлено)';
    else
      raise exception 'FAILED 6: чужая анкета обновлена (n=%)', n;
    end if;
  exception when others then
    if sqlstate = '42501' then
      raise notice 'PASSED 6: RLS отклонила чужое UPDATE (42501)';
    else
      raise;
    end if;
  end;
  -- Фактическая проверка: город не изменился
  select city into v_city from public.palanart_profiles
    where id = 'aaaaaaaa-aaaa-aaaa-aaaa-aaaaaaaaaaa1';
  if v_city <> 'Санкт-Петербург' then
    raise exception 'FAILED 6b: данные чужой анкеты изменились (city=%)', v_city;
  end if;
end $$;

-- ============================================================
-- ШАГ 7: Админ скрывает (status='hidden') -> аноним не видит
-- ============================================================
set role authenticated;
select set_config('request.jwt.claim.sub', 'cccccccc-cccc-cccc-cccc-ccccccccccc3', false);
update public.palanart_profiles set status = 'hidden'
  where id = 'aaaaaaaa-aaaa-aaaa-aaaa-aaaaaaaaaaa1';

set role anon;
select set_config('request.jwt.claim.sub', '', false);
do $$
declare n int;
begin
  select count(*) into n from public.palanart_profiles_public
    where id = 'aaaaaaaa-aaaa-aaaa-aaaa-aaaaaaaaaaa1';
  if n = 0 then
    raise notice 'PASSED 7: скрытая анкета не видна анониму';
  else
    raise exception 'FAILED 7: скрытая анкета видна анониму (n=%)', n;
  end if;
end $$;

-- ============================================================
-- ШАГ 8: Админ блокирует (status='blocked') -> аноним не видит
-- ============================================================
set role authenticated;
select set_config('request.jwt.claim.sub', 'cccccccc-cccc-cccc-cccc-ccccccccccc3', false);
update public.palanart_profiles set status = 'blocked'
  where id = 'aaaaaaaa-aaaa-aaaa-aaaa-aaaaaaaaaaa1';

set role anon;
select set_config('request.jwt.claim.sub', '', false);
do $$
declare n int;
begin
  select count(*) into n from public.palanart_profiles_public
    where id = 'aaaaaaaa-aaaa-aaaa-aaaa-aaaaaaaaaaa1';
  if n = 0 then
    raise notice 'PASSED 8: заблокированная анкета не видна анониму';
  else
    raise exception 'FAILED 8: заблокированная анкета видна анониму (n=%)', n;
  end if;
end $$;

-- ============================================================
-- ШАГ 9: Админ публикует + ставит VIP/featured -> видно
-- ============================================================
set role authenticated;
select set_config('request.jwt.claim.sub', 'cccccccc-cccc-cccc-cccc-ccccccccccc3', false);
update public.palanart_profiles
  set status = 'published', is_vip = true, featured = true,
      vip_until = now() + interval '30 days'
  where id = 'aaaaaaaa-aaaa-aaaa-aaaa-aaaaaaaaaaa1';

set role anon;
select set_config('request.jwt.claim.sub', '', false);
do $$
declare n int; v_vip boolean; v_feat boolean;
begin
  select is_vip, featured into v_vip, v_feat
    from public.palanart_profiles_public where id = 'aaaaaaaa-aaaa-aaaa-aaaa-aaaaaaaaaaa1';
  select count(*) into n from public.palanart_profiles_public
    where id = 'aaaaaaaa-aaaa-aaaa-aaaa-aaaaaaaaaaa1';
  if n = 1 and v_vip and v_feat then
    raise notice 'PASSED 9: VIP/featured от админа видны в публичном каталоге';
  else
    raise exception 'FAILED 9: VIP/featured не видны (n=%, vip=%, feat=%)', n, v_vip, v_feat;
  end if;
end $$;

-- ============================================================
-- ШАГ 10: Не-админ НЕ может сам опубликоваться (гард)
-- Исполнитель Y создаёт анкету со status='published' -> pending.
-- ============================================================
set role authenticated;
select set_config('request.jwt.claim.sub', 'bbbbbbbb-bbbb-bbbb-bbbb-bbbbbbbbbbb2', false);
insert into public.palanart_profiles
  (id, user_id, full_name, name, role, city, phone, email, category, price_min, price_max, status)
values
  ('bbbbbbbb-bbbb-bbbb-bbbb-bbbbbbbbbbb2', 'bbbbbbbb-bbbb-bbbb-bbbb-bbbbbbbbbbb2',
   'Исполнитель Y', 'Исполнитель Y', 'artist', 'Казань', '+79000000002',
   'artist-y@modcycle.test', 'DJ', 10000, 18000, 'published');

do $$
declare n int;
begin
  select count(*) into n from public.palanart_profiles
    where id = 'bbbbbbbb-bbbb-bbbb-bbbb-bbbbbbbbbbb2' and status = 'pending';
  if n = 1 then
    raise notice 'PASSED 10: самопубликация не-админа сброшена в pending';
  else
    raise exception 'FAILED 10: самопубликация не-админа не сброшена (n=%)', n;
  end if;
end $$;

-- ============================================================
-- Очистка тестовых данных
-- ============================================================
-- Очистка как superuser (postgres): в локальном моке service_role не имеет
-- DELETE на auth.users (в боевом Supabase — имеет). Сбрасываем роль.
reset role;
delete from public.palanart_profiles where id in (
  'aaaaaaaa-aaaa-aaaa-aaaa-aaaaaaaaaaa1',
  'bbbbbbbb-bbbb-bbbb-bbbb-bbbbbbbbbbb2');
delete from public.palanart_admins where user_id = 'cccccccc-cccc-cccc-cccc-ccccccccccc3';
delete from auth.users where email like '%@modcycle.test';

select 'MODERATION CYCLE: ALL PASSED' as result;
