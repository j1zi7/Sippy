-- =====================================================================
-- Sippy — Supabase Row Level Security (RLS) setup — REFERENCE FILE
-- =====================================================================
-- This file is NOT executed automatically by the app, CI or Vercel.
-- Run it in: Supabase Dashboard → SQL Editor → New query.
--
-- Why this exists
--   The app talks to Supabase directly from the phone / browser with the
--   public `anon` key (EXPO_PUBLIC_SUPABASE_ANON_KEY is shipped inside the
--   app bundle). Row Level Security is therefore the only thing stopping one
--   signed-in user from reading or editing another user's row in
--   `public.profiles`.
--
-- Before you run anything
--   • Run PART 1 first (read-only) and look at what already exists.
--   • Run PART 2 and PART 3 together: turning RLS on with no policies blocks
--     every read/write from the app.
--   • Columns assumed by the app code: `public.profiles` with id (uuid, same
--     value as auth.users.id), water_count, last_date, timezone,
--     connection_code, push_token, history, cup_size, nickname and
--     connected_user_id (uuid). Check PART 1.2; if a column type differs,
--     adjust the comparisons (e.g. auth.uid() = id).
-- =====================================================================


-- =====================================================================
-- PART 1 — CHECK CURRENT SETUP (read-only, changes nothing)
-- =====================================================================

-- 1.1 Is RLS enabled on `profiles`? (rls_enabled = true means ON)
select n.nspname            as schema_name,
       c.relname            as table_name,
       c.relrowsecurity     as rls_enabled,
       c.relforcerowsecurity as rls_forced
from pg_class c
join pg_namespace n on n.oid = c.relnamespace
where n.nspname = 'public' and c.relname = 'profiles';

-- 1.2 Columns of `profiles`
select column_name, data_type, is_nullable, column_default
from information_schema.columns
where table_schema = 'public' and table_name = 'profiles'
order by ordinal_position;

-- 1.3 Existing policies on `profiles`
select policyname, permissive, roles, cmd, qual, with_check
from pg_policies
where schemaname = 'public' and tablename = 'profiles'
order by policyname;

-- 1.4 Existing delete_my_account() function (owner should be postgres,
--     security_definer should be true)
select p.proname                                   as function_name,
       pg_get_function_identity_arguments(p.oid)   as arguments,
       pg_get_function_result(p.oid)               as returns,
       p.prosecdef                                 as security_definer,
       pg_get_userbyid(p.proowner)                 as owner,
       p.proconfig                                 as settings,
       pg_get_functiondef(p.oid)                   as definition
from pg_proc p
join pg_namespace n on n.oid = p.pronamespace
where n.nspname = 'public' and p.proname = 'delete_my_account';


-- =====================================================================
-- PART 2 — ENABLE RLS ON `profiles`
-- =====================================================================
alter table public.profiles enable row level security;

-- (Optional extra belt-and-braces: this also applies RLS to the table owner.
--  Leave it off unless you know you need it; the dashboard/service_role still
--  bypasses RLS either way.)
-- alter table public.profiles force row level security;


-- =====================================================================
-- PART 3 — POLICIES THAT MATCH SIPPY'S CURRENT QUERIES
-- =====================================================================
-- If PART 1.3 showed old permissive policies (for example template policies
-- such as "Enable read access for all users"), drop them first: permissive
-- policies combine with OR, so one broad old policy defeats every restriction
-- below. Example:
--   drop policy if exists "Enable read access for all users" on public.profiles;

-- ---------------------------------------------------------------------
-- 3.1 Your own profile row (SELECT / INSERT / UPDATE / DELETE)  [required]
--     Matches the app's own-row queries:
--       select('*').eq('id', session.user.id)
--       insert([{ id: session.user.id, ... }])
--       update({...}).eq('id', session.user.id)
--     A user can only touch the row whose id is their own auth uid.
-- ---------------------------------------------------------------------
drop policy if exists "profiles_select_own" on public.profiles;
create policy "profiles_select_own"
  on public.profiles for select
  to authenticated
  using (auth.uid() = id);

drop policy if exists "profiles_insert_own" on public.profiles;
create policy "profiles_insert_own"
  on public.profiles for insert
  to authenticated
  with check (auth.uid() = id);

drop policy if exists "profiles_update_own" on public.profiles;
create policy "profiles_update_own"
  on public.profiles for update
  to authenticated
  using (auth.uid() = id)
  with check (auth.uid() = id);

drop policy if exists "profiles_delete_own" on public.profiles;
create policy "profiles_delete_own"
  on public.profiles for delete
  to authenticated
  using (auth.uid() = id);

-- ---------------------------------------------------------------------
-- 3.2 Read your linked partner's profile                        [required]
--     The app polls the partner row every 3 seconds:
--       select id, water_count, push_token, connection_code, cup_size, nickname
--       from profiles where id = <my connected_user_id>
--     Because your partner's row has connected_user_id = your uid, this lets
--     you read the row that is linked to you (in addition to your own row
--     from 3.1).
--     Note: the row includes push_token — the app needs it to send the
--     "Send Reminder" notification directly to Expo. It is only readable by
--     the person the row points to (connected_user_id = auth.uid()).
-- ---------------------------------------------------------------------
drop policy if exists "profiles_select_linked_partner" on public.profiles;
create policy "profiles_select_linked_partner"
  on public.profiles for select
  to authenticated
  using (connected_user_id = auth.uid());

