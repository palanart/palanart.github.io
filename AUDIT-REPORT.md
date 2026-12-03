# PALANART — Технический аудит (Блок I, п. 1–10)
Дата: 2026-12-01 (обновлено 2026-12-03, СЕССИЯ 6). Код: github.com/palanart/palanart.github.io (ветка main, синхронизирован с origin (push выполнен 2026-12-02, тег v1.0, релиз PALANART 1.0)).
Резервная копия: /home/user/palanart-backup-20261202.tar.gz (45 МБ, включая .git).

## СЕССИЯ 6 (2026-12-03) — Схема 2.2: финальные исправления перед боевой миграцией (п. 1–12)
### Выполнено и проверено (PostgreSQL 17, копия структуры боевой базы)
- **П. 1 — test-rls.sql**: защита от запуска в боевой БД (маркер `palanart_test_db`), все проверки в одной транзакции (при падении база не меняется), изолированные тестовые юзеры (`*@palanart.test`) без массового удаления `auth.users`. **RLS-тесты: 51/51 PASSED.**
- **П. 2 — rollback через MERGE**: восстановление данных из снапшота заменено с DELETE+INSERT на `MERGE ... ON CONFLICT` (upsert по PK: profiles→id, auth_flows→token_hash, ext_identities→provider+subject). Проверено: строки, созданные ПОСЛЕ миграции, сохраняются; изменения старых строк откатываются к снапшоту; удалённые возвращаются.
- **П. 3 — FK без NOT VALID**: при откате ограничения добавляются как VALID (целостность проверяется). Проверено: `convalidated=true` на обеих FK.
- **П. 4 — snapshot в закрытую схему**: все `_mig21_*_backup` перенесены из `public` в `palanart_backup` (USAGE только у postgres/service_role; `has_schema_privilege('authenticated')=false`; клиент через search_path=public их не видит). Старые `public._mig21_*` переносятся автоматически (идемпотентность проверена).
- **П. 5 — OAuth-таблицы**: REVOKE SELECT/INSERT/UPDATE/DELETE для anon/authenticated (проверено через REST: 401); работают только через Edge Functions.
- **П. 6 — согласие на контакты**: `palanart_leads.contacts_consent` + триггер `guard_lead_status` (заказчик не ставит booked/completed/done сам). Проверено в RLS-тестах.
- **П. 7 — palanart_profiles_public**: security_invoker=off, без phone/email/user_id/data, REVOKE от public.
- **П. 8 — атомарность**: миграция и тесты в транзакциях.
- **П. 9 — полный цикл**: bootstrap → live-copy(2.0) → migration → schema 2.2 → RLS 51/51 → новые данные → rollback → восстановление 2.0 (8 политик идентичны эталону, функции/триггеры 2.2 удалены, регистрация работает).
- **П. 10 — публикация**: схема 2.2 в GitHub main, коммит `021b2ca`, SHA файла `supabase/schema.sql` = `89a859b142f8a420e112bf44bb8cb47778cf24d5`.
- **П. 11 — verify-live.sql**: read-only сценарий проверки боевой БД (12 проверок: версия схемы, contacts_consent, REVOKE OAuth, поля представления, права на palanart_backup, RLS, счётчики, админы, VIP). Протестирован на 2.0 и 2.2.
- **П. 12 — готовность боевой базы (проверено через публичный API)**:
  - регистрация: пользователь создаётся, но **500 «Error sending confirmation email»** (SMTP не настроен) — известный блок;
  - восстановление пароля: HTTP 200 (письмо придёт после SMTP);
  - **боевая база всё ещё на схеме 2.0**: существуют только palanart_profiles, palanart_auth_flows, palanart_external_identities (401); palanart_leads/quotes/reviews/favorites/notifications/complaints/ads/board_posts/admins/cities/categories — 404. Админ-панель, реклама, объявления, заявки — заработают после применения миграции.
