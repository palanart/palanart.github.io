/* Зад.2 / Зад.2.1.2 — юнит-тесты mergeCloudRows / pullCollectionFromCloud (Node).
 * Проверяют: КУРСОРНУЮ пагинацию по уникальному id (order=id.asc + id=gt.<курсор>),
 * пустой облачный результат, смену аккаунта (включая смену НА СТРАНИЦЕ —
 * контроль сессии на каждой странице), сохранение локальных записей при их
 * отсутствии в ответе Supabase (отсутствие в ответе НЕ является доказательством
 * удаления: RLS может скрывать строки, а ответ может быть неполным).
 */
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
// ---- document / window shims ----
global.document = { readyState: "complete", addEventListener: () => {} };
global.window = global;
global.location = { hostname: "localhost", protocol: "http:", pathname: "/", search: "" };
global.PalanartAuthBridge = { isAuthenticated: () => true };
const { webcrypto } = require("crypto");
if (!global.crypto) global.crypto = webcrypto;
else if (!global.crypto.subtle) global.crypto.subtle = webcrypto.subtle;

// Конфиг облака (мок-домен) — до загрузки core, чтобы cloudConfig его увидел.
window.PalanartAuthConfig = { supabaseUrl: "https://mock.supabase.test", supabaseAnonKey: "mock-key" };

// ---- fetch mock: отвечает по таблице из URL (курсорная пагинация) ----
let fetchLog = [];
let tableResponses = {}; // tableName -> fn(cursor|null) -> {status, body}
global.fetch = async function (url, init) {
  const m = String(url).match(/\/rest\/v1\/([a-z_]+)/);
  const table = m ? m[1] : "unknown";
  const cm = /id=gt\.([^&]*)/.exec(String(url));
  const cursor = cm ? decodeURIComponent(cm[1]) : null;
  fetchLog.push({ table: table, method: (init && init.method) || "GET", cursor: cursor });
  const handler = tableResponses[table];
  if (!handler) return { ok: true, status: 200, json: async () => [] };
  return handler(cursor, init);
};

// Эмуляция PostgREST: order=id.asc + id=gt.<курсор>, limit 1000.
// id сравниваются как строки (как uuid) — то же поведение, что и в БД.
// ВСЕ страницы отдаются в сортировке по id (как order=id.asc в PostgREST).
function pageOf(rows, cursor) {
  const sorted = rows.slice().sort(function (a, b) { return a.id < b.id ? -1 : a.id > b.id ? 1 : 0; });
  const filtered = cursor ? sorted.filter(r => r.id > cursor) : sorted;
  return filtered.slice(0, 1000);
}

store["palan_marketplace_session_v3"] = JSON.stringify({type:"user",id:"uA",authUserId:"user-A"});
store["sb-mock-auth-token"] = JSON.stringify({access_token:"test-token-A",user:{id:"user-A"}});
const src = fs.readFileSync(path.join(__dirname, "..", "marketplace-core.js"), "utf8");
eval(src);
const M = global.MarketplaceStore;

let passed = 0, failed = 0;
function check(name, cond, extra) {
  if (cond) { passed++; console.log("  PASS  " + name); }
  else { failed++; console.log("  FAIL  " + name + (extra ? " | " + extra : "")); }
}

function row(localId, id, updatedAt) {
  return { id: id, local_id: localId, name: "n-" + localId, updated_at: updatedAt || "2026-01-01T00:00:00Z", created_at: "2026-01-01T00:00:00Z" };
}

