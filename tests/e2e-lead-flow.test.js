/* PALANART — E2E-тест полного пути заявки (п. 50 ТЗ) + смежные сценарии.
   Прогоняет реальный код marketplace-core.js в Node-эмуляции браузера:
   регистрация -> профиль -> заявка -> получение исполнителем -> статусы ->
   коммерческое предложение -> сделка -> отзыв/рейтинг -> избранное ->
   объявления -> реклама -> жалобы -> уведомления -> статистика админа. */
"use strict";

const fs = require("fs");
const path = require("path");

// ---------- Эмуляция браузерной среды ----------
const store = {};
global.window = global;
global.localStorage = {
  getItem(k) { return Object.prototype.hasOwnProperty.call(store, k) ? store[k] : null; },
  setItem(k, v) { store[k] = String(v); },
  removeItem(k) { delete store[k]; }
};
global.document = {
  readyState: "complete",
  body: {},
  getElementById() { return null; },
  querySelector() { return null; },
  addEventListener() {},
  createElement() { return { style: { cssText: "" }, addEventListener() {}, setAttribute() {}, appendChild() {} }; }
};
global.location = { protocol: "https:", hostname: "palanart.ru", pathname: "/", search: "", href: "https://palanart.ru/" };
try { if (!global.navigator) Object.defineProperty(global, "navigator", { value: {}, configurable: true }); } catch (e) { /* Node 22: navigator уже есть */ }
// Мок авторизации: «подтверждённый вход» для любых authUserId
global.PalanartAuthBridge = { isAuthenticated() { return true; } };

eval(fs.readFileSync(path.join(__dirname, "..", "marketplace-core.js"), "utf8"));
const S = window.MarketplaceStore;

// ---------- Мини-фреймворк ----------
let passed = 0, failed = 0;
const failures = [];
function check(name, cond, extra) {
  if (cond) { passed++; console.log("  PASS " + name); }
  else { failed++; failures.push(name + (extra ? " :: " + extra : "")); console.log("  FAIL " + name + (extra ? " :: " + extra : "")); }
}

console.log("== 1. Регистрация аккаунтов (внешняя авторизация) ==");
// Регистрация исполнителя первыми, заказчика последним: единый слот сессии -> финальная сессия = заказчик.
const artist = S.ensureExternalArtistAccount({ authUserId: "auth-artist-1", name: "DJ Тест", email: "dj@example.com", phone: "+79000000002", city: "Москва" });
check("исполнитель зарегистрирован", !!(artist && artist.ok !== false && (artist.artist || artist.id)), JSON.stringify(artist).slice(0, 120));
const cust = S.ensureExternalUserAccount({ authUserId: "auth-cust-1", name: "Иван Клиент", email: "ivan@example.com", phone: "+79000000001", city: "Москва" });
check("заказчик зарегистрирован", !!(cust && cust.ok !== false && (cust.user || cust.id)), JSON.stringify(cust).slice(0, 120));
const custId = (cust.user && cust.user.id) || (cust.id && !String(cust.id).startsWith("err") ? cust.id : null) || (S.getCurrentUser() || {}).id;
const artistId = (artist.artist && artist.artist.id) || (artist.id && !String(artist.id).startsWith("err") ? artist.id : null) || (S.getCurrentArtist() && S.getCurrentArtist().id);
check("получены id заказчика и исполнителя", !!custId && !!artistId, "cust=" + custId + " artist=" + artistId);

console.log("== 2. Карточка исполнителя (п. 40, 31) ==");
const prof = S.createOrUpdateArtistProfile(artistId, {
  name: "DJ Тест", role: "dj", categories: ["dj"], city: "Москва",
  price: 15000, bio: "Тестовый DJ", photo: "", experience: 5
});
check("профиль создан", !!(prof && prof.ok !== false), JSON.stringify(prof).slice(0, 160));
const profileId = (prof && (prof.profile && prof.profile.id || prof.id)) || null;
const profiles = S.getProfiles();
const found = profiles.filter(p => p.artistId === artistId);
check("профиль виден в каталоге getProfiles()", found.length === 1, "найдено: " + found.length);
check("каталог: имя и специализация", found[0] && /DJ Тест/.test(found[0].name || found[0].ownerName || "") && /dj/i.test(JSON.stringify(found[0].role || found[0].categories || "")), JSON.stringify(found[0] || {}).slice(0, 160));

