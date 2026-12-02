#!/usr/bin/env python3
"""PALANART — UI-тест живого сайта (п. 96 компьютер, 97 Android, 98 iPhone).
Загружает palanart.ru в headless Chromium в трёх профилях устройств,
собирает JS-ошибки, проверяет ключевые элементы и клики.
"""
import json, sys, time
from playwright.sync_api import sync_playwright

import os
BASE = os.environ.get("UI_TEST_BASE", "https://palanart.github.io")
IGNORE_CERT = BASE.endswith("palanart.ru")  # сертификат GitHub ещё выпускается для кастомного домена
RESULTS = []

def check(name, ok, detail=""):
    RESULTS.append((name, bool(ok), detail))
    print(("  PASS " if ok else "  FAIL ") + name + ("" if ok else "  -> " + str(detail)[:160]))

DEVICES = {
    "desktop": {
        "viewport": {"width": 1440, "height": 900},
        "user_agent": "Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/131.0.0.0 Safari/537.36",
        "is_mobile": False,
    },
    "android": {
        "viewport": {"width": 393, "height": 851},
        "user_agent": "Mozilla/5.0 (Linux; Android 14; Pixel 8) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/131.0.0.0 Mobile Safari/537.36",
        "is_mobile": True,
    },
    "iphone": {
        "viewport": {"width": 390, "height": 844},
        "user_agent": "Mozilla/5.0 (iPhone; CPU iPhone OS 17_5 like Mac OS X) AppleWebKit/605.1.15 (KHTML, like Gecko) Version/17.5 Mobile/15E148 Safari/604.1",
        "is_mobile": True,
    },
}

