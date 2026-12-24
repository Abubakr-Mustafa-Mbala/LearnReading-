-- 2026-12-24: a student's progress shows on any phone they use (not only the phone that watched)
create policy "student reads own progress" on public.views for select using (student = public.my_student() and (not test or dev = auth.uid()));
