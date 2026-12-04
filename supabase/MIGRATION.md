# PALANART — Инструкция по миграции схемы 2.0 → 2.3

## ВЕРСИЯ 2.3 (03.12.2026) — ЕДИНЫЙ ФАЙЛ МИГРАЦИИ

**Главное изменение 2.3:** миграция и новая схема объединены в **ОДИН файл**
`supabase/migration-2.3.sql`, который выполняется в **ОДНОЙ атомарной
транзакции** (BEGIN ... COMMIT).

### Почему (по независимой проверке, п. 12–14)

В версии 2.2 `migration.sql` удалял ВСЕ старые RLS-политики `palanart_*` и делал
`COMMIT`, а новую схему (`schema.sql`) требовалось запускать **отдельно**. Между
DROP и CREATE новых политик было окно без политик, и это были ДВЕ транзакции —
при сбое между ними база оставалась без RLS.

В 2.3 порядок внутри одной транзакции:
1. Snapshot данных и метаданных → `palanart_backup`;
2. DROP старых политик;
3. Миграция привязки user_id;
4. **Полная новая схема** (таблицы, функции, политики, триггеры, GRANT, storage);
5. Контрольные проверки;
6. COMMIT.

Либо всё применено, либо (при любой ошибке) ничего не изменилось. Атомарность
проверена: намеренный сбой посередине → ROLLBACK вернул старые 8 политик и данные.

### Как применить (боевая база)

1. Supabase Dashboard → **SQL Editor** → New query.
2. Вставить **весь** файл `supabase/migration-2.3.sql` → Run.
3. Дождаться результата (в конце — блок контрольных проверок).
4. Выполнить `supabase/verify-live.sql` (read-only, без удаления пользователей).
5. Назначить администратора (см. конец migration-2.3.sql).

**Исправления в 2.3:**
* п. 12/13 — одна атомарная транзакция (было две);
* п. 14 — убраны psql-команды (`\set ON_ERROR_STOP on`) из migration и rollback;
* rollback.sql — добавлены в список удаления 5 таблиц 2.2 (admin_actions,
  availability, customers, portfolio_items, settings), которые раньше оставались.

Проверено на PostgreSQL 17 (копия структуры боевой базы): миграция → RLS
**51/51 PASSED** → откат без потери новых данных → повторная миграция.

---

## Версия 2.2 (предыдущая)

Дата: 03.12.2026. Состояние: схема 2.2 протестирована на копии фактической
структуры боевой базы (PostgreSQL 17, мок-окружение Supabase). RLS-тесты
**51/51 PASSED**. Откат (rollback) протестирован, включая сохранение данных,
созданных после миграции. Идемпотентность миграции проверена.

## Что добавлено в 2.2 (к 2.1)

1. **Согласие на контакты** (`palanart_leads.contacts_consent` + триггер
   `guard_lead_status`): заказчик не может сам перевести заявку в
   `booked`/`completed`/`done`; контакты исполнителя раскрываются только при
   подтверждённом статусе И согласии исполнителя.
2. **OAuth-таблицы**: прямой клиентский доступ закрыт `REVOKE` для
   `anon`/`authenticated` (жёстче, чем RLS-фильтр); работают только через
   Edge Functions (`service_role`).
3. **Snapshot-таблицы перенесены в закрытую схему `palanart_backup`** (P4):
   PostgREST отдаёт только `public`, поэтому снапшоты не видны клиентам.
   Старые `public._mig21_*` (если остались) переносятся автоматически.
4. **Rollback через MERGE** (P2): данные восстанавливаются upsert'ом по PK —
   строки, созданные ПОСЛЕ миграции, сохраняются; изменения старых строк
   откатываются к состоянию снапшота.
5. **FK без `NOT VALID`** (P3): при откате ограничения валидируются
   (целостность проверяется), т.к. `auth.users` больше не очищается тестами.
6. **test-rls.sql**: защита от запуска в боевой базе (маркер
   `palanart_test_db`), все проверки в одной транзакции, изолированные
   тестовые пользователи (без массового удаления `auth.users`).
7. **Откат чистит артефакты 2.2**: триггер `trg_handle_new_customer` на
   `auth.users` и все функции 2.2 (иначе регистрация ломается).

## Файлы миграционного пакета

| Файл | Назначение |
|------|-----------|
| `supabase/schema.sql` | Полная схема 2.1 (идемпотентна). Применяется в SQL Editor. |
| `supabase/migration.sql` | Шапка-обвязка: бэкап (snapshot) + применение schema.sql + создание админа + контрольные проверки. |
| `supabase/rollback.sql` | Откат 2.1 → 2.0: восстановление старых политик, функций, триггеров, ограничений и данных из snapshot. |
| `supabase/test-rls.sql` | RLS-тесты (51 проверка). Локальный запуск: PostgreSQL. |
| `supabase/live-copy.sql` | Симуляция ТОЧНОЙ боевой структуры (для локальной проверки миграции). |
| `supabase/local-bootstrap.sql` | Мок-окружение Supabase для локального PostgreSQL (auth.users, storage, роли). |
| `supabase/tests-rql.md` | Тесты для боевой базы через REST API (после применения). |

## Что меняется в 2.1 (кратко)

1. **Профили**: PK `(id)` и FK `(id)→auth.users(id)` сохранены (не заменяются).
   Добавлены колонки `user_id` (служебная), `name`, `slug`, `category`,
   `price_min/max`, `description`, `photo_url`, `portfolio`, `videos`, `skills`,
   `languages`, `status`, `is_vip`, `vip_until`, `featured`, `rating`,
   `reviews_count`, `local_id`. Привязка `user_id = id` — по id, не по email.
