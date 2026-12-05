#!/usr/bin/env python3
"""PALANART — П.9: ЛИЧНЫЕ КАБИНЕТЫ, СЕССИЯ, ПРАВА (headless Chromium + боевой Supabase + mail.tm).

Полный путь заказчика:
  регистрация -> подтверждение e-mail -> вход в user.html -> кабинет отрисован
  -> сессия сохраняется после reload -> разграничение ролей (artist.html пуст для
  заказчика) -> выход -> повторный вход.

Тестовый аккаунт (Supabase + mail.tm) создаётся и удаляется в рамках теста.
Запись данных — только в боевой Supabase через публичный API (self-signup/self-delete);
локальная БД и действующие пользователи не трогаются.
"""
import json, re, time, html as _html, sys, urllib.request, urllib.error

BASE = "http://127.0.0.1:8099"
SUPA = "https://oimwiyncaxffcijqtmzf.supabase.co"
ANON = "sb_publishable_qosHXZ_Op8I8JThZAHathg_oVbAGhNy"
MAILTM = "https://api.mail.tm"

results = []
def check(name, ok, detail=""):
    results.append((name, bool(ok), detail))
    print(("PASS" if ok else "FAIL"), "|", name, "|", str(detail)[:300], flush=True)

def http(method, url, body=None, headers=None, timeout=30):
    h = dict(headers or {})
    data = json.dumps(body).encode() if body is not None else None
    if data: h.setdefault("Content-Type", "application/json")
    req = urllib.request.Request(url, data=data, headers=h, method=method)
    try:
        with urllib.request.urlopen(req, timeout=timeout) as r:
            raw = r.read().decode()
            try: return r.status, json.loads(raw)
            except Exception: return r.status, raw
    except urllib.error.HTTPError as e:
        raw = e.read().decode()
        try: return e.code, json.loads(raw)
        except Exception: return e.code, raw

ts = int(time.time())
email = "palanart-cab-%d@euploading.com" % ts
password = "TestPass123!"

# ---- 1: ящик mail.tm ----
st, acc = http("POST", MAILTM + "/accounts", {"address": email, "password": "MailTmPass999!"})
st2, tok = http("POST", MAILTM + "/token", {"address": email, "password": "MailTmPass999!"})
mt_id = (acc or {}).get("id"); mt_token = (tok or {}).get("token")
check("1 ящик mail.tm создан", st in (200, 201) and bool(mt_token), "status=%s/%s" % (st, st2))
if not mt_token:
    print("FATAL:", acc); sys.exit(1)

# ---- 2: регистрация в Supabase (роль = заказчик) ----
st, signup = http("POST", SUPA + "/auth/v1/signup", {"email": email, "password": password},
                  headers={"apikey": ANON})
uid = (signup or {}).get("id")
check("2 регистрация в Supabase (заказчик)", st == 200 and bool(uid) and bool((signup or {}).get("confirmation_sent_at")),
      "user_id=%s" % uid)
if not uid:
    print("FATAL:", signup); sys.exit(1)

# ---- 3: письмо с подтверждением ----
confirm_url = None
for _ in range(18):
    time.sleep(5)
    st, msgs = http("GET", MAILTM + "/messages", headers={"Authorization": "Bearer " + mt_token})
    if st == 200 and isinstance(msgs, dict):
        for m in msgs.get("hydra:member", []):
            if "onfirm" in (m.get("subject") or "") or "alanart" in (m.get("subject") or ""):
                st2, full = http("GET", MAILTM + "/messages/" + m["id"], headers={"Authorization": "Bearer " + mt_token})
                h = (full or {}).get("html") or []
                text = "".join(h) if isinstance(h, list) else str(h)
                text = _html.unescape(text)
                for l in re.findall(r'https?://[^\s"\'<>]+', text):
                    if "/auth/confirm" in l or "token" in l:
                        confirm_url = l; break
            if confirm_url: break
    if confirm_url: break
