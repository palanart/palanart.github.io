# PALANART — План отката и применение схемы v2.1

Дата: 03.12.2026. Состояние: схема 2.1 протестирована на копии фактической
структуры боевой базы (PostgreSQL 17, мок-окружение Supabase). RLS-тесты
**48/48 PASSED**. Откат протестирован. Идемпотентность проверена.

> Полный план миграции 2.0 → 2.1 и отката — в `supabase/MIGRATION.md`.
> Ниже — краткая сводка и история резервных копий.

## 1. Резервные копии (созданы)

| Тип | Идентификатор | Что покрывает |
|-----|---------------|---------------|
| Git-ветка | `backup/pre-v1.1` | Всё состояние main до ввода схемы v2 (коммит e4784a0 = v1.0) |
| Git-тег | `backup-pre-v1.1` | То же, метка для быстрого отката |
| Тег релиза | `v1.0` | Последний стабильный публичный релиз |

Возврат к резервной копии (локально):
```
git checkout backup/pre-v1.1        # посмотреть
git reset --hard backup/pre-v1.1    # вернуть main (после push --force)
```

## 2. Применение схемы v2 к боевой БД Supabase

Схема: `supabase/schema.sql` (идемпотентна: `CREATE TABLE IF NOT EXISTS`,
`ADD COLUMN IF NOT EXISTS`, `CREATE POLICY ... DO $$ ... END $$` — повторное
применение безопасно, проверено двойным прогоном).

**Способ A — Dashboard (рекомендуется, без секретов в CLI):**
1. https://supabase.com/dashboard/project/oimwiyncaxffcijqtmzf → SQL Editor.
2. Вставить содержимое `supabase/schema.sql` целиком, Run.
3. Ожидаемый результат: только NOTICE, без ERROR.
4. Проверка: `select count(*) from information_schema.tables where table_schema='public' and table_name like 'palanart_%';` → 12+ таблиц.

**Способ B — Supabase CLI (нужен access token `sbp_...`):**
```
supabase link --project-ref oimwiyncaxffcijqtmzf
supabase db execute -f supabase/schema.sql
```

**ВАЖНО:** `schema.sql` НЕ удаляет существующие таблицы/данные. Таблица
`palanart_profiles` уже существует в боевой БД (аудит 02.12.2026): схема
приведена к её фактической структуре (`id` = UUID auth, `full_name`, `role`),
новые rich-поля добавляются через `ADD COLUMN IF NOT EXISTS`.

## 3. Порядок применения (зависимости)

1. `schema.sql` — таблицы, RLS, функции, триггеры.
2. Проверить GRANT: `GRANT SELECT ON public.palanart_profiles TO anon;`
   (в схеме есть блок GRANT; если таблица создавалась раньше — GRANT
   применяется при повторном прогоне).
3. Задеплоить Edge Function `notify-telegram`:
   `supabase functions deploy notify-telegram`
   (код: `supabase/functions/notify-telegram/index.ts`).
4. Секреты: `supabase secrets set TELEGRAM_BOT_TOKEN=... TELEGRAM_CHAT_ID=...`
5. SMTP (Dashboard → Authentication → SMTP): настроить провайдер писем.
   Пока SMTP не работает — signup возвращает 500 "Error sending
   confirmation email"; фронт (auth-bridge.js) показывает понятное сообщение.
   Флаг `emailConfirmationReady` в `auth-config.js` = false блокирует
   регистрацию до починки SMTP (подтверждение почты НЕ отключено:
   `mailer_autoconfirm=false`).

## 4. Откат по компонентам

### 4.0 Откат схемы 2.1 → 2.0 (полный, через snapshot)

**Принцип:** обычный `ROLLBACK` после `COMMIT` не является полноценным планом
восстановления. Поэтому `migration.sql` (шаг 0) **до** применения схемы 2.1
создаёт **snapshot-таблицы** (`_backup_*`) с полным дублированием данных и
метаданных (политики, триггеры, функции, ограничения) текущих таблиц.

`rollback.sql` восстанавливает:
1. Данные — DELETE + INSERT из snapshot (строки, созданные после миграции,
   откатываются).
2. Столбные политики — из snapshot (ссылаются на id, не на имена).
3. Триггеры — из snapshot.
4. Функции — из snapshot (удаление функций, созданных 2.1, которых не было
   в backup; восстановление старых).
5. Ограничения — из snapshot (NOT VALID при восстановлении FK, чтобы не
   ломать при пустой auth.users).
6. Удаляет служебную колонку `user_id` (созданную 2.1) и пустые новые таблицы 2.1.
7. Удаляет публичное представление `palanart_profiles_public`.
8. Удаляет snapshot-таблицы после успешного отката.

Запуск: SQL Editor → вставить `supabase/rollback.sql` → Run.

**Важно:** откат работает только если `migration.sql` был выполнен (snapshot
существует). Если snapshot удалён вручную — восстановление только по данным
(таблицы 2.1 можно дропнуть, колонки-добавки оставить).

### 4.1 Откат фронтенда (быстрый, без потери данных)
```
git checkout backup/pre-v1.1 -- marketplace-core.js auth-bridge.js auth-config.js notify-telegram.js admin.html
# push → GitHub Pages пересоберёт сайт
```
Данные в localStorage пользователей при этом сохраняются (формат совместим:
sync-слой v1 читал те же поля).

### 4.2 Откат схемы (осторожно — данные)
Схема v2 добавляет таблицы и колонки, но не удаляет ничего из v1.
Полный откат схемы (если нужно убрать v2-таблицы):
```sql
-- ТОЛЬКО если в v2-таблицах нет нужных данных!
drop table if exists public.palanart_leads cascade;
drop table if exists public.palanart_quotes cascade;
drop table if exists public.palanart_deals cascade;
drop table if exists public.palanart_reviews cascade;
drop table if exists public.palanart_board_posts cascade;
drop table if exists public.palanart_ads cascade;
drop table if exists public.palanart_complaints cascade;
drop table if exists public.palanart_notifications cascade;
drop table if exists public.palanart_admins cascade;
-- palanart_profiles НЕ трогать (существует с v1, данные исполнителей)
```
Колонки-добавки в `palanart_profiles` можно оставить (не ломают v1-фронт).

### 4.3 Откат Edge Function
```
supabase functions delete notify-telegram
```
Фронт без функции работает: telegram-очередь копится в localStorage (не теряется).

## 5. Чек-лист после применения

- [ ] `select count(*) ... palanart_%` ≥ 12
- [ ] `select * from public.palanart_profiles limit 1` — данные на месте
- [ ] Регистрация (после починки SMTP): аккаунт создан, письмо ушло
- [ ] Вход по e-mail, подтверждение, восстановление пароля
- [ ] Заявка → sync в `palanart_leads` (проверить в Dashboard)
- [ ] Карточка исполнителя → sync в `palanart_profiles` (local_id ↔ id маппинг)
- [ ] Админка: статистика, модерация (через service_role/RLS)
- [ ] Telegram-уведомление после деплоя функции + секретов

## 6. Что требуется от владельца

1. Доступ к SQL Editor (или access token `sbp_...`) — для применения схемы.
2. SMTP-настройки (провайдер, хост, порт, логин, пароль) — для писем.
3. Токен Telegram-бота + chat_id — для уведомлений.
4. Ключи OAuth (Google/VK/Яндекс/Telegram/MAX) — для соцвхода (см. AUTH-PROVIDERS.md).