2. **OAuth-таблицы** (`palanart_auth_flows` PK `token_hash`,
   `palanart_external_identities` PK `(provider, subject)`): PK и существующие
   колонки сохранены. Прямой клиентский доступ закрыт (только `service_role`);
   клиент работает через Edge Functions.
3. **Публичный каталог**: представление `palanart_profiles_public`
   (только `status='published'`, без `phone`/`email`/`user_id`/`data`).
4. **Контакты исполнителя**: раскрываются заказчику только после подтверждения
   брони (статус заявки `booked`/`completed`/`done`). На этапах `new`/`quoted`
   контакты скрыты (п. 6).
5. **Триггер `guard_profile_privileged`** (INSERT + UPDATE): защищает
   `is_vip`/`featured`/`vip_until`, `rating`/`reviews_count`, `status`
   (самопубликация → pending), `role` (самоадминистрирование → artist).
6. **Storage**: единый путь `uploads/{uuid_owner}/...` — клиентский код
   (`marketplace-core.js`) и RLS-политики используют одинаковую структуру.
7. **Администраторы**: `palanart_admins` управляется только `service_role`;
   `is_admin()` — SECURITY DEFINER с фиксированным `search_path`.

## ПОРЯДОК ПРИМЕНЕНИЯ (боевая база Supabase)

### Шаг 0. Резервная копия (обязательно)

1. **Git**: коммит текущего состояния main (уже сделано — см. SHA в отчёте).
   Тег: `backup/pre-2.1`.
2. **БД**: Supabase Dashboard → Database → Backups → **Create backup**
   (или PITR, если включён). Записать имя бэкапа.
3. **Snapshot таблиц** (делает `migration.sql` автоматически): создаёт
   `public.palanart_backup_*` — полные копии всех `palanart_*` таблиц
   перед изменениями. Это основа отката (не просто ROLLBACK).

### Шаг 1. Применение

1. Supabase Dashboard → **SQL Editor** → New query.
2. Вставить содержимое **`supabase/migration.sql`** целиком → **Run**.
   (migration.sql сам применяет schema.sql, делает snapshot и проверки.)
   Альтернатива: выполнить `schema.sql` напрямую — эффект тот же,
   но без автосоздания админа и контрольных проверок.
3. Ожидаемый результат: только NOTICE, **без ERROR**.
4. Контроль:
   ```sql
   select count(*) from information_schema.tables
   where table_schema='public' and table_name like 'palanart_%';
   -- ожидается 12+
   select count(*) from public.palanart_profiles;
   -- данные не должны измениться
   ```

### Шаг 2. Администратор

Заменить `<ADMIN_USER_UUID>` на id вашего аккаунта
(Authentication → Users → ваш e-mail → ID):

```sql
insert into public.palanart_admins (user_id, email, name)
values ('<ADMIN_USER_UUID>', 'admin@palanart.ru', 'Владелец')
on conflict (user_id) do update set email = excluded.email, name = excluded.name;
```

### Шаг 3. Проверка в боевой базе

Выполнить тесты из `supabase/tests-rql.md` (два пользователя + админ,
через REST API с JWT). Критерий: все проверки PASSED.

### Шаг 4. Подтверждение e-mail

**Не отключать.** Настройка SMTP — отдельно (Authentication → SMTP Settings).
Пока SMTP не настроен, регистрация по e-mail возвращает 500
«Error sending confirmation email» — это ожидаемое поведение, фронтенд
гейтит регистрацию флагом `emailConfirmationReady: false`.

## ОТКАТ (2.1 → 2.0)

Полный план: `supabase/ROLLBACK-PLAN.md`. Кратко:

1. Supabase Dashboard → SQL Editor → вставить **`supabase/rollback.sql`** → Run.
2. Что восстанавливается:
   - старые политики RLS (из snapshot `palanart_backup_*`);
   - старые функции/триггеры (drop новых, restore старых определений);
   - ограничения (constraints) — как VALID (целостность проверяется);
   - данные таблиц (restore из snapshot, `ON CONFLICT DO UPDATE`);
   - GRANT-права.
3. Данные, созданные ПОСЛЕ миграции, сохраняются (merge, а не замена).
4. После отката: проверить сайт (каталог, кабинет) и повторить
   `tests-rql.md` для версии 2.0.

**Важно**: обычный `ROLLBACK` после `COMMIT` не является планом восстановления.
Здесь откат — это отдельный скрипт, восстанавливающий состояние из
snapshot-таблиц, созданных ДО миграции.

## ЛОКАЛЬНАЯ ПРОВЕРКА (до боевого применения)

```bash
createdb palanart_review
psql -d palanart_review -f supabase/local-bootstrap.sql   # мок Supabase
psql -d palanart_review -f supabase/live-copy.sql         # боевая структура
psql -d palanart_review -f supabase/migration.sql         # бэкап + миграция
psql -d palanart_review -f supabase/schema.sql            # схема 2.1
psql -d palanart_review -f supabase/test-rls.sql          # 48/48 PASSED
psql -d palanart_review -f supabase/rollback.sql          # откат (проверка)
```

## ЧТО НЕ ТРОГАТЬ

- Боевую базу до независимой проверки (миграция не применяется автоматически).
- AIRUSS, SportsLab и другие проекты.
- Подтверждение e-mail (остаётся включённым).
- VPN.
