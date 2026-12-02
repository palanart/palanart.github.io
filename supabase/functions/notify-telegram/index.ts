// PALANART Telegram notification relay (п. 8: секрет бота в Supabase Secrets).
// Деплой:
//   supabase functions deploy notify-telegram \
//     --secret TELEGRAM_BOT_TOKEN="<токен от @BotFather>" \
//     --secret TELEGRAM_CHAT_ID="<chat_id админ-чата/канала>"
// Клиент (notify-telegram.js) шлёт сюда { text, meta } с anon-ключом.
// Функция отправляет сообщение через Bot API и возвращает { ok: true }.

const BOT_TOKEN = Deno.env.get("TELEGRAM_BOT_TOKEN") || "";
const CHAT_ID = Deno.env.get("TELEGRAM_CHAT_ID") || "";

function json(body: unknown, status = 200): Response {
  return new Response(JSON.stringify(body), {
    status,
    headers: {
      "Content-Type": "application/json",
      "Access-Control-Allow-Origin": "*",
      "Access-Control-Allow-Headers": "authorization, x-client-info, apikey, content-type",
      "Access-Control-Allow-Methods": "POST, OPTIONS",
    },
  });
}

Deno.serve(async (req: Request) => {
  if (req.method === "OPTIONS") return new Response("ok", { status: 200 });

  if (req.method !== "POST") return json({ ok: false, error: "method" }, 405);

  if (!BOT_TOKEN || !CHAT_ID) {
    return json({ ok: false, error: "not-configured" }, 503);
  }

  let payload: { text?: string; meta?: Record<string, unknown> };
  try {
    payload = await req.json();
  } catch {
    return json({ ok: false, error: "bad-json" }, 400);
  }

  const text = String(payload.text || "").trim().slice(0, 4000);
  if (!text) return json({ ok: false, error: "empty-text" }, 400);

  try {
    const res = await fetch(`https://api.telegram.org/bot${BOT_TOKEN}/sendMessage`, {
      method: "POST",
      headers: { "Content-Type": "application/json" },
      body: JSON.stringify({
        chat_id: CHAT_ID,
        text: text,
        disable_web_page_preview: true,
      }),
    });
    const data = await res.json();
    if (res.ok && data && data.ok) {
      return json({ ok: true });
    }
    // 429 rate limit / 400 — сообщаем клиенту, чтобы он поставил failed
    return json({ ok: false, error: (data && data.description) ? String(data.description) : ("http-" + res.status) }, res.status === 429 ? 429 : 502);
  } catch (err) {
    return json({ ok: false, error: String((err as Error).message || err) }, 502);
  }
});
