-- Trojillion: name filter, a hide list, and one Los Angeles game day.
-- Run once in Supabase, after the other .sql files: SQL Editor -> New query -> paste -> Run. Safe to run again.
--
-- 1. Names that fail the filter are saved as blank (the play itself still saves), so they never reach
--    the public leaderboard, even from someone who skips the game's own check.
-- 2. To hide a player's name for good: Table Editor -> hidden_players -> Insert row -> paste their uid
--    (from the plays table). Their name is blanked now and on every later save.
-- 3. Plays are checked against the Los Angeles date (today, or yesterday for a game finished just after midnight).

-- ---------- 1. The name filter (same lists as the game) ----------
create or replace function public.name_ok(n text) returns boolean
language plpgsql immutable as $$
declare
  low  text := lower(coalesce(n, ''));
  leet text;
  flat text;
  sq   text;
  words text[];
  b    text;
  any_bad  text[] := array['nigg','niga','fuck','fck','cunt','fagot','faggot','kike','chink','wetback','beaner','tranny','retard','nazi','hitler','kkk','whore','slut','bitch','pussy','penis','vagina','porn','jizz','dildo','asshole','bastard','twat','wank','blowjob','handjob','motherf','raghead','towelhead','killyourself','heilh','siegh'];
  word_bad text[] := array['ass','dick','cock','cum','anal','sex','tit','boob','hoe','fag','coon','gook','dyke','paki','jap','spic','negro','rape','rapist','shit','shitty','fuk','kys','admin','moderator','mod','official','staff'];
begin
  if low = '' then return true; end if;
  leet := translate(low, '@4310!|5$78', 'aaeioiisstb');
  flat := regexp_replace(leet, '[^a-z]', '', 'g');
  sq   := regexp_replace(flat, '(.)\1+', '\1', 'g');
  foreach b in array any_bad loop
    if position(b in flat) > 0 or position(b in sq) > 0 then return false; end if;
  end loop;
  words := regexp_split_to_array(leet, '[^a-z]+');
  foreach b in array word_bad loop
    if b = any(words) or (b || 's') = any(words) then return false; end if;
  end loop;
  return true;
end $$;

-- ---------- 2. Hide list (only you can read or change it, from the Supabase dashboard) ----------
create table if not exists public.hidden_players (
  uid  uuid primary key references auth.users (id) on delete cascade,
  note text,
  added_at timestamptz not null default now()
);
alter table public.hidden_players enable row level security;
revoke all on public.hidden_players from anon, authenticated;

create or replace function public.plays_name_guard() returns trigger
language plpgsql security definer set search_path = public as $$
begin
  if new.name is not null and (not public.name_ok(new.name)
      or exists (select 1 from public.hidden_players h where h.uid = new.uid)) then
    new.name := null;
  end if;
  return new;
end $$;

drop trigger if exists plays_name_guard on public.plays;
create trigger plays_name_guard before insert or update on public.plays
  for each row execute function public.plays_name_guard();

-- Blank a name as soon as its player is added to the hide list.
create or replace function public.hide_player_names() returns trigger
language plpgsql security definer set search_path = public as $$
begin
  update public.plays set name = null where uid = new.uid;
  return new;
end $$;

drop trigger if exists hide_player_names on public.hidden_players;
create trigger hide_player_names after insert on public.hidden_players
  for each row execute function public.hide_player_names();

-- Suggestions keep their text, but a bad name is dropped.
create or replace function public.suggestions_name_guard() returns trigger
language plpgsql as $$
begin
  if new.name is not null and not public.name_ok(new.name) then new.name := null; end if;
  return new;
end $$;

drop trigger if exists suggestions_name_guard on public.suggestions;
create trigger suggestions_name_guard before insert on public.suggestions
  for each row execute function public.suggestions_name_guard();

-- Clean up names already on the board.
update public.plays set name = null where name is not null and not public.name_ok(name);

-- ---------- 3. One game day: Los Angeles time (replaces the day check from supabase-hardening.sql) ----------
create or replace function public.plays_guard() returns trigger
language plpgsql as $$
declare
  la    date := (now() at time zone 'America/Los_Angeles')::date;
  old_n int := 0;
  new_n int := (select count(*) from unnest(new.answers) a where coalesce(a, '') <> '');
  secs  numeric;
  i     int;
begin
  -- A name-only change (renaming, or hiding a name) is allowed on any day; the name filter still applies.
  if tg_op = 'UPDATE' and new.uid = old.uid and new.day = old.day
     and new.answers is not distinct from old.answers and new.cats is not distinct from old.cats
     and new.yards is not distinct from old.yards then
    return new;
  end if;
  if new.day < la - 1 or new.day > la then
    raise exception 'plays: only today''s game can be saved';
  end if;

  if tg_op = 'INSERT' then
    if new_n > 2 then
      raise exception 'plays: answers must be saved one throw at a time';
    end if;
  else
    if new.uid <> old.uid or new.day <> old.day then
      raise exception 'plays: a play can''t be moved';
    end if;
    old_n := (select count(*) from unnest(old.answers) a where coalesce(a, '') <> '');
    for i in 1 .. coalesce(cardinality(old.answers), 0) loop
      if coalesce(old.answers[i], '') <> '' then
        if coalesce(new.answers[i], '') <> old.answers[i]
           or coalesce(new.cats[i], '') <> coalesce(old.cats[i], '') then
          raise exception 'plays: saved answers can''t be changed';
        end if;
      end if;
    end loop;
    secs := extract(epoch from (now() - old.updated_at));
    if new_n - old_n > 1 + floor(secs / 2) then
      raise exception 'plays: answers must be saved one throw at a time';
    end if;
  end if;

  new.updated_at := now();
  return new;
end $$;