console.log("== 3. Заявка (п. 41-46): форма -> отправка исполнителю ==");
const lead = S.createLead({
  userId: custId, profileId: profileId,
  customerName: "Иван Клиент", customerPhone: "+79000000001", customerEmail: "ivan@example.com",
  city: "Москва", eventDate: "2026-12-25", eventTime: "18:00",
  budget: 20000, eventType: "Свадьба", guestCount: 100,
  requirements: "Нужен DJ на свадьбу, 100 гостей, танцпол"
});
check("заявка создана", !!(lead && lead.ok !== false && (lead.lead || lead.id)), JSON.stringify(lead).slice(0, 160));
const leadId = (lead && (lead.lead && lead.lead.id || lead.id)) || null;
check("у заявки есть id", !!leadId);

console.log("== 4. Путь до исполнителя (п. 50) ==");
const leadsForArtist = S.getLeadsForArtist(artistId);
check("исполнитель видит заявку в кабинете", leadsForArtist.length === 1 && leadsForArtist[0].id === leadId, "leads=" + leadsForArtist.length);
const leadsForUser = S.getLeadsForUser(custId);
check("заказчик видит свою заявку", leadsForUser.length === 1 && leadsForUser[0].id === leadId);
const leadRecord = S.getLeadById(leadId);
check("данные заявки сохранены (дата/город/бюджет/описание)", !!leadRecord && leadRecord.eventDate === "2026-12-25" && leadRecord.city === "Москва" && leadRecord.budget === 20000 && /свадьбу/i.test(leadRecord.requirements || ""), JSON.stringify(leadRecord || {}).slice(0, 200));

console.log("== 5. Статусы заявки (п. 49) ==");
const st1 = S.updateLeadStatus(leadId, "replied");
check("статус -> replied", st1 && st1.status === "replied");
const st2 = S.updateLeadStatus(leadId, "booked");
check("статус -> booked", st2 && st2.status === "booked");

console.log("== 6. Коммерческое предложение и сделка (п. 49) ==");
const quote = S.createQuote({ leadId: leadId, packageName: "Свадьба под ключ", amount: 25000, depositPercent: 30, includes: "DJ, свет, звук, ведущий" });
check("КП создано", !!(quote && quote.ok !== false && (quote.quote || quote.id)), JSON.stringify(quote).slice(0, 160));
const quoteId = (quote && (quote.quote && quote.quote.id || quote.id)) || null;
const quotesForUser = S.getQuotesForUser(custId);
check("заказчик видит КП", quotesForUser.length === 1 && quotesForUser[0].id === quoteId);
const quotesForArtist = S.getQuotesForArtist(artistId);
check("исполнитель видит своё КП", quotesForArtist.length === 1);
const acc = S.updateQuoteStatus(quoteId, "accepted");
check("КП принято", !!acc);
const dealsForUser = S.getDealsForUser(custId);
check("сделка создана после принятия КП", dealsForUser.length === 1 && dealsForUser[0].leadId === leadId, "deals=" + dealsForUser.length);
const dealsForArtist = S.getDealsForArtist(artistId);
check("сделка видна исполнителю", dealsForArtist.length === 1);

console.log("== 7. Отзывы и рейтинг (п. 38) ==");
const rev1 = S.createReview({ profileId: profileId, authorName: "Мария", rating: 5, text: "Отличный DJ!" });
const rev2 = S.createReview({ profileId: profileId, authorName: "Пётр", rating: 4, text: "Хорошо отработал" });
check("отзывы созданы", !!(rev1 && rev1.ok !== false) && !!(rev2 && rev2.ok !== false));
const rating = S.getProfileRating(profileId);
check("рейтинг рассчитан (4.5, 2 отзыва)", rating.average === 4.5 && rating.count === 2, JSON.stringify(rating));

