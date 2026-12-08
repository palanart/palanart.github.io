"use strict";
const assert = require("node:assert/strict");
const fs = require("node:fs");
const vm = require("node:vm");
const path = require("node:path");
const source = fs.readFileSync(path.join(__dirname, "../marketplace-core.js"), "utf8");
const A = "aaaaaaaa-0000-0000-0000-000000000001";
const B = "bbbbbbbb-0000-0000-0000-000000000002";
const DB = "palan_marketplace_db_v7";
const SESSION = "palan_marketplace_session_v3";
const SDK = "sb-example-auth-token";
const IDMAP = "palanart_cloud_id_map_v1";

function fixture() {
  const storage = new Map(), writes = [];
  let uid = A, admin = false, onWrite = null;
  const ctx = {
    console, URL, Date, setTimeout, clearTimeout,
    location: { hostname: "localhost", protocol: "http:" },
    document: { readyState: "loading", addEventListener() {} },
    localStorage: {
      getItem: key => storage.get(key) ?? null,
      setItem: (key, val) => storage.set(key, String(val)),
      removeItem: key => storage.delete(key)
    },
    PalanartAuthConfig: { supabaseUrl: "https://example.supabase.co", supabaseAnonKey: "test-key" },
    PalanartAuthBridge: { isAuthenticated: id => id === uid },
    fetch: async (url, init) => {
      if (url.includes("/rpc/is_admin")) return {ok:true,status:200,json:async()=>admin};
      if (init.method === "POST") {
        const payload = JSON.parse(init.body);
        writes.push({url,headers:init.headers,payload});
        const body = onWrite ? await onWrite(payload) : payload.map(r=>({id:r.id||"cloud-"+r.local_id,local_id:r.local_id}));
        return {ok:true,status:200,json:async()=>body};
      }
      return {ok:true,status:200,json:async()=>[]};
    }
  };
  ctx.window=ctx;
  vm.createContext(ctx);
  vm.runInContext(source,ctx);
  const M=ctx.MarketplaceStore;
  M.cloudState.enabled=true;
  const db=M.getDb();
  db.users=[{id:"ua",authUserId:A,name:"A"},{id:"ub",authUserId:B,name:"B"}];
  db.artists=[{id:"aa",authUserId:A},{id:"ab",authUserId:B}];
  db.profiles=[{id:"pa",artistId:"aa",name:"A"},{id:"pb",artistId:"ab",name:"B"}];
  storage.set(DB,JSON.stringify(db));
  storage.set(IDMAP,JSON.stringify({profiles:{pa:A,pb:B},leads:{la:"cloud-la",lb:"cloud-lb"}}));
  function session(local, sdk=local) {
    uid=local;
    storage.set(SESSION,JSON.stringify({type:"user",id:"ua",authUserId:local}));
    if(sdk)storage.set(SDK,JSON.stringify({access_token:"token-"+sdk,user:{id:sdk}}));else storage.delete(SDK);
  }
  session(A);
  function put(key,rows){const d=M.getDb();d[key]=rows;storage.set(DB,JSON.stringify(d));}
  function ids(){return writes.flatMap(w=>w.payload.map(r=>r.local_id));}
  return {M,storage,writes,put,ids,session,setAdmin:v=>admin=v,setOnWrite:v=>onWrite=v};
}
(async()=>{
  let t=fixture();
  t.put("leads",[{id:"own",userId:"ua",profileId:"pb"},{id:"foreign",userId:"ub",profileId:"pa"},{id:"unknown",userId:"missing"},{id:"legacy-other",userId:"ua",_cloudSyncedBy:B},{id:"unresolved-profile",userId:"ua",profileId:"missing"}]);
  await t.M.syncCollectionToCloud("leads");
  assert.deepEqual(t.ids(),["own"]);
  assert.equal(t.writes[0].headers.Authorization,"Bearer token-"+A);
  console.log("PASS leads: own only; foreign, unresolved and other-account cache rejected");
  t=fixture();await t.M.syncCollectionToCloud("profiles");assert.deepEqual(t.ids(),["pa"]);
  console.log("PASS profiles: own artist only");
  t=fixture();t.put("quotes",[{id:"qa",profileId:"pa",leadId:"lb"},{id:"qb",profileId:"pb",leadId:"la"},{id:"qbad",profileId:"pa",leadId:"missing"}]);await t.M.syncCollectionToCloud("quotes");assert.deepEqual(t.ids(),["qa"]);
  console.log("PASS quote insert gate: artist owner and resolved lead");
  t=fixture();t.put("deals",[{id:"da",profileId:"pa",leadId:"lb",clientUserId:"ub"},{id:"db",profileId:"pb",leadId:"la",clientUserId:"ua"},{id:"dx",profileId:"pa",leadId:"lb"}]);await t.M.syncCollectionToCloud("deals");assert.deepEqual(t.ids(),["da"]);assert.equal(t.writes[0].payload[0].customer_user_id,B);
  console.log("PASS deal insert gate and clientUserId mapping");
  t=fixture();t.put("notifications",[{id:"na",targetType:"artist",targetId:"aa"},{id:"nb",targetType:"artist",targetId:"ab"},{id:"nc",targetType:"user",targetId:"ua"}]);await t.M.syncCollectionToCloud("notifications");assert.deepEqual(t.ids(),["na","nc"]);
  console.log("PASS notification recipient gate");
  t=fixture();t.put("boardPosts",[{id:"ba",authorId:"aa"},{id:"bb",authorId:"ub"}]);await t.M.syncCollectionToCloud("boardPosts");assert.deepEqual(t.ids(),["ba"]);
  console.log("PASS board author mapping");
  t=fixture();t.put("ads",[{id:"ad1",title:"test"}]);await t.M.syncCollectionToCloud("ads");assert.deepEqual(t.ids(),[]);t.setAdmin(true);await t.M.syncCollectionToCloud("ads");assert.deepEqual(t.ids(),["ad1"]);
  console.log("PASS ads require server administrator check");
  t=fixture();t.session(A,B);await t.M.syncCollectionToCloud("profiles");assert.deepEqual(t.ids(),[]);t.session(A,null);await t.M.syncCollectionToCloud("profiles");assert.deepEqual(t.ids(),[]);
  console.log("PASS mismatched and missing SDK session blocked");
  t=fixture();t.put("leads",[{id:"own",userId:"ua"}]);t.setOnWrite(async rows=>{t.session(B);return [{id:"remote",local_id:"own"}];});await t.M.syncCollectionToCloud("leads");assert.equal(t.M.getDb().leads[0]._cloudSyncedBy,undefined);
  console.log("PASS response after account switch cannot stamp cache");
  t=fixture();t.put("leads",[{id:"l1",userId:"ua"},{id:"l2",userId:"ua"}]);t.setOnWrite(async rows=>[{id:"remote",local_id:"l1"}]);await t.M.syncCollectionToCloud("leads");assert.equal(t.M.getDb().leads[0]._cloudSyncedBy,A);assert.equal(t.M.getDb().leads[1]._cloudSyncedBy,undefined);
  console.log("PASS only returned rows stamped");
  t=fixture();t.put("leads",[{id:"l1",userId:"ua",description:"old"}]);t.setOnWrite(async rows=>{t.put("leads",[{id:"l1",userId:"ua",description:"new"}]);return [{id:"remote",local_id:"l1"}];});await t.M.syncCollectionToCloud("leads");assert.equal(t.M.getDb().leads[0].description,"new");assert.equal(t.M.getDb().leads[0]._cloudSyncedBy,undefined);
  console.log("PASS concurrent local edit preserved");
  console.log("CLOUD OWNER: 11 scenarios PASSED");
})().catch(err=>{console.error(err);process.exitCode=1;});
