"use strict";
const assert = require("node:assert/strict");
const fs = require("node:fs");
const vm = require("node:vm");
const path = require("node:path");
// Expose the private local save function only inside this isolated test VM.
const source = fs.readFileSync(path.join(__dirname, "../marketplace-core.js"), "utf8")
  .replace("window.MarketplaceStore = {", "window.MarketplaceStore = { testSaveDb: saveDb,");
const A = "aaaaaaaa-0000-0000-0000-000000000001";
const B = "bbbbbbbb-0000-0000-0000-000000000002";
const DB = "palan_marketplace_db_v7";
const SESSION = "palan_marketplace_session_v3";
const SDK = "sb-example-auth-token";
const IDMAP = "palanart_cloud_id_map_v1";
const VERSION = "2026-01-09T00:00:00Z";
const tables = {profiles:"palanart_profiles",leads:"palanart_leads",quotes:"palanart_quotes",
  deals:"palanart_deals",reviews:"palanart_reviews",ads:"palanart_ads",complaints:"palanart_complaints",
  boardPosts:"palanart_board_posts",notifications:"palanart_notifications"};

function fixture() {
  const storage=new Map(), writes=[], reads=[], remote=new Map();
  let uid=A, admin=false, onWrite=null;
  function response(body,status=200){return {ok:status>=200&&status<300,status,json:async()=>body};}
  const ctx={
    console, URL, Date, setTimeout:()=>0, clearTimeout:()=>{},
    location:{hostname:"localhost",protocol:"http:"},
    document:{readyState:"loading",addEventListener(){}},
    localStorage:{getItem:k=>storage.get(k)??null,setItem:(k,v)=>storage.set(k,String(v)),removeItem:k=>storage.delete(k)},
    PalanartAuthConfig:{supabaseUrl:"https://example.supabase.co",supabaseAnonKey:"test-key"},
    PalanartAuthBridge:{isAuthenticated:id=>id===uid},
    fetch:async(url,init)=>{
      const u=new URL(url), table=u.pathname.split("/").pop();
      if(u.pathname.endsWith("/rpc/is_admin"))return response(admin);
      const eq=u.searchParams.get("id"), id=eq&&eq.startsWith("eq.")?eq.slice(3):null;
      const key=id?table+":"+id:null;
      const version=u.searchParams.get("updated_at");
      if(init.method==="GET"){
        reads.push({url,headers:init.headers});
        return response(key&&remote.has(key)?[remote.get(key)]:[]);
      }
      const payload=JSON.parse(init.body);
      const noVersion=["palanart_reviews","palanart_notifications"].includes(table);
      if(table==="palanart_deals"){assert.ok(!("local_id" in payload));assert.ok(!(u.searchParams.get("select")||"").split(",").includes("local_id"));}
      if(noVersion){assert.ok(!("updated_at" in payload));assert.ok(!(u.searchParams.get("select")||"").split(",").includes("updated_at"));}
      const write={url,method:init.method,headers:init.headers,payload};
      writes.push(write);
      const override=onWrite?await onWrite(write):undefined;
      if(override!==undefined)return response(override.body,override.status);
      let row;
      if(init.method==="POST"){
        const newId="cloud-"+(payload.local_id || payload.data.id);
        if(remote.has(table+":"+newId))return response({code:"23505"},409);
        row={...payload,id:newId};
        if(!noVersion)row.updated_at=payload.updated_at||VERSION;
        remote.set(table+":"+newId,row);
      }else if(init.method==="PATCH"){
        const old=remote.get(key);
        if(!old||(version&&version!=="eq."+old.updated_at)||
          (u.searchParams.get("local_id")==="is.null"&&old.local_id!==null))return response([]);
        if(noVersion){
          for(const [k,v] of u.searchParams){
            if(k==="id"||k==="select")continue;
            const oldValue=old[k];
            const serialized=typeof oldValue==="object"?JSON.stringify(oldValue):String(oldValue);
            if(v==="is.null"?oldValue!==null:v!=="eq."+serialized)return response([]);
          }
        }
        row={...old,...payload};
        if(!noVersion)row.updated_at=payload.updated_at||new Date().toISOString();
        remote.set(key,row);
      }else throw Error("Unexpected method "+init.method);
      if(table==="palanart_profiles") {
        return response([{id:row.id,local_id:row.local_id,updated_at:row.updated_at,status:row.status==="published"?"pending":row.status,is_vip:false,featured:false}]);
      }
      if(noVersion)return response([row]);
      if(table==="palanart_deals")return response([{id:row.id,data:row.data,updated_at:row.updated_at}]);
      return response([{id:row.id,local_id:row.local_id,updated_at:row.updated_at}]);
    }
  };
  ctx.window=ctx;vm.createContext(ctx);vm.runInContext(source,ctx);
  const M=ctx.MarketplaceStore;
  M.cloudState.enabled=true;
  const db=M.getDb();
  db.users=[{id:"ua",authUserId:A,name:"A"},{id:"ub",authUserId:B,name:"B"}];
  db.artists=[{id:"aa",authUserId:A,name:"A"},{id:"ab",authUserId:B,name:"B"}];
  db.profiles=[{id:"pa",artistId:"aa",name:"A"},{id:"pb",artistId:"ab",name:"B"}];
  storage.set(DB,JSON.stringify(db));
  storage.set(IDMAP,JSON.stringify({profiles:{pa:A,pb:B},leads:{la:"cloud-la",lb:"cloud-lb"}}));
  remote.set(tables.profiles+":"+A,{id:A,user_id:A,local_id:null,updated_at:VERSION,data:{}});
  function session(local,sdk=local){
    uid=local;storage.set(SESSION,JSON.stringify({type:"user",id:"ua",authUserId:local}));
    if(sdk)storage.set(SDK,JSON.stringify({access_token:"token-"+sdk,user:{id:sdk}}));else storage.delete(SDK);
  }
  session(A);
  function put(key,rows,raw=false){const d=M.getDb();d[key]=rows;if(raw)storage.set(DB,JSON.stringify(d));else M.testSaveDb(d);}
  function edit(key,id,patch){const d=M.getDb();Object.assign(d[key].find(x=>x.id===id),patch);M.testSaveDb(d);}
  function setRemote(collection,row){remote.set(tables[collection]+":"+row.id,row);}
  function load(collection,row){setRemote(collection,row);const d=M.getDb();M.mergeCloudRows(d,collection,{rows:[row],complete:true,pullUid:uid});M.testSaveDb(d,true);}
  function removeRemote(collection,id){remote.delete(tables[collection]+":"+id);}
  function ids(){return writes.map(w=>w.payload.local_id || (w.payload.data && w.payload.data.id));}
  function item(collection,id){return M.getDb()[collection].find(x=>x.id===id);}
  return {M,storage,writes,reads,put,edit,setRemote,load,removeRemote,ids,item,session,setAdmin:v=>admin=v,setOnWrite:v=>onWrite=v};
}
function lead(id="l1",owner=A,version=VERSION) {
  return {id:"cloud-"+id,local_id:id,customer_user_id:owner,profile_id:B,updated_at:version,
    created_at:VERSION,description:"old",status:"new",data:{id,userId:owner===A?"ua":"ub",profileId:"pb",description:"old",serverOnly:"preserve"}};
}
(async()=>{
  let t=fixture();
  t.put("leads",[{id:"legacy",userId:"ua",_cloudSyncedAt:VERSION}],true);
  await t.M.syncCollectionToCloud("leads");assert.equal(t.writes.length,0);
  t.put("leads",[{id:"legacy",userId:"ua",description:"edited",_cloudSyncedAt:VERSION},
    {id:"own",userId:"ua",profileId:"pb"},{id:"foreign",userId:"ub",profileId:"pa"},
    {id:"unknown",userId:"missing"},{id:"other-cache",userId:"ua",_cloudSyncedBy:B},
    {id:"unresolved-profile",userId:"ua",profileId:"missing"}]);
  await t.M.syncCollectionToCloud("leads");
  assert.deepEqual(t.ids(),["own"]);assert.equal(t.writes[0].method,"POST");
  assert.ok(!t.writes[0].url.includes("on_conflict"));assert.equal(t.writes[0].headers.Authorization,"Bearer token-"+A);
  assert.ok(!Object.keys(t.writes[0].payload.data).some(k=>k.startsWith("_cloud")));
  await t.M.syncCollectionToCloud("leads");assert.equal(t.writes.length,1);
  console.log("PASS 1: explicit own INSERT only; no legacy, foreign, unresolved or repeated writes");

  t=fixture();await t.M.syncCollectionToCloud("profiles");assert.equal(t.writes.length,0);
  t.put("profiles",[{id:"pb",artistId:"ab",name:"B"}],true);
  const registered=t.M.createOrUpdateArtistProfile("aa",{name:"New artist",city:"Moscow",categories:["host"]});
  assert.ok(registered.ok);await t.M.syncCollectionToCloud("profiles");
  assert.equal(t.writes.length,1);assert.equal(t.writes[0].method,"PATCH");
  assert.ok(t.writes[0].url.includes("local_id=is.null"));
  assert.equal(t.writes[0].payload.local_id,registered.profile.id);
  console.log("PASS 2: first real artist form attaches to Auth row; legacy profile not replayed");

  t=fixture();t.put("quotes",[{id:"qa",profileId:"pa",leadId:"lb"},{id:"qb",profileId:"pb",leadId:"la"},{id:"qbad",profileId:"pa",leadId:"missing"}]);
  await t.M.syncCollectionToCloud("quotes");assert.deepEqual(t.ids(),["qa"]);
  console.log("PASS 3: quote INSERT only by profile owner with resolved lead");

  t=fixture();t.put("deals",[{id:"da",profileId:"pa",leadId:"lb",clientUserId:"ub"},{id:"db",profileId:"pb",leadId:"la",clientUserId:"ua"},{id:"dx",profileId:"pa",leadId:"lb"}]);
  await t.M.syncCollectionToCloud("deals");assert.deepEqual(t.ids(),["da"]);assert.equal(t.writes[0].payload.customer_user_id,B);
  console.log("PASS 4: deal INSERT ownership and client mapping");

  t=fixture();t.put("notifications",[{id:"na",targetType:"artist",targetId:"aa"},{id:"nb",targetType:"artist",targetId:"ab"},{id:"nc",targetType:"user",targetId:"ua"}]);
  await t.M.syncCollectionToCloud("notifications");assert.deepEqual(t.ids(),["na","nc"]);
  console.log("PASS 5: notifications only for verified recipient");

  t=fixture();t.put("boardPosts",[{id:"ba",authorId:"aa"},{id:"bb",authorId:"ub"}]);t.put("ads",[{id:"ad",title:"test"}]);t.put("complaints",[{id:"cmp",subject:"test"}]);
  for(const key of ["boardPosts","ads","complaints"])await t.M.syncCollectionToCloud(key);
  assert.equal(t.writes.length,0);
  console.log("PASS 6: no automatic replay of direct-API creations");

  t=fixture();t.session(A,B);t.put("leads",[{id:"mismatch",userId:"ua"}]);await t.M.syncCollectionToCloud("leads");t.session(A,null);t.put("leads",[{id:"missing",userId:"ua"}]);await t.M.syncCollectionToCloud("leads");
  t.session(A);await t.M.syncCollectionToCloud("leads");assert.equal(t.writes.length,0);
  console.log("PASS 7: mismatched/missing SDK session never queues a write");

  t=fixture();t.put("leads",[{id:"own",userId:"ua"}]);t.setOnWrite(async w=>{t.session(B);return {status:200,body:[{id:"remote",local_id:"own",updated_at:VERSION}]};});
  await t.M.syncCollectionToCloud("leads");assert.equal(t.item("leads","own")._cloudSyncedBy,undefined);
  t.session(A);await t.M.syncCollectionToCloud("leads");assert.equal(t.writes.length,1);
  console.log("PASS 8: account switch discards acknowledgement; no second INSERT");

  t=fixture();t.put("leads",[{id:"lost",userId:"ua"}]);t.setOnWrite(async w=>({status:200,body:[]}));
  await t.M.syncCollectionToCloud("leads");await t.M.syncCollectionToCloud("leads");
  assert.equal(t.writes.length,1);assert.equal(t.item("leads","lost")._cloudPending.attempted,true);
  console.log("PASS 9: unconfirmed INSERT kept locally and not replayed");

  t=fixture();t.load("leads",lead());t.edit("leads","l1",{description:"new"});
  await t.M.syncCollectionToCloud("leads");assert.equal(t.writes.length,1);assert.equal(t.writes[0].method,"PATCH");
  assert.ok(t.writes[0].url.includes("updated_at=eq."));assert.equal(t.writes[0].payload.description,"new");
  assert.equal(t.writes[0].payload.data.serverOnly,"preserve");
  assert.equal(t.writes[0].payload.customer_user_id,undefined);
  assert.equal(t.item("leads","l1")._cloudPending,undefined);
  console.log("PASS 10: existing row PATCH uses expected version and preserves server-only data");

  t=fixture();t.load("leads",lead());t.edit("leads","l1",{description:"local"});
  t.setRemote("leads",lead("l1",A,"2026-01-10T00:00:00Z"));await t.M.syncCollectionToCloud("leads");
  assert.equal(t.writes.length,0);assert.equal(t.item("leads","l1").description,"local");
  console.log("PASS 11: stale version conflict, no overwrite");

  t=fixture();t.load("leads",lead());t.edit("leads","l1",{description:"local"});t.removeRemote("leads","cloud-l1");
  await t.M.syncCollectionToCloud("leads");assert.equal(t.writes.length,0);assert.ok(t.item("leads","l1")._cloudPending);
  console.log("PASS 12: missing/deleted remote row never recreated");

  t=fixture();t.load("leads",lead());t.edit("leads","l1",{description:"local"});
  t.setOnWrite(async w=>({status:200,body:[]}));await t.M.syncCollectionToCloud("leads");
  assert.deepEqual(t.writes.map(w=>w.method),["PATCH"]);assert.ok(t.item("leads","l1")._cloudPending);
  console.log("PASS 13: zero-row PATCH never falls back to INSERT");

  t=fixture();t.setRemote("leads",lead("la",A));t.load("quotes",{id:"cloud-q",local_id:"q",profile_id:B,lead_id:"cloud-la",status:"sent",updated_at:VERSION,data:{id:"q",profileId:"pb",leadId:"la",status:"sent"}});
  t.edit("quotes","q",{status:"accepted"});await t.M.syncCollectionToCloud("quotes");
  assert.deepEqual(t.writes.map(w=>w.method),["PATCH"]);assert.equal(t.writes[0].payload.status,"accepted");
  console.log("PASS 14: customer may UPDATE quote through server-confirmed lead; cannot INSERT quote");

  t=fixture();t.load("leads",{...lead("foreign",B),profile_id:B});t.edit("leads","foreign",{description:"local"});
  await t.M.syncCollectionToCloud("leads");assert.equal(t.writes.length,0);
  console.log("PASS 15: server row participant check rejects foreign UPDATE");

  t=fixture();t.load("ads",{id:"cloud-ad",local_id:"ad",title:"old",updated_at:VERSION,data:{id:"ad",title:"old"}});
  t.edit("ads","ad",{title:"new"});await t.M.syncCollectionToCloud("ads");assert.equal(t.writes.length,0);
  t.setAdmin(true);await t.M.syncCollectionToCloud("ads");assert.equal(t.writes.length,1);assert.equal(t.writes[0].method,"PATCH");
  console.log("PASS 16: advertising UPDATE requires server administrator check");

  t=fixture();t.put("leads",[{id:"l1",userId:"ua",description:"first"}]);
  t.setOnWrite(async w=>{if(w.method==="POST")t.edit("leads","l1",{description:"second"});});
  await t.M.syncCollectionToCloud("leads");assert.equal(t.item("leads","l1").description,"second");assert.equal(t.item("leads","l1")._cloudPending.mode,"update");
  await t.M.syncCollectionToCloud("leads");assert.deepEqual(t.writes.map(w=>w.method),["POST","PATCH"]);
  assert.equal(t.writes[1].payload.description,"second");
  console.log("PASS 17: concurrent local edit retained and converted to PATCH");

  t=fixture();t.load("leads",lead());t.edit("leads","l1",{description:"pending"});
  const d=t.M.getDb();t.M.mergeCloudRows(d,"leads",{rows:[lead("l1",A,"2026-01-11T00:00:00Z")],complete:true,pullUid:A});t.M.testSaveDb(d,true);
  assert.equal(t.item("leads","l1").description,"pending");assert.ok(t.item("leads","l1")._cloudPending);
  console.log("PASS 18: pending local edit survives a newer pull");

  t=fixture();const created=t.M.createLead({userId:"ua",profileId:"pb",customerName:"Customer",city:"Moscow"});
  await t.M.syncCollectionToCloud("leads");assert.equal(t.writes.length,1);assert.equal(t.writes[0].payload.local_id,created.id);
  console.log("PASS 19: real createLead API queues a new customer record");

  t=fixture();t.put("profiles",[{id:"pb",artistId:"ab",name:"B"}],true);
  const first=t.M.createOrUpdateArtistProfile("aa",{name:"First",city:"Moscow",categories:["host"]});
  await t.M.syncCollectionToCloud("profiles");
  const second=t.M.createOrUpdateArtistProfile("aa",{name:"Second",city:"Moscow",categories:["host"]});
  assert.equal(first.profile.id,second.profile.id);
  await t.M.syncCollectionToCloud("profiles");
  assert.deepEqual(t.writes.map(w=>w.method),["PATCH","PATCH"]);
  assert.equal(t.writes[1].payload.name,"Second");
  console.log("PASS 20: second real profile save updates the acknowledged version");

  t=fixture();t.put("leads",[{id:"rejected",userId:"ua"}]);
  t.setOnWrite(async w=>({status:400,body:{code:"PGRST204",message:"column unavailable"}}));
  await t.M.syncCollectionToCloud("leads");
  assert.ok(t.item("leads","rejected")._cloudPending);
  assert.equal(t.item("leads","rejected")._cloudSyncedAt,undefined);
  assert.ok(t.M.getCloudState().lastError.includes("write-unconfirmed"));
  console.log("PASS 21: API schema rejection is not reported as a successful write");

  t=fixture();
  t.put("deals",[{id:"da",profileId:"pa",leadId:"lb",clientUserId:"ub",status:"quoted",agreedAmount:12000}]);
  await t.M.syncCollectionToCloud("deals");
  assert.equal(t.writes[0].payload.status,"active");assert.equal(t.writes[0].payload.amount,12000);
  assert.equal(t.writes[0].payload.local_id,undefined);
  assert.equal(t.item("deals","da")._cloudPending,undefined);
  t.edit("deals","da",{status:"done"});await t.M.syncCollectionToCloud("deals");
  assert.equal(t.writes[1].method,"PATCH");assert.equal(t.writes[1].payload.status,"completed");
  console.log("PASS 22: actual deal columns, status mapping and data.id ACK/PATCH");

  t=fixture();
  t.put("notifications",[{id:"n1",targetType:"user",targetId:"ua",message:"test",read:false,createdAt:VERSION}]);
  await t.M.syncCollectionToCloud("notifications");
  assert.equal(t.writes[0].payload.updated_at,undefined);
  assert.equal(t.item("notifications","n1")._cloudPending,undefined);
  t.edit("notifications","n1",{read:true});await t.M.syncCollectionToCloud("notifications");
  assert.equal(t.writes[1].method,"PATCH");assert.equal(t.writes[1].payload.read,true);
  assert.ok(t.writes[1].url.includes("read=eq.false"));
  assert.ok(!t.writes[1].url.includes("message=") && !t.writes[1].url.includes("data="));
  assert.deepEqual(t.writes[1].payload,{read:true});
  console.log("PASS 23: notifications without updated_at, conditional PATCH");

  t=fixture();
  t.put("reviews",[{id:"r1",userId:"ua",profileId:"pb",rating:5,text:"test",createdAt:VERSION}]);
  await t.M.syncCollectionToCloud("reviews");
  assert.equal(t.writes[0].payload.updated_at,undefined);
  assert.equal(t.item("reviews","r1")._cloudPending,undefined);
  t.edit("reviews","r1",{text:"changed"});await t.M.syncCollectionToCloud("reviews");
  assert.equal(t.writes[1].method,"PATCH");assert.equal(t.writes[1].payload.text,"changed");
  assert.ok(t.writes[1].url.includes("data=eq."));
  console.log("PASS 24: reviews without updated_at, snapshot version guarded PATCH");

  t=fixture();t.load("deals",{id:"cloud-d",data:{id:"d",status:"booked",profileId:"pa"},profile_id:A,customer_user_id:B,status:"active",amount:123,created_at:VERSION,updated_at:VERSION});
  assert.equal(t.item("deals","d").status,"booked");assert.equal(t.item("deals","d").agreedAmount,123);
  console.log("PASS 25: deal pull resolves data.id without local_id and preserves booking phase");

  t=fixture();
  const created2=t.M.createLead({userId:"ua",profileId:"pb",customerName:"Customer"});
  const saved2=await t.M.cloudUpsertItem("leads",created2);
  assert.ok(saved2.ok);assert.equal(t.writes.length,1);
  assert.ok(!t.writes[0].url.includes("on_conflict"));
  t.setOnWrite(async w=>({status:200,body:[]}));
  const failed=t.M.createLead({userId:"ua",profileId:"pb",customerName:"Other"});
  assert.equal((await t.M.cloudUpsertItem("leads",failed)).ok,false);
  console.log("PASS 26: explicit form writes share queue and require confirmation");

  t=fixture();t.put("profiles",[{id:"pb",artistId:"ab",name:"B"}],true);
  const ownForm=t.M.createOrUpdateArtistProfile("aa",{name:"Moderated",city:"Moscow",categories:["host"]});
  const formAck=await t.M.cloudUpsertItem("profiles",ownForm.profile);
  assert.ok(formAck.ok);assert.equal(formAck.status,"pending");
  assert.equal(t.item("profiles",ownForm.profile.id).status,"pending");
  console.log("PASS 27: form uses actual server moderation status");

  t=fixture();
  t.setRemote("profiles",{id:A,user_id:A,local_id:"own-on-other-device",status:"pending",name:"Remote artist",updated_at:VERSION,created_at:VERSION,data:{id:"own-on-other-device",artistId:"old-device",name:"Remote artist"}});
  await t.M.initCloudSync();
  assert.equal(t.item("profiles","own-on-other-device").artistId,"aa");
  assert.equal(t.item("profiles","own-on-other-device")._cloudVersion.uid,A);
  console.log("PASS 28: own private profile and version recovered from actual table");

  t=fixture();
  const lead1=t.M.createLead({userId:"ua",profileId:"pb",customerName:"Parallel"});
  let entered, release;
  const start=new Promise(resolve=>entered=resolve), gate=new Promise(resolve=>release=resolve);
  t.setOnWrite(async w=>{entered();await gate;});
  const firstSave=t.M.cloudUpsertItem("leads",lead1);
  await start;
  const secondSave=t.M.cloudUpsertItem("leads",lead1);
  const background=t.M.syncCollectionToCloud("leads");
  const initA=t.M.initCloudSync(), initB=t.M.initCloudSync();
  assert.equal(initA,initB,"same-session initialization must be coalesced");
  await Promise.resolve();
  assert.equal(t.writes.length,1,"only the first job may write while it is in flight");
  release();
  const results=await Promise.all([firstSave,secondSave,background,initA,initB]);
  assert.ok(results[0].ok&&results[1].ok);
  assert.equal(t.writes.length,1,"queued jobs must not repeat confirmed insert");
  console.log("PASS 29: simultaneous form, background and init jobs serialize; one INSERT");

  t=fixture();
  const lead2=t.M.createLead({userId:"ua",profileId:"pb",customerName:"First account"});
  let entered2, release2;
  const start2=new Promise(resolve=>entered2=resolve), gate2=new Promise(resolve=>release2=resolve);
  t.setOnWrite(async w=>{entered2();await gate2;});
  const saving=t.M.cloudUpsertItem("leads",lead2);
  await start2;
  t.M.createLead({userId:"ua",profileId:"pb",customerName:"Queued old account"});
  const queued=t.M.syncCollectionToCloud("leads");
  t.session(B);
  release2();await Promise.all([saving,queued]);
  assert.equal(t.writes.length,1,"queued previous-session job must not write under new account");
  assert.equal(t.item("leads",lead2.id)._cloudSyncedBy,undefined);
  console.log("PASS 30: queued previous-account job is cancelled after switch");

  t=fixture();t.session(A,null);
  const privatePull=await t.M.pullCollectionFromCloud("leads");
  assert.equal(privatePull.rows,null);assert.equal(t.reads.length,0);
  const publicPull=await t.M.pullCollectionFromCloud("profiles");
  assert.ok(Array.isArray(publicPull.rows));assert.equal(t.reads[0].headers.Authorization,undefined);
  console.log("PASS 31: unverified session cannot pull private records; public catalog still works");

  console.log("CLOUD OWNER/WRITE: 31 scenarios PASSED");
})().catch(err=>{console.error(err);process.exitCode=1;});
