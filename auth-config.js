(function () {
  // Public deployment settings. Browser-saved settings from the simulated auth release are ignored.
  window.PalanartAuthConfig = Object.freeze({
    configVersion: 7,
    mode: "supabase",
    supabaseUrl: "https://oimwiyncaxffcijqtmzf.supabase.co",
    supabaseAnonKey: "sb_publishable_qosHXZ_Op8I8JThZAHathg_oVbAGhNy",
    // SMTP verified working on 2026-12-03: signup returns HTTP 200 with
    // confirmation_sent_at populated (was 500 "Error sending confirmation email").
    // Recovery endpoint also returns 200. Flag flipped to true to unblock the UI.
    emailConfirmationReady: true,
    // Email notifications (free EmailJS plan, up to 200 emails/month).
    // Owner: create a free account at https://www.emailjs.com, add an SMTP
    // service and a template with variables {{to_email}}, {{subject}}, {{message}}.
    // Until keys are set, emails are queued locally and never lost.
    email: {
      provider: "emailjs",
      publicKey: "",
      serviceId: "",
      templateId: ""
    },
    // Telegram notifications (п. 8): секрет бота НЕ здесь, а в Supabase
    // Secrets Edge Function "notify-telegram" (TELEGRAM_BOT_TOKEN,
    // TELEGRAM_CHAT_ID). В публичном JS остаётся только URL проекта.
    telegram: {
      enabled: true
    },
    socialProviders: [
      { id: "google", label: "Google" },
      { id: "telegram", label: "Telegram" }, { id: "vk", label: "VK ID" },
      { id: "max", label: "MAX" }, { id: "yandex", label: "Яндекс ID" }
    ]
  });
})();
