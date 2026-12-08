"use strict";
const assert = require("node:assert/strict");
const fs = require("node:fs");
const vm = require("node:vm");
const path = require("node:path");

async function checkSession(value, expected) {
  const calls = [];
  const storage = new Map();
  if (value !== null) storage.set("sb-example-auth-token", value);
  const context = {
    console, URL, Date, setTimeout, clearTimeout,
    location: { hostname: "localhost", protocol: "http:" },
    document: { readyState: "loading", addEventListener() {} },
    localStorage: {
      getItem: key => storage.get(key) ?? null,
      setItem: (key, val) => storage.set(key, String(val)),
      removeItem: key => storage.delete(key)
    },
    PalanartAuthConfig: { supabaseUrl: "https://example.supabase.co", supabaseAnonKey: "test-publishable" },
    PalanartAuthBridge: { isAuthenticated: () => true },
    fetch: async (url, init) => { calls.push({url, init}); return {ok: true, status: 200, json: async () => []}; }
  };
  context.window = context;
  vm.createContext(context);
  vm.runInContext(fs.readFileSync(path.join(__dirname,"../marketplace-core.js"),"utf8"),context);
  const registered=context.MarketplaceStore.ensureExternalArtistAccount({authUserId:"99999999-0000-0000-0000-000000000001",email:"artist@palanart.test",name:"Test Artist"});
  assert.ok(registered.ok);
  assert.ok(context.MarketplaceStore.createOrUpdateArtistProfile(registered.artist.id,{name:"Test Artist",city:"Москва",categories:["host"],phone:"+70000000000",email:"artist@palanart.test"}).ok);
  await context.MarketplaceStore.initCloudSync();
  assert.ok(calls.length > 0);
  assert.equal(calls[0].init.headers.Authorization, expected);
  const write=calls.find(call=>call.init.method==="POST");
  if (!expected) { assert.equal(write,undefined,"no write without SDK session"); return; }
  assert.ok(write,"profile save sent to Data API");
  assert.ok(write.url.includes("palanart_profiles?on_conflict=id&"));
  assert.equal(write.init.headers.Authorization,expected);
  assert.equal(write.init.headers.Prefer,"resolution=merge-duplicates,return=representation");
}
(async () => {
  await checkSession(JSON.stringify({access_token:"sdk-v2-test-token",user:{id:"99999999-0000-0000-0000-000000000001"}}),"Bearer sdk-v2-test-token");
  await checkSession(JSON.stringify({session:{access_token:"legacy-test-token",user:{id:"99999999-0000-0000-0000-000000000001"}}}),"Bearer legacy-test-token");
  await checkSession("invalid-json",undefined);
  await checkSession(null,undefined);
  console.log("CLOUD AUTH: 4 session scenarios PASSED; profile writes merge Auth row by id with JWT and representation");
})().catch(error => { console.error(error); process.exitCode=1; });