-- ---------------------------------------------------------------------
-- 3.3 Partner lookup by connection_code (Handle Connect)        [required*]
--     Current app code runs, as the signed-in user:
--       select('id').from('profiles').eq('connection_code', friendInput).single()
--     RLS cannot see the query's filter value, so "let a user look up a row
--     by its code" can only be expressed as "let signed-in users SELECT
--     profile rows". Trade-off you should know about:
--
--       ⚠️  With this policy ANY signed-in user (sign-up is open) could read
--           every profile with the public anon key: nickname, water counts /
--           history, connection_code and push_token.
--       ✅  Anonymous (not signed-in) callers are still blocked — the policy
--           is only for the `authenticated` role, and `anon` has no policy.
--       ✅  Reads are open, but writes remain limited to 3.1 and 3.4.
--       ⚠️  push_token: it is in the row because "Send Reminder" sends the
--           push straight from the phone to Expo using the partner's token.
--           You cannot hide only that column with RLS (RLS is row-level, and
--           the app also selects the partner row's push_token). If this
--           matters to you, move the lookup/send server-side later (PART 6)
--           and drop this policy.
--
--     * Required only while the app queries `profiles` by connection_code
--       directly. Once you switch Handle Connect to an RPC (PART 6), drop it.
-- ---------------------------------------------------------------------
drop policy if exists "profiles_select_code_lookup" on public.profiles;
create policy "profiles_select_code_lookup"
  on public.profiles for select
  to authenticated
  using (connection_code is not null);

-- ---------------------------------------------------------------------
-- 3.4 Link / unlink your partner (UPDATE on the partner's row)  [required*]
--     App code:
--       handleConnect : update profiles set connected_user_id = <partner id> where id = <my id>
--                       update profiles set connected_user_id = <my id>     where id = <partner id>
--       unlinkPartner : update profiles set connected_user_id = null        where id = <partner id>
--     Two of those statements update ANOTHER user's row. RLS works on rows,
--     not on columns, so this policy lets a user target another profile row
--     only when the row is linked to them or is a not-yet-linked profile
--     (connection_code present), and the resulting value keeps the link
--     pointing at the caller or clears it:
--       new.connected_user_id is null  → unlink
--       new.connected_user_id = auth.uid() → link to me
--
--       ⚠️  By itself this policy still allows changing OTHER columns of an
--           unlinked user's row (e.g. water_count). The guard trigger in 3.5
--           closes that gap: run 3.4 and 3.5 together.
--
--     * Required only while the app updates the partner row directly. Once
--       you switch link/unlink to an RPC (PART 6), drop 3.4 and 3.5.
-- ---------------------------------------------------------------------
drop policy if exists "profiles_update_partner_link" on public.profiles;
create policy "profiles_update_partner_link"
  on public.profiles for update
  to authenticated
  using (connected_user_id = auth.uid() or connection_code is not null)
  with check (connected_user_id is null or connected_user_id = auth.uid());

-- ---------------------------------------------------------------------
-- 3.5 Guard trigger for 3.4 (recommended — runs together with 3.4)
--     On another user's row, only `connected_user_id` may be changed and it
--     may only be set to the caller or cleared. Your own row is untouched by
--     this guard. When auth.uid() is null (SQL editor / service_role /
--     dashboard) the guard steps aside so you can still administer the table.
-- ---------------------------------------------------------------------
create or replace function public.profiles_guard_partner_update()
returns trigger
language plpgsql
set search_path = ''
as $$
begin
  if auth.uid() is null or auth.uid() = old.id then
    return new;
  end if;

  -- Editing someone else's row: every column except connected_user_id must stay the same.
  if (to_jsonb(new) - 'connected_user_id') is distinct from (to_jsonb(old) - 'connected_user_id') then
    raise exception 'Only connected_user_id can be changed on another user''s profile';
  end if;

  -- The new link must point at the caller, or clear the link.
  if new.connected_user_id is not null and new.connected_user_id is distinct from auth.uid() then
    raise exception 'You can only link your own account';
  end if;

  return new;
end;
$$;

drop trigger if exists profiles_guard_partner_update on public.profiles;
create trigger profiles_guard_partner_update
  before update on public.profiles
  for each row
  execute function public.profiles_guard_partner_update();


-- =====================================================================
-- PART 4 — delete_my_account() RPC (Apple Guideline 5.1.1(v))
-- =====================================================================
-- The app's Delete Account button calls:
--     supabase.rpc('delete_my_account')   then   supabase.auth.signOut()
--
-- A signed-in user cannot delete from `auth.users` with a normal query.
-- This SECURITY DEFINER function runs as its owner (postgres, which has the
-- needed privileges) and takes the user id from the caller's JWT via
-- auth.uid(), so a caller can ONLY delete their own account.
--
-- NOTE: if PART 1.4 shows an existing delete_my_account() whose `returns`
-- column is not `void`, `create or replace` will fail with
-- "cannot change return type of existing function". In that case run once:
--     drop function public.delete_my_account();
-- and then run this block again.
-- ---------------------------------------------------------------------
create or replace function public.delete_my_account()
returns void
language plpgsql
security definer
set search_path = ''
as $$
declare
  me uuid := auth.uid();
begin
  if me is null then
    raise exception 'Not authenticated' using errcode = '28000';
  end if;

  -- Unlink the partner first so their app stops polling a deleted profile.
  update public.profiles
     set connected_user_id = null
   where connected_user_id = me;

  -- Remove the Sippy profile row, then the actual auth account.
  delete from public.profiles where id = me;
  delete from auth.users       where id = me;
end;
$$;

-- Only signed-in users may call it; never anonymous callers.
revoke all on function public.delete_my_account() from public;
revoke all on function public.delete_my_account() from anon;
grant execute on function public.delete_my_account() to authenticated;


-- =====================================================================
-- PART 5 — VERIFY
-- =====================================================================

-- 5.1 RLS is on
select c.relname as table_name, c.relrowsecurity as rls_enabled
from pg_class c
join pg_namespace n on n.oid = c.relnamespace
where n.nspname = 'public' and c.relname = 'profiles';

-- 5.2 Policies now present (expect the 7 policies created in PART 3:
--     profiles_select_own, profiles_insert_own, profiles_update_own,
--     profiles_delete_own, profiles_select_linked_partner,
--     profiles_select_code_lookup, profiles_update_partner_link)
select policyname, cmd, roles, qual, with_check
from pg_policies
where schemaname = 'public' and tablename = 'profiles'
order by cmd, policyname;

-- 5.3 delete_my_account is SECURITY DEFINER, owned by postgres, with a pinned search_path
select p.proname                 as function_name,
       p.prosecdef               as security_definer,
       pg_get_userbyid(p.proowner) as owner,
       p.proconfig               as settings
from pg_proc p
join pg_namespace n on n.oid = p.pronamespace
where n.nspname = 'public' and p.proname = 'delete_my_account';

-- 5.4 Manual end-to-end check (use a throwaway account in the app):
--   1. Sign in as the throwaway user → Dashboard → tap profile → Delete Account.
--   2. Run here with that user's id:
--        select count(*) from auth.users where id = '<throwaway-user-id>';
--      → 0 means the auth account was really deleted (not just signed out).
--   3. Also confirm the user's row is gone:
--        select count(*) from public.profiles where id = '<throwaway-user-id>';


-- =====================================================================
-- PART 6 — OPTIONAL HARDENING (not needed for the current app code)
-- =====================================================================
-- The broad read (3.3) and cross-row update (3.4) exist only because the app
-- currently looks up / updates the other user's profile directly from the
-- client. If you want tighter security later, move both operations into
-- SECURITY DEFINER functions, call them from App.js, and then drop 3.3, 3.4
-- and the 3.5 trigger:
--
--   drop policy if exists "profiles_select_code_lookup"  on public.profiles;
--   drop policy if exists "profiles_update_partner_link" on public.profiles;
--   drop trigger if exists profiles_guard_partner_update on public.profiles;
--   drop function if exists public.profiles_guard_partner_update();
--
-- Example sketch (adapt the App.js calls first — do not run this alone):
/*
create or replace function public.link_partner_by_code(p_code text)
returns uuid
language plpgsql
security definer
set search_path = ''
as $$
declare
  me uuid := auth.uid();
  target public.profiles%rowtype;
begin
  if me is null then
    raise exception 'Not authenticated' using errcode = '28000';
  end if;
  select * into target from public.profiles where connection_code = p_code;
  if not found then
    return null;
  end if;
  if target.id = me then
    raise exception 'That is your own code.' using errcode = '22023';
  end if;
  update public.profiles set connected_user_id = target.id where id = me;
  update public.profiles set connected_user_id = me        where id = target.id;
  return target.id;
end;
$$;
revoke all on function public.link_partner_by_code(text) from public;
revoke all on function public.link_partner_by_code(text) from anon;
grant execute on function public.link_partner_by_code(text) to authenticated;

create or replace function public.unlink_partner()
returns void
language plpgsql
security definer
set search_path = ''
as $$
declare
  me uuid := auth.uid();
  partner uuid;
begin
  if me is null then
    raise exception 'Not authenticated' using errcode = '28000';
  end if;
  select connected_user_id into partner from public.profiles where id = me;
  update public.profiles set connected_user_id = null where id = me;
  if partner is not null then
    update public.profiles set connected_user_id = null
     where id = partner and connected_user_id = me;
  end if;
end;
$$;
revoke all on function public.unlink_partner() from public;
revoke all on function public.unlink_partner() from anon;
grant execute on function public.unlink_partner() to authenticated;
*/
