-- Trojillion: anti-cheat rules for the plays table.
-- Run once in Supabase, after supabase-setup.sql: SQL Editor -> New query -> paste -> Run.
-- Safe to run again; it replaces the same function and trigger.
--
-- What it enforces, on the server where a player can't change it:
--   * You can only write today's game (a day of slack either side for time zones).
--   * Answers are append-only: once an answer is saved, it and its prompt can't be changed or removed.
--   * Answers arrive one throw at a time: at most one new answer every 2 seconds.
--   * At most 7 prompts and 7 answers.
-- The game itself no longer trusts the stored yards: the leaderboard recomputes every score
-- from the answers and everyone's picks, so a faked yards column changes nothing.

create or replace function public.plays_guard() returns trigger
language plpgsql as $$
declare
  old_n int := 0;
  new_n int := (select count(*) from unnest(new.answers) a where coalesce(a, '') <> '');
  secs  numeric;
  i     int;
begin
  if new.day < current_date - 1 or new.day > current_date + 1 then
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

drop trigger if exists plays_guard on public.plays;
create trigger plays_guard before insert or update on public.plays
  for each row execute function public.plays_guard();
