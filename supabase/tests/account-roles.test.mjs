import assert from 'node:assert/strict';
import {readFileSync} from 'node:fs';
import {PGlite} from '@electric-sql/pglite';
const read=n=>readFileSync(new URL('../'+n,import.meta.url),'utf8').replace(/^\\.*$/gm,'');
const db=new PGlite(); let passed=0;
process.on('uncaughtException',error=>{console.error('ROLE TEST FAILED:',error.message);process.exit(1);});
const scalar=async sql=>Object.values((await db.query(sql)).rows[0])[0];
const ok=(name,value)=>{assert.ok(value,name);console.log('ROLE PASS',++passed,name);};
const asUser=async(uid,sql)=>{
  await db.exec(`set role authenticated; select set_config('request.jwt.claim.sub','${uid}',false);`);
  try {return (await db.exec(sql)).at(-1);} finally {await db.exec("reset role; select set_config('request.jwt.claim.sub','',false);");}
};
const deny=async(uid,sql)=>assert.rejects(()=>asUser(uid,sql));
const client='99999999-1000-0000-0000-000000000001';
const artist='99999999-1000-0000-0000-000000000002';
const pending='99999999-1000-0000-0000-000000000003';
await db.exec(read('local-bootstrap.sql'));
await db.exec('alter table public.palanart_test_db enable row level security;');
await db.exec(read('live-copy.sql'));
await db.exec(read('migration.sql'));
ok('existing artist retained',await scalar("select role='artist' from palanart_roles_private.account_roles where user_id='aaaa0000-0000-0000-0000-000000000001'"));
ok('existing user without profile sealed as client',await scalar("select role='client' from palanart_roles_private.account_roles where user_id='aaaa0000-0000-0000-0000-000000000002'"));
await deny('aaaa0000-0000-0000-0000-000000000002',"select public.palanart_enroll_account('artist')");
ok('visiting artist page cannot promote existing client',true);
await db.exec(`insert into auth.users(id,email,raw_user_meta_data) values
('${client}','role-client@palanart.test','{"role":"admin","palanart_role":"artist"}'),
('${artist}','role-artist@palanart.test','{}'),('${pending}','role-pending@palanart.test','{}');
update auth.users set email_confirmed_at=null where id='${pending}';`);
ok('editable metadata cannot assign authority',await asUser(client,"select public.palanart_account_role() as role").then(r=>r.rows[0].role===null));
await deny(pending,"select public.palanart_enroll_account('artist')");
await assert.rejects(()=>db.exec("set role anon; select public.palanart_enroll_account('artist');"));await db.exec('reset role;');
ok('unconfirmed and anonymous callers cannot enroll',true);
await deny(client,"select public.palanart_enroll_account('admin')");
await deny(client,"select public.palanart_enroll_account(null)");
ok('admin and invalid enrollment choices rejected',true);
ok('client chooses ordinary role once',await asUser(client,"select public.palanart_enroll_account('client') as role").then(r=>r.rows[0].role==='client'));
await asUser(client,"select public.palanart_enroll_account('client')");
await deny(client,"select public.palanart_enroll_account('artist')");
ok('same-role retry is idempotent and switching rejected',true);
await deny(client,`update palanart_roles_private.account_roles set role='artist' where user_id='${client}'`);
await deny(client,`insert into palanart_roles_private.account_roles(user_id,role) values('${pending}','artist')`);
ok('no direct private read/write permissions',!await scalar("select has_table_privilege('authenticated','palanart_roles_private.account_roles','SELECT')"));
await asUser(client,`insert into public.palanart_profiles(id,role,full_name) values('${client}','admin','Customer');
 update public.palanart_profiles set role='artist' where id='${client}';`);
ok('profile insert and update cannot forge authority',await scalar(`select role='client' from public.palanart_profiles where id='${client}'`));
await asUser(client,`delete from public.palanart_profiles where id='${client}';
 insert into public.palanart_profiles(id,role,full_name) values('${client}','artist','Recreated');`);
