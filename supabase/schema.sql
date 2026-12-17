-- Gift tracker: tables, access rules and helper functions.
-- Paste the whole file into the Supabase SQL editor and run it. Safe to run again.

create table if not exists public.households (
  id uuid primary key default gen_random_uuid(),
  name text not null,
  created_by uuid not null references auth.users (id),
  created_at timestamptz not null default now()
);

create table if not exists public.members (
  household_id uuid not null references public.households (id) on delete cascade,
  user_id uuid not null references auth.users (id) on delete cascade,
  email text,
  role text not null default 'member',
  joined_at timestamptz not null default now(),
  primary key (household_id, user_id)
);

create table if not exists public.invites (
  household_id uuid not null references public.households (id) on delete cascade,
  email text not null check (email = lower(email)),
  invited_by uuid references auth.users (id),
  created_at timestamptz not null default now(),
  primary key (household_id, email)
);

-- One row per document. coll is 'people', 'events' or 'gifts' (shared by the household),
-- or 'u:<user id>' for one member's private documents (gifts for people they hide, and their marks).
create table if not exists public.docs (
  household_id uuid not null references public.households (id) on delete cascade,
  coll text not null,
  id text not null,
  data jsonb not null default '{}'::jsonb,
  updated_at timestamptz not null default now(),
  primary key (household_id, coll, id)
);

-- Is the signed-in user a member of this household?
create or replace function public.is_member(h uuid) returns boolean
language sql stable security definer set search_path = public as $$
  select exists (select 1 from public.members where household_id = h and user_id = auth.uid());
$$;

alter table public.households enable row level security;
alter table public.members enable row level security;
alter table public.invites enable row level security;
alter table public.docs enable row level security;

drop policy if exists households_read on public.households;
create policy households_read on public.households for select to authenticated
  using (public.is_member(id));

drop policy if exists members_read on public.members;
create policy members_read on public.members for select to authenticated
  using (public.is_member(household_id));

drop policy if exists invites_all on public.invites;
create policy invites_all on public.invites for all to authenticated
  using (public.is_member(household_id))
  with check (public.is_member(household_id));

-- Members read and write their household's shared documents, and only their own private ones.
drop policy if exists docs_all on public.docs;
create policy docs_all on public.docs for all to authenticated
  using (public.is_member(household_id) and (coll in ('people', 'events', 'gifts') or coll = 'u:' || auth.uid()::text))
  with check (public.is_member(household_id) and (coll in ('people', 'events', 'gifts') or coll = 'u:' || auth.uid()::text));

-- Create a household and make the caller its owner.
create or replace function public.create_household(p_name text) returns uuid
language plpgsql security definer set search_path = public as $$
declare h uuid;
begin
  if auth.uid() is null then raise exception 'Sign in first'; end if;
  if coalesce(trim(p_name), '') = '' then raise exception 'Give the household a name'; end if;
  insert into public.households (name, created_by) values (trim(p_name), auth.uid()) returning id into h;
  insert into public.members (household_id, user_id, email, role)
    values (h, auth.uid(), lower(auth.jwt() ->> 'email'), 'owner');
  return h;
end $$;

-- Join every household that invited the caller's email address.
create or replace function public.accept_invites() returns integer
language plpgsql security definer set search_path = public as $$
declare n integer; em text := lower(auth.jwt() ->> 'email');
begin
  if auth.uid() is null or em is null then return 0; end if;
  insert into public.members (household_id, user_id, email)
    select household_id, auth.uid(), em from public.invites where email = em
    on conflict do nothing;
  get diagnostics n = row_count;
  delete from public.invites where email = em;
  return n;
end $$;

-- Merge a partial change into a document, so two people editing different fields do not overwrite each other.
create or replace function public.jsonb_deep_merge(a jsonb, b jsonb) returns jsonb
language sql immutable as $$
  select case
    when jsonb_typeof(a) = 'object' and jsonb_typeof(b) = 'object' then (
      select coalesce(jsonb_object_agg(k,
        case when a ? k and b ? k then public.jsonb_deep_merge(a -> k, b -> k)
             when b ? k then b -> k else a -> k end), '{}'::jsonb)
      from (select jsonb_object_keys(a) as k union select jsonb_object_keys(b)) keys)
    else b end;
$$;

create or replace function public.doc_merge(p_household uuid, p_coll text, p_id text, p_patch jsonb) returns void
language sql set search_path = public as $$
  update public.docs set data = public.jsonb_deep_merge(data, p_patch), updated_at = now()
  where household_id = p_household and coll = p_coll and id = p_id;
$$;

revoke execute on function public.create_household(text), public.accept_invites(), public.doc_merge(uuid, text, text, jsonb), public.is_member(uuid) from public, anon;
grant execute on function public.create_household(text), public.accept_invites(), public.doc_merge(uuid, text, text, jsonb), public.is_member(uuid) to authenticated;

-- Table access for signed-in users. The row level security rules above decide which rows.
grant select on public.households, public.members to authenticated;
grant select, insert, update, delete on public.invites, public.docs to authenticated;
revoke all on public.households, public.members, public.invites, public.docs from anon;

-- Live updates between devices.
do $$ begin
  alter publication supabase_realtime add table public.docs;
exception when duplicate_object then null; when undefined_object then null; end $$;
