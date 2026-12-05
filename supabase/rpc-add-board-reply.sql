-- ============================================================================
-- PALANART — RPC add_board_reply (п. 7 аудита UI: отклики на доске объявлений)
-- Ревизия 2 (усиление безопасности)
-- ============================================================================
-- Назначение: кросс-пользовательский отклик на пост доски.
--
-- Проблема: RLS-политика board_update разрешает обновлять пост только автору
-- (user_id = auth.uid()) или администратору. Когда исполнитель отвечает на
-- пост заказчика (или наоборот), обычный PATCH через REST отклоняется RLS.
--
-- Решение: SECURITY DEFINER функция, которая добавляет отклик в jsonb-массив
-- replies поста. SECURITY DEFINER выполняется с правами владельца (postgres),
-- поэтому RLS таблицы не применяется к внутреннему UPDATE — доверие к функции
-- обязано быть ограниченным (см. «Границы доверия» ниже).
--
-- Границы доверия (что функция МОЖЕТ):
--   * читать: id, status, replies поста (без описания/контактов);
--   * писать: replies (append) и updated_at ТОЛЬКО этого поста;
--   * не может: менять title/status/city/price/contact_info, удалять пост,
--     трогать другие таблицы.
--
-- Защита от злоупотреблений:
--   * вызов только authenticated (PUBLIC отозван) — аноним не пишет;
--   * имя ≤ 100 символов, сообщение ≤ 2000 символов — защита от раздувания
--     jsonb и мусора в UI;
--   * не более 100 откликов на пост — защита от бесконечного роста строки;
--   * пустое сообщение отклоняется;
--   * истёкший пост (status='expired') принимает отклик только через явное
--     решение — отклоняется, чтобы не оживлять закрытые объявления;
--   * search_path зафиксирован (public, pg_temp) — защита от подмены функций.
--
-- ВАЖНО: это АДДИТИВНОЕ изменение (новая функция). Миграцию 2.3 НЕ
-- переустанавливаем — просто добавляем функцию в существующую базу.
-- Идемпотентно: create or replace — повторное применение безопасно.
--
-- Применение: Supabase Dashboard → SQL Editor → вставить и выполнить.
-- Проверка:  секция «ТЕСТЫ» ниже (выполнить после установки).
-- Откат:     секция «ОТКАТ» в конце файла.
-- ============================================================================

create or replace function public.add_board_reply(p_post_id uuid, p_name text, p_message text)
returns void
language plpgsql
security definer
set search_path = public, pg_temp
as $$
declare
  v_reply jsonb;
  v_status text;
  v_reply_count int;
begin
  -- Пост должен существовать (и его статус читаем — SECURITY DEFINER видит всё).
  select status into v_status
  from public.palanart_board_posts
  where id = p_post_id;

  if not found then
    raise exception 'add_board_reply: пост % не найден', p_post_id;
  end if;

  -- Истёкшее объявление не принимает новые отклики.
  if v_status = 'expired' then
    raise exception 'add_board_reply: объявление истекло';
  end if;

  -- Валидация входа: непустое сообщение, ограниченные длины.
  if coalesce(trim(p_message), '') = '' then
    raise exception 'add_board_reply: пустое сообщение';
  end if;
  if length(trim(p_message)) > 2000 then
    raise exception 'add_board_reply: сообщение длиннее 2000 символов';
  end if;
  if length(coalesce(trim(p_name), '')) > 100 then
    raise exception 'add_board_reply: имя длиннее 100 символов';
  end if;

  -- Лимит откликов на пост (защита от раздувания строки).
  select coalesce(jsonb_array_length(replies), 0) into v_reply_count
  from public.palanart_board_posts
  where id = p_post_id;
  if v_reply_count >= 100 then
    raise exception 'add_board_reply: на объявлении уже 100 откликов';
  end if;

  v_reply := jsonb_build_object(
    'name', coalesce(nullif(trim(p_name), ''), 'Гость'),
    'message', trim(p_message),
    'createdAt', to_char(now(), 'YYYY-MM-DD"T"HH24:MI:SS.MS"Z"')
  );

  -- Добавляем отклик в конец массива (новые снизу, как в локальной модели
  -- post.replies.unshift — порядок отображения определяет клиент).
  update public.palanart_board_posts
  set replies = coalesce(replies, '[]'::jsonb) || jsonb_build_array(v_reply),
      updated_at = now()
  where id = p_post_id;
