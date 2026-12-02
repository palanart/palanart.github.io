# PALANART — Проверка RLS и прав доступа (независимая проверка)

Дата: 2026-12-02. Схема: `supabase/schema.sql` (v2.0).

## Подготовка

1. Примените `supabase/schema.sql` в Supabase Dashboard → SQL Editor.
2. Зарегистрируйте двух тестовых пользователей:
   - **А** (заказчик): `user_a@test.ru`
   - **Б** (исполнитель): `user_b@test.ru`
3. Сделайте **Б** администратором (для проверки прав админа):
   ```sql
   insert into public.palanart_admins (user_id, email, name)
   select id, email, 'Admin B' from auth.users where email = 'user_b@test.ru'
   on conflict (user_id) do nothing;
   ```
4. Для каждого пользователя возьмите JWT: Dashboard → Authentication → Users →
   «API key» / или через `supabase.auth.signInWithPassword` в консоли браузера
   (`localStorage.supabase-...-auth` → access_token).

Обозначения:
- `ANON` — запрос без Authorization (только apikey).
- `A` — `Authorization: Bearer <JWT пользователя А>`.
- `B` — `Authorization: Bearer <JWT пользователя Б>`.
- `BASE` — `https://oimwiyncaxffcijqtmzf.supabase.co`

## Тест 1. Публичное чтение каталога (п. 1)

```bash
# Аноним видит только опубликованные карточки БЕЗ phone/email
curl "$BASE/rest/v1/palanart_profiles_public?select=*" \
  -H "apikey: $ANON_KEY"
# Ожидаемый результат: строки только со status='published';
# полей phone и email в ответе НЕТ (их нет в представлении).

# Аноним НЕ видит таблицу профилей напрямую (phone/email скрыты)
curl "$BASE/rest/v1/palanart_profiles?select=*" -H "apikey: $ANON_KEY"
# Ожидаемый результат: 401 или пустой список (политика только для authenticated).
```

## Тест 2. Чужие заявки не видны (п. 1, 2)

```bash
# А создаёт заявку на карточку Б
curl -X POST "$BASE/rest/v1/palanart_leads" \
  -H "apikey: $ANON_KEY" -H "Authorization: Bearer $JWT_A" \
  -H "Content-Type: application/json" -H "Prefer: return=representation" \
  -d '{"profile_id":"<ID_КАРТОЧКИ_Б>","city":"Чебоксары","description":"Тест","contact_name":"А"}'
# Ожидаемый результат: 201, customer_user_id = uuid А.

# А видит свои заявки
curl "$BASE/rest/v1/palanart_leads?select=*" -H "apikey: $ANON_KEY" -H "Authorization: Bearer $JWT_A"
# Ожидаемый результат: заявка А есть.

# Б (владелец карточки) видит заявку к своей карточке
curl "$BASE/rest/v1/palanart_leads?select=*" -H "apikey: $ANON_KEY" -H "Authorization: Bearer $JWT_B"
# Ожидаемый результат: заявка видна (по profile_id).

# Третий пользователь В (или А после удаления заявки) заявку не видит:
# создайте В, выполните тот же запрос — заявка А/Б отсутствует.
```

## Тест 3. Нельзя изменить чужую карточку (п. 2)

```bash
# А пытается изменить имя карточки Б
curl -X PATCH "$BASE/rest/v1/palanart_profiles?id=eq.<ID_КАРТОЧКИ_Б>" \
  -H "apikey: $ANON_KEY" -H "Authorization: Bearer $JWT_A" \
  -H "Content-Type: application/json" -d '{"name":"Взлом А"}'
# Ожидаемый результат: 200, но изменено 0 строк (RLS using() не прошёл).

# Б (владелец) меняет свою карточку
curl -X PATCH "$BASE/rest/v1/palanart_profiles?id=eq.<ID_КАРТОЧКИ_Б>" \
  -H "apikey: $ANON_KEY" -H "Authorization: Bearer $JWT_B" \
  -H "Content-Type: application/json" -d '{"name":"Новое имя Б"}'
# Ожидаемый результат: 200, изменена 1 строка.
```

## Тест 4. Серверная проверка администратора (п. 3)

```bash
# Б — админ. Проверяем функцию на сервере:
curl -X POST "$BASE/rest/v1/rpc/is_admin" \
  -H "apikey: $ANON_KEY" -H "Authorization: Bearer $JWT_B"
# Ожидаемый результат: true

curl -X POST "$BASE/rest/v1/rpc/is_admin" \
  -H "apikey: $ANON_KEY" -H "Authorization: Bearer $JWT_A"
# Ожидаемый результат: false

# А (не админ) пытается прочитать журнал админа
curl "$BASE/rest/v1/palanart_admin_actions?select=*" \
  -H "apikey: $ANON_KEY" -H "Authorization: Bearer $JWT_A"
# Ожидаемый результат: пустой список.

# А пытается добавить себя в админы
curl -X POST "$BASE/rest/v1/palanart_admins" \
  -H "apikey: $ANON_KEY" -H "Authorization: Bearer $JWT_A" \
  -H "Content-Type: application/json" \
  -d '{"user_id":"<UUID_А>","email":"user_a@test.ru"}'
# Ожидаемый результат: 401/403 (with check is_admin() не прошёл).

# Б (админ) читает журнал
curl "$BASE/rest/v1/palanart_admin_actions?select=*" \
  -H "apikey: $ANON_KEY" -H "Authorization: Bearer $JWT_B"
# Ожидаемый результат: 200, список (возможно пустой).
```

