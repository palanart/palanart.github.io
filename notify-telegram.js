(function () {
  "use strict";
  // PALANART Telegram notifications.
  // Works on a static site: keeps a durable outbox in localStorage and sends
  // through the Telegram Bot API when the owner configures a bot in
  // auth-config.js (telegram: { botToken, chatId }).
  // Until then, messages are queued (never lost) and in-app notifications still fire.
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

  function getConfig() {
    var cfg = (typeof window !== "undefined" && window.PalanartAuthConfig) ? window.PalanartAuthConfig.telegram : null;
    return (cfg && cfg.botToken && cfg.chatId) ? cfg : null;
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
    for (var i = 0; i < items.length; i++) {
      var item = items[i];
      if (item.status !== "pending" && item.status !== "failed") continue;
      if (item.attempts >= MAX_ATTEMPTS) { item.status = "failed"; continue; }
      item.attempts += 1;
      try {
        var response = await fetch("https://api.telegram.org/bot" + cfg.botToken + "/sendMessage", {
          method: "POST",
          headers: { "Content-Type": "application/json" },
          body: JSON.stringify({
            chat_id: cfg.chatId,
            text: item.text,
            disable_web_page_preview: true
          })
        });
        var body = null;
        try { body = await response.json(); } catch (parseError) { /* ignore */ }
        if (response.ok && body && body.ok) {
          item.status = "sent";
          item.sentAt = new Date().toISOString();
          sent += 1;
        } else {
          item.status = "failed";
          item.lastError = (body && body.description) ? String(body.description) : ("HTTP " + response.status);
        }
      } catch (err) {
        item.status = "failed";
        item.lastError = String((err && err.message) || err);
      }
    }
    saveOutbox(items);
    return { sent: sent, skipped: false };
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
