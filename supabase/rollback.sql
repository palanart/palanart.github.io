-- PALANART 2.2 compatibility rollback. SQL Editor: run the ENTIRE file.
-- No row restoration, MERGE, DELETE, TRUNCATE, column/table drops or CASCADE.
-- Old policies/functions/triggers/ACL are restored; additive columns/tables and
-- ALL current data (including edits after migration) remain. New API surfaces
-- are closed to clients. Snapshots remain for separate, reviewed reconciliation.
-- Production execution still requires the owner's separate approval.
begin;
set local search_path = public, pg_temp;
set local lock_timeout = '10s';
set local statement_timeout = '120s';
select pg_advisory_xact_lock(72222026);
do $$ begin
  if not exists(select 1 from palanart_backup._mig22_checkpoint
                where id=1 and applied_at is not null and rolled_back_at is null) then
    raise exception 'PALANART: no active, successfully applied migration baseline';
  end if;
end $$;
lock table auth.users in share row exclusive mode;
-- Enrollment writes its private record before the public profile: keep that
-- same lock order, rather than holding profiles while waiting for enrollment.
lock table palanart_roles_private.account_roles in share row exclusive mode;
lock table public.palanart_profiles, public.palanart_auth_flows,
  public.palanart_external_identities in share row exclusive mode;

-- Restore existing functions before policies/triggers which may refer to them.
do $$ declare r record; begin
  for r in select definition from palanart_backup._mig21_functions_backup loop
    execute r.definition;
  end loop;
end $$;

-- Restore triggers only on pre-existing tables, plus the Auth trigger added by
-- this release. The existing private Auth/OAuth sync function is not replaced.
do $$ declare r record; begin
  for r in
    select t.tgname, c.oid::regclass::text as table_name
    from pg_trigger t join pg_class c on c.oid=t.tgrelid
    where not t.tgisinternal and (
      c.oid::regclass::text in (select table_name from palanart_backup._mig22_relations)
      or (c.oid='auth.users'::regclass and (
        t.tgname='trg_handle_new_customer' or t.tgname in (
          select trigger_name from palanart_backup._mig21_triggers_backup where table_name='auth.users'))))
  loop execute format('drop trigger %I on %s',r.tgname,r.table_name); end loop;
  for r in select * from palanart_backup._mig21_triggers_backup loop
    execute r.definition;
    if r.enabled='D' then
      execute format('alter table %s disable trigger %I',r.table_name,r.trigger_name);
    elsif r.enabled='A' then
      execute format('alter table %s enable always trigger %I',r.table_name,r.trigger_name);
    elsif r.enabled='R' then
      execute format('alter table %s enable replica trigger %I',r.table_name,r.trigger_name);
    end if;
  end loop;
end $$;

-- Restore exact old policies (ALL/PUBLIC/RESTRICTIVE included).
do $$ declare r record; q text; begin
  for r in select c.oid::regclass::text as table_name,p.polname
    from pg_policy p join pg_class c on c.oid=p.polrelid
    where c.oid::regclass::text in (select table_name from palanart_backup._mig22_relations)
  loop execute format('drop policy %I on %s',r.polname,r.table_name); end loop;
  for r in select * from palanart_backup._mig21_policies_backup loop
    q := format('create policy %I on %s as %s for %s to %s', r.policy_name,
      r.table_name, case when r.permissive then 'PERMISSIVE' else 'RESTRICTIVE' end,
      r.cmd,r.roles);
    if r.qual is not null then q:=q||' using ('||r.qual||')'; end if;
    if r.with_check is not null then q:=q||' with check ('||r.with_check||')'; end if;
    execute q;
  end loop;
  for r in select * from palanart_backup._mig22_relations where relkind='r' loop
    execute format('alter table %s %s row level security',r.table_name,
      case when r.relrowsecurity then 'enable' else 'disable' end);
    execute format('alter table %s %s force row level security',r.table_name,
      case when r.relforcerowsecurity then '' else 'no' end);
  end loop;
end $$;

-- Only PALANART's four Storage policies are changed; object rows are untouched.
do $$ declare r record; q text; begin
  for r in select policyname from pg_policies where schemaname='storage' and tablename='objects'
    and policyname in ('media_public_read','media_owner_write','media_owner_update','media_owner_delete')
  loop execute format('drop policy %I on storage.objects',r.policyname); end loop;
  for r in select * from palanart_backup._mig22_storage_policies loop
    q:=format('create policy %I on storage.objects as %s for %s to %s',r.policyname,r.permissive,
      r.cmd,array_to_string(r.roles,','));
    if r.qual is not null then q:=q||' using ('||r.qual||')'; end if;
    if r.with_check is not null then q:=q||' with check ('||r.with_check||')'; end if;
    execute q;
  end loop;
end $$;

-- Restore grants on the old tables. New relations stay in place but are closed
-- to anon/authenticated/PUBLIC; service_role retains operational access.
do $$ declare r record; begin
  for r in select c.oid::regclass::text as table_name
    from pg_class c join pg_namespace n on n.oid=c.relnamespace
    where n.nspname='public' and c.relname like 'palanart\_%' escape '\' and c.relkind in ('r','v')
  loop
    execute format('revoke all on %s from public, anon, authenticated',r.table_name);
    if r.table_name in (select table_name from palanart_backup._mig22_relations) then
      execute format('revoke all on %s from service_role',r.table_name);
    end if;
  end loop;
  for r in select * from palanart_backup._mig22_acl where table_name<>'storage.objects' loop
    execute format('grant %s on %s to %s%s',r.privilege_type,r.table_name,r.grantee,
      case when r.is_grantable then ' with grant option' else '' end);
  end loop;
  -- New helper RPCs are closed, while definitions needed by retained tables stay.
  for r in select format('%I.%I(%s)',n.nspname,p.proname,oidvectortypes(p.proargtypes)) as function_name
    from pg_proc p join pg_namespace n on n.oid=p.pronamespace
    where n.nspname='public' and p.proname in (
      'is_admin','has_lead_to_profile','is_profile_owner','current_user_id',
      'touch_updated_at','guard_profile_privileged','guard_lead_status',
      'handle_new_customer','track_ad_event','palanart_account_role','palanart_enroll_account')
      and not exists(select 1 from palanart_backup._mig21_functions_backup b
                     where b.function_name=format('%I.%I(%s)',n.nspname,p.proname,oidvectortypes(p.proargtypes)))
  loop execute format('revoke execute on function %s from public, anon, authenticated',r.function_name); end loop;
  for r in select function_name from palanart_backup._mig21_functions_backup loop
    execute format('revoke execute on function %s from public, anon, authenticated, service_role',r.function_name);
  end loop;
  for r in select * from palanart_backup._mig22_function_acl loop
    execute format('grant execute on function %s to %s%s',r.function_name,r.grantee,
      case when r.is_grantable then ' with grant option' else '' end);
  end loop;
end $$;

-- Preserve the new role records but close both their private implementations
-- and the invoker RPC wrappers (revoked above). Existing private Auth sync is
-- in another schema and is deliberately untouched.
revoke all on schema palanart_roles_private from public, anon, authenticated;
revoke all on all tables in schema palanart_roles_private from public, anon, authenticated;
revoke all on all functions in schema palanart_roles_private from public, anon, authenticated;

update palanart_backup._mig22_checkpoint set rolled_back_at=now() where id=1;
select 'Compatibility rollback: current rows preserved; new tables/columns and backups retained' as result;
commit;
