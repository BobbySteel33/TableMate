-- ============================================================================
-- Table Mate — Per-User Data Isolation (Supabase Auth + Row Level Security)
-- Run this ONCE in your Supabase Dashboard -> SQL Editor.
--
-- STEP 1: First, open https://bobbysteel33.github.io/TableMate/ and create
--         YOUR account with your email & password.
-- STEP 2: Replace 'YOUR_EMAIL@EXAMPLE.COM' below with that exact email address,
--         then click "Run" in Supabase SQL Editor.
--
-- What this does:
--   1. Adds a `user_id` column (defaulting to the signed-in user) to
--      `sessions`, `hands`, and `check_ins`.
--   2. Assigns ALL your existing sessions, hands, and check-ins to YOUR user ID.
--   3. Turns on Row Level Security (RLS) and removes any old public/anon access
--      policies so every user can ONLY read, insert, update, and delete their
--      own rows. Friends can never see or touch your data!
-- ============================================================================

-- 1. Add user_id columns (safe to re-run)
alter table public.sessions
  add column if not exists user_id uuid references auth.users(id) default auth.uid();

alter table public.hands
  add column if not exists user_id uuid references auth.users(id) default auth.uid();

alter table public.check_ins
  add column if not exists user_id uuid references auth.users(id) default auth.uid();

-- Optional indexes for fast per-user queries
create index if not exists idx_sessions_user_id on public.sessions(user_id);
create index if not exists idx_hands_user_id on public.hands(user_id);
create index if not exists idx_check_ins_user_id on public.check_ins(user_id);

-- 2. Claim all existing pre-auth rows for YOUR account
--    >>> REPLACE 'YOUR_EMAIL@EXAMPLE.COM' WITH YOUR ACTUAL EMAIL BEFORE RUNNING <<<
do $$
declare
  owner_id uuid;
begin
  select id into owner_id
  from auth.users
  where lower(email) = lower('YOUR_EMAIL@EXAMPLE.COM')
  limit 1;

  if owner_id is null then
    raise exception 'No user found with that email. First create your account in the Table Mate web app, then re-run this script.';
  end if;

  update public.sessions  set user_id = owner_id where user_id is null;
  update public.hands     set user_id = owner_id where user_id is null;
  update public.check_ins set user_id = owner_id where user_id is null;
end $$;

-- 3. Drop ALL existing policies on sessions, hands, and check_ins (clears any old public/anon policies)
do $$
declare
  pol record;
begin
  for pol in
    select schemaname, tablename, policyname
    from pg_policies
    where schemaname = 'public'
      and tablename in ('sessions', 'hands', 'check_ins')
  loop
    execute format('drop policy if exists %I on %I.%I', pol.policyname, pol.schemaname, pol.tablename);
  end loop;
end $$;

-- 4. Enable strict Row Level Security (RLS) on all three tables
alter table public.sessions  enable row level security;
alter table public.hands     enable row level security;
alter table public.check_ins enable row level security;

-- 5. Create strict per-user policies (authenticated users only see/edit their own rows)
create policy "Users manage own sessions"
  on public.sessions
  for all
  to authenticated
  using (auth.uid() = user_id)
  with check (auth.uid() = user_id);

create policy "Users manage own hands"
  on public.hands
  for all
  to authenticated
  using (auth.uid() = user_id)
  with check (auth.uid() = user_id);

create policy "Users manage own check_ins"
  on public.check_ins
  for all
  to authenticated
  using (auth.uid() = user_id)
  with check (auth.uid() = user_id);