console.log("== 8. Избранное (п. 37) ==");
S.toggleFavoriteProfile(custId, profileId);
const favs = S.getFavoriteProfiles(custId);
check("профиль в избранном", Array.isArray(favs) && favs.some(p => p.id === profileId), "favs=" + (Array.isArray(favs) ? favs.length : typeof favs));
S.toggleFavoriteProfile(custId, profileId);
check("убран из избранного", S.getFavoriteProfiles(custId).some(p => p.id === profileId) === false);

console.log("== 9. Объявления + сроки (п. 65-68) ==");
const post = S.createBoardPost({ authorType: "client", postType: "request", title: "Ищу фотографа", description: "Свадьба в марте", city: "Москва", budget: 30000, contact: "ivan@example.com" });
check("объявление создано", !!(post && post.ok !== false && (post.post || post.id)), JSON.stringify(post).slice(0, 160));
const postId = (post && (post.post && post.post.id || post.id)) || null;
const posts = S.getBoardPosts();
check("объявление видно на доске", posts.some(p => p.id === postId), "posts=" + posts.length);
if (postId && S.setBoardPostExpiry) {
  const exp = S.setBoardPostExpiry(postId, new Date(Date.now() - 1000).toISOString());
  const after = S.getBoardPosts();
  check("просроченное объявление скрыто", !after.some(p => p.id === postId), "после expiry: " + after.length);
}

console.log("== 10. Реклама (п. 61-70) ==");
const ad = S.createAd({ title: "Студия звукозаписи", slot: "catalog", url: "https://example.com", image: "", active: true });
check("реклама создана", !!(ad && ad.ok !== false && (ad.ad || ad.id)), JSON.stringify(ad).slice(0, 160));
const activeAds = S.getActiveAds("catalog");
check("активная реклама возвращается", activeAds.length >= 1);
if (ad && (ad.ad || ad.id) && S.trackAdEvent) {
  const adId = ad.ad ? ad.ad.id : ad.id;
  S.trackAdEvent(adId, "view");
  S.trackAdEvent(adId, "click");
  const ads = S.getAds();
  const tracked = ads.find(a => a.id === adId);
  check("просмотры/переходы считаются", tracked && (tracked.views >= 1 || (tracked.stats && tracked.stats.views >= 1) || tracked.clicks >= 1), JSON.stringify(tracked || {}).slice(0, 160));
}

console.log("== 11. Жалобы и обращения (п. 89-90) ==");
const cmp = S.createComplaint({ type: "error", subject: "Кнопка не работает", text: "На странице каталога", contact: "ivan@example.com", page: "/index.html" });
check("жалоба создана", !!(cmp && cmp.ok !== false && (cmp.complaint || cmp.id)), JSON.stringify(cmp).slice(0, 160));
const cmps = S.getComplaints();
check("жалоба в списке", cmps.length >= 1);

console.log("== 12. Уведомления (п. 29, 47) ==");
const artistNotifs = S.getNotificationsForOwner("artist", artistId);
check("исполнитель получил уведомления по заявке", artistNotifs.length >= 1, "notifs=" + artistNotifs.length);
const custNotifs = S.getNotificationsForOwner("user", custId);
check("заказчик получил уведомления (статусы/КП)", custNotifs.length >= 1, "notifs=" + custNotifs.length);
const unread = S.getUnreadNotificationCount("artist", artistId);
check("счётчик непрочитанных работает", typeof unread === "number" && unread >= 0, "unread=" + unread);
S.markNotificationsRead("artist", artistId);
check("прочитаны после markNotificationsRead", S.getUnreadNotificationCount("artist", artistId) === 0);

console.log("== 13. Статистика админа (п. 52) ==");
const stats = S.getStats();
check("статистика: заявки/сделки/пользователи", stats && stats.leads >= 1 && stats.users >= 1 && stats.artists >= 1, JSON.stringify(stats).slice(0, 200));

console.log("== 14. Сессии и выход (п. 20) ==");
check("текущий пользователь определён", !!S.getCurrentUser());
const beforeLogout = S.getCurrentUser();
S.logout();
check("после logout сессия сброшена", !S.getCurrentUser() || S.getCurrentUser().id !== (beforeLogout && beforeLogout.id));

console.log("\nИТОГО E2E: " + passed + " пройдено, " + failed + " упало");
if (failed) { console.log("Падения:\n - " + failures.join("\n - ")); process.exit(1); }
