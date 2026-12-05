-- ============================================================================
-- PALANART — RPC add_board_reply (п. 7: отклики на доске объявлений)
-- ============================================================================
-- Назначение: кросс-пользовательский отклик на пост доски.
--
-- Проблема: RLS-политика board_update разрешает обновлять пост только автору
-- (user_id = auth.uid()) или администратору. Когда исполнитель отвечает на
-- пост заказчика (или наоборот), обычный PATCH через REST отклоняется RLS.
--
-- Решение: SECURITY DEFINER функция, которая добавляет отклик в jsonb-массив
-- replies поста. SECURITY DEFINER выполняется с правами владельца (postgres),
-- поэтому RLS таблицы не применяется к внутреннему UPDATE.
--
-- ВАЖНО: это АДДИТИВНОЕ изменение (новая функция). Миграцию 2.3 НЕ
-- переустанавливаем — просто добавляем функцию в существующую базу.
-- Идиempotent: create or replace — повторное применение безопасно.
--
-- Применение: Supabase Dashboard → SQL Editor → вставить и выполнить.
-- ============================================================================

create or replace function public.add_board_reply(p_post_id uuid, p_name text, p_message text)
returns void
language plpgsql
security definer
set search_path = public, pg_temp
as $$
declare
  v_reply jsonb;
begin
  -- Отклик должен быть непустым.
  if coalesce(trim(p_message), '') = '' then
    raise exception 'add_board_reply: пустое сообщение';
  end if;

  -- Пост должен существовать.
  if not exists (select 1 from public.palanart_board_posts where id = p_post_id) then
    raise exception 'add_board_reply: пост % не найден', p_post_id;
  end if;

  v_reply := jsonb_build_object(
    'name', coalesce(trim(p_name), 'Гость'),
    'message', trim(p_message),
    'createdAt', to_char(now(), 'YYYY-MM-DD"T"HH24:MI:SS.MS"Z"')
  );

  -- Добавляем отклик в начало массива (новые сверху), как в локальной модели.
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
