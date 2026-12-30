
-- Lesson books: the study screen (where you stopped, what you've watched, your notes)
alter table public.lb_work add column if not exists watch jsonb not null default '{}'::jsonb;
notify pgrst, 'reload schema';