## Тест 5. Привязка к auth.users (п. 4)

```bash
# После регистрации А в palanart_customers появилась строка с user_id = uuid А
curl "$BASE/rest/v1/palanart_customers?select=*" \
  -H "apikey: $ANON_KEY" -H "Authorization: Bearer $JWT_A"
# Ожидаемый результат: 1 строка, user_id = uuid А (создана триггером).

# А пытается создать заявку от имени Б
curl -X POST "$BASE/rest/v1/palanart_leads" \
  -H "apikey: $ANON_KEY" -H "Authorization: Bearer $JWT_A" \
  -H "Content-Type: application/json" \
  -d '{"customer_user_id":"<UUID_Б>","profile_id":"<ID>","description":"x"}'
# Ожидаемый результат: 401/403 (with check customer_user_id = auth.uid()).
```

## Тест 6. Жалобы и уведомления не публичны (п. 1)

```bash
# Аноним создаёт жалобу (кнопка «Сообщить об ошибке»)
curl -X POST "$BASE/rest/v1/palanart_complaints" \
  -H "apikey: $ANON_KEY" -H "Content-Type: application/json" \
  -d '{"type":"error","subject":"Тест","text":"Текст","contact":"anon@test.ru"}'
# Ожидаемый результат: 201.

# Аноним читает жалобы
curl "$BASE/rest/v1/palanart_complaints?select=*" -H "apikey: $ANON_KEY"
# Ожидаемый результат: 401 (политика только для authenticated).

# А читает чужие уведомления
curl "$BASE/rest/v1/palanart_notifications?select=*" \
  -H "apikey: $ANON_KEY" -H "Authorization: Bearer $JWT_A"
# Ожидаемый результат: только уведомления с user_id = uuid А.
```

## Тест 7. Реклама

```bash
# Аноним видит только активные баннеры в срок
curl "$BASE/rest/v1/palanart_ads?select=slot,title,status" -H "apikey: $ANON_KEY"
# Ожидаемый результат: только status='active' и в срок.

# А (не админ) создаёт баннер
curl -X POST "$BASE/rest/v1/palanart_ads" \
  -H "apikey: $ANON_KEY" -H "Authorization: Bearer $JWT_A" \
  -H "Content-Type: application/json" -d '{"slot":"hero","title":"x"}'
# Ожидаемый результат: 401/403.

# Б (админ) создаёт баннер
curl -X POST "$BASE/rest/v1/palanart_ads" \
  -H "apikey: $ANON_KEY" -H "Authorization: Bearer $JWT_B" \
  -H "Content-Type: application/json" -d '{"slot":"hero","title":"x","status":"active"}'
# Ожидаемый результат: 201.

# Счётчик просмотров (RPC)
curl -X POST "$BASE/rest/v1/rpc/track_ad_event" \
  -H "apikey: $ANON_KEY" -H "Content-Type: application/json" \
  -d '{"ad_id":"<ID_БАННЕРА>","kind":"view"}'
# Ожидаемый результат: 200, views увеличен на 1.
```

## Тест 8. Медиа (Storage)

```bash
# А загружает файл в свою папку
curl -X POST "$BASE/storage/v1/object/palanart-media/<UUID_А>/test.jpg" \
  -H "apikey: $ANON_KEY" -H "Authorization: Bearer $JWT_A" \
  -H "Content-Type: image/jpeg" --data-binary @test.jpg
# Ожидаемый результат: 200.

# А пытается записать в папку Б
curl -X POST "$BASE/storage/v1/object/palanart-media/<UUID_Б>/hack.jpg" \
  -H "apikey: $ANON_KEY" -H "Authorization: Bearer $JWT_A" \
  -H "Content-Type: image/jpeg" --data-binary @test.jpg
# Ожидаемый результат: 403.
```

## Итоговая таблица

| # | Проверка | Ожидание |
|---|----------|----------|
| 1 | Публичный каталог без phone/email | ✅ только published, без контактов |
| 2 | Чужие заявки не видны | ✅ только свои/по своей карточке |
| 3 | Чужую карточку не изменить | ✅ 0 строк изменено |
| 4 | Админ — на сервере (is_admin) | ✅ true/false, журнал только у админа |
| 5 | Данные привязаны к auth.users | ✅ триггер + with check |
| 6 | Жалобы/уведомления не публичные | ✅ 401 для анонима |
| 7 | Реклама: активные — все, писать — админ | ✅ |
| 8 | Медиа: своя папка | ✅ чужая папка 403 |

Если хотя бы один тест дал другой результат — схема не применена полностью
(проверьте, что выполнены ВСЕ шаги, включая GRANT и политики Storage).