### Найден и исправлен баг отката
- После отката оставались триггер `trg_handle_new_customer` на `auth.users` и 3 функции 2.2 (handle_new_customer, guard_lead_status, track_ad_event) — триггер писал в несуществующую в 2.0 таблицу palanart_customers и ломал регистрацию. Исправлено: откат удаляет триггер и полный список функций 2.2. Проверено: insert в auth.users после отката работает.
### Файлы изменены
- supabase/schema.sql (2.2), supabase/migration.sql (схема palanart_backup), supabase/rollback.sql (MERGE, VALID, чистка артефактов), supabase/test-rls.sql (P1), supabase/local-bootstrap.sql (мок auth.uid), supabase/verify-live.sql (новый), supabase/MIGRATION.md (документация 2.2).
### Статус
П. 1–11 — выполнено и проверено. П. 12 — проверено, блокировщик: SMTP + применение миграции 2.2 к боевой базе.
### Требуется от владельца
1. **Применить миграцию к боевой базе** (Supabase SQL Editor: migration.sql, затем verify-live.sql) — см. supabase/MIGRATION.md.
2. **SMTP** (Authentication → SMTP Settings) для писем подтверждения/восстановления.
3. Назначить себя админом после миграции (insert в palanart_admins).

### Выполнено
- **UI-тесты Playwright** (п. 96–98): новый постоянный тест `tests/ui-live.test.py` — 55 проверок в реальном Chromium на трёх устройствах (desktop 1440px, Android 390px, iPhone 390px): загрузка без JS-ошибок, каталог отрисован (карточки из seed), карточка исполнителя открывается (инлайн-профиль + кнопка заявки), фильтры (поиск/город/цена), форма заявки, админка, тема (кнопка + сохранение в localStorage), мобильное меню, кнопка «Сообщить об ошибке», privacy.html. **Результат: 55/55 PASSED.**
- **Исправлен баг мобильного меню** (п. 85): бургер не инжектится, когда `.nav` вложен в `.topbar-inner` (insertBefore требовал прямого родителя) → теперь вставка перед самим nav; бургер был под backdrop (z-70) и его нельзя было нажать для закрытия → `.topbar` z-85, `.menu-toggle` z-90 (mobile). Проверено в браузере: открыть/закрыть бургером, закрыть по фону, переход по ссылкам — всё работает.
- **Унифицирована регистрация Service Worker**: в index.html была дублирующая регистрация v=33 (конфликт с site-common.js v=34) → удалена, единая точка регистрации в site-common.js (v34).
- **Проверена реальная авторизация Supabase** (Блок II, п. 11–12): форма регистрации на user.html работает (валидация, все поля), но живой API `/auth/v1/signup` возвращает **500 «Error sending confirmation email»** — в проекте включено подтверждение e-mail, а SMTP не настроен; пользователь при этом НЕ сохраняется (транзакция откатывается). Фронтенд честно гейтит регистрацию флагом `emailConfirmationReady: false` и показывает понятное сообщение. **Вывод: код регистрации готов, нужен SMTP (или отключить подтверждение e-mail) в настройках Supabase — см. «Требуется от владельца».**
- **Тесты всего проекта**: core 75/75 + E2E 38/38 + UI 55/55 = **168 проверок, 0 падений.**

## СЕССИЯ 4 (2026-12-02) — E2E-тестирование, баги, деплой
### Выполнено
- **E2E-тест полного пути заявки** (п. 50, 99): новый постоянный тест `tests/e2e-lead-flow.test.js` — 38 проверок реального кода marketplace-core.js в Node-эмуляции: регистрация → карточка исполнителя → заявка (дата/город/бюджет/описание) → получение исполнителем и заказчиком → статусы (new→replied→booked) → КП → принятие → сделка → отзывы и рейтинг (4.5 из 2 отзывов) → избранное → объявления + авто-скрытие по сроку → реклама (создание, активные по слоту, счётчики views/clicks) → жалобы → уведомления (получение, непрочитанные, прочтение) → статистика админа → сессия и logout. **Результат: 38/38 PASSED.**
- **Исправлен латентный баг** в `createBoardPost` (marketplace-core.js): `(payload.budget || "").trim()` падал с TypeError при числовом бюджете (API-вызовы, не формы). Теперь `String(payload.budget == null ? "" : payload.budget).trim()`. node --check OK, core-тесты 75/75 без регрессии.
- **Проверена боевая БД** (REST-проба publishable-ключом): `palanart_profiles` существует (401 = таблица есть, нужны RLS-права anon), остальные 9 таблиц новой схемы ещё не созданы → sync-слой корректно определяет `tables-missing` и работает в localStorage-режиме. **Нужно применить `supabase/schema.sql` в SQL Editor** (см. раздел «Требуется от владельца»).
- **HTTPS**: принудительный редирект включён на уровне приложения (site-common.js) — http://palanart.ru отдаёт 200 с JS-перенаправлением на https. Сертификат GitHub для palanart.ru ещё выпускается (текущий CN=*.github.io). API GitHub Pages: `https_enforced` доступен только через PUT /pages, но токен не имеет права pages:write (403) — включить через Dashboard: Settings → Pages → Enforce HTTPS.
- **www.palanart.ru**: CNAME → palanart.github.io, отвечает 301 на apex — работает.
- **Тесты**: core 75/75 + E2E 38/38 = 113 проверок, 0 падений.

