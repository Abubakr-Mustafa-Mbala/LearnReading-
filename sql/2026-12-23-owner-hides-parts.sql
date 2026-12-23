-- Al-Halaqa: the owner can hide parts of an academy (its page, Import a course, Backup, Trash, Rooms, Timetable, Register).
-- settings.hide is the owner's alone: an academy's head can't change it. Safe to run again.
create or replace function public.org_games_owner() returns trigger
language plpgsql security definer set search_path = public as $$
declare k text;
begin
  if not public.is_owner() then
    foreach k in array array['games', 'qa_lock', 'media_paid', 'qa_off_all', 'hide'] loop
      if coalesce(new.settings -> k, 'null'::jsonb) is distinct from coalesce(old.settings -> k, 'null'::jsonb) then
        new.settings := case when old.settings ? k then jsonb_set(coalesce(new.settings, '{}'::jsonb), array[k], old.settings -> k) else coalesce(new.settings, '{}'::jsonb) - k end;
      end if;
    end loop;
    foreach k in array array['mushaf', 'islamic', 'studio'] loop
      if coalesce((new.settings ->> k)::boolean, false) and not coalesce((old.settings ->> k)::boolean, false) then
        new.settings := coalesce(new.settings, '{}'::jsonb) - k;
      end if;
    end loop;
    if coalesce((old.settings ->> 'qa_lock')::boolean, false) and coalesce((new.settings ->> 'qa_off')::boolean, false) is distinct from true then
      new.settings := jsonb_set(new.settings, '{qa_off}', 'true'::jsonb);
    end if;
  end if;
  return new;
end
$$;
