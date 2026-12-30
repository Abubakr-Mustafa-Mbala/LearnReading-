
-- Lesson books: a book can be put away for now
alter table public.lb_books add column if not exists hidden boolean not null default false;
notify pgrst, 'reload schema';
