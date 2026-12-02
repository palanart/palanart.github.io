(function () {
  "use strict";
  // PALANART email notifications.
  // Works on a static site: keeps a durable outbox in localStorage and sends
  // through EmailJS when the owner configures keys in auth-config.js.
  // Until then, emails are queued (never lost) and in-app notifications still fire.
  var OUTBOX_KEY = "palan_email_outbox_v1";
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
    var cfg = (typeof window !== "undefined" && window.PalanartAuthConfig) ? window.PalanartAuthConfig.email : null;
    return (cfg && cfg.provider === "emailjs" && cfg.publicKey && cfg.serviceId && cfg.templateId) ? cfg : null;
  }

  function queueEmail(to, subject, html) {
    if (!to || !subject) return null;
    var items = getOutbox();
    var now = Date.now();
    var dup = items.some(function (item) {
      return item.to === to && item.subject === subject && item.status !== "sent" &&
        (now - new Date(item.createdAt).getTime()) < DEDUPE_WINDOW_MS;
    });
    if (dup) return null;
    var item = {
      id: "em_" + Math.random().toString(36).slice(2, 10) + Date.now().toString(36),
      to: to,
      subject: subject,
      html: html || "",
      status: "pending",
      attempts: 0,
      createdAt: new Date().toISOString()
    };
    items.unshift(item);
    if (items.length > MAX_ITEMS) items = items.slice(0, MAX_ITEMS);
    saveOutbox(items);
    return item;
  }

  function loadEmailJs() {
    return new Promise(function (resolve) {
      if (typeof window !== "undefined" && window.emailjs) return resolve(window.emailjs);
      if (typeof document === "undefined") return resolve(null);
      var script = document.createElement("script");
      script.src = "https://cdn.jsdelivr.net/npm/@emailjs/browser@4/dist/email.min.js";
      script.onload = function () { resolve(window.emailjs || null); };
      script.onerror = function () { resolve(null); };
      document.head.appendChild(script);
    });
  }

  async function flushEmailOutbox() {
    var cfg = getConfig();
    if (!cfg) return { sent: 0, skipped: true };
    var emailjs = await loadEmailJs();
    if (!emailjs) return { sent: 0, skipped: true };
    var items = getOutbox();
    var sent = 0;
    for (var i = 0; i < items.length; i++) {
      var item = items[i];
      if (item.status !== "pending" && item.status !== "failed") continue;
      if (item.attempts >= MAX_ATTEMPTS) { item.status = "failed"; continue; }
      item.attempts += 1;
      try {
        await emailjs.send(cfg.serviceId, cfg.templateId, {
          to_email: item.to,
          subject: item.subject,
          message: item.html
        }, { publicKey: cfg.publicKey });
        item.status = "sent";
        item.sentAt = new Date().toISOString();
        sent += 1;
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

  window.PalanartEmail = {
    queueEmail: queueEmail,
    flushEmailOutbox: flushEmailOutbox,
    getOutbox: getOutbox,
    getOutboxStats: getOutboxStats,
    isConfigured: function () { return !!getConfig(); }
  };
})();