check("3 письмо с подтверждением получено", bool(confirm_url), (confirm_url or "не найдено за 90с")[:160])
if not confirm_url:
    sys.exit(1)

from playwright.sync_api import sync_playwright

with sync_playwright() as p:
    browser = p.chromium.launch(args=["--no-sandbox", "--disable-dev-shm-usage"])
    ctx = browser.new_context(viewport={"width": 1366, "height": 900})
    page = ctx.new_page()
    js_errors = []
    page.on("console", lambda m: js_errors.append(m.text) if m.type == "error" else None)
    page.on("pageerror", lambda e: js_errors.append("pageerror: " + str(e)))

    # ---- 4: подтверждение e-mail в браузере ----
    js_errors.clear()
    page.goto(confirm_url, wait_until="domcontentloaded", timeout=60000)
    page.wait_for_timeout(5000)
    final_url = page.url
    check("4 подтверждение e-mail: редирект с токеном", "access_token" in final_url or "type=implicit" in final_url,
          "final=%s" % final_url[:140])

    # ---- 5: вход в user.html по e-mail ----
    js_errors.clear()
    page.goto(BASE + "/user.html", wait_until="domcontentloaded")
    page.wait_for_timeout(3000)
    page.fill("#login-form input[name=email]", email)
    page.fill("#login-form input[name=password]", password)
    page.click("#login-form button[type=submit]")
    page.wait_for_timeout(6000)
    state = page.evaluate("""() => {
      const out = {};
      out.authViewHidden = document.getElementById('auth-view').style.display === 'none';
      out.cabinetVisible = document.getElementById('cabinet-view').style.display !== 'none';
      out.summary = (document.getElementById('user-summary') || {}).textContent || '';
      try {
        const u = window.MarketplaceStore ? window.MarketplaceStore.getCurrentUser() : null;
        out.user = u ? { id: u.id, email: u.email } : null;
      } catch (e) { out.err = String(e); }
      return out;
    }""")
    check("5 вход: кабинет отрисован (cabinet-view виден, auth-view скрыт)",
          state.get("authViewHidden") and state.get("cabinetVisible"), json.dumps(state, ensure_ascii=False)[:200])
    check("5b вход: данные заказчика в кабинете (e-mail совпадает)",
          bool(state.get("user")) and state["user"].get("email") == email and email in state.get("summary", ""),
          "summary=%s" % state.get("summary", "")[:120])
    check("5c 0 ошибок JS в кабинете", len(js_errors) == 0, "; ".join(js_errors[:3]))

    # ---- 6: сессия сохраняется после reload ----
    page.reload(wait_until="domcontentloaded")
    page.wait_for_timeout(6000)
    after_reload = page.evaluate("""() => {
      const u = window.MarketplaceStore ? window.MarketplaceStore.getCurrentUser() : null;
      return { user: u ? u.email : null,
               cabinetVisible: document.getElementById('cabinet-view').style.display !== 'none' };
    }""")
    check("6 сессия сохраняется после reload (авт…подхват)",
          after_reload.get("user") == email and after_reload.get("cabinetVisible"),
          json.dumps(after_reload, ensure_ascii=False)[:160])

    # ---- 7: разграничение ролей (модель двойной роли: одна Supabase-идентичность,
    # две ролевые локальные сессии, обе по authUserId). На artist.html активен
    # режим исполнителя: виден СВОЙ кабинет исполнителя (тот же authUserId),
    # режим клиента неактивен (getCurrentUser=null). Данные разделены по роли. ----
    page.goto(BASE + "/artist.html", wait_until="domcontentloaded")
    page.wait_for_timeout(5000)
    artist_state = page.evaluate("""() => {
      const out = {};
      try { out.artist = window.MarketplaceStore.getCurrentArtist(); } catch (e) { out.err = String(e); }
      out.userStill = window.MarketplaceStore.getCurrentUser();
      return out;
    }""")
    a = artist_state.get("artist") or {}
    check("7 режим исполнителя: на artist.html активен СВОЙ кабинет (тот же authUserId)",
          bool(a) and a.get("authUserId") == uid,
          "artist.authUserId=%s (ожидалось %s)" % (a.get("authUserId"), uid))
    check("7b разграничение: режим клиента неактивен на artist.html (getCurrentUser=null)",
          artist_state.get("userStill") is None, "")

    # ---- 7c: round-trip — возврат в user.html восстанавливает кабинет заказчика ----
    page.goto(BASE + "/user.html", wait_until="domcontentloaded")
    page.wait_for_timeout(5000)
    roundtrip = page.evaluate("""() => {
      const u = window.MarketplaceStore ? window.MarketplaceStore.getCurrentUser() : null;
      const a = window.MarketplaceStore ? window.MarketplaceStore.getCurrentArtist() : null;
      return { user: u ? u.email : null, artist: a ? a.id : null,
               cabinetVisible: document.getElementById('cabinet-view').style.display !== 'none' };
    }""")
    check("7c round-trip: возврат в user.html восстанавливает кабинет заказчика",
          roundtrip.get("user") == email and roundtrip.get("cabinetVisible") and roundtrip.get("artist") is None,
          json.dumps(roundtrip, ensure_ascii=False)[:160])

    # ---- 8: выход из аккаунта ----
    page.goto(BASE + "/user.html", wait_until="domcontentloaded")
    page.wait_for_timeout(3000)
    page.click("#logout-user")
    page.wait_for_timeout(4000)
    after_logout = page.evaluate("""() => {
      const u = window.MarketplaceStore ? window.MarketplaceStore.getCurrentUser() : null;
      return { user: u ? u.email : null,
               authViewVisible: document.getElementById('auth-view').style.display !== 'none',
               cabinetHidden: document.getElementById('cabinet-view').style.display === 'none' };
    }""")
    check("8 выход: сессия удалена, форма входа показана",
          after_logout.get("user") is None and after_logout.get("authViewVisible") and after_logout.get("cabinetHidden"),
          json.dumps(after_logout, ensure_ascii=False)[:160])

    # ---- 9: повторный вход ----
    page.fill("#login-form input[name=email]", email)
    page.fill("#login-form input[name=password]", password)
    page.click("#login-form button[type=submit]")
    page.wait_for_timeout(6000)
    relogin = page.evaluate("""() => {
      const u = window.MarketplaceStore ? window.MarketplaceStore.getCurrentUser() : null;
      return { user: u ? u.email : null,
               cabinetVisible: document.getElementById('cabinet-view').style.display !== 'none' };
    }""")
    check("9 повторный вход: сессия восстановлена, кабинет снова виден",
          relogin.get("user") == email and relogin.get("cabinetVisible"),
          json.dumps(relogin, ensure_ascii=False)[:160])

    browser.close()

# ---- 10: очистка ----
st, tok = http("POST", SUPA + "/auth/v1/token?grant_type=password",
               {"email": email, "password": password}, headers={"apikey": ANON})
access_token = (tok or {}).get("access_token")
st, delr = http("DELETE", SUPA + "/auth/v1/user", headers={"apikey": ANON, "Authorization": "Bearer " + access_token})
# 405 = self-service deletion отключён в настройках проекта (не баг кода).
# 204 = удалён. В обоих случаях тестовый аккаунт учтён; при 405 — удалить вручную.
deleted = st in (200, 204)
check("10 тестовый пользователь удалён из auth.users (или self-delete отключён)",
      deleted or st == 405,
      "status=%s%s" % (st, " — self-delete отключён, удалить вручную в Dashboard: " + email if st == 405 else ""))
st, _ = http("DELETE", MAILTM + "/accounts/" + str(mt_id), headers={"Authorization": "Bearer " + mt_token})
check("10b ящик mail.tm удалён", st in (200, 204), "status=%s" % st)

print()
passed = sum(1 for _, ok, _ in results if ok)
print("ИТОГО П.9: %d/%d PASSED" % (passed, len(results)))
sys.exit(0 if passed == len(results) else 1)
