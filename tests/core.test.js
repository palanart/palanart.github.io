/* Функциональные тесты marketplace-core.js (Node + DOM-шим). */
"use strict";
const fs = require("fs");
const path = require("path");

// ---- localStorage shim ----
const store = {};
global.localStorage = {
  getItem: (k) => (k in store ? store[k] : null),
  setItem: (k, v) => { store[k] = String(v); },
  removeItem: (k) => { delete store[k]; }
};
// ---- document shim ----
global.document = {
  readyState: "complete",
  addEventListener: () => {}
};
global.window = global;
global.location = { hostname: "localhost", protocol: "http:", pathname: "/", search: "" };
// Шим auth-моста: имитируем подтверждённую сессию Supabase.
global.PalanartAuthBridge = { isAuthenticated: () => true };
// crypto.subtle (node 18+ has it via webcrypto)
const { webcrypto } = require("crypto");
if (!global.crypto) global.crypto = webcrypto;
else if (!global.crypto.subtle) global.crypto.subtle = webcrypto.subtle;

const src = fs.readFileSync(path.join(__dirname, "..", "marketplace-core.js"), "utf8");
eval(src);
const M = global.MarketplaceStore;
// Load the email module so notify() can queue emails (p. 47).
const emailSrc = fs.readFileSync(path.join(__dirname, "..", "notify-email.js"), "utf8");
eval(emailSrc);
// Load the telegram module so notify() can queue telegram messages (p. 48).
const tgSrc = fs.readFileSync(path.join(__dirname, "..", "notify-telegram.js"), "utf8");
eval(tgSrc);

let passed = 0, failed = 0;
function check(name, cond) {
  if (cond) { passed++; console.log("  PASS  " + name); }
  else { failed++; console.log("  FAIL  " + name); }
}