def run_profile(browser, dev_name, dev):
    print(f"\n== Профиль: {dev_name} ==")
    ctx = browser.new_context(
        viewport=dev["viewport"], user_agent=dev["user_agent"],
        is_mobile=dev["is_mobile"], has_touch=dev["is_mobile"],
        locale="ru-RU", ignore_https_errors=IGNORE_CERT,
    )
    page = ctx.new_page()
    js_errors = []
    page.on("pageerror", lambda e: js_errors.append(str(e)))
    page.on("console", lambda m: js_errors.append(m.text) if m.type == "error" else None)

    # 1. Главная
    resp = page.goto(BASE + "/", wait_until="domcontentloaded", timeout=30000)
    page.wait_for_timeout(2500)
    check(f"[{dev_name}] главная загрузилась (HTTP {resp.status if resp else '?'})", resp and resp.status == 200)
    check(f"[{dev_name}] заголовок PALANART", "PALANART" in (page.title() or "") or "palanart" in (page.title() or "").lower())
    check(f"[{dev_name}] каталог отрисован (карточки)", page.locator("#catalog-grid .card").count() > 0,
          "нет ни одной карточки в #catalog-grid")
    check(f"[{dev_name}] кнопка «Оставить заявку» видна", page.locator("a:has-text('заявк'), button:has-text('заявк')").first.is_visible())
    check(f"[{dev_name}] нет JS-ошибок на главной", not js_errors, "; ".join(js_errors[:3]))

    # 2. Навигация: переход в каталог/категорию
    try:
        link = page.locator("a[href*='vedushie'], a:has-text('Ведущие')").first
        if link.count():
            link.click()
            page.wait_for_timeout(2000)
            check(f"[{dev_name}] переход в категорию «Ведущие»", "vedushie" in page.url, page.url)
        else:
            check(f"[{dev_name}] ссылка на категорию «Ведущие» найдена", False, "ссылка не найдена")
    except Exception as e:
        check(f"[{dev_name}] переход в категорию «Ведущие»", False, str(e)[:120])

    # 3. Открытие карточки исполнителя
    try:
        page.goto(BASE + "/", wait_until="domcontentloaded", timeout=30000)
        page.wait_for_timeout(2000)
        more_btn = page.locator("#catalog-grid .card button:has-text('Подробнее')").first
        if more_btn.count():
            more_btn.click()
            page.wait_for_timeout(1500)
            detail = page.locator("#profile-detail")
            check(f"[{dev_name}] карточка исполнителя открылась (инлайн-профиль)", detail.count() > 0 and detail.inner_text().strip() != "", "пусто")
            check(f"[{dev_name}] в профиле есть кнопка заявки", page.locator("#profile-detail button:has-text('Отправить запрос'), #profile-detail button:has-text('Запросить')").count() > 0)
        else:
            check(f"[{dev_name}] кнопка «Подробнее» на карточке найдена", False, "не найдена")
    except Exception as e:
        check(f"[{dev_name}] карточка исполнителя", False, str(e)[:120])

    # 4. Форма заявки
    try:
        page.goto(BASE + "/zayavka.html", wait_until="domcontentloaded", timeout=30000)
        page.wait_for_timeout(2000)
        check(f"[{dev_name}] страница заявки загрузилась", page.locator("form").count() > 0, "нет формы")
        check(f"[{dev_name}] форма: поле даты", page.locator("input[type='date']").count() > 0)
        check(f"[{dev_name}] форма: выбор города", page.locator("select").count() > 0)
        check(f"[{dev_name}] форма: описание/бюджет", page.locator("textarea, input[name*=budget], input[name*=Бюджет], [name*=budget]").count() > 0)
    except Exception as e:
        check(f"[{dev_name}] страница заявки", False, str(e)[:120])

    # 5. Мобильное меню (только мобильные профили)
    if dev["is_mobile"]:
        try:
            burger = page.locator(".menu-toggle").first
            if burger.count():
                burger.click()
                page.wait_for_timeout(500)
                opened = page.evaluate("document.body.classList.contains('nav-open')")
                check(f"[{dev_name}] мобильное меню открывается (nav-open)", opened)
            else:
                check(f"[{dev_name}] мобильное меню (бургер) найдено", False, ".menu-toggle не найден")
        except Exception as e:
            check(f"[{dev_name}] мобильное меню", False, str(e)[:120])
        # Горизонтальный скролл — признак плохой мобильной адаптации
        has_hscroll = page.evaluate("document.documentElement.scrollWidth > document.documentElement.clientWidth + 2")
        check(f"[{dev_name}] нет горизонтального скролла", not has_hscroll, f"scrollWidth={page.evaluate('document.documentElement.scrollWidth')}")

    # 6. Тёмная тема
    try:
        page.goto(BASE + "/", wait_until="domcontentloaded", timeout=30000)
        page.wait_for_timeout(1500)
        toggle = page.locator("#theme-toggle").first
        if toggle.count():
            before = page.evaluate("document.body.getAttribute('data-theme')")
            toggle.click()
            page.wait_for_timeout(500)
            after = page.evaluate("document.body.getAttribute('data-theme')")
            check(f"[{dev_name}] переключение темы работает", before != after, f"before={before} after={after}")
        else:
            check(f"[{dev_name}] кнопка темы найдена", False, "#theme-toggle не найден")
    except Exception as e:
        check(f"[{dev_name}] тёмная тема", False, str(e)[:120])

    # 7. Кнопка «Сообщить об ошибке»
    try:
        fab = page.locator("#report-error-fab, [class*=report-error]").first
        check(f"[{dev_name}] кнопка «Сообщить об ошибке» присутствует", fab.count() > 0)
        if fab.count():
            fab.click()
            page.wait_for_timeout(500)
            modal_open = page.evaluate("!!(document.querySelector('#report-error-overlay, [class*=report-error][style*=flex], .report-error-modal') && getComputedStyle(document.querySelector('#report-error-overlay, [class*=report-error]')).display !== 'none')")
            check(f"[{dev_name}] форма обращения открывается", modal_open or page.locator("form:visible").count() > 0)
            # закрываем модалку, чтобы не блокировала футер
            page.evaluate("(function(){var b=document.querySelector('#report-error-close, [class*=report-error] [class*=close], #report-error-cancel'); if(b) b.click(); var o=document.querySelector('#report-error-overlay, [class*=report-error]'); if(o) o.style.display='none';})()")
            page.wait_for_timeout(300)
    except Exception as e:
        check(f"[{dev_name}] кнопка «Сообщить об ошибке»", False, str(e)[:120])

    # 8. Ссылки в футере (privacy/terms)
    try:
        priv = page.locator("a[href*='privacy']").first
        check(f"[{dev_name}] ссылка на политику конфиденциальности", priv.count() > 0)
        if priv.count():
            priv.scroll_into_view_if_needed()
            priv.click()
            page.wait_for_timeout(1500)
            check(f"[{dev_name}] privacy.html открывается", "privacy" in page.url)
    except Exception as e:
        check(f"[{dev_name}] privacy.html", False, str(e)[:120])

    ctx.close()

def main():
    with sync_playwright() as p:
        browser = p.chromium.launch(headless=True)
        for name, dev in DEVICES.items():
            run_profile(browser, name, dev)
        browser.close()
    passed = sum(1 for _, ok, _ in RESULTS if ok)
    failed = len(RESULTS) - passed
    print(f"\nИТОГО UI: {passed} пройдено, {failed} упало из {len(RESULTS)}")
    if failed:
        print("Падения:")
        for n, ok, d in RESULTS:
            if not ok:
                print(f"  - {n}: {str(d)[:140]}")
    sys.exit(1 if failed else 0)

if __name__ == "__main__":
    main()
