
-- Lesson books: their pictures are in a private store, for the owner only
insert into storage.buckets (id, name, public) values ('lessonbooks', 'lessonbooks', false) on conflict (id) do update set public = false;
drop policy if exists "lesson books owner only" on storage.objects;
create policy "lesson books owner only" on storage.objects for all to authenticated using (bucket_id = 'lessonbooks' and public.is_owner()) with check (bucket_id = 'lessonbooks' and public.is_owner());