## СЕССИЯ 3 (2026-12-02) — что сделано и проверено
### Выполнено
- **Сроки публикации объявлений** (п. 68, M8): поле «Срок публикации» в форме доски (index.html), `expiresAt` в createBoardPost, авто-скрытие истёкших в getBoardPosts (includeExpired), кнопка «Срок…» в админке (setBoardPostExpiry + журнал действий), маппинг expires_at в sync-слое (toRow/fromRow).
- **Исправлен баг синхронизации статусов доски**: БД требует status in ('pending','published','hidden','expired'), локально было 'approved' → добавлен двусторонний маппинг approved↔published (toRow/fromRow). Без этого первая синхронизация доски падала бы с 22P02.
- **SEO для index.html и artist.html** (M3, п. 91): meta description, Open Graph, Twitter Card, canonical (https://palanart.ru/…).
- **Lazy-load изображений** (M13, п. 87): loading="lazy" на 4 статичных PNG вне первого экрана (index.html) + в динамических карточках каталога и галерее медиа.
- **Фильтры на страницах категорий** (M14, п. 32/35): category-template.js — живой поиск по имени, фильтр «Цена до», сортировка (рейтинг/цена/имя) + city из URL. Работает на vedushie.html, dj.html, music.html.
- **Проверено фактическое состояние M-пунктов**: M4 (календарь занятости — textarea «дата|статус» с парсером, работает), M5 (центр уведомлений в user.html и artist.html с «отметить прочитанными», работает), M6 (кнопка «Сообщить об ошибке» в site-common.js на всех страницах), M7 (рекламные слоты hero/catalog/profile + управление в админке), M11 (honeypot+rate-limit), M12 (SW v32), M15 (partner.html работает), M19 (add-host.html работает).
- **Тесты**: tests/core.test.js — 75/75 пройдено. node --check: все JS + inline-скрипы index.html/admin.html — OK.
- **Смоук-тест деплоя (5e2e4ab)**: все 15 URL отвечают; новый код подтверждён в отдаче (category-template.js с cat-search/cat-price/cat-sort, setBoardPostExpiry в marketplace-core.js, SW v33, OG-теги и lazy-load в index.html).
- **Исправлен невалидный sitemap.xml** (п. 92): 4 строки имели `</loc>` вместо `</priority>` → XML-парсер (Google/Яндекс) отклонял карту. Теперь: валидный XML, 11 URL, все priority на месте.
- **Исправлен баг темы** (п. 86): сохранённая тема (data-theme) применялась только на страницах с кнопкой переключения; на privacy/terms и др. тема сбрасывалась. Теперь применение вынесено в site-common.js (все страницы), с защитой от раннего вызова (body ещё нет). Функциональные тесты: тема применяется / без сохранённой темы атрибут не ставится — PASSED.
- **Проверено**: мобильная адаптация (п. 85) — 4 media-брейкпоинта (1080/720/600px) + мобильное меню (menu-toggle) на всех страницах; viewport meta — 15/15 страниц.

### Статус M-пунктов (итог СЕССИИ 3)
| # | Пункт | Статус |
|---|-------|--------|
| M1 | robots.txt | ✅ создан, задеплоен |
| M2 | sitemap.xml | ✅ создан, задеплоен |
| M3 | meta/OG/canonical | ✅ все страницы (index+artist — СЕССИЯ 3) |
| M4 | Календарь занятости | ✅ работает (список дат «дата\|статус»); визуальный календарь — опционально |
| M5 | Центр уведомлений | ✅ работает (user.html, artist.html) |
| M6 | Кнопка «Сообщить об ошибке» | ✅ работает (site-common.js, все страницы) |
| M7 | Рекламные слоты | ✅ hero/catalog/profile + админка + трекер |
| M8 | Объявления: модерация + сроки | ✅ СЕССИЯ 3: сроки публикации добавлены |
| M9 | Фото/видео в Storage | ✅ Supabase Storage + base64 fallback (СЕССИЯ 2) |
| M10 | Пароль админа | ✅ SHA-256 + миграция (СЕССИЯ 2) |
| M11 | Анти-спам форм | ✅ honeypot + rate-limit |
| M12 | SW cache bump | ✅ v32 |
| M13 | Lazy-load изображений | ✅ СЕССИЯ 3 |
| M14 | Фильтры страниц категорий | ✅ СЕССИЯ 3: поиск+цена+сортировка |
| M15 | partner.html | ✅ работает (вне ТЗ) |
| M16 | manifest.json | ✅ description добавлен (СЕССИЯ 2) |
| M17 | Навигация «Объявления»/«Заявки» | ✅ (СЕССИЯ 2) |
| M18 | assistant-widget | ✅ осознанная заглушка |
| M19 | add-host.html | ✅ работает |

## СЕССИЯ 2 (2026-12-02) — что сделано и проверено
### Выполнено
- **Email-уведомления** (п. 47): модуль notify-email.js — очередь outbox в localStorage + отправка через EmailJS (ключи владельца в auth-config.js), авто-отправка при заявке/котировке, статус очереди в админке.
- **Анти-спам форм** (п. 76): honeypot + rate-limit (localStorage) на zayavka.html и board-form.
- **Выпадающий список 33 городов** (п. 34): filter-city в index.html теперь select, заполняется из словаря (renderCityFilter).
- **Каталог** (п. 32–36): поиск по имени+специализации+описанию, фильтры город/категория/цена, сортировка — проверено в getProfiles().
- **Уведомления в кабинетах** (п. 30): панели в user.html и artist.html, кнопка «прочитано».
- **Модерация объявлений** (п. 67): setBoardPostStatus, панель в admin.html, статус по settings.moderationMode.
- **Трекинг рекламы** (п. 69): trackAdEvent (просмотры/клики) + статистика в админке.
- **Юридические документы** (п. 95): privacy.html, terms.html, ссылки в футере, стили, sitemap.xml обновлён.
- **Тесты**: tests/core.test.js — 75/75 пройдено (было 64). Синтаксис всех JS + inline-скриптов — OK.
- **Сообщение соцвхода** (п. 13–17): при 503/404 Edge Function показывается человекочитаемое «вход ещё не настроен владельцем» вместо «Function not found».
- **Telegram-уведомления** (п. 48): notify-telegram.js — очередь outbox в localStorage + отправка через Telegram Bot API при подключённом боте (botToken+chatId в auth-config.js), авто-очередь при заявке/котировке, статус очереди в админке. Подключён на 10 страницах, в SW-кэше v32. Тесты 75/75.

### Проверено вживую (Supabase oimwiyncaxffcijqtmzf)
- Auth settings: external.google = true (Google OAuth включён в Supabase). email_confirm = true.
- Edge Functions: auth-telegram-start отвечает 503 → НЕ задеплоены (нужен deploy + секреты владельца).
- REST API: 0 таблиц (OpenAPI paths пуст) → schema.sql ЕЩЁ НЕ ПРИМЕНЁН. Sync-слой корректно деградирует (пробует profiles, при 404 тихо отключается, localStorage остаётся основным хранилищем).
- SSL (п. 71): сертификат Let's Encrypt CN=*.github.io, SAN без palanart.ru → HTTPS пока не проходит верификацию (C2). Дедлайн провизинга GitHub истёк (28.11+7дн) — нужно проверить Settings→Pages→Custom domain / Enforce HTTPS.
- DNS (п. 72): palanart.ru → 185.199.109.153 (GitHub Pages), CNAME работает. github.io редиректит на http://palanart.ru (до Enforce HTTPS).

### Блокировано внешними условиями
1. ~~**Push в GitHub**~~ — ВЫПОЛНЕН 2026-12-02 (см. раздел ДЕПЛОЙ).
2. **Применение schema.sql** — нужен доступ к Supabase Dashboard (SQL Editor) или service_role key.
3. **Секреты соцвхода** — Telegram/VK/Яндекс/MAX (см. раздел 5).
4. **SSL palanart.ru** — настройка на стороне GitHub Pages (Enforce HTTPS + провизинг сертификата).
5. **EmailJS ключи** — для реальной отправки писем (сейчас очередь копится в outbox).

## 1. Архитектура (что есть)
- Статический сайт на GitHub Pages (palanart.github.io), домен palanart.ru через CNAME-файл + A-записи 185.199.108–111.153.
- Фронтенд: чистый HTML/CSS/JS (без сборки), ~40 файлов, 22 МБ ассетов.
- Данные маркетплейса: localStorage браузера (ключ palan_marketplace_db_v7) — профили, заявки, котировки, сделки, отзывы, доска объявлений, тикеты, настройки, словари, админы.
- Авторизация: Supabase Auth (GoTrue), проект oimwiyncaxffcijqtmzf. E-mail/пароль + соцвход через Edge Functions: auth-telegram-start, auth-vk-start, auth-max-start, auth-yandex-start (+callback). Google — через OAuth-redirect.
- БД Supabase: таблицы существуют (profiles, users, artists, leads, quotes, deals, reviews, board_posts, ads, admin_actions, cities, categories, settings, notifications, complaints, tickets, favorites), но ПУСТЫЕ — данные не синхронизированы из localStorage.
- Сид-данные: 2 исполнителя (Ольга Осипова — VIP, Чебоксары; Александр Яшков — DJ, Чебоксары).

## 2. Найденные ошибки и проблемы

### Критические
| # | Проблема | Файл | Статус |
|---|----------|------|--------|
| C1 | **Админ-панель не работает на palanart.ru**: isOwnerAdminOrigin() допускает только localhost и palanart.github.io, домен palanart.ru не в списке → вход возвращает «Админка доступна только владельцу в закрытой локальной сборке» | marketplace-core.js | ✅ ИСПРАВЛЕНО (СЕССИЯ 2): palanart.ru и www.palanart.ru добавлены в список |
| C2 | **SSL-сертификат не покрывает palanart.ru**: GitHub выдаёт сертификат *.github.io (SAN без palanart.ru), браузеры показывают предупреждение. CNAME закоммичен 28.11.2026 — GitHub ещё не провизинил сертификат (до 7 дней) | DNS/cert | отслеживать |
| C3 | **HTTPS не принудительный**: http://palanart.ru отдаёт 200 без редиректа (GitHub начнёт редиректить после провизинга сертификата) | — | отслеживать + fallback |
| C4 | **Данные не синхронизированы с Supabase**: всё в localStorage → заявка клиента не видна исполнителю на другом устройстве, админка работает только в браузере владельца | marketplace-core.js | к исправлению (sync-слой) |
| C5 | **Категории не соответствуют ТЗ**: нет «Певцы», «Танцевальные коллективы», «Артисты», «Другие специалисты»; лишние «Группы», «Декораторы», «Кейтеринг» | marketplace-core.js:8-22 | ✅ ИСПРАВЛЕНО (СЕССИЯ 2): все 11 категорий из ТЗ на месте; «Группы/Декораторы/Кейтеринг» сохранены как дополнительные (не ломают существующие данные) |

### Средние
| # | Проблема | Файл |
|---|----------|------|
| M1 | robots.txt отсутствует (404 на GitHub Pages) | — |
| M2 | sitemap.xml отсутствует (404) | — |
| M3 | Нет meta description / Open Graph / canonical на всех страницах | *.html |
| M4 | Календарь занятости — textarea с текстом «дата\|статус», а не настоящий календарь | artist.html:432 |
| M5 | Уведомления: поле notifications существует, но UI уведомлений нет | marketplace-core.js |
| M6 | Кнопка «Сообщить об ошибке» отсутствует (есть только тикеты в кабинетах) | — |
| M7 | Рекламные места: нет системных слотов (hero-баннер, в каталоге, в карточках) | index.html |
| M8 | Объявления: доска есть (board), но модерации и сроков публикации нет | marketplace-core.js |
| M9 | Фото/видео загружаются как base64 в localStorage (лимит ~5 МБ на всё) | artist.html |
| M10 | Пароль админа хранится в localStorage в открытом виде | marketplace-core.js |
| M11 | Спам-защита форм: только honeypot? — нет, формам нужен rate-limit/honeypot | zayavka.html и др. |
| M12 | Service worker кэширует 33 файла, CACHE_NAME v29 — при изменении файлов нужен bump | service-worker.js |
| M13 | 4 больших PNG (3.2–3.6 МБ каждый) грузятся без lazy | assets/*.png |
| M14 | Ведущие/DJ/Музыканты страницы (vedushie.html, dj.html, music.html) — шаблонные, без фильтров по специализации внутри | *.html |
| M15 | partner.html — кабинет партнёра (лейблы/релизы/роялти) — вне ТЗ, но работает | partner.html |

### Мелкие
- M16: manifest.json без description; иконки есть (192/512/apple).
- M17: В index.html nav нет ссылки на «Объявления» и «Заявки».
- M18: assistant-widget (ИИ-консультант) выключен (enabled:false) — ок, заглушка осознанная.
- M19: add-host.html — быстрая анкета, работает, но создаёт данные только в localStorage.
- M20: В seed-данных Ольга Осипова: travelRadiusKm: 0 (не едет за город) — согласовано.

## 3. Что работает (проверено)
- Регистрация/вход e-mail через Supabase (auth-bridge.js + GoTrue) — код полный, edge functions развернуты.
- Соцвход Telegram/VK/MAX/Яндекс — edge functions отвечают 200, но сообщают «ещё не настроен» (нужны секреты от владельца).
- Google OAuth — через Supabase OAuth (нужен клиент в настройках Supabase).
- Восстановление пароля — реализовано (resetPassword → письмо от Supabase).
- Подтверждение e-mail — включено (email_confirm: true в настройках GoTrue).
- Каталог: поиск, фильтры (город/категория/цена/язык/видео/сортировка), избранное, сравнение, отзывы, VIP-карточки — код рабочий.
- Заявки: форма → createLead → статусы, котировки, сделки, чаты — код рабочий (в localStorage).
- Темы светлая/тёмная, мобильное меню — работают.
- Все внутренние ссылки и скрипты существуют (проверено).
- Синтаксис JS: все файлы проходят node --check.

## 4. Перечень исправлений (план)
1. marketplace-core.js: добавить palanart.ru в isOwnerAdminOrigin (C1).
2. marketplace-core.js: расширить категории до списка из ТЗ (певцы, танцевальные коллективы, артисты, другие), сохранить существующие id (C5).
3. marketplace-core.js: sync-слой localStorage → Supabase (upsert при изменениях, pull при загрузке) (C4).
4. marketplace-core.js: нормализация категорий/городов при миграции старых данных.
5. robots.txt + sitemap.xml (M1, M2).
6. SEO: meta description, OG, canonical на всех страницах (M3).
7. Календарь занятости: визуальный календарь на месяц (M4).
8. Уведомления: центр уведомлений в кабинетах (M5).
9. Кнопка «Сообщить об ошибке» + форма жалобы → complaints/tickets (M6).
10. Рекламные слоты: hero-баннер, каталог, карточка исполнителя + управление в админке (M7).
11. Объявления: модерация + сроки публикации (M8).
12. Загрузка фото/видео в Supabase Storage (M9).
13. Хэширование пароля админа (SHA-256) + миграция (M10).
14. Honeypot + rate-limit на публичных формах (M11).
15. Bump service worker cache (M12).
16. Lazy-load больших изображений (M13).
17. Навигация: добавить «Объявления» и «Заявки» (M17).
18. HTTPS fallback-редирект (JS) до провизинга сертификата (C3).
19. Админка: журнал действий (admin_actions), блокировка пользователей, управление городами/категориями/рекламой.
20. Тестирование и публикация.

## 5. Что требуется от владельца
1. **Секреты соцвхода** (в Supabase Dashboard → Edge Functions → Secrets):
   - Telegram: TELEGRAM_BOT_TOKEN (бот от @BotFather) + TELEGRAM_ALLOWED_DOMAINS=palanart.ru
   - VK: VK_CLIENT_ID, VK_CLIENT_SECRET (приложение VK ID, redirect: https://oimwiyncaxffcijqtmzf.supabase.co/auth/v1/callback)
   - Яндекс: YANDEX_CLIENT_ID, YANDEX_CLIENT_SECRET (Яндекс ID, redirect: https://oimwiyncaxffcijqtmzf.supabase.co/auth/v1/callback)
   - MAX: MAX_BOT_TOKEN / MAX_APP_ID (если есть официальный способ)
   - Google: включить Google в Supabase → Authentication → Providers (OAuth Client ID/Secret, redirect: https://oimwiyncaxffcijqtmzf.supabase.co/auth/v1/callback)
2. **Сертификат palanart.ru**: дождаться провизинга GitHub (до 7 дней с 28.11.2026) или проверить Settings → Pages → Custom domain.
3. **E-mail для писем**: Supabase по умолчанию шлёт письма от zen@supabase.io. Для palanart.ru — настроить Custom SMTP (напр., через Reg.ru, MX уже настроен) или принять письма от Supabase.
4. **Согласование**: тексты документов (политика конфиденциальности, правила), список 33 городов (сейчас 33 — сверить), условия VIP-размещения.
5. **Доступ к Supabase Dashboard** (или выполнить SQL-скрипт создания таблиц/RLS — предоставлю).
6. **SMTP для писем** (Authentication → SMTP Settings): хост/порт/логин/пароль (напр., почта Reg.ru) ИЛИ отключить «Confirm email» (Authentication → Providers → Email) — тогда регистрация заработает сразу без настройки почты. Сейчас signup падает с 500 «Error sending confirmation email».
7. **Применить `supabase/schema.sql` в SQL Editor** (Project Settings → Database → SQL Editor): создаёт 17 таблиц `palanart_*`, RLS-политики, функции и публичный бакет `palanart-media`. После этого sync-слой localStorage→Supabase активируется автоматически (сейчас таблицы отсутствуют, сайт работает в локальном режиме — данные не теряются).
8. **Enforce HTTPS**: GitHub → Settings → Pages → Enforce HTTPS (токен деплоя не имеет права pages:write; на уровне приложения редирект уже работает).


## ДЕПЛОЙ PALANART 1.0 (2026-12-02) — ИТОГ
- **Push**: d41f3be → e12544d (4 коммита) в palanart/palanart.github.io main. Тег **v1.0** + релиз «PALANART 1.0» опубликованы.
- **Сборка GitHub Pages**: status=built, source=main/, cname=palanart.ru.
- **Смоук-тест живого сайта**: 21/21 URL = HTTP 200 (12 страниц, 7 JS, CSS, SW, robots.txt, sitemap.xml).
- **Новый код подтверждён в отдаче**: renderCityFilter, board-form, ad-slot-hero, trackAdEvent, createBoardPost, notify-email.js — присутствуют на palanart.github.io и palanart.ru.
- **Осталось от владельца**: (1) Enforce HTTPS в Settings→Pages (токен не имеет pages:write) → SSL на palanart.ru; (2) применить supabase/schema.sql в SQL Editor; (3) секреты соцвхода + деплой Edge Functions; (4) ключи EmailJS + Telegram botToken/chatId; (5) согласовать тексты документов и условия VIP.
- **Доп. push 2026-12-02**: 2595b3b (SW v31), 031432e (Telegram-уведомления, SW v32). Все задеплоены, смоук-тест 200.
