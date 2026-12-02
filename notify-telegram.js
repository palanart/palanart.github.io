(function () {
  "use strict";
  // PALANART Telegram notifications (п. 8: секрет бота НЕ в публичном JS).
  // Очередь (outbox) хранится в localStorage; отправка — через Edge Function
  // "notify-telegram" (Supabase), где TELEGRAM_BOT_TOKEN и TELEGRAM_CHAT_ID
  // лежат в Supabase Secrets. В браузере остаётся только публичный anon-ключ.
  // Пока функция не задеплоена — сообщения копятся в очереди и не теряются.
  var OUTBOX_KEY = "palan_telegram_outbox_v1";
  var DEDUPE_WINDOW_MS = 15 * 60 * 1000; // 15 min
  var MAX_ATTEMPTS = 3;
  var MAX_ITEMS = 200;

  function getOutbox() {
    try {
      var raw = (typeof localStorage !== "undefined") ? localStorage.getItem(OUTBOX_KEY) : null;
      var parsed = raw ? JSON.parse(raw) : [];
      return Array.isArray(parsed) ? parsed : [];
    } catch (e) { return []; }
  }

  function saveOutbox(items) {
    try {
      if (typeof localStorage !== "undefined") localStorage.setItem(OUTBOX_KEY, JSON.stringify(items));
    } catch (e) { /* ignore quota */ }
  }

  function getBaseUrl() {
    var cfg = (typeof window !== "undefined" && window.PalanartAuthConfig) ? window.PalanartAuthConfig : null;
    return (cfg && cfg.supabaseUrl) ? cfg.supabaseUrl : "https://oimwiyncaxffcijqtmzf.supabase.co";
  }

  function getAnonKey() {
    var cfg = (typeof window !== "undefined" && window.PalanartAuthConfig) ? window.PalanartAuthConfig : null;
    return (cfg && cfg.supabaseAnonKey) ? cfg.supabaseAnonKey : "";
  }

  function getConfig() {
    // «Настроен» = Edge Function задеплоена (проверяется при flush).
    // Локальных секретов больше нет — только URL проекта.
    return { url: getBaseUrl() };
  }

  function queueTelegram(text, meta) {
    if (!text) return null;
    var items = getOutbox();
    var now = Date.now();
    var dup = items.some(function (item) {
      return item.text === text && item.status !== "sent" &&
        (now - new Date(item.createdAt).getTime()) < DEDUPE_WINDOW_MS;
    });
    if (dup) return null;
    var item = {
      id: "tg_" + Math.random().toString(36).slice(2, 10) + Date.now().toString(36),
      text: String(text).slice(0, 4000),
      meta: meta || {},
      status: "pending",
      attempts: 0,
      createdAt: new Date().toISOString()
    };
    items.unshift(item);
    if (items.length > MAX_ITEMS) items = items.slice(0, MAX_ITEMS);
    saveOutbox(items);
    return item;
  }

  async function flushTelegramOutbox() {
    var cfg = getConfig();
    if (!cfg) return { sent: 0, skipped: true };
    var items = getOutbox();
    var sent = 0;
    var deployed = null; // кэш статуса деплоя функции на время flush
    for (var i = 0; i < items.length; i++) {
      var item = items[i];
      if (item.status !== "pending" && item.status !== "failed") continue;
      if (item.attempts >= MAX_ATTEMPTS) { item.status = "failed"; continue; }
      item.attempts += 1;
      try {
        var response = await fetch(cfg.url + "/functions/v1/notify-telegram", {
          method: "POST",
          headers: {
            "Content-Type": "application/json",
            "apikey": getAnonKey(),
            "Authorization": "Bearer " + getAnonKey()
          },
          body: JSON.stringify({ text: item.text, meta: item.meta })
        });
        var body = null;
        try { body = await response.json(); } catch (parseError) { /* ignore */ }
        if (response.status === 503 || response.status === 404) {
          deployed = false;
          item.status = "pending"; // функция ещё не задеплоена — не тратим попытки
          break;
        }
        if (response.ok && body && body.ok) {
          item.status = "sent";
          item.sentAt = new Date().toISOString();
          sent += 1;
        } else {
          item.status = "failed";
          item.lastError = (body && (body.error || body.message)) ? String(body.error || body.message) : ("HTTP " + response.status);
        }
      } catch (err) {
        item.status = "failed";
        item.lastError = String((err && err.message) || err);
      }
    }
    saveOutbox(items);
    return { sent: sent, skipped: false, deployed: deployed };
  }

  function getOutboxStats() {
    var items = getOutbox();
    return {
      total: items.length,
      pending: items.filter(function (i) { return i.status === "pending"; }).length,
      sent: items.filter(function (i) { return i.status === "sent"; }).length,
      failed: items.filter(function (i) { return i.status === "failed"; }).length
    };
  }

  window.PalanartTelegram = {
    queueTelegram: queueTelegram,
    flushTelegramOutbox: flushTelegramOutbox,
    getOutbox: getOutbox,
    getOutboxStats: getOutboxStats,
    isConfigured: function () { return !!getConfig(); }
  };
})();
