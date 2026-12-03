import assert from 'node:assert/strict';
import { readFileSync } from 'node:fs';
import { PGlite } from '@electric-sql/pglite';

const read = name => readFileSync(new URL('../' + name, import.meta.url), 'utf8');
const fixture = name => read(name).replace(/^\\.*$/gm, '');
const migration = read('migration.sql');
const rollback = read('rollback.sql');
let passed = 0;
const ok = (label, condition) => { assert.ok(condition, label); console.log('PASS', ++passed, label); };
const scalar = async (db, sql) => Object.values((await db.query(sql)).rows[0])[0];
async function fresh() {
  const db = new PGlite();
  await db.exec(fixture('local-bootstrap.sql'));
  await db.exec('alter table public.palanart_test_db enable row level security;');
  await db.exec(fixture('live-copy.sql'));
  await db.exec(`create policy baseline_all on public.palanart_profiles as restrictive for all to public using(true) with check(true);
    create function public.is_profile_owner(p_profile_id uuid) returns boolean language sql as $$select false$$;
    revoke execute on function public.is_profile_owner(uuid) from public;
    grant execute on function public.is_profile_owner(uuid) to authenticated;`);
  return db;
}
const counts = db => db.query("select tablename,policyname,permissive,roles,cmd,qual,with_check from pg_policies where schemaname='public' order by tablename,policyname");
const snapshot = async db => {
  const names = (await db.query("select tablename from pg_tables where schemaname='public' and tablename like 'palanart_%' order by tablename")).rows;
  const result = {};
  for (const {tablename} of names) result[tablename] = await scalar(db, `select coalesce(jsonb_agg(j order by j::text),'[]'::jsonb) from (select to_jsonb(t) j from public.${tablename} t) q`);
  result.auth = await scalar(db, "select jsonb_agg(j order by j::text) from (select to_jsonb(t) j from auth.users t) q");
  return result;
};

ok('SQL Editor artifact has one BEGIN and one COMMIT', (migration.match(/^begin;$/gmi)||[]).length===1 && (migration.match(/^commit;$/gmi)||[]).length===1);
ok('no psql commands in migration or rollback', !/^\s*\\/m.test(migration + rollback));
ok('schema is embedded before COMMIT', migration.indexOf('create policy "profiles_select"') < migration.lastIndexOf('commit;'));
ok('both SQL Editor filenames contain the same generated transaction',migration===read('migration-2.3.sql'));
const failed = await fresh();
const before = await counts(failed);
const failingSql = migration.slice(0, migration.indexOf('-- BEGIN EMBEDDED SCHEMA')) + '\nselect 1/0;\ncommit;';
await assert.rejects(() => failed.exec(failingSql));
await failed.exec('rollback;');
assert.deepEqual((await counts(failed)).rows, before.rows);
ok('failure after old-policy removal restores every original policy', true);
ok('failed migration leaves no partial backup checkpoint', await scalar(failed,"select to_regclass('palanart_backup._mig22_checkpoint') is null"));
const partial = migration.slice(0,migration.indexOf('create policy "profiles_update"'))+'\nselect 1/0;\ncommit;';
await assert.rejects(()=>failed.exec(partial));
await failed.exec('rollback;');
assert.deepEqual((await counts(failed)).rows,before.rows);
ok('failure after new policy creation also restores the original schema',await scalar(failed,"select not exists(select 1 from information_schema.columns where table_schema='public' and table_name='palanart_profiles' and column_name='user_id')"));
const afterRoles=migration.slice(0,migration.indexOf('-- END ACCOUNT ROLES'))+'\nselect 1/0;\ncommit;';
await assert.rejects(()=>failed.exec(afterRoles));
await failed.exec('rollback;');
assert.deepEqual((await counts(failed)).rows,before.rows);
ok('failure after role enrollment installation restores all old policies and leaves no private role schema',await scalar(failed,"select to_regnamespace('palanart_roles_private') is null"));
await failed.exec('create schema palanart_backup; create table palanart_backup._mig21_profiles_backup(untouched text);');
await assert.rejects(()=>failed.exec(migration));
await failed.exec('rollback;');
ok('older snapshots are never reused or overwritten',await scalar(failed,"select to_regclass('palanart_backup._mig21_profiles_backup') is not null"));
await failed.close();

