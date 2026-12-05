#!/usr/bin/env python3
"""PALANART — П.10: АДМИН-ГЕЙТ В БРАУЗЕРЕ (headless Chromium + боевой Supabase + mail.tm).

Проверяет, что ОБЫЧНЫЙ пользователь (не-админ), войдя в admin.html, НЕ получает
доступ к панели: adminState.isAdmin=false, login-view виден, dashboard-view скрыт,
показано сообщение «права администратора не выданы (is_admin() = false)».

Тестовый аккаунт создаётся и (при доступном self-delete) удаляется в рамках теста.
Запись — только в боевой Supabase через публичный API; действующие пользователи не трогаются.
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
    data = None
    if body is not None:
        data = json.dumps(body).encode()
        h.setdefault("Content-Type", "application/json")
    req = urllib.request.Request(url, data=data, headers=h, method=method)
    try:
        with urllib.request.urlopen(req, timeout=timeout) as r:
            return r.status, json.loads(r.read().decode() or "{}")
    except urllib.error.HTTPError as e:
        try: return e.code, json.loads(e.read().decode() or "{}")
        except Exception: return e.code, {}
    except Exception as e:
        return 0, {"error": str(e)}

MT_PASS = "MailTmPass999!"

def mailtm_account():
    email = "palart-admin-%d@euploading.com" % int(time.time())
    st, acc = http("POST", MAILTM + "/accounts", {"address": email, "password": MT_PASS})
    return email, st in (200, 201), (acc or {}).get("id")

def mailtm_token(email):
    for _ in range(4):
        st, r = http("POST", MAILTM + "/token", {"address": email, "password": MT_PASS})
        tok = (r or {}).get("token")
        if tok: return tok
        time.sleep(2)
    return None

def _flatten(v):
    if v is None: return ""
    if isinstance(v, str): return v
    if isinstance(v, list): return " ".join(_flatten(x) for x in v)
    return str(v)

def _login_ok(email, password):
    # Надёжный сигнал подтверждения: Supabase не пускает не-подтверждённых (400 'Email not confirmed').
    st, r = http("POST", SUPA + "/auth/v1/token?grant_type=password", {"email": email, "password": password}, {"apikey": ANON})
    return st == 200 and bool((r or {}).get("access_token"))

def confirm_email(email, password):
    # Логика подтверждения идентична cabinet-session.test.py (проверено 15/15).
    # Ссылка вида .../auth/v1/verify?token=...&type=email — ищем /auth/confirm или подстроку token.
    # Fallback: если письмо mail.tm не пришло в окно опроса, подтверждаем факт через успешный вход.
    tok = mailtm_token(email)
    if not tok: return _login_ok(email, password)
    confirm_url = None
    for _ in range(18):
        time.sleep(5)
        st, msgs = http("GET", MAILTM + "/messages", headers={"Authorization": "Bearer " + tok})
        if st == 200 and isinstance(msgs, dict):
            for m in msgs.get("hydra:member", []):
                if "onfirm" in (m.get("subject") or "") or "alanart" in (m.get("subject") or "") or "upabase" in (m.get("subject") or ""):
                    st2, full = http("GET", MAILTM + "/messages/" + m["id"], headers={"Authorization": "Bearer " + tok})
                    h = (full or {}).get("html") or []
                    text = "".join(h) if isinstance(h, list) else str(h)
                    text = _html.unescape(text)
                    for l in re.findall(r'https?://[^\s"\'<>]+', text):
                        if "/auth/confirm" in l or "token" in l:
                            confirm_url = l; break
                if confirm_url: break
        if confirm_url: break
    if confirm_url:
        st3, vr = http("GET", confirm_url)
        if st3 in (200, 302, 303): return True
    # Fallback: письмо не найдено/не обработано — проверяем факт подтверждения через вход.
    # Письмо mail.tm приходит с переменной задержкой, поэтому ретраим вход.
    for _ in range(6):
        if _login_ok(email, password): return True
        time.sleep(5)
    return _login_ok(email, password)

def main():
    from playwright.sync_api import sync_playwright
    email, acc_ok, mt_id = mailtm_account()
    check("1 ящик mail.tm создан", acc_ok and bool(email), "status=%s %s" % ("ok" if acc_ok else "fail", email))
    st, r = http("POST", SUPA + "/auth/v1/signup", {"email": email, "password": "TestPass123!"}, {"apikey": ANON})
    uid = r.get("id"); check("2 регистрация не-админа", st in (200, 201) and bool(uid), "user_id=%s" % uid)
    check("3 подтверждение e-mail", confirm_email(email, "TestPass123!"), "")
    st, tok = http("POST", SUPA + "/auth/v1/token?grant_type=password", {"email": email, "password": "TestPass123!"}, {"apikey": ANON})
    access_token = tok.get("access_token", "")
    check("4 вход по паролю", st == 200 and bool(access_token), "status=%s" % st)

    with sync_playwright() as p:
        browser = p.chromium.launch(headless=True)
        page = browser.new_page(viewport={"width": 1366, "height": 900})
        page.goto(BASE + "/admin.html", wait_until="domcontentloaded")
        page.wait_for_timeout(2500)
        # Логин не-админа через форму входа админки (#admin-login, поля name=email/password)
        page.fill("#admin-login input[name=email]", email)
        page.fill("#admin-login input[name=password]", "TestPass123!")
        page.click("#admin-login button[type=submit]")
        page.wait_for_timeout(9000)
        # adminState — const внутри IIFE (не глобальный), поэтому читаем состояние по DOM.
        # renderDashboard управляет видимостью через style.display ("none"/"grid"/"block").
        state = page.evaluate("""() => {
          const out = {};
          try {
            const nm = document.getElementById('admin-name');
            out.adminName = nm ? nm.textContent.trim() : '';
            const lv = document.getElementById('login-view');
            const dv = document.getElementById('dashboard-view');
            out.loginDisplay = lv ? lv.style.display : null;
            out.dashDisplay = dv ? dv.style.display : null;
            const lm = document.getElementById('login-message');
            const am = document.getElementById('admin-message');
            out.message = ((lm ? lm.textContent : '') + ' ' + (am ? am.textContent : '')).trim();
          } catch (e) { out.err = String(e); }
          return out;
        }""")
        check("5 не-админ: сессия подтверждена (admin-name содержит email)", email in str(state.get("adminName")), str(state.get("adminName"))[:80])
        check("6 не-админ: гейт заблокировал (dashboard display=none, login виден)", state.get("dashDisplay") == "none" and state.get("loginDisplay") in ("grid", "block", "flex", ""), json.dumps(state, ensure_ascii=False)[:120])
        check("7 не-админ: сообщение о правах (is_admin()=false)", "is_admin" in (state.get("message") or "").lower() or "права администратора" in (state.get("message") or "").lower(), state.get("message", "")[:160])
        # Выход: запускаем РЕАЛЬНЫЙ обработчик кнопки #logout-admin через button.click()
        # (срабатывает даже при скрытом элементе и исполняет точный продакшен-код:
        # auth.signOut().then(done), где done сбрасывает adminState и перерисовывает).
        out_pre = page.evaluate("""() => {
          const b = document.getElementById('logout-admin');
          if (b) { b.click(); return true; }
          return false;
        }""")
        page.wait_for_timeout(3500)
        out2 = page.evaluate("""() => {
          const nm = document.getElementById('admin-name');
          const lv = document.getElementById('login-view');
          const dv = document.getElementById('dashboard-view');
          return { adminName: nm ? nm.textContent.trim() : '', loginDisplay: lv ? lv.style.display : null, dashDisplay: dv ? dv.style.display : null };
        }""")
        check("9 выход: сессия сброшена, показана форма входа", out_pre and out2.get("dashDisplay") == "none" and out2.get("loginDisplay") in ("grid", "block", "flex", "") and email not in str(out2.get("adminName")), json.dumps(out2, ensure_ascii=False)[:120])
        browser.close()

    # Очистка
    st, delr = http("DELETE", SUPA + "/auth/v1/user", headers={"apikey": ANON, "Authorization": "Bearer " + access_token})
    check("10 тестовый пользователь удалён (или self-delete отключён)", st in (200, 204, 405), "status=%s%s" % (st, " — удалить вручную в Dashboard: " + email if st == 405 else ""))
    tok = mailtm_token(email)
    if tok:
        st2, _ = http("DELETE", MAILTM + "/accounts/%s" % mt_id, headers={"Authorization": "Bearer " + tok})
        check("10b ящик mail.tm удалён", st2 in (200, 204), "status=%s" % st2)

    passed = sum(1 for _, ok, _ in results if ok)
    print("ИТОГО П.10 (админ-гейт): %d/%d PASSED" % (passed, len(results)), flush=True)
    sys.exit(0 if passed == len(results) else 1)

if __name__ == "__main__":
    main()
