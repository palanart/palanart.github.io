"use strict";
const assert=require('node:assert/strict');
const fs=require('node:fs');const vm=require('node:vm');
const source=fs.readFileSync(require('node:path').join(__dirname,'../auth-bridge.js'),'utf8');
let passed=0;
function fixture({serverRole='client',enrolledRole='artist',rpcError=false,ready=true}={}) {
  const calls=[],synced=[];let cleared=0;let event;
  const user={id:'verified-user',email:'qa@palanart.test',user_metadata:{role:'admin',palanart_role:'artist'}};
  const client={rpc:async(name,args)=>{calls.push({name,args});return {data:name==='palanart_account_role'?serverRole:enrolledRole,error:rpcError?new Error('Endpoint unavailable'):null};},
    auth:{getSession:async()=>({data:{session:{access_token:'test'}}}),getUser:async()=>({data:{user}}),
      onAuthStateChange:fn=>{event=fn;return {};},signOut:async()=>({error:null})}};
  const context={console,URL,URLSearchParams,setTimeout,clearTimeout,AbortController,
    location:{href:'https://palanart.test/artist.html',hash:''},
    PalanartAuthConfig:{supabaseUrl:'https://example.supabase.co',supabaseAnonKey:'test',accountRolesReady:ready},
    supabase:{createClient:()=>client},
    MarketplaceStore:{authProtocolVersion:2,clearExternalSession:()=>cleared++,logout:()=>{},
      ensureExternalArtistAccount:()=>{synced.push('artist');return {ok:true};},
      ensureExternalUserAccount:()=>{synced.push('client');return {ok:true};}},
    sessionStorage:{removeItem(){}},document:{}};
  context.window=context;vm.createContext(context);vm.runInContext(source,context);
  return {bridge:context.PalanartAuthBridge,client,calls,synced,get cleared(){return cleared;},event:()=>event};
}
async function check(name,run){await run();console.log('AUTH ROLE PASS',++passed,name);}
(async()=>{
  await check('correct server role opens requested cabinet',async()=>{const f=fixture({serverRole:'artist'});await f.bridge.init({role:'artist'});assert.deepEqual(f.synced,['artist']);});
  await check('page and forged user metadata cannot grant performer cabinet',async()=>{const f=fixture();await assert.rejects(()=>f.bridge.init({role:'artist'}),e=>/кабинет клиента/.test(e.safeMessage));assert.equal(f.synced.length,0);assert.equal(f.bridge.isAuthenticated('verified-user'),false);assert.equal(f.calls.length,1);});
  await check('new account enrollment uses server reply, once',async()=>{const f=fixture({serverRole:null});await f.bridge.init({role:'artist'});assert.equal(f.calls.length,2);assert.equal(f.calls[1].name,'palanart_enroll_account');assert.equal(f.calls[1].args.requested_role,'artist');assert.deepEqual(f.synced,['artist']);});
  await check('enrollment reply cannot silently choose another role',async()=>{const f=fixture({serverRole:null,enrolledRole:'client'});await assert.rejects(()=>f.bridge.init({role:'artist'}));assert.equal(f.synced.length,0);});
  await check('missing endpoint or unknown role fails closed',async()=>{for(const opts of [{rpcError:true},{serverRole:'unexpected'}]){const f=fixture(opts);await assert.rejects(()=>f.bridge.init({role:'artist'}));assert.equal(f.synced.length,0);}});
  await check('server administrator can open either cabinet',async()=>{const f=fixture({serverRole:'admin'});await f.bridge.init({role:'client'});assert.deepEqual(f.synced,['client']);});
  await check('disabled rollout retains current production behavior',async()=>{const f=fixture({ready:false});await f.bridge.init({role:'artist'});assert.equal(f.calls.length,0);assert.deepEqual(f.synced,['artist']);});
  await check('logout during role lookup cannot restore a stale session',async()=>{const f=fixture({serverRole:'artist'});let release,started;const waiting=new Promise(r=>started=r);f.client.rpc=()=>{started();return new Promise(r=>release=r);};const work=f.bridge.init({role:'artist'});await waiting;await f.bridge.logout();release({data:'artist',error:null});await work;assert.equal(f.synced.length,0);assert.equal(f.bridge.isAuthenticated('verified-user'),false);});
  console.log(`ACCOUNT ROLE AUTH: ${passed} PASSED`);
})().catch(e=>{console.error(e);process.exitCode=1;});
