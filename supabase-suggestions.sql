-- Trojillion: the suggestions box.
-- Run once in Supabase: SQL Editor -> New query -> paste -> Run. Safe to run again.
-- Players (signed in anonymously, like for plays) can send suggestions but can't read anyone's,
-- including their own. You read them in Supabase: Table Editor -> suggestions.

create table if not exists public.suggestions (
  id         bigint generated always as identity primary key,
  uid        uuid        not null default auth.uid() references auth.users (id) on delete cascade,
  kind       text        not null default 'idea',
  body       text        not null,
  name       text,
  created_at timestamptz not null default now(),
  constraint suggestions_kind check (kind in ('idea', 'bug', 'prompt', 'other')),
  constraint suggestions_body check (char_length(btrim(body)) between 3 and 1000),
  constraint suggestions_name check (name is null or char_length(name) between 1 and 20)
);

create index if not exists suggestions_created_idx on public.suggestions (created_at desc);

alter table public.suggestions enable row level security;

drop policy if exists "players send suggestions" on public.suggestions;
create policy "players send suggestions" on public.suggestions
  for insert to authenticated with check (uid = auth.uid());

revoke all on public.suggestions from anon, authenticated;
grant insert (kind, body, name) on public.suggestions to authenticated;

-- At most 5 suggestions per player per day, so the box can't be flooded.
create or replace function public.suggestions_guard() returns trigger
language plpgsql security definer set search_path = public as $$
begin
  if (select count(*) from public.suggestions
      where uid = new.uid and created_at > now() - interval '1 day') >= 5 then
    raise exception 'suggestions: daily limit reached';
  end if;
  new.created_at := now();
  return new;
end $$;

drop trigger if exists suggestions_guard on public.suggestions;
create trigger suggestions_guard before insert on public.suggestions
  for each row execute function public.suggestions_guard();
