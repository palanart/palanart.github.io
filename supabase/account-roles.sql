-- SOURCE ONLY: embedded by build-migration.py in the one atomic transaction.
-- Registration is a one-time, authenticated choice of an ordinary account type.
-- User metadata and the page URL are never an authorization authority.
create schema if not exists palanart_roles_private;
revoke all on schema palanart_roles_private from public, anon, authenticated;
grant usage on schema palanart_roles_private to authenticated, service_role;

create table if not exists palanart_roles_private.account_roles (
  user_id uuid primary key references auth.users(id) on delete cascade,
  role text not null check (role in ('client','artist','admin')),
  enrolled_at timestamptz not null default now()
);
alter table palanart_roles_private.account_roles enable row level security;
revoke all on palanart_roles_private.account_roles from public, anon, authenticated;
grant all on palanart_roles_private.account_roles to service_role;

-- Seal ALL existing users, including those without a profile. No inference from
-- their current browser, metadata, signup URL, category or test account name.
insert into palanart_roles_private.account_roles(user_id,role)
select u.id, case when exists(select 1 from public.palanart_admins a where a.user_id=u.id) then 'admin'
                  when p.role='artist' then 'artist' else 'client' end
from auth.users u left join public.palanart_profiles p on p.id=u.id
on conflict(user_id) do nothing;

create or replace function palanart_roles_private.current_account_role()
returns text language sql stable security definer set search_path = ''
as $$
  select case when public.is_admin() then 'admin' else
    (select r.role from palanart_roles_private.account_roles r where r.user_id=auth.uid()) end
$$;
revoke all on function palanart_roles_private.current_account_role() from public, anon;
grant execute on function palanart_roles_private.current_account_role() to authenticated, service_role;

create or replace function palanart_roles_private.enroll_account(requested_role text)
returns text language plpgsql security definer set search_path = ''
as $$
declare v_uid uuid:=auth.uid(); v_role text;
begin
  if v_uid is null then raise exception using errcode='42501', message='PALANART: authentication required'; end if;
  if requested_role is null or requested_role not in ('client','artist') then
    raise exception using errcode='22023', message='PALANART: invalid account type';
  end if;
  if not exists(select 1 from auth.users u where u.id=v_uid and u.email_confirmed_at is not null) then
    raise exception using errcode='42501', message='PALANART: confirmed email required';
  end if;
  -- The primary key arbitrates concurrent first choices. Existing users are
  -- already sealed above; retries cannot change their role, even after deleting
  -- a profile. Never accepts an arbitrary user id or a requested admin role.
  insert into palanart_roles_private.account_roles(user_id,role) values(v_uid,requested_role)
    on conflict(user_id) do nothing;
  select r.role into v_role from palanart_roles_private.account_roles r where r.user_id=v_uid;
  if v_role is distinct from requested_role and v_role <> 'admin' then
    raise exception using errcode='P0001', message='PALANART: account type already selected';
  end if;
  update public.palanart_profiles set role=v_role where id=v_uid;
  return v_role;
end;
$$;
revoke all on function palanart_roles_private.enroll_account(text) from public, anon;
grant execute on function palanart_roles_private.enroll_account(text) to authenticated;

-- Thin invoker RPCs expose only the current user's role. Private tables and
-- privileged implementations are not exposed through the Data API schema list.
create or replace function public.palanart_account_role()
returns text language sql stable security invoker set search_path = ''
as $$ select palanart_roles_private.current_account_role() $$;
create or replace function public.palanart_enroll_account(requested_role text)
returns text language sql volatile security invoker set search_path = ''
as $$ select palanart_roles_private.enroll_account(requested_role) $$;
revoke all on function public.palanart_account_role() from public, anon;
revoke all on function public.palanart_enroll_account(text) from public, anon;
grant execute on function public.palanart_account_role() to authenticated;
grant execute on function public.palanart_enroll_account(text) to authenticated;

-- Restrictive policies are combined with the existing ownership policies.
-- An owned customer profile is not permission to act as a performer.
create policy account_role_lead_insert on public.palanart_leads as restrictive
  for insert to authenticated
  with check(public.is_admin() or (select public.palanart_account_role())='client');
create policy account_role_quote_insert on public.palanart_quotes as restrictive
  for insert to authenticated
  with check(public.is_admin() or (select public.palanart_account_role())='artist');
create policy account_role_quote_delete on public.palanart_quotes as restrictive
  for delete to authenticated
  using(public.is_admin() or (select public.palanart_account_role())='artist');
create policy account_role_deal_insert on public.palanart_deals as restrictive
  for insert to authenticated
  with check(public.is_admin() or (select public.palanart_account_role())='artist');
create policy account_role_review_insert on public.palanart_reviews as restrictive
  for insert to authenticated
  with check(public.is_admin() or (select public.palanart_account_role())='client');

do $$ declare t text; begin
  foreach t in array array['palanart_availability','palanart_portfolio_items'] loop
    execute format('create policy account_role_insert on public.%I as restrictive for insert to authenticated with check(public.is_admin() or (select public.palanart_account_role())=''artist'')',t);
    execute format('create policy account_role_update on public.%I as restrictive for update to authenticated using(public.is_admin() or (select public.palanart_account_role())=''artist'') with check(public.is_admin() or (select public.palanart_account_role())=''artist'')',t);
    execute format('create policy account_role_delete on public.%I as restrictive for delete to authenticated using(public.is_admin() or (select public.palanart_account_role())=''artist'')',t);
  end loop;
end $$;
