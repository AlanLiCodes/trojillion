-- Trojillion: shared plays for the leaderboard and live answer rarity.
-- Run once in Supabase: SQL Editor -> New query -> paste -> Run.
-- Players sign in anonymously (one id per browser). Everyone can read today's plays;
-- each player can only write their own row.

create table if not exists public.plays (
  uid        uuid        not null default auth.uid() references auth.users (id) on delete cascade,
  day        date        not null,
  cats       text[]      not null default '{}',
  answers    text[]      not null default '{}',
  yards      int[]       not null default '{}',
  name       text,
  updated_at timestamptz not null default now(),
  primary key (uid, day),
  constraint plays_sizes   check (cardinality(cats) <= 7 and cardinality(answers) <= 7 and cardinality(yards) <= 7),
  constraint plays_yards   check (0 <= all (yards) and 100 >= all (yards)),
  constraint plays_answers check (char_length(array_to_string(answers, '')) <= 420),
  constraint plays_name    check (name is null or char_length(name) between 1 and 20)
);

create index if not exists plays_day_idx on public.plays (day);

alter table public.plays enable row level security;

drop policy if exists "plays are public to read" on public.plays;
create policy "plays are public to read" on public.plays
  for select to anon, authenticated using (true);

drop policy if exists "players add their own play" on public.plays;
create policy "players add their own play" on public.plays
  for insert to authenticated with check (uid = auth.uid());

drop policy if exists "players update their own play" on public.plays;
create policy "players update their own play" on public.plays
  for update to authenticated using (uid = auth.uid()) with check (uid = auth.uid());

grant select on public.plays to anon, authenticated;
grant insert, update on public.plays to authenticated;
