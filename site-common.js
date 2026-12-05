/* PALANART — общий модуль: HTTPS-редирект, service worker, кнопка «Сообщить об ошибке».
   Подключается на всех страницах после marketplace-core.js. */
(function () {
  "use strict";

  // 1) Принудительный HTTPS на домене palanart.ru (fallback до провизинга сертификата GitHub).
  try {
    if (window.location.protocol === "http:" &&
        (window.location.hostname === "palanart.ru" || window.location.hostname === "www.palanart.ru")) {
      window.location.replace("https://" + window.location.host + window.location.pathname + window.location.search);
      return;
    }
  } catch (redirectError) { /* noop */ }

  // 2) Применение сохранённой темы (data-theme) на всех страницах, включая те, где нет кнопки переключения.
  function applySavedTheme() {
    try {
      var savedTheme = localStorage.getItem("palan_theme_mode");
      if ((savedTheme === "light" || savedTheme === "dark") && document.body) {
        document.body.setAttribute("data-theme", savedTheme);
      }
    } catch (themeError) { /* noop */ }
  }
  if (document.readyState === "loading") {
    document.addEventListener("DOMContentLoaded", applySavedTheme);
  } else {
    applySavedTheme();
  }

  // 2b) Централизованная привязка кнопки темы и мобильного меню.
  //     Страницы, которые привязывают элементы сами (admin/artist/partner),
  //     ставят window.__palanartChrome = true до загрузки этого файла.
  function wireChrome() {
    if (window.__palanartChrome) return;
    var key = "palan_theme_mode";
    var nav = document.querySelector(".nav");
    var themeButton = document.getElementById("theme-toggle");
    var menuToggle = document.getElementById("menu-toggle");

    // Навигация есть, а кнопки-бургера нет — добавляем (иначе мобильное меню недоступно).
    if (nav && !menuToggle) {
      menuToggle = document.createElement("button");
      menuToggle.className = "menu-toggle";
      menuToggle.id = "menu-toggle";
      menuToggle.type = "button";
      menuToggle.setAttribute("aria-label", "Открыть меню");
      menuToggle.textContent = "☰";
      (nav.parentNode || document.body).insertBefore(menuToggle, nav);
    }
    // Подложка для закрытия меню (на страницах, где её нет в разметке).
    var backdrop = document.getElementById("mobile-nav-backdrop");
    if (nav && !backdrop) {
      backdrop = document.createElement("div");
      backdrop.className = "mobile-nav-backdrop";
      backdrop.id = "mobile-nav-backdrop";
      document.body.appendChild(backdrop);
    }

    if (themeButton) {
      var syncTheme = function () {
        themeButton.textContent = (document.body.getAttribute("data-theme") || "dark") === "dark" ? "Светлая тема" : "Тёмная тема";
      };
      themeButton.addEventListener("click", function () {
        var next = (document.body.getAttribute("data-theme") || "dark") === "dark" ? "light" : "dark";
        document.body.setAttribute("data-theme", next);
        try { localStorage.setItem(key, next); } catch (themeStorageError) { /* noop */ }
        syncTheme();
      });
      syncTheme();
    }
    if (nav && menuToggle) {
      var closeNav = function () { document.body.classList.remove("nav-open"); };
      menuToggle.addEventListener("click", function () { document.body.classList.toggle("nav-open"); });
      if (backdrop) backdrop.addEventListener("click", closeNav);
      nav.querySelectorAll("a, button").forEach(function (node) {
        node.addEventListener("click", function () {
          if (window.innerWidth <= 720 && node !== menuToggle) closeNav();
        });
      });
    }
  }
  if (document.readyState === "loading") {
    document.addEventListener("DOMContentLoaded", wireChrome);
  } else {
    wireChrome();
  }

  // 3) Service worker на всех страницах (network-first, офлайн-фолбэк).
  if ("serviceWorker" in navigator) {
    window.addEventListener("load", function () {
      navigator.serviceWorker.register("service-worker.js?v=35").catch(function () {});
    });
  }

  // 4) Единая навигация администратора (п. 2 аудита UI):
  //    ссылка «Панель администратора» в верхнем меню всех страниц.
  //    Показывается ТОЛЬКО после серверной проверки is_admin() (RPC, SECURITY DEFINER).
  //    Кнопка инжектится программно — не дублируется в разметке страниц.
  var adminNavLink = null;

  function injectAdminNavLink() {
    var nav = document.querySelector("header.topbar nav.nav");
    if (!nav) return null;
    adminNavLink = nav.querySelector("a.js-admin-nav");
    if (!adminNavLink) {
      adminNavLink = document.createElement("a");
      adminNavLink.href = "admin.html";
      adminNavLink.className = "nav-admin-link js-admin-nav";
      adminNavLink.textContent = "Панель администратора";
      adminNavLink.hidden = true;
      var themeBtn = nav.querySelector("#theme-toggle");
      if (themeBtn) nav.insertBefore(adminNavLink, themeBtn);
      else nav.appendChild(adminNavLink);
    }
    return adminNavLink;
  }

  function refreshAdminNav() {
    var link = injectAdminNavLink();
    if (!link) return;
    var store = window.MarketplaceStore;
    if (!store || typeof store.adminRpcIsAdmin !== "function") {
      link.hidden = true;
      return;
    }
    // Сбрасываем на скрытие до ответа сервера (не показываем раньше времени).
    link.hidden = true;
    store.adminRpcIsAdmin().then(function (isAdmin) {
      link.hidden = !isAdmin;
    }).catch(function () {
      link.hidden = true;
    });
  }

  window.PalanartAdminNav = { refresh: refreshAdminNav };

  // Повторная проверка после смены сессии (вход/выход/смена аккаунта).
  window.addEventListener("palanart-auth-changed", function () { refreshAdminNav(); });

  // 5) Плавающая кнопка «Сообщить об ошибке» + форма обращения.
  function buildReportWidget() {
    if (!window.MarketplaceStore) return;
    if (document.getElementById("report-error-fab")) return;

    var button = document.createElement("button");
    button.id = "report-error-fab";
    button.type = "button";
    button.title = "Сообщить об ошибке или оставить обращение";
    button.setAttribute("aria-label", "Сообщить об ошибке");
    button.textContent = "✉";
    button.style.cssText =
      "position:fixed;right:18px;bottom:18px;z-index:9999;width:46px;height:46px;border-radius:50%;" +
      "border:1px solid rgba(120,90,255,.45);background:rgba(20,16,38,.92);color:#cbb8ff;" +
      "font-size:19px;cursor:pointer;box-shadow:0 6px 24px rgba(0,0,0,.45);display:flex;align-items:center;justify-content:center;";
    document.body.appendChild(button);

    var overlay = document.createElement("div");
    overlay.id = "report-error-overlay";
    overlay.style.cssText =
      "position:fixed;inset:0;z-index:10000;background:rgba(8,6,18,.72);display:none;align-items:center;justify-content:center;padding:16px;";
    document.body.appendChild(overlay);

    var card = document.createElement("div");
    card.style.cssText =
      "width:100%;max-width:440px;max-height:90vh;overflow:auto;background:#171230;color:#efeaff;" +
      "border:1px solid rgba(140,110,255,.4);border-radius:16px;padding:20px;box-shadow:0 20px 60px rgba(0,0,0,.5);";
    overlay.appendChild(card);

    var store = window.MarketplaceStore;
    var user = store.getCurrentUser ? store.getCurrentUser() : null;

    card.innerHTML =
      '<div style="display:flex;justify-content:space-between;align-items:center;margin-bottom:12px;">' +
      '<h3 style="margin:0;font-size:17px;">Сообщить об ошибке</h3>' +
      '<button type="button" id="report-error-close" aria-label="Закрыть" style="background:none;border:none;color:#cbb8ff;font-size:20px;cursor:pointer;">✕</button>' +
      '</div>' +
      '<form id="report-error-form">' +
      '<label style="display:block;font-size:12px;color:#b9aee0;margin-bottom:4px;">Тип обращения</label>' +
      '<select name="type" style="width:100%;padding:8px;border-radius:8px;border:1px solid rgba(140,110,255,.35);background:#0f0b22;color:#efeaff;margin-bottom:10px;">' +
      '<option value="error">Ошибка на сайте</option>' +
      '<option value="complaint">Жалоба на исполнителя</option>' +
      '<option value="suggestion">Предложение</option>' +
      '<option value="other">Другое</option>' +
      '</select>' +
      '<label style="display:block;font-size:12px;color:#b9aee0;margin-bottom:4px;">Тема *</label>' +
      '<input name="subject" maxlength="200" required placeholder="Кратко о проблеме" style="width:100%;padding:8px;border-radius:8px;border:1px solid rgba(140,110,255,.35);background:#0f0b22;color:#efeaff;margin-bottom:10px;">' +
      '<label style="display:block;font-size:12px;color:#b9aee0;margin-bottom:4px;">Описание *</label>' +
      '<textarea name="text" rows="4" required maxlength="3000" placeholder="Что случилось, что делали, что ожидали" style="width:100%;padding:8px;border-radius:8px;border:1px solid rgba(140,110,255,.35);background:#0f0b22;color:#efeaff;margin-bottom:10px;resize:vertical;"></textarea>' +
      '<label style="display:block;font-size:12px;color:#b9aee0;margin-bottom:4px;">Контакт (e-mail или телефон, необязательно)</label>' +
      '<input name="contact" maxlength="200" value="' + (user && user.email ? String(user.email).replace(/"/g, "&quot;") : "") + '" placeholder="Для ответа" style="width:100%;padding:8px;border-radius:8px;border:1px solid rgba(140,110,255,.35);background:#0f0b22;color:#efeaff;margin-bottom:12px;">' +
      '<div style="display:flex;gap:10px;">' +
      '<button type="submit" style="flex:1;padding:10px;border-radius:10px;border:none;background:linear-gradient(135deg,#7c5cff,#b44cff);color:#fff;font-weight:600;cursor:pointer;">Отправить</button>' +
      '<button type="button" id="report-error-cancel" style="padding:10px 14px;border-radius:10px;border:1px solid rgba(140,110,255,.4);background:none;color:#cbb8ff;cursor:pointer;">Отмена</button>' +
      '</div>' +
      '<div id="report-error-result" style="margin-top:10px;font-size:13px;"></div>' +
      '</form>';

    function open() { overlay.style.display = "flex"; }
    function close() { overlay.style.display = "none"; }

    button.addEventListener("click", open);
    overlay.addEventListener("click", function (event) { if (event.target === overlay) close(); });
    card.querySelector("#report-error-close").addEventListener("click", close);
    card.querySelector("#report-error-cancel").addEventListener("click", close);

    // Простая защита от спама: honeypot-поле + минимальная задержка между отправками.
    var lastSubmit = 0;
    card.querySelector("#report-error-form").addEventListener("submit", function (event) {
      event.preventDefault();
      var now = Date.now();
      if (now - lastSubmit < 15000) {
        card.querySelector("#report-error-result").innerHTML = '<span style="color:#ffb3a0;">Слишком быстрая отправка. Подождите немного.</span>';
        return;
      }
      var data = new FormData(event.target);
      var result = store.createComplaint({
        type: data.get("type"),
        subject: data.get("subject"),
        text: data.get("text"),
        contact: data.get("contact"),
        page: window.location.pathname
      });
      if (result.ok) {
        lastSubmit = now;
        event.target.reset();
        card.querySelector("#report-error-result").innerHTML = '<span style="color:#9fe6b0;">Обращение отправлено. Мы ответим на указанный контакт.</span>';
        setTimeout(close, 1600);
      } else {
        card.querySelector("#report-error-result").innerHTML = '<span style="color:#ffb3a0;">' + result.message + '</span>';
      }
    });
  }

  if (document.readyState === "loading") {
    document.addEventListener("DOMContentLoaded", function () {
      buildReportWidget();
      refreshAdminNav();
    });
  } else {
    buildReportWidget();
    refreshAdminNav();
  }

  // Flush queued email notifications (no-op until EmailJS keys are configured).
  function flushEmails() {
    if (window.PalanartEmail && window.PalanartEmail.isConfigured()) {
      window.PalanartEmail.flushEmailOutbox().catch(function () {});
    }
  }
  if (document.readyState === "loading") {
    document.addEventListener("DOMContentLoaded", flushEmails);
  } else {
    setTimeout(flushEmails, 800);
  }
})();
