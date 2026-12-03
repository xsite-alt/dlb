create table if not exists public.profiles (
 id uuid primary key references auth.users(id) on delete cascade,
 nickname text not null check (char_length(nickname) between 2 and 40),
 created_at timestamptz not null default now()
);
alter table public.profiles enable row level security;
drop policy if exists "own profile read" on public.profiles;
create policy "own profile read" on public.profiles for select to authenticated using (auth.uid() = id);
drop policy if exists "own profile insert" on public.profiles;
create policy "own profile insert" on public.profiles for insert to authenticated with check (auth.uid() = id);
drop policy if exists "own profile update" on public.profiles;
create policy "own profile update" on public.profiles for update to authenticated using (auth.uid() = id) with check (auth.uid() = id);
grant select, insert, update on public.profiles to authenticated;

revoke all on public.profiles from anon;

-- Wave 3/4: optional public-facing profile fields; current RLS still allows owner only.
alter table public.profiles add column if not exists bio text not null default '' check (char_length(bio) <= 280);
alter table public.profiles add column if not exists favorite_hero text not null default '' check (char_length(favorite_hero) <= 60);