await deny(client,"select public.palanart_enroll_account('artist')");
ok('profile deletion and recreation cannot reset enrollment',await scalar(`select role='client' from public.palanart_profiles where id='${client}'`));
await asUser(artist,"select public.palanart_enroll_account('artist')");
await asUser(artist,`insert into public.palanart_profiles(id,role,full_name) values('${artist}','client','Artist');`);
ok('artist enrollment and profile mirror agree',await scalar(`select role='artist' from public.palanart_profiles where id='${artist}'`));
await db.exec(`update public.palanart_profiles set role='client' where id='${artist}';`);
ok('server Auth-style writes preserve the role mirror',await scalar(`select role='artist' from public.palanart_profiles where id='${artist}'`));
await deny(client,`insert into public.palanart_availability(profile_id,day_date) values('${client}','2027-01-01')`);
await deny(client,`insert into public.palanart_portfolio_items(profile_id,url) values('${client}','https://example.test/a.jpg')`);
await asUser(artist,`insert into public.palanart_availability(profile_id,day_date) values('${artist}','2027-01-01');
 insert into public.palanart_portfolio_items(profile_id,url) values('${artist}','https://example.test/a.jpg');`);
ok('performer calendar and portfolio writes require artist role',true);
await deny(artist,`insert into public.palanart_leads(customer_user_id,profile_id) values('${artist}','aaaa0000-0000-0000-0000-000000000001')`);
await asUser(client,`insert into public.palanart_leads(customer_user_id,profile_id) values('${client}','${artist}')`);
const lead=await scalar(`select id from public.palanart_leads where customer_user_id='${client}'`);
await deny(client,`insert into public.palanart_quotes(lead_id,profile_id) values('${lead}','${client}')`);
await asUser(artist,`insert into public.palanart_quotes(lead_id,profile_id) values('${lead}','${artist}')`);
ok('client creates request and performer creates quote; crossed actions denied',true);
await asUser(client,`insert into public.palanart_leads(customer_user_id,profile_id) values('${client}','${client}')`);
await deny(client,`update public.palanart_leads set status='booked',contacts_consent=true where customer_user_id='${client}' and profile_id='${client}'`);
ok('own client profile cannot impersonate the performer in status guard',true);
await deny(client,`insert into public.palanart_deals(profile_id,customer_user_id) values('${client}','${client}')`);
await asUser(artist,`insert into public.palanart_deals(profile_id,customer_user_id) values('${artist}','${client}')`);
ok('deal creation requires performer role, not just profile ownership',true);
await db.exec(`update auth.users set raw_user_meta_data='{"role":"artist"}' where id='${client}';`);
ok('later user metadata changes cannot switch roles',await asUser(client,"select public.palanart_account_role() as role").then(r=>r.rows[0].role==='client'));
ok('private RLS enabled, public RPC invoker, anonymous execution denied',await scalar(`select
 (select relrowsecurity from pg_class where oid='palanart_roles_private.account_roles'::regclass)
 and not (select prosecdef from pg_proc where oid='public.palanart_enroll_account(text)'::regprocedure)
 and not has_function_privilege('anon','public.palanart_enroll_account(text)','EXECUTE')
 and not has_function_privilege('anon','palanart_roles_private.enroll_account(text)','EXECUTE')`));
await db.exec(`delete from auth.users where id='${pending}'`);
await deny(pending,"select public.palanart_enroll_account('client')");
ok('stale subject without an Auth user cannot enroll',true);
const before=(await db.query('select * from palanart_roles_private.account_roles order by user_id')).rows;
await db.exec(read('rollback.sql'));
assert.deepEqual((await db.query('select * from palanart_roles_private.account_roles order by user_id')).rows,before);
ok('rollback preserves role records while closing private schema and RPCs',await scalar(`select
 not has_schema_privilege('authenticated','palanart_roles_private','USAGE')
 and not has_function_privilege('authenticated','public.palanart_enroll_account(text)','EXECUTE')
 and not has_function_privilege('authenticated','palanart_roles_private.enroll_account(text)','EXECUTE')`));
await db.close();console.log(`ACCOUNT ROLE TESTS: ${passed} PASSED`);