const staleRoles=await fresh();
await staleRoles.exec("create schema palanart_roles_private; create table palanart_roles_private.account_roles(untouched text); insert into palanart_roles_private.account_roles values('preserve');");
await assert.rejects(()=>staleRoles.exec(migration),e=>/role baseline already exists/.test(e.message));
await staleRoles.exec('rollback;');
ok('stale private role authority is never silently reused',await scalar(staleRoles,"select untouched='preserve' from palanart_roles_private.account_roles"));
await staleRoles.close();

const db = await fresh();
console.log('ENGINE', await scalar(db,'select version()'));
const originalPolicies = (await counts(db)).rows;
await db.exec(migration);
ok('migration marks completed checkpoint', await scalar(db,'select applied_at is not null from palanart_backup._mig22_checkpoint'));
ok('backup schema denies client usage',!await scalar(db,"select has_schema_privilege('authenticated','palanart_backup','USAGE')"));
ok('snapshot contains all original PALANART relations', Number(await scalar(db,'select count(*) from palanart_backup._mig22_rows'))===4);
await assert.rejects(() => db.exec(migration));
await db.exec('rollback;');
ok('repeated migration refuses to overwrite the baseline', true);
const rlsNotices=[];
await db.exec(fixture('test-rls.sql'),{onNotice:notice=>{if(notice.message.startsWith('PASSED'))rlsNotices.push(notice.message);}});
ok(`existing RLS suite completed (${rlsNotices.length} actual PASSED notices)`,rlsNotices.length===50);

// Regressions missing from the old suite: INSERT bypass, consent edit and FK swap.
await db.exec(`set role authenticated; select set_config('request.jwt.claim.sub','11111111-1111-1111-1111-111111111111',false);
do $$ declare denied boolean:=false; begin
  begin insert into public.palanart_leads(customer_user_id,profile_id,status,contacts_consent)
    values(auth.uid(),'22222222-2222-2222-2222-222222222222','booked',true);
  exception when others then denied:=true; end;
  if not denied then raise exception 'booked INSERT bypass'; end if;
end $$; reset role; select set_config('request.jwt.claim.sub','',false);`);
ok('customer cannot insert a booked lead with consent',true);
await db.exec(`insert into public.palanart_leads(id,customer_user_id,profile_id,status,contacts_consent)
 values('88888888-0000-0000-0000-000000000001','11111111-1111-1111-1111-111111111111','22222222-2222-2222-2222-222222222222','new',false);
set role authenticated; select set_config('request.jwt.claim.sub','11111111-1111-1111-1111-111111111111',false);
do $$ declare denied boolean:=false; begin
  begin update public.palanart_leads set contacts_consent=true where id='88888888-0000-0000-0000-000000000001';
  exception when others then denied:=true; end;
  if not denied then raise exception 'consent UPDATE bypass'; end if;
end $$;
do $$ declare denied boolean:=false; begin
  begin update public.palanart_leads set profile_id='55555555-5555-5555-5555-555555555555' where id='88888888-0000-0000-0000-000000000001';
  exception when others then denied:=true; end;
  if not denied then raise exception 'profile swap bypass'; end if;
end $$; reset role; select set_config('request.jwt.claim.sub','',false);`);
ok('customer cannot forge consent or move a lead to another performer',true);

