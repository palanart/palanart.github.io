-- ============================================================================
-- PALANART — ОЧИСТКА ТЕСТОВЫХ АККАУНТОВ (п.7)
--
-- Назначение: безопасное удаление пользователей, созданных автотестами
-- (admin-gate.test.py, cabinet-session.test.py) при разработке.
--
-- ВАЖНО:
--   * Удаляются ТОЛЬКО пользователи с e-mail по паттернам тестов.
--     Реальные аккаунты (в т.ч. админ i0625156@gmail.com) НЕ затрагиваются.
--   * Self-delete через API отключён (405), поэтому очистка идёт через
--     SQL Editor / Dashboard Supabase (service_role).
--   * Скрипт идемпотентен: повторный прогон безопасен.
--
-- КАК ВЫПОЛНИТЬ:
--   1. Откройте Supabase Dashboard → SQL Editor.
--   2. Сначала выполните СЕКЦИЮ 1 (просмотр) — убедитесь, что список
--      совпадает с тестовыми аккаунтами и реальные пользователи не в нём.
--   3. Затем выполните СЕКЦИЮ 2 (удаление).
--
-- ПАТТЕРНЫ ТЕСТОВЫХ E-MAIL (из тест-скриптов):
--   palart-admin-<unix-ts>@euploading.com    (admin-gate.test.py)
--   palanart-cab-<unix-ts>@euploading.com    (cabinet-session.test.py)
--   login-probe-<unix-ts>@palanart.test      (разовые проверки)
--   probe-del-<unix-ts>@euploading.com       (разовые проверки self-delete)
-- ============================================================================

-- ----------------------------------------------------------------------------
-- СЕКЦИЯ 1: ПРОСМОТР (только чтение, ничего не меняет)
-- ----------------------------------------------------------------------------
-- Список всех пользователей, которые ПОДХОДЯТ под тестовые паттерны.
-- Осмотрите e-mail и created_at перед удалением.
select
  u.id                                   as user_id,
  u.email,
  u.created_at,
  (u.email_confirmed_at is not null)     as confirmed,
  case
    when u.email like 'palart-admin-%@euploading.com'   then 'admin-gate'
    when u.email like 'palanart-cab-%@euploading.com'   then 'cabinet-session'
    when u.email like 'login-probe-%@palanart.test'     then 'login-probe'
    when u.email like 'probe-del-%@euploading.com'      then 'probe-del'
    else 'other-test'
  end                                    as source
from auth.users u
where
  u.email like 'palart-admin-%@euploading.com'
  or u.email like 'palanart-cab-%@euploading.com'
  or u.email like 'login-probe-%@palanart.test'
  or u.email like 'probe-del-%@euploading.com'
order by u.created_at desc;

-- Контроль: сколько таких пользователей всего.
select count(*) as test_accounts_count
from auth.users u
where
  u.email like 'palart-admin-%@euploading.com'
  or u.email like 'palanart-cab-%@euploading.com'
  or u.email like 'login-probe-%@palanart.test'
  or u.email like 'probe-del-%@euploading.com';

-- ----------------------------------------------------------------------------
-- СЕКЦИЯ 2: УДАЛЕНИЕ (выполнять ПОСЛЕ проверки СЕКЦИИ 1)
-- ----------------------------------------------------------------------------
-- Удаляем связанные записи (в порядке зависимостей), затем самого пользователя.
-- Обёрнуто в транзакцию: либо всё, либо ничего.

begin;

-- 1) Заявки/котировки/отзывы, привязанные к тестовым пользователям
delete from public.palanart_leads    l where l.customer_user_id in (select id from auth.users where email like 'palart-admin-%@euploading.com' or email like 'palanart-cab-%@euploading.com' or email like 'login-probe-%@palanart.test' or email like 'probe-del-%@euploading.com');
delete from public.palanart_quotes   q where q.customer_user_id in (select id from auth.users where email like 'palart-admin-%@euploading.com' or email like 'palanart-cab-%@euploading.com' or email like 'login-probe-%@palanart.test' or email like 'probe-del-%@euploading.com');
delete from public.palanart_reviews  r where r.customer_user_id in (select id from auth.users where email like 'palart-admin-%@euploading.com' or email like 'palanart-cab-%@euploading.com' or email like 'login-probe-%@palanart.test' or email like 'probe-del-%@euploading.com');

-- 2) Профили исполнителей/заказчиков тестовых пользователей
delete from public.palanart_profiles p where p.user_id in (select id from auth.users where email like 'palart-admin-%@euploading.com' or email like 'palanart-cab-%@euploading.com' or email like 'login-probe-%@palanart.test' or email like 'probe-del-%@euploading.com');

-- 3) Сам пользователь (cascade по auth.identities/auth.sessions)
delete from auth.users u
where
  u.email like 'palart-admin-%@euploading.com'
  or u.email like 'palanart-cab-%@euploading.com'
  or u.email like 'login-probe-%@palanart.test'
  or u.email like 'probe-del-%@euploading.com';

commit;

-- Итог: сколько осталось после очистки (должно быть 0 по этим паттернам).
select count(*) as remaining_test_accounts
from auth.users u
where
  u.email like 'palart-admin-%@euploading.com'
  or u.email like 'palanart-cab-%@euploading.com'
  or u.email like 'login-probe-%@palanart.test'
  or u.email like 'probe-del-%@euploading.com';