(async function main() {
  console.log("== Зад.2.1.2: pullCollectionFromCloud — курсорная пагинация ==");

  // T1: 1000 + 500 = 1500 строк, complete=true, обе страницы прочитаны;
  //     2-й запрос несёт курсор id=gt.<id последней строки 1-й страницы>.
  const big = [];
  for (let i = 0; i < 1500; i++) big.push(row("L" + i, "id-" + i));
  tableResponses["palanart_leads"] = (cursor) => ({
    ok: true, status: 200, json: async () => pageOf(big, cursor)
  });
  // Ждём завершения фонового syncAllToCloud (от init при загрузке), чтобы он
  // не мешал замеру запросов.
  await new Promise(r => setTimeout(r, 300));
  fetchLog = [];
  let pull = await M.pullCollectionFromCloud("leads");
  const t1gets = fetchLog.filter(f => f.table === "palanart_leads" && f.method === "GET");
  check("T1 курсор: прочитаны обе страницы", t1gets.length === 2, "GET-запросов=" + t1gets.length);
  check("T1 курсор: 1-й запрос без фильтра, 2-й с id=gt.<курсор>",
    t1gets[0] && t1gets[0].cursor === null && t1gets[1] && typeof t1gets[1].cursor === "string" && t1gets[1].cursor.length > 0,
    JSON.stringify(t1gets.map(f => f.cursor)));
  check("T1 курсор: 1500 строк", pull.rows.length === 1500, "rows=" + pull.rows.length);
  check("T1 курсор: без дублей", new Set(pull.rows.map(r => r.id)).size === 1500);
  check("T1 курсор: complete=true", pull.complete === true);

  // T2: ровно 1000 строк — допрашивается 2-я (пустая) страница, после чего
  //     complete=true (таблица целиком прочитана).
  const exactly = [];
  for (let i = 0; i < 1000; i++) exactly.push(row("E" + i, "id-e" + i));
  tableResponses["palanart_quotes"] = (cursor) => ({
    ok: true, status: 200, json: async () => pageOf(exactly, cursor)
  });
  fetchLog = [];
  pull = await M.pullCollectionFromCloud("quotes");
  check("T2 граница: 1000 строк, 2 запроса, complete=true",
    pull.rows.length === 1000 && pull.complete === true && fetchLog.filter(f => f.table === "palanart_quotes").length === 2,
    "rows=" + pull.rows.length + " complete=" + pull.complete);

  // T2b: 10000 строк = 10 полных страниц (MAX_PAGES) — список может быть
  //      неполным (есть ещё), complete=false; устаревшие удалять нельзя.
  const tenk = [];
  for (let i = 0; i < 10000; i++) tenk.push(row("T" + i, "id-t" + i));
  tableResponses["palanart_deals"] = (cursor) => ({
    ok: true, status: 200, json: async () => pageOf(tenk, cursor)
  });
  pull = await M.pullCollectionFromCloud("deals");
  check("T2b 10000 строк: complete=false (неполный список)", pull.rows.length === 10000 && pull.complete === false);

  // T3: ошибка запроса -> rows=null.
  tableResponses["palanart_deals"] = (offset) => ({ ok: false, status: 404, json: async () => ({ code: "PGRST205" }) });
  pull = await M.pullCollectionFromCloud("deals");
  check("T3 ошибка: rows=null, complete=false", pull.rows === null && pull.complete === false);

  console.log("== Зад.2: mergeCloudRows — пустой результат / удалённые / смена аккаунта ==");

  // База: локальные записи в коллекции leads.
  const db = M.getDb();
  db.leads = [
    { id: "synced-clean", name: "synced", createdAt: "2026-01-01T00:00:00Z", updatedAt: "2026-01-01T00:00:00Z", _cloudSyncedAt: "2026-01-02T00:00:00Z", _cloudSyncedBy: "user-A" },
    { id: "synced-edited", name: "edited", createdAt: "2026-01-01T00:00:00Z", updatedAt: "2026-01-05T00:00:00Z", _cloudSyncedAt: "2026-01-02T00:00:00Z", _cloudSyncedBy: "user-A" },
    { id: "local-new", name: "new", createdAt: "2026-01-01T00:00:00Z", updatedAt: "2026-01-01T00:00:00Z" },
    { id: "other-account", name: "other", createdAt: "2026-01-01T00:00:00Z", updatedAt: "2026-01-01T00:00:00Z", _cloudSyncedAt: "2026-01-02T00:00:00Z", _cloudSyncedBy: "user-B" },
    { id: "legacy", name: "legacy", createdAt: "2026-01-01T00:00:00Z", updatedAt: "2026-01-01T00:00:00Z", _cloudSyncedAt: "2026-01-02T00:00:00Z" }
  ];

  // T4: облако ПУСТО (complete=true), текущий аккаунт user-A.
  // Отсутствие в ответе НЕ доказательство удаления — все локальные записи
  // сохраняются, включая legacy (без метки владельца) и чужой аккаунт.
  M.cloudState.currentUserId = "user-A";
  M.mergeCloudRows(db, "leads", { rows: [], complete: true });
  const ids4 = db.leads.map(x => x.id).sort();
  check("T4 пустое облако: все 5 записей сохранены", db.leads.length === 5, ids4.join(","));
  check("T4 пустое облако: сохранена legacy (без метки владельца)", ids4.includes("legacy"));
  check("T4 пустое облако: сохранена other-account (чужая)", ids4.includes("other-account"));
  check("T4 пустое облако: сохранена synced-clean", ids4.includes("synced-clean"));
  check("T4 пустое облако: сохранена local-new (ещё не пушилась)", ids4.includes("local-new"));

  // T5: облако вернуло ОДНУ запись (complete=true). 'keep' обновляется из
  //     облака (remote новее), а 'gone' (отсутствует в ответе) сохраняется —
  //     отсутствие в ответе не является доказательством удаления.
  db.leads = [
    { id: "keep", name: "k", createdAt: "2026-01-01T00:00:00Z", updatedAt: "2026-01-01T00:00:00Z", _cloudSyncedAt: "2026-01-02T00:00:00Z", _cloudSyncedBy: "user-A" },
    { id: "gone", name: "g", createdAt: "2026-01-01T00:00:00Z", updatedAt: "2026-01-01T00:00:00Z", _cloudSyncedAt: "2026-01-02T00:00:00Z", _cloudSyncedBy: "user-A" }
  ];
  M.mergeCloudRows(db, "leads", { rows: [row("keep", "id-keep", "2026-01-03T00:00:00Z")], complete: true });
  const ids5 = db.leads.map(x => x.id).sort();
  check("T5 'keep' обновлён из облака (remote новее)", db.leads.some(x => x.id === "keep" && x.name === "n-keep"));
  check("T5 'gone' сохранена (отсутствие в ответе ≠ удаление)", ids5.includes("gone") && db.leads.length === 2, ids5.join(","));

  // T6: complete=false (неполная страница) — ничего не удаляется.
  db.leads = [
    { id: "x1", name: "x", createdAt: "2026-01-01T00:00:00Z", updatedAt: "2026-01-01T00:00:00Z", _cloudSyncedAt: "2026-01-02T00:00:00Z", _cloudSyncedBy: "user-A" }
  ];
  M.mergeCloudRows(db, "leads", { rows: [], complete: false });
  check("T6 неполный результат: устаревшая запись НЕ удалена", db.leads.length === 1);

  // T7: rows=null (ошибка) — изменений нет.
  const before = db.leads.length;
  const changed = M.mergeCloudRows(db, "leads", { rows: null, complete: false });
  check("T7 ошибка: изменений нет", changed === false && db.leads.length === before);

  // T8: обновление существующей записи из облака (remote новее local).
  db.leads = [{ id: "u1", name: "old", createdAt: "2026-01-01T00:00:00Z", updatedAt: "2026-01-01T00:00:00Z" }];
  M.mergeCloudRows(db, "leads", { rows: [row("u1", "id-u1", "2026-01-09T00:00:00Z")], complete: true });
  check("T8 обновление: remote новее — запись заменена", db.leads[0].name === "n-u1");

  console.log("== Зад.2.1.2: контроль сессии на каждой странице ==");

  // T10: аккаунт сменился ПОСЛЕ 1-й страницы — pull abort'ится (rows=null):
  //      2-я страница не запрашивается уже под новой сессией, строки чужой
  //      сессии не попадают в кеш.
  const SESSION_KEY = "palan_marketplace_session_v3";
  store[SESSION_KEY] = JSON.stringify({ type: "user", id: "uA", authUserId: "user-A" });
  const multi = [];
  for (let i = 0; i < 1500; i++) multi.push(row("M" + i, "id-m" + i));
  let pageCalls = 0;
  let switched = false;
  tableResponses["palanart_deals"] = (cursor) => {
    pageCalls++;
    // Смена аккаунта ОДИН РАЗ — во время запроса 2-й страницы.
    if (cursor && !switched) {
      switched = true;
      store[SESSION_KEY] = JSON.stringify({ type: "user", id: "uB", authUserId: "user-B" });
    }
    return { ok: true, status: 200, json: async () => pageOf(multi, cursor) };
  };
  let pull10 = await M.pullCollectionFromCloud("deals");
  check("T10 смена сессии на 2-й странице: rows=null (abort)", pull10.rows === null && pull10.complete === false);
  check("T10 смена сессии: ответ 2-й страницы отброшен (не сливается)", pageCalls === 2, "calls=" + pageCalls);
  // Контроль: при неизменной сессии та же таблица читается целиком.
  store[SESSION_KEY] = JSON.stringify({ type: "user", id: "uA", authUserId: "user-A" });
  pageCalls = 0;
  pull10 = await M.pullCollectionFromCloud("deals");
  check("T10 контроль: неизменная сессия — 1500 строк, complete=true",
    pull10.rows.length === 1500 && pull10.complete === true, "rows=" + (pull10.rows ? pull10.rows.length : pull10.rows));

  console.log("== Зад.2: смена аккаунта во время запроса ==");

  // T9: ответ, полученный для сессии user-A, не должен попасть в merge,
  //     если во время запроса аккаунт сменился на user-B. Проверка идёт по
  //     ЖИВОЙ сессии (localStorage), а не по CLOUD_STATE.currentUserId.
  store[SESSION_KEY] = JSON.stringify({ type: "user", id: "uA", authUserId: "user-A" });
  db.deals = [
    { id: "d1", name: "d1", createdAt: "2026-01-01T00:00:00Z", updatedAt: "2026-01-01T00:00:00Z" }
  ];
  tableResponses["palanart_deals"] = (cursor) => ({
    ok: true, status: 200, json: async () => [{ id: "id-dX", data: { id: "dX" }, updated_at: "2026-01-09T00:00:00Z", created_at: "2026-01-01T00:00:00Z" }]
  });
  let pull9 = await M.pullCollectionFromCloud("deals");
  check("T9 pull несёт pullUid сессии на момент запроса", pull9.pullUid === "user-A", "pullUid=" + pull9.pullUid);
  // Смена аккаунта ВО ВРЕМЯ запроса: после начала pull, до merge.
  store[SESSION_KEY] = JSON.stringify({ type: "user", id: "uB", authUserId: "user-B" });
  const dealsBefore = JSON.stringify(db.deals);
  const changed9 = M.mergeCloudRows(db, "deals", pull9);
  check("T9 смена аккаунта: ответ отклонён целиком (changed=false)", changed9 === false);
  check("T9 смена аккаунта: локальные данные не изменены", JSON.stringify(db.deals) === dealsBefore);
  // Контроль: тот же самый ответ при совпадающей сессии сливается.
  store[SESSION_KEY] = JSON.stringify({ type: "user", id: "uA", authUserId: "user-A" });
  M.mergeCloudRows(db, "deals", pull9);
  check("T9 контроль: при совпадении сессии ответ сливается", db.deals.some(x => x.id === "dX"));

  // A refresh can change the SDK token while the app uid stays the same.
  store["sb-mock-auth-token"] = JSON.stringify({access_token:"test-token-A",user:{id:"user-A"}});
  tableResponses["palanart_leads"] = (cursor) => {
    if (cursor) store["sb-mock-auth-token"] = JSON.stringify({access_token:"test-token-refreshed",user:{id:"user-A"}});
    return {ok:true,status:200,json:async()=>pageOf(big,cursor)};
  };
  const tokenPull = await M.pullCollectionFromCloud("leads");
  check("T11 same-account SDK token change aborts full pull", tokenPull.rows === null && tokenPull.complete === false);

  tableResponses["palanart_leads"] = () => ({ok:true,status:200,json:async()=>[row("d1","id-d1")]});
  const oldPull = await M.pullCollectionFromCloud("leads");
  M.clearExternalSession();
  const relogin = M.ensureExternalUserAccount({authUserId:"user-A",email:"account-a@example.test",name:"A"});
  check("T12 same-account relogin fixture", relogin.ok);
  check("T12 pre-logout response cannot merge after same uid relogin", M.mergeCloudRows(db,"leads",oldPull) === false);

  tableResponses["palanart_leads"] = () => ({ok:true,status:200,json:async()=>[row("dup","id-dup"),row("dup","id-dup")]});
  const duplicate = await M.pullCollectionFromCloud("leads");
  check("T13 duplicate cursor response discarded", duplicate.rows === null && duplicate.complete === false);

  console.log("\nИТОГО Зад.2: " + passed + " passed, " + failed + " failed");
  process.exit(failed ? 1 : 0);
})().catch(function (e) { console.error("ОШИБКА ТЕСТА:", e); process.exit(2); });