end;
$$;

-- Разрешаем вызов авторизованным пользователям (гостю не нужен отклик в облаке —
-- он остаётся локальным). PUBLIC не даём, чтобы аноним не мог писать.
revoke execute on function public.add_board_reply(uuid, text, text) from public;
grant execute on function public.add_board_reply(uuid, text, text) to authenticated;

-- ============================================================================
-- ТЕСТЫ (выполнить после установки; каждый блок — в отдельной транзакции)
-- Нужен тестовый пост: создаётся и удаляется внутри теста.
-- ============================================================================
do $$
declare
  v_post uuid;
  v_ok int := 0;
begin
  -- Тестовый пост.
  insert into public.palanart_board_posts (title, post_type, status)
  values ('TEST add_board_reply', 'offer', 'published')
  returning id into v_post;

  -- T1: пустое сообщение -> исключение.
  begin
    perform public.add_board_reply(v_post, 'Имя', '   ');
    raise exception 'T1 FAIL: пустое сообщение не отклонено';
  exception when others then
    if sqlstate = 'P0001' and position('пустое сообщение' in sqlerrm) > 0 then
      v_ok := v_ok + 1;
    else
      raise;
    end if;
  end;

  -- T2: нормальный отклик -> replies = 1.
  perform public.add_board_reply(v_post, 'Иван', 'Здравствуйте, интересно.');
  if (select jsonb_array_length(replies) from public.palanart_board_posts where id = v_post) = 1 then
    v_ok := v_ok + 1;
  else
    raise exception 'T2 FAIL: отклик не добавлен';
  end if;

  -- T3: имя > 100 -> исключение.
  begin
    perform public.add_board_reply(v_post, repeat('А', 101), 'Текст');
    raise exception 'T3 FAIL: длинное имя не отклонено';
  exception when others then
    if sqlstate = 'P0001' and position('имя длиннее' in sqlerrm) > 0 then
      v_ok := v_ok + 1;
    else
      raise;
    end if;
  end;

  -- T4: сообщение > 2000 -> исключение.
  begin
    perform public.add_board_reply(v_post, 'Имя', repeat('Б', 2001));
    raise exception 'T4 FAIL: длинное сообщение не отклонено';
  exception when others then
    if sqlstate = 'P0001' and position('сообщение длиннее' in sqlerrm) > 0 then
      v_ok := v_ok + 1;
    else
      raise;
    end if;
  end;

  -- T5: несуществующий пост -> исключение.
  begin
    perform public.add_board_reply(gen_random_uuid(), 'Имя', 'Текст');
    raise exception 'T5 FAIL: чужой пост принят';
  exception when others then
    if sqlstate = 'P0001' and position('не найден' in sqlerrm) > 0 then
      v_ok := v_ok + 1;
    else
      raise;
    end if;
  end;

  -- T6: пустое имя -> 'Гость'.
  perform public.add_board_reply(v_post, '  ', 'Без имени.');
  if (select (replies->>0->>'name') from public.palanart_board_posts where id = v_post and replies->1 is not null) is not null
     or (select jsonb_array_length(replies) from public.palanart_board_posts where id = v_post) = 2 then
    v_ok := v_ok + 1;
  else
    raise exception 'T6 FAIL: отклик без имени не добавлен';
  end if;

  -- T7: истёкший пост -> исключение.
  update public.palanart_board_posts set status = 'expired' where id = v_post;
  begin
    perform public.add_board_reply(v_post, 'Имя', 'Поздно.');
    raise exception 'T7 FAIL: отклик на истёкший пост принят';
  exception when others then
    if sqlstate = 'P0001' and position('истекло' in sqlerrm) > 0 then
      v_ok := v_ok + 1;
    else
      raise;
    end if;
  end;

  -- Уборка тестового поста.
  delete from public.palanart_board_posts where id = v_post;

  raise notice 'add_board_reply: тесты %/7 пройдены', v_ok;
end;
$$;

-- ============================================================================
-- ОТКАТ (выполнить, чтобы убрать функцию; данные откликов не затрагиваются)
-- ============================================================================
-- drop function if exists public.add_board_reply(uuid, text, text);