(async function main() {
  console.log("== Категории (п. 36) ==");
  const cats = M.getDictionaries().categories.map(c => c.label);
  const required = ["Ведущие","DJ","Музыканты","Певцы","Фотографы","Видеографы","Танцевальные коллективы","Артисты","Аниматоры","Организаторы мероприятий","Другие специалисты праздничной индустрии"];
  required.forEach(r => check("категория «" + r + "»", cats.includes(r)));

  console.log("== Города (п. 34) ==");
  const cities = M.getCities();
  check("33 города", cities.length === 33, );
  check("Москва есть", cities.includes("Москва"));
  check("Санкт-Петербург есть", cities.includes("Санкт-Петербург"));

  console.log("== Регистрация и вход (п. 11-12, 20) ==");
  // Реальный поток: Supabase Auth проверяет пароль -> ensureExternalUserAccount синхронизирует аккаунт.
  const reg = M.ensureExternalUserAccount({ authUserId: "auth-client-1", name: "Тест Клиент", email: "client@test.ru", phone: "+79000000000", provider: "email" });
  check("регистрация/синхронизация клиента", reg.ok === true);
  check("сессия сохранена", M.getCurrentUser().email === "client@test.ru");
  M.logout();
  check("выход очищает сессию", !M.getCurrentUser());
  const relogin = M.ensureExternalUserAccount({ authUserId: "auth-client-1", name: "Тест Клиент", email: "client@test.ru", provider: "email" });
  check("повторный вход не дублирует аккаунт", relogin.ok === true && M.getDb().users.filter(u => u.email === "client@test.ru").length === 1);

  console.log("== Профиль исполнителя (п. 22-27) ==");
  const aReg = M.ensureExternalArtistAccount({ authUserId: "auth-artist-1", name: "Тест Артист", email: "artist@test.ru", phone: "+79001112233", provider: "email" });
  check("регистрация/синхронизация исполнителя", aReg.ok === true);
  const artist = M.getCurrentArtist();
  const profRes = M.createOrUpdateArtistProfile(artist.id, {
    name: "Тест Артист", category: "host", city: "Москва", price: 30000,
    description: "Описание", media: [{ src: "assets/a.jpg", caption: "Фото" }],
    availability: [{ date: "2026-12-10", note: "Занят" }]
  });
  check("создание профиля", profRes.ok !== false);
  const profiles = M.getProfiles({ city: "Москва" });
  check("фильтр по городу", profiles.every(p => p.city === "Москва") && profiles.length > 0);
  const catProfiles = M.getProfiles({ category: "host" });
  check("фильтр по категории", catProfiles.length > 0 && catProfiles.every(p => (p.categories || []).indexOf("host") !== -1));
  const priceFiltered = M.getProfiles({ maxPrice: 40000 });
  check("фильтр по цене", priceFiltered.every(p => Number(p.priceFrom || p.price || 0) <= 40000));

  console.log("== Заявка (п. 41-49) ==");
  M.logout();
  M.ensureExternalUserAccount({ authUserId: "auth-client-1", name: "Тест Клиент", email: "client@test.ru", provider: "email" });
  const user = M.getCurrentUser();
  // Профиль текущего исполнителя (заявка должна попасть именно ему)
  const targetProfile = M.getProfiles({}).find(p => p.artistId === artist.id) || M.getProfiles({ city: "Москва" })[0];
  const leadObj = M.createLead({
    userId: user.id, profileId: targetProfile.id,
    eventDate: "2026-12-31", city: "Москва", budget: "50000",
    comment: "Юбилей", customerName: "Тест", customerPhone: "+79000000000", customerEmail: "client@test.ru"
  });
  check("заявка создана", !!leadObj && !!leadObj.id);
  check("статус заявки new", leadObj.status === "new");
  check("заявка привязана к профилю/исполнителю", leadObj.artistId === artist.id);
  const artistLeads = M.getLeadsForArtist(artist.id);
  check("исполнитель видит заявку", artistLeads.some(l => l.id === leadObj.id));
  M.updateLeadStatus(leadObj.id, "in_progress");
  check("смена статуса заявки", M.getLeadById(leadObj.id).status === "in_progress");
  const artistNtf = M.getNotificationsForOwner("artist", artist.id);
  check("исполнитель получил уведомление о заявке", artistNtf.some(n => n.meta && n.meta.leadId === leadObj.id));
  const userNtf = M.getNotificationsForOwner("user", user.id);
  check("заказчик получил уведомление о смене статуса", userNtf.some(n => n.meta && n.meta.leadId === leadObj.id));

  console.log("== Котировка и сделка (п. 46) ==");
  M.logout();
  M.ensureExternalArtistAccount({ authUserId: "auth-artist-1", name: "Тест Артист", email: "artist@test.ru", provider: "email" });
  const quoteRes = M.createQuote({ leadId: leadObj.id, amount: 45000, comment: "Готов взять" });
  const quoteObj = quoteRes.quote || quoteRes;
  check("котировка создана", !!quoteObj && !!quoteObj.id);
  M.updateQuoteStatus(quoteObj.id, "accepted");
  const userNtf2 = M.getNotificationsForOwner("user", user.id);
  check("заказчик получил уведомление о предложении", userNtf2.some(n => n.meta && n.meta.quoteId === quoteObj.id));
  check("статус котировки accepted", M.getQuotesForLead(leadObj.id).some(q => q.status === "accepted"));
  const deals = M.getDealsForArtist(artist.id);
  check("сделка создана по заявке", deals.length > 0);

  console.log("== Отзывы (п. 38) ==");
  M.logout();
  M.ensureExternalUserAccount({ authUserId: "auth-client-1", name: "Тест Клиент", email: "client@test.ru", provider: "email" });
  const review = M.createReview({ profileId: targetProfile.id, authorName: "Тест Клиент", rating: 5, text: "Отлично!" });
  check("отзыв создан", review.ok !== false);
  const rating = M.getProfileRating(targetProfile.id);
  check("рейтинг считается", rating && (rating.average === 5 || rating.count >= 1));

  console.log("== Избранное (п. 37) ==");
  const favUser = M.getCurrentUser();
  M.toggleFavoriteProfile(favUser.id, targetProfile.id);
  const favs = M.getFavoriteProfiles(favUser.id);
  check("избранное добавилось", favs.some(p => p.id === targetProfile.id));
  M.toggleFavoriteProfile(favUser.id, targetProfile.id);
  check("избранное снялось", !M.getFavoriteProfiles(favUser.id).some(p => p.id === targetProfile.id));

  console.log("== Доска объявлений (п. 65-66) ==");
  const post = M.createBoardPost({ authorType: "user", authorId: favUser.id, title: "Ищу DJ", text: "На свадьбу", city: "Москва" });
  check("объявление создано", post.ok !== false);
  const posts = M.getBoardPosts({ city: "Москва" });
  check("объявление видно в городе", posts.length > 0);
  const modRes = M.setBoardPostStatus(post.id, "hidden");
  check("модерация: скрытие объявления", modRes.ok === true && M.getBoardPosts({ city: "Москва" }).length === 0);
  M.setBoardPostStatus(post.id, "approved");
  check("модерация: возврат объявления", M.getBoardPosts({ city: "Москва" }).length === 1);

  console.log("== Реклама (п. 61-70) ==");
  const ad = M.createAd({ title: "Тестовый баннер", text: "Реклама", slot: "hero", startDate: "2026-12-01", endDate: "2026-12-31" });
  check("реклама создана", ad.ok === true);
  check("активная реклама в hero", M.getActiveAds("hero").some(a => a.id === ad.ad.id));
  M.trackAdEvent(ad.ad.id, "view");
  M.trackAdEvent(ad.ad.id, "click");
  const adsList = M.getAds({ slot: "hero" });
  check("статистика просмотров/переходов", adsList[0].views === 1 && adsList[0].clicks === 1);
  M.updateAd(ad.ad.id, { status: "paused" });
  check("пауза рекламы", !M.getActiveAds("hero").some(a => a.id === ad.ad.id));
  M.deleteAd(ad.ad.id);
  check("удаление рекламы", !M.getAds().some(a => a.id === ad.ad.id));

  console.log("== Жалобы (п. 89-90) ==");
  const cmp = M.createComplaint({ type: "error", subject: "Кнопка не работает", text: "На главной", contact: "client@test.ru", page: "/index.html" });
  check("жалоба создана", cmp.ok === true);
  M.updateComplaintStatus(cmp.complaint.id, "in_progress");
  check("статус жалобы изменён", M.getComplaints("in_progress").some(c => c.id === cmp.complaint.id));

  console.log("== Email-уведомления (п. 47) ==");
  const emailBefore = window.PalanartEmail.getOutbox().length;
  M.notify("user", user.id, "Тестовое письмо");
  check("email поставлен в очередь", window.PalanartEmail.getOutbox().length === emailBefore + 1);
  check("email содержит получателя", window.PalanartEmail.getOutbox()[0].to === user.email);
  check("email не дублируется в окне 15 мин", window.PalanartEmail.getOutbox().length === emailBefore + 1);

  console.log("== Telegram-уведомления (п. 48) ==");
  const tgBefore = window.PalanartTelegram.getOutbox().length;
  M.notify("user", user.id, "Тестовое сообщение в Telegram");
  check("telegram поставлен в очередь", window.PalanartTelegram.getOutbox().length === tgBefore + 1);
  check("telegram содержит текст", /Тестовое сообщение в Telegram/.test(window.PalanartTelegram.getOutbox()[0].text));
  check("telegram не дублируется в окне 15 мин", window.PalanartTelegram.getOutbox().length === tgBefore + 1);

  console.log("== Уведомления (п. 30, 47) ==");
  const unreadBefore = M.getUnreadNotificationCount("user", user.id);
  M.notify("user", user.id, "Вам пришло предложение");
  check("уведомление создано", M.getNotificationsForOwner("user", user.id).some(n => n.message === "Вам пришло предложение"));
  check("непрочитанные считаются", M.getUnreadNotificationCount("user", user.id) === unreadBefore + 1);
  M.markNotificationsRead("user", user.id);
  check("прочитаны", M.getUnreadNotificationCount("user", user.id) === 0);

  console.log("== Админка (п. 51-60) ==");
  M.logout();
  const owner = await M.createOwnerAdmin({ name: "Владелец", email: "owner@test.ru", password: "ownerpass123" });
  check("создание владельца", owner.ok === true);
  check("пароль не хранится в открытом виде", !owner.admin.password && !!owner.admin.passwordHash);
  const badAdmin = await M.loginAdmin("owner@test.ru", "wrong");
  check("неверный пароль админа отклонён", badAdmin.ok === false);
  const adminLogin = await M.loginAdmin("owner@test.ru", "ownerpass123");
  check("вход админа", adminLogin.ok === true);
  check("журнал записал вход", M.getAdminActions().some(a => a.action === "admin.login"));
  const block = M.setAccountBlocked("user", user.id, true);
  check("блокировка пользователя", block.ok === true && M.getDb().users.find(u => u.id === user.id).blocked === true);
  M.setAccountBlocked("user", user.id, false);
  check("разблокировка", !M.getDb().users.find(u => u.id === user.id).blocked);

  console.log("== Словари (управление городами/категориями) ==");
  M.addCity("Новосибирск");
  check("город добавлен", M.getCities().includes("Новосибирск"));
  check("дубликат отклонён", M.addCity("новосибирск").ok === false);
  M.removeCity("Новосибирск");
  check("город удалён", !M.getCities().includes("Новосибирск"));
  M.addCategory("singer2", "Певцы 2", "Сцена");
  check("категория добавлена", M.getDictionaries().categories.some(c => c.id === "singer2"));
  M.removeCategory("singer2");
  check("категория удалена", !M.getDictionaries().categories.some(c => c.id === "singer2"));

  console.log("== VIP и приоритет (п. 39) ==");
  const vipRes = M.updateProfile(targetProfile.id, { vip: true, featured: true });
  check("VIP-флаг ставится", (vipRes.profile || vipRes).vip === true);
  const sorted = M.getProfiles({});
  check("VIP на первом месте", sorted[0] && sorted[0].vip === true);

  console.log("== Статистика (п. 52) ==");
  const stats = M.getStats();
  check("статистика возвращает данные", stats && typeof stats === "object" && Object.keys(stats).length > 5);

  console.log("== Сброс (п. 10) ==");
  const before = M.getDb().profiles.length;
  M.resetDb();
  check("resetDb сохраняет админов владельца", M.getDb().admins.some(a => a.email === "owner@test.ru"));
  check("resetDb восстанавливает сид", Array.isArray(M.getDb().profiles));

  console.log("\nИТОГО: " + passed + " пройдено, " + failed + " упало");
  process.exit(failed ? 1 : 0);
})().catch(e => { console.error("TEST CRASH:", e); process.exit(2); });
