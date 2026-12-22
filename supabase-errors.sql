-- Trojillion: the error log.
-- Run once in Supabase: SQL Editor -> New query -> paste -> Run. Safe to run again.
-- The game sends a short report when something breaks for a player (the message, where it happened,
-- which screen, the browser type). Players can send reports but can't read them.
-- You read them in Supabase: Table Editor -> errors (newest first by created_at).

create table if not exists public.errors (
  id         bigint generated always as identity primary key,
  uid        uuid        default auth.uid() references auth.users (id) on delete cascade,
  msg        text        not null,
  at         text,
  stack      text,
  page       text,
  ua         text,
  build      text,
  created_at timestamptz not null default now(),
  constraint errors_sizes check (char_length(msg) <= 300 and char_length(coalesce(at, '')) <= 200
    and char_length(coalesce(stack, '')) <= 1500 and char_length(coalesce(page, '')) <= 40
    and char_length(coalesce(ua, '')) <= 200 and char_length(coalesce(build, '')) <= 40)
);

create index if not exists errors_created_idx on public.errors (created_at desc);

alter table public.errors enable row level security;

drop policy if exists "players send error reports" on public.errors;
create policy "players send error reports" on public.errors
  for insert to authenticated with check (uid = auth.uid());

revoke all on public.errors from anon, authenticated;
grant insert (msg, at, stack, page, ua, build) on public.errors to authenticated;

-- At most 20 reports per player per day, so one broken browser can't flood the table.
create or replace function public.errors_guard() returns trigger
language plpgsql security definer set search_path = public as $$
begin
  if (select count(*) from public.errors
      where uid = new.uid and created_at > now() - interval '1 day') >= 20 then
    return null; -- drop it quietly
  end if;
  new.created_at := now();
  return new;
end $$;

drop trigger if exists errors_guard on public.errors;
create trigger errors_guard before insert on public.errors
  for each row execute function public.errors_guard();

-- Keep the table small: reports older than 30 days are removed whenever a new one arrives.
create or replace function public.errors_prune() returns trigger
language plpgsql security definer set search_path = public as $$
begin
  delete from public.errors where created_at < now() - interval '30 days';
  return null;
end $$;

drop trigger if exists errors_prune on public.errors;
create trigger errors_prune after insert on public.errors
  for each statement execute function public.errors_prune();