// Same insert shape as the production private Auth trigger (does not supply user_id).
await db.exec(`insert into auth.users(id,email) values('99999999-0000-0000-0000-000000000001','after@palanart.test');
insert into public.palanart_profiles(id,full_name,role,email) values('99999999-0000-0000-0000-000000000001','After migration','client','after@palanart.test');`);
ok('legacy Auth profile insert receives the correct RLS owner',await scalar(db,"select user_id=id from public.palanart_profiles where email='after@palanart.test'"));
await db.exec("update public.palanart_profiles set full_name='Edited after migration' where email='artist-live@palanart.ru';");
const current = await snapshot(db);
await db.exec(rollback);
assert.deepEqual(await snapshot(db),current);
ok('rollback preserves ALL current rows, edits and new records byte-for-byte',true);
assert.deepEqual((await counts(db)).rows.filter(x=>['palanart_profiles','palanart_auth_flows','palanart_external_identities'].includes(x.tablename)), originalPolicies.filter(x=>x.tablename!=='palanart_test_db'));
ok('old policies restored exactly',true);
ok('new tables inaccessible to authenticated after rollback',!await scalar(db,"select has_table_privilege('authenticated','public.palanart_leads','SELECT')"));
ok('snapshots retained after rollback',Number(await scalar(db,'select count(*) from palanart_backup._mig22_rows'))===4);
ok('old function ACL restored without PUBLIC access', !await scalar(db,"select has_function_privilege('anon','public.is_profile_owner(uuid)','EXECUTE')"));
ok('old named-argument function remains callable by its original grantee', await scalar(db,"select has_function_privilege('authenticated','public.is_profile_owner(uuid)','EXECUTE')"));
await assert.rejects(()=>db.exec(rollback));
await db.exec('rollback;');
ok('rollback without active checkpoint refuses safely',true);
await db.close();

// Reproduce production's richer OAuth rows and private Auth insert/update trigger.
const live = await fresh();
await live.exec(`alter table auth.users add column raw_app_meta_data jsonb not null default '{}'::jsonb;
alter table public.palanart_profiles add column providers jsonb not null default '["email"]'::jsonb;
alter table public.palanart_profiles alter column role set default 'client';
alter table public.palanart_auth_flows add column role text not null default 'client';
alter table public.palanart_auth_flows add column return_to text not null default 'https://palanart.ru/user.html';
alter table public.palanart_auth_flows add column expires_at timestamptz not null default now()+interval '10 minutes';
alter table public.palanart_auth_flows add column verifier text;
create schema palanart_private;
create function palanart_private.sync_auth_profile() returns trigger language plpgsql security definer set search_path='' as $$begin
  insert into public.palanart_profiles(id,full_name,email,providers,created_at)
  values(new.id,coalesce(new.raw_user_meta_data->>'full_name',''),new.email,
    coalesce(new.raw_app_meta_data->'providers','["email"]'::jsonb),new.created_at)
  on conflict(id) do update set full_name=excluded.full_name,email=excluded.email,providers=excluded.providers;
  return new;
end$$;
create trigger palanart_sync_auth_profile after insert or update on auth.users
 for each row execute function palanart_private.sync_auth_profile();`);
const syncDefinition = await scalar(live,"select pg_get_functiondef('palanart_private.sync_auth_profile()'::regprocedure)");
await live.exec(migration);
await live.exec(`insert into auth.users(id,email,raw_app_meta_data) values('99999999-0000-0000-0000-000000000003','social@palanart.test','{"providers":["telegram"]}');
 update public.palanart_auth_flows set verifier='updated-verifier', return_to='https://palanart.ru/artist.html';
 insert into public.palanart_auth_flows(token_hash,provider,role,return_to,expires_at,verifier)
 values('new_oauth_flow','telegram','artist','https://palanart.ru/artist.html',now()+interval '10 minutes','new-verifier');`);
ok('real Auth trigger and profile RLS remain compatible',await scalar(live,"select user_id=id from public.palanart_profiles where email='social@palanart.test'"));
const liveCurrent=await snapshot(live);
await live.exec(rollback);
assert.deepEqual(await snapshot(live),liveCurrent);
ok('rollback preserves full OAuth columns and post-migration changes',true);
assert.equal(await scalar(live,"select pg_get_functiondef('palanart_private.sync_auth_profile()'::regprocedure)"),syncDefinition);
ok('private social/Auth sync definition unchanged',true);
await live.exec("insert into auth.users(id,email) values('99999999-0000-0000-0000-000000000004','after-rollback@palanart.test');");
ok('registration still creates a profile after rollback',await scalar(live,"select exists(select 1 from public.palanart_profiles where email='after-rollback@palanart.test')"));
await live.close();
console.log(`MIGRATION TESTS: ${passed} PASSED`);
