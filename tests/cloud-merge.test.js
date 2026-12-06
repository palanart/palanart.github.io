/* Зад.2 — юнит-тесты mergeCloudRows / pullCollectionFromCloud (Node).
 * Проверяют: пагинацию, пустой облачный результат, смену аккаунта,
 * сохранение локальных записей при их отсутствии в ответе Supabase
 * (отсутствие в ответе НЕ является доказательством удаления: RLS может
 * скрывать строки, а ответ может быть неполным).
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

// ---- fetch mock: отвечает по таблице из URL ----
let fetchLog = [];
let tableResponses = {}; // tableName -> fn(offset) -> {status, body}
global.fetch = async function (url, init) {
  const m = String(url).match(/\/rest\/v1\/([a-z_]+)/);
  const table = m ? m[1] : "unknown";
  const offset = /offset=(\d+)/.exec(String(url));
  fetchLog.push({ table: table, method: (init && init.method) || "GET", offset: offset ? +offset[1] : 0 });
  const handler = tableResponses[table];
  if (!handler) return { ok: true, status: 200, json: async () => [] };
  return handler(offset ? +offset[1] : 0, init);
};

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
  console.log("== Зад.2: pullCollectionFromCloud — пагинация ==");

  // T1: 1000 + 500 = 1500 строк, complete=true, обе страницы прочитаны.
  const big = [];
  for (let i = 0; i < 1500; i++) big.push(row("L" + i, "id-" + i));
  tableResponses["palanart_leads"] = (offset) => ({
    ok: true, status: 200, json: async () => big.slice(offset, offset + 1000)
  });
  // Ждём завершения фонового syncAllToCloud (от init при загрузке), чтобы он
  // не мешал замеру запросов.
  await new Promise(r => setTimeout(r, 300));
  fetchLog = [];
  let pull = await M.pullCollectionFromCloud("leads");
  const t1gets = fetchLog.filter(f => f.table === "palanart_leads" && f.method === "GET").length;
  check("T1 пагинация: прочитаны обе страницы", t1gets === 2, "GET-запросов=" + t1gets);
  check("T1 пагинация: 1500 строк", pull.rows.length === 1500, "rows=" + pull.rows.length);
  check("T1 пагинация: complete=true", pull.complete === true);

  // T2: ровно 1000 строк — допрашивается 2-я (пустая) страница, после чего
  //     complete=true (таблица целиком прочитана).
  const exactly = [];
  for (let i = 0; i < 1000; i++) exactly.push(row("E" + i, "id-e" + i));
  tableResponses["palanart_quotes"] = (offset) => ({
    ok: true, status: 200, json: async () => exactly.slice(offset, offset + 1000)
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
  tableResponses["palanart_deals"] = (offset) => ({
    ok: true, status: 200, json: async () => tenk.slice(offset, offset + 1000)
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

  console.log("== Зад.2: смена аккаунта во время запроса ==");

  // T9: ответ, полученный для сессии user-A, не должен попасть в merge,
  //     если во время запроса аккаунт сменился на user-B. Проверка идёт по
  //     ЖИВОЙ сессии (localStorage), а не по CLOUD_STATE.currentUserId.
  const SESSION_KEY = "palan_marketplace_session_v3";
  store[SESSION_KEY] = JSON.stringify({ type: "user", id: "uA", authUserId: "user-A" });
  db.deals = [
    { id: "d1", name: "d1", createdAt: "2026-01-01T00:00:00Z", updatedAt: "2026-01-01T00:00:00Z" }
  ];
  tableResponses["palanart_deals"] = (offset) => ({
    ok: true, status: 200, json: async () => [row("dX", "id-dX", "2026-01-09T00:00:00Z")]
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

  console.log("\nИТОГО Зад.2: " + passed + " passed, " + failed + " failed");
  process.exit(failed ? 1 : 0);
})().catch(function (e) { console.error("ОШИБКА ТЕСТА:", e); process.exit(2); });
