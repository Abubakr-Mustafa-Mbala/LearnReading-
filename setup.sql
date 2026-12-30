-- Al-Halaqa: database setup. Paste all of this into Supabase > SQL Editor and tap Run.
-- Safe to run more than once. It never deletes anything.

create table if not exists public.teachers (
  user_id uuid primary key references auth.users(id) on delete cascade,
  created_at timestamptz not null default now()
);

create table if not exists public.lessons (
  id text primary key default gen_random_uuid()::text,
  stage int not null default 1,
  ord int not null default 1,
  title text not null default 'New lesson',
  note text not null default '',
  board text not null default '',
  explain text,
  explain_secs real not null default 0,
  cues jsonb not null default '[]'::jsonb,
  updated_at timestamptz not null default now()
);
-- For projects set up before the teacher's stick existed:
alter table public.lessons add column if not exists cues jsonb not null default '[]'::jsonb;

create table if not exists public.recs (
  id text primary key,
  lesson text not null references public.lessons(id) on delete cascade,
  tile text not null,
  audio text not null,
  secs real not null default 0,
  created_at timestamptz not null default now()
);
create index if not exists recs_lesson_idx on public.recs (lesson);

create table if not exists public.students (
  id text primary key default gen_random_uuid()::text,
  name text not null default 'Student',
  color text not null default '#2E7D5B',
  unlocked text,
  invite text not null unique default replace(gen_random_uuid()::text, '-', ''),
  created_at timestamptz not null default now()
);

create table if not exists public.devices (
  user_id uuid primary key references auth.users(id) on delete cascade,
  student text not null references public.students(id) on delete cascade,
  created_at timestamptz not null default now()
);
create index if not exists devices_student_idx on public.devices (student);

create table if not exists public.msgs (
  id text primary key default gen_random_uuid()::text,
  student text not null references public.students(id) on delete cascade,
  lesson text not null,
  sender text not null check (sender in ('teacher', 'student')),
  kind text not null check (kind in ('voice', 'photo', 'text', 'pass')),
  media text,
  secs real not null default 0,
  body text not null default '',
  hw boolean not null default false,
  point text[] not null default '{}',
  next text,
  seen boolean not null default false,
  cid text unique,
  created_at timestamptz not null default now()
);
create index if not exists msgs_student_time_idx on public.msgs (student, created_at desc);

-- A live class in progress (one row per student while the class is on)
create table if not exists public.live (
  id text primary key references public.students(id) on delete cascade,
  lesson text,
  mode text not null default 'tiles',
  started_at timestamptz not null default now(),
  updated_at timestamptz not null default now()
);

-- Who is who
create or replace function public.is_teacher() returns boolean
language sql stable security definer set search_path = public as $$
  select exists (select 1 from public.teachers where user_id = auth.uid())
$$;

create or replace function public.my_student() returns text
language sql stable security definer set search_path = public as $$
  select student from public.devices where user_id = auth.uid()
$$;

create or replace function public.is_member() returns boolean
language sql stable security definer set search_path = public as $$
  select public.is_teacher() or public.my_student() is not null
$$;

create or replace function public.whoami() returns json
language sql stable security definer set search_path = public as $$
  select json_build_object('teacher', public.is_teacher(), 'student', public.my_student())
$$;

-- The first real (non-anonymous) account to sign in becomes the teacher.
create or replace function public.claim_teacher() returns boolean
language plpgsql security definer set search_path = public as $$
begin
  if auth.uid() is null or coalesce((auth.jwt() ->> 'is_anonymous')::boolean, false) then
    return false;
  end if;
  if public.is_teacher() then
    return true;
  end if;
  if exists (select 1 from public.teachers) then
    return false;
  end if;
  insert into public.teachers (user_id) values (auth.uid());
  return true;
end
$$;

-- A student's phone opens the join link: link this sign-in to that student.
create or replace function public.claim_invite(code text) returns text
language plpgsql security definer set search_path = public as $$
declare
  sid text;
begin
  if auth.uid() is null then
    raise exception 'not signed in';
  end if;
  select id into sid from public.students where invite = code;
  if sid is null then
    raise exception 'invalid invite';
  end if;
  insert into public.devices (user_id, student) values (auth.uid(), sid)
  on conflict (user_id) do update set student = excluded.student, created_at = now();
  return sid;
end
$$;

-- Teacher makes a new join link; the old link and all linked phones stop working.
create or replace function public.reset_invite(sid text) returns text
language plpgsql security definer set search_path = public as $$
declare
  code text := replace(gen_random_uuid()::text, '-', '');
begin
  if not public.is_teacher() then
    raise exception 'teacher only';
  end if;
  update public.students set invite = code where id = sid;
  delete from public.devices where student = sid;
  return code;
end
$$;

grant execute on function public.whoami() to anon, authenticated;
grant execute on function public.claim_teacher() to authenticated;
grant execute on function public.claim_invite(text) to authenticated;
grant execute on function public.reset_invite(text) to authenticated;

-- Row level security
alter table public.teachers enable row level security;
alter table public.lessons enable row level security;
alter table public.recs enable row level security;
alter table public.students enable row level security;
alter table public.devices enable row level security;
alter table public.msgs enable row level security;
alter table public.live enable row level security;

drop policy if exists "teacher sees self" on public.teachers;
create policy "teacher sees self" on public.teachers for select to authenticated using (user_id = auth.uid());

drop policy if exists "members read lessons" on public.lessons;
create policy "members read lessons" on public.lessons for select to authenticated using (public.is_member());
drop policy if exists "teacher writes lessons" on public.lessons;
create policy "teacher writes lessons" on public.lessons for all to authenticated using (public.is_teacher()) with check (public.is_teacher());

drop policy if exists "members read recs" on public.recs;
create policy "members read recs" on public.recs for select to authenticated using (public.is_member());
drop policy if exists "teacher writes recs" on public.recs;
create policy "teacher writes recs" on public.recs for all to authenticated using (public.is_teacher()) with check (public.is_teacher());

drop policy if exists "read students" on public.students;
create policy "read students" on public.students for select to authenticated using (public.is_teacher() or id = public.my_student());
drop policy if exists "teacher writes students" on public.students;
create policy "teacher writes students" on public.students for all to authenticated using (public.is_teacher()) with check (public.is_teacher());

drop policy if exists "teacher manages devices" on public.devices;
create policy "teacher manages devices" on public.devices for all to authenticated using (public.is_teacher()) with check (public.is_teacher());

drop policy if exists "read msgs" on public.msgs;
create policy "read msgs" on public.msgs for select to authenticated using (public.is_teacher() or student = public.my_student());
drop policy if exists "send msgs" on public.msgs;
create policy "send msgs" on public.msgs for insert to authenticated with check (
  public.is_teacher() or (student = public.my_student() and sender = 'student' and kind <> 'pass')
);
drop policy if exists "mark msgs seen" on public.msgs;
create policy "mark msgs seen" on public.msgs for update to authenticated
  using (public.is_teacher() or student = public.my_student())
  with check (public.is_teacher() or student = public.my_student());
drop policy if exists "teacher deletes msgs" on public.msgs;
create policy "teacher deletes msgs" on public.msgs for delete to authenticated using (public.is_teacher());

drop policy if exists "read live" on public.live;
create policy "read live" on public.live for select to authenticated using (public.is_teacher() or id = public.my_student());
drop policy if exists "teacher runs live" on public.live;
create policy "teacher runs live" on public.live for all to authenticated using (public.is_teacher()) with check (public.is_teacher());

-- Messages can only be changed to mark them seen.
revoke update on public.msgs from anon, authenticated;
grant update (seen) on public.msgs to authenticated;

-- Storage for voice notes, recordings and photos (file names are long random codes).
insert into storage.buckets (id, name, public, file_size_limit, allowed_mime_types)
values ('class', 'class', true, 52428800,
  array['audio/webm', 'audio/mp4', 'audio/mpeg', 'audio/ogg', 'audio/wav', 'audio/aac', 'image/jpeg', 'image/png', 'image/webp', 'image/gif', 'video/mp4', 'video/webm', 'video/quicktime'])
on conflict (id) do update set public = excluded.public, file_size_limit = excluded.file_size_limit,
  allowed_mime_types = excluded.allowed_mime_types;

drop policy if exists "class members read files" on storage.objects;
create policy "class members read files" on storage.objects for select to authenticated
  using (bucket_id = 'class' and public.is_member());
drop policy if exists "class members upload files" on storage.objects;
create policy "class members upload files" on storage.objects for insert to authenticated
  with check (bucket_id = 'class' and public.is_member());
drop policy if exists "teacher deletes files" on storage.objects;
create policy "teacher deletes files" on storage.objects for delete to authenticated
  using (bucket_id = 'class' and public.is_teacher());

-- Live updates
do $$
declare t text;
begin
  foreach t in array array['lessons', 'recs', 'students', 'msgs', 'live'] loop
    begin
      execute format('alter publication supabase_realtime add table public.%I', t);
    exception when duplicate_object or undefined_object then null;
    end;
  end loop;
end
$$;

-- The 15 Stage 1 lessons
insert into public.lessons (id, stage, ord, title, board, note) values
  ('s1-01', 1, 1, $q$The alphabet$q$, $q$Aa Bb Cc Dd Ee Ff Gg
Hh Ii Jj Kk Ll Mm Nn
Oo Pp Qq Rr Ss Tt Uu
Vv Ww Xx Yy Zz$q$, $q$A quick check on the order and the letter NAMES. He says he knows these, so keep it short. Record each tile with the letter's name. Point out that big and small letters are the same letter, and that books mostly use the small ones.$q$),
  ('s1-02', 1, 2, $q$Letters have sounds$q$, $q$a b c d e f g
h i j k l m n
o p q r s t u
v w x y z$q$, $q$The big idea of the whole course: every letter has a name and a sound, and reading uses the sound. Record each tile with its SOUND, not its name. Keep c and g hard, as in cup and go. q almost always travels with u and says 'kw'. x at the end of a word says 'ks', as in box.$q$),
  ('s1-03', 1, 3, $q$The five vowels$q$, $q$a e i o u
bag bed sit hot cup$q$, $q$Vowels are the letters that sing, and every English word has at least one. Tell him plainly that English vowels don't always sound like the vowels in our language: the u in cup is not the u in our words. This is the lesson that stops 'kut' for cut. The top row reuses the sounds from lesson 2, so only the five words need recording.$q$),
  ('s1-04', 1, 4, $q$Consonants$q$, $q$b c d f g h j
k l m n p q r
s t v w x y z$q$, $q$The other 21 letters. They can't make a word on their own; they need a vowel beside them. These tiles reuse the sounds you recorded in lesson 2, so there's nothing new to record. Mention y: at the start of a word it's a consonant, as in yes.$q$),
  ('s1-05', 1, 5, $q$Joining sounds, part 1$q$, $q$ba be bi bo bu
da de di do du
fa fe fi fo fu
ha he hi ho hu
ja je ji jo ju
ka ke ki ko ku
la le li lo lu
ma me mi mo mu
na ne ni no nu$q$, $q$Consonant plus vowel, joined, exactly the way we learned. Use the English vowel sounds from lesson 3. These are pieces of words, not words. A few look like real words (he, me, no, do); real words follow other rules we'll meet later, so treat these as pieces for now. Good homework: copy the chart into his book.$q$),
  ('s1-06', 1, 6, $q$Joining sounds, part 2$q$, $q$pa pe pi po pu
ra re ri ro ru
sa se si so su
ta te ti to tu
va ve vi vo vu
wa we wi wo wu
ya ye yi yo yu
za ze zi zo zu
ca co cu
ga go gu$q$, $q$Same chart, the rest of the consonants. c and g only join with a, o and u here on purpose: before e and i they usually change their sound, and that's a rule for later. Same warning as part 1: so, to, we and go are pieces here, not the real words.$q$),
  ('s1-07', 1, 7, $q$Words with a$q$, $q$bag cab dad fan
gas ham jam lab
man map tax van$q$, $q$Three sounds joined into a word: b-a-g, bag. Have him say each sound, then say them faster until it becomes the word. Every word here follows rules he already has, so there's nothing to memorise.$q$),
  ('s1-08', 1, 8, $q$Words with e$q$, $q$bed beg jet leg
men net pen red
set ten wet yes$q$, $q$Same method with e. Watch that he keeps e different from i: bed, not bid.$q$),
  ('s1-09', 1, 9, $q$Words with i$q$, $q$big bin dig fix
hit kid lip mix
pin six tin win$q$, $q$Same method with i. x at the end says 'ks' (fix, mix, six).$q$),
  ('s1-10', 1, 10, $q$Words with o$q$, $q$box cot dog hot
job jog lot mop
not pot rod top$q$, $q$Same method with o.$q$),
  ('s1-11', 1, 11, $q$Words with u$q$, $q$bus bug cup cut
fun gum hut jug
mud nut run sun$q$, $q$Same method with u, the vowel behind the 'kut' problem, so go slowly. Worth warning him that a small group of words breaks this (put, push, pull, full, bush). Don't teach them yet; just tell him they exist, so a surprise later doesn't make him doubt the rule.$q$),
  ('s1-12', 1, 12, $q$Change the vowel$q$, $q$bat bet bit but
hat hit hot hut
bag beg big bug
pan pen pin
sat set sit
cat cot cut
tap tip top
fan fin fun
ham him hum$q$, $q$Only the vowel changes in each row. Read across slowly and make every vowel sound clearly different. This is the drill that stops him reading every u like the u in our language. Most of these words already have recordings from lessons 7 to 11.$q$),
  ('s1-13', 1, 13, $q$Change one letter$q$, $q$cat hat mat rat sat
can pan man fan van
pet net jet wet set
pig big dig wig fig
hot pot not lot dot
sun run fun bun
cat cap cup pup pop top tip tin$q$, $q$Playing with letters, like we did in class: change the first letter, then the last, then the middle. The last row is a chain; each word changes one letter from the word before it. Good homework: build his own chain in his book and read it to you.$q$),
  ('s1-14', 1, 14, $q$Two consonants together$q$, $q$stop step spin swim
flag frog drum trip
plan glad club slip
hand lamp milk jump
best desk list tent$q$, $q$Two consonants side by side: each keeps its own sound, just said quickly together, s-t-o-p. The first three rows have them at the start, the last two at the end. (Pairs that make a brand-new sound, like sh, ch and th, are a rule for later.)$q$),
  ('s1-15', 1, 15, $q$First sentences$q$, $q$the a I is to
I can fix the van.
Sam got a job.
The bus is red.
I got ten cups.
Tom and Pat run to the bus.$q$, $q$Five small words to know by sight for now: the, a, I, is, to. Tell him they don't follow the rules yet and we'll explain them later. Re-record 'a' and 'to' in this lesson: the ones reused from earlier are the letter sound and the sound piece, not the words. Then real sentences using only what he's learned. Record each sentence at a natural speed and have him read them to you.$q$)
on conflict (id) do nothing;

-- Version 3: homework, spelling and tests travel as messages.
alter table public.msgs drop constraint if exists msgs_kind_check;
alter table public.msgs add constraint msgs_kind_check check (kind in ('voice', 'photo', 'text', 'pass', 'hw', 'hwans', 'hwmark'));
drop policy if exists "send msgs" on public.msgs;
create policy "send msgs" on public.msgs for insert to authenticated with check (
  public.is_teacher() or (student = public.my_student() and sender = 'student' and kind in ('voice', 'photo', 'text', 'hwans'))
);
-- languages: each student has one; recordings and explanations belong to one ("en" is English)
alter table public.students add column if not exists lang text not null default 'en';
alter table public.recs add column if not exists lang text not null default 'en';
create table if not exists public.explains (
  id text primary key,
  lesson text not null,
  lang text not null,
  explain text,
  explain_secs real not null default 0,
  cues jsonb not null default '[]'::jsonb,
  updated_at timestamptz not null default now()
);
alter table public.explains enable row level security;
drop policy if exists "members read explains" on public.explains;
create policy "members read explains" on public.explains for select to authenticated using (public.is_member());
drop policy if exists "teacher writes explains" on public.explains;
create policy "teacher writes explains" on public.explains for all to authenticated using (public.is_teacher()) with check (public.is_teacher());
do $$
begin
  alter publication supabase_realtime add table public.explains;
exception when duplicate_object or undefined_object then null;
end
$$;

-- phone notifications: each phone's push address; who may notify whom is decided here
create table if not exists public.push_subs (
  endpoint text primary key,
  user_id uuid not null default auth.uid(),
  student text,
  p256dh text not null,
  auth text not null,
  created_at timestamptz not null default now()
);
alter table public.push_subs enable row level security;
drop policy if exists "own push subs" on public.push_subs;
create policy "own push subs" on public.push_subs for all to authenticated
  using (user_id = auth.uid())
  with check (user_id = auth.uid() and ((student is null and public.is_teacher()) or student = public.my_student()));
create or replace function public.push_targets(p_to text, p_student text)
returns table (endpoint text, p256dh text, auth text) language sql stable security definer set search_path = public as $$
  select s.endpoint, s.p256dh, s.auth from public.push_subs s
  where (p_to = 'teacher' and public.my_student() is not null and s.student is null)
     or (p_to = 'student' and public.is_teacher() and s.student = p_student);
$$;
revoke all on function public.push_targets(text, text) from public;
grant execute on function public.push_targets(text, text) to authenticated;
create or replace function public.push_gone(p_endpoint text) returns void language sql security definer set search_path = public as $$
  delete from public.push_subs where endpoint = p_endpoint;
$$;
revoke all on function public.push_gone(text) from public;
grant execute on function public.push_gone(text) to authenticated;

-- games only when the teacher allows them
alter table public.students add column if not exists games boolean not null default false;

-- Version 8: a private class. Once your teacher account exists, nobody else can make an account here.
-- Students still come in only through the join link you give them.
create or replace function public.has_teacher() returns boolean
language sql stable security definer set search_path = public as $$
  select exists (select 1 from public.teachers)
$$;
grant execute on function public.has_teacher() to anon, authenticated;
create or replace function public.private_signups() returns trigger
language plpgsql security definer set search_path = public as $$
begin
  if coalesce(new.is_anonymous, false) then
    return new;   -- a student's phone opening a join link (it gets nothing until the link is checked)
  end if;
  if exists (select 1 from public.teachers) then
    raise exception 'This class is private. Ask the teacher for a join link.';
  end if;
  return new;
end
$$;
drop trigger if exists private_signups on auth.users;
create trigger private_signups before insert on auth.users for each row execute function public.private_signups();

-- Version 9: your audience's anonymous questions (from your ask page). Anyone can send one; only you can read them.
create table if not exists public.asks (
  id uuid primary key default gen_random_uuid(),
  body text not null check (char_length(body) between 1 and 600),
  kind text not null default 'question' check (kind in ('question', 'news', 'confession')),
  used boolean not null default false,
  created_at timestamptz not null default now()
);
alter table public.asks enable row level security;
drop policy if exists "anyone asks" on public.asks;
create policy "anyone asks" on public.asks for insert to anon, authenticated with check (used = false);
drop policy if exists "teacher reads asks" on public.asks;
create policy "teacher reads asks" on public.asks for select to authenticated using (public.is_teacher());
drop policy if exists "teacher tidies asks" on public.asks;
create policy "teacher tidies asks" on public.asks for update to authenticated using (public.is_teacher()) with check (public.is_teacher());
drop policy if exists "teacher deletes asks" on public.asks;
create policy "teacher deletes asks" on public.asks for delete to authenticated using (public.is_teacher());
grant insert on public.asks to anon;
grant select, insert, update, delete on public.asks to authenticated;

-- Version 10: what each student did (opened a lesson, how much they heard, where they skipped, when they came back,
-- homework and games), and your own test phone kept out of it: nothing it does counts, and it never notifies you.
alter table public.devices add column if not exists test boolean not null default false;
alter table public.devices add column if not exists label text not null default '';
alter table public.devices add column if not exists seen_at timestamptz not null default now();
create table if not exists public.test_invites (
  student text primary key references public.students(id) on delete cascade,
  code text not null unique default replace(gen_random_uuid()::text, '-', '')
);
alter table public.test_invites enable row level security;
drop policy if exists "teacher test links" on public.test_invites;
create policy "teacher test links" on public.test_invites for all to authenticated using (public.is_teacher()) with check (public.is_teacher());
grant select, insert, update, delete on public.test_invites to authenticated;
create or replace function public.test_link(sid text) returns text
language plpgsql security definer set search_path = public as $$
declare c text;
begin
  if not public.is_teacher() then raise exception 'teacher only'; end if;
  insert into public.test_invites (student) values (sid) on conflict (student) do nothing;
  select code into c from public.test_invites where student = sid;
  return c;
end
$$;
revoke all on function public.test_link(text) from public;
grant execute on function public.test_link(text) to authenticated;
create or replace function public.my_test() returns boolean
language sql stable security definer set search_path = public as $$
  select coalesce((select test from public.devices where user_id = auth.uid()), false)
$$;
grant execute on function public.my_test() to authenticated;
create or replace function public.whoami() returns json
language sql stable security definer set search_path = public as $$
  select json_build_object('teacher', public.is_teacher(), 'student', public.my_student(), 'test', public.my_test())
$$;
create or replace function public.claim_invite(code text) returns text
language plpgsql security definer set search_path = public as $$
declare
  sid text;
  is_test boolean := false;
begin
  if auth.uid() is null then
    raise exception 'not signed in';
  end if;
  select id into sid from public.students where invite = code;
  if sid is null then
    select student into sid from public.test_invites t where t.code = claim_invite.code;
    is_test := sid is not null;
  end if;
  if sid is null then
    raise exception 'invalid invite';
  end if;
  insert into public.devices (user_id, student, test) values (auth.uid(), sid, is_test)
  on conflict (user_id) do update set student = excluded.student, test = excluded.test, created_at = now();
  return sid;
end
$$;
create or replace function public.reset_invite(sid text) returns text
language plpgsql security definer set search_path = public as $$
declare
  code text := replace(gen_random_uuid()::text, '-', '');
begin
  if not public.is_teacher() then
    raise exception 'teacher only';
  end if;
  update public.students set invite = code where id = sid;
  delete from public.devices where student = sid and not test;   -- your own test phone stays in
  return code;
end
$$;
-- a phone says what it is (for your list of phones on a link) and when it was last used
create or replace function public.device_hello(p_label text) returns void
language sql security definer set search_path = public as $$
  update public.devices set label = left(coalesce(p_label, ''), 80), seen_at = now() where user_id = auth.uid();
$$;
revoke all on function public.device_hello(text) from public;
grant execute on function public.device_hello(text) to authenticated;
create table if not exists public.views (
  id text primary key,
  student text not null references public.students(id) on delete cascade,
  lesson text not null,
  kind text not null default 'lesson' check (kind in ('lesson', 'hw', 'game')),
  ref text,
  dev uuid not null default auth.uid(),
  test boolean not null default false,
  opened_at timestamptz not null default now(),
  updated_at timestamptz not null default now(),
  secs real not null default 0,
  dur real not null default 0,
  watched jsonb not null default '[]'::jsonb,
  jumps jsonb not null default '[]'::jsonb
);
create index if not exists views_student_idx on public.views (student, opened_at desc);
alter table public.views enable row level security;
drop policy if exists "read views" on public.views;
create policy "read views" on public.views for select to authenticated using (public.is_teacher() or dev = auth.uid());
drop policy if exists "student logs views" on public.views;
create policy "student logs views" on public.views for insert to authenticated with check (student = public.my_student() and dev = auth.uid());
drop policy if exists "student updates views" on public.views;
create policy "student updates views" on public.views for update to authenticated using (dev = auth.uid()) with check (student = public.my_student() and dev = auth.uid());
drop policy if exists "teacher deletes views" on public.views;
create policy "teacher deletes views" on public.views for delete to authenticated using (public.is_teacher());
grant select, insert, update, delete on public.views to authenticated;
create or replace function public.views_mark() returns trigger
language plpgsql security definer set search_path = public as $$
begin
  new.test := coalesce((select test from public.devices where user_id = new.dev), false);
  new.updated_at := now();
  if tg_op = 'UPDATE' then new.opened_at := old.opened_at; end if;
  return new;
end
$$;
drop trigger if exists views_mark on public.views;
create trigger views_mark before insert or update on public.views for each row execute function public.views_mark();
-- messages from your test phone (questions, homework) are marked too
alter table public.msgs add column if not exists dev uuid default auth.uid();
alter table public.msgs add column if not exists test boolean not null default false;
create or replace function public.msgs_mark() returns trigger
language plpgsql security definer set search_path = public as $$
begin
  new.dev := auth.uid();
  new.test := new.sender = 'student' and coalesce((select test from public.devices where user_id = auth.uid()), false);
  return new;
end
$$;
drop trigger if exists msgs_mark on public.msgs;
create trigger msgs_mark before insert on public.msgs for each row execute function public.msgs_mark();
-- you switch a phone to "my test phone" (or back): what it already did follows
create or replace function public.devices_test_follow() returns trigger
language plpgsql security definer set search_path = public as $$
begin
  if new.test is distinct from old.test then
    update public.views set test = new.test where dev = new.user_id;
    update public.msgs set test = new.test where dev = new.user_id and sender = 'student';
  end if;
  return new;
end
$$;
drop trigger if exists devices_test_follow on public.devices;
create trigger devices_test_follow after update on public.devices for each row execute function public.devices_test_follow();
-- notifications: a test phone never buzzes you
create or replace function public.push_targets(p_to text, p_student text)
returns table (endpoint text, p256dh text, auth text) language sql stable security definer set search_path = public as $$
  select s.endpoint, s.p256dh, s.auth from public.push_subs s
  where (p_to = 'teacher' and public.my_student() is not null and not public.my_test() and s.student is null)
     or (p_to = 'student' and public.is_teacher() and s.student = p_student);
$$;
do $$
begin
  alter publication supabase_realtime add table public.views;
exception when duplicate_object or undefined_object then null;
end
$$;

-- Version 11: the Arabic class. Its own students and links, your own Arabic lessons (built from the Fusha lesson bank
-- or written by you), the words you want each student to learn, and who has learned them.
alter table public.students add column if not exists course text not null default 'read';
alter table public.students drop constraint if exists students_course_check;
do $$ begin if not exists (select 1 from public.students where course not in ('read', 'ar')) then alter table public.students add constraint students_course_check check (course in ('read', 'ar')); end if; end $$;   -- (taken off again further down, once academies have their own classes)
create or replace function public.ar_me() returns text
language sql stable security definer set search_path = public as $$
  select case when public.is_teacher() then 'teacher' when public.my_test() then 'test-' || public.my_student() else public.my_student() end
$$;
grant execute on function public.ar_me() to authenticated;
update storage.buckets set allowed_mime_types = array['audio/webm', 'audio/mp4', 'audio/mpeg', 'audio/ogg', 'audio/wav', 'audio/aac', 'image/jpeg', 'image/png', 'image/webp', 'image/gif', 'video/mp4', 'video/webm', 'video/quicktime', 'application/pdf']
  where id = 'class';
-- your Arabic lessons, in your order: each one is a few concepts (a board, a title, your notes), the words to learn, your recording
create table if not exists public.ar_lessons (
  id text primary key default 'a' || replace(gen_random_uuid()::text, '-', ''),
  ord real not null default 0,
  title text not null default 'New lesson',
  pages jsonb not null default '[]'::jsonb,
  words jsonb not null default '[]'::jsonb,
  src text[] not null default '{}',
  explain text,
  explain_secs real not null default 0,
  cues jsonb not null default '[]'::jsonb,
  updated_at timestamptz not null default now()
);
alter table public.ar_lessons enable row level security;
drop policy if exists "class reads arabic lessons" on public.ar_lessons;
create policy "class reads arabic lessons" on public.ar_lessons for select to authenticated using (public.is_member());
drop policy if exists "teacher writes arabic lessons" on public.ar_lessons;
create policy "teacher writes arabic lessons" on public.ar_lessons for all to authenticated using (public.is_teacher()) with check (public.is_teacher());
grant select, insert, update, delete on public.ar_lessons to authenticated;
alter table public.ar_lessons add column if not exists summary text not null default '';
-- each student's own notebook, one page per lesson: they write it, you can read it
create table if not exists public.ar_notes (
  user_id text not null, lesson_id text not null, body text not null default '', updated_at timestamptz not null default now(), primary key (user_id, lesson_id));
alter table public.ar_notes enable row level security;
drop policy if exists "own notebook" on public.ar_notes;
create policy "own notebook" on public.ar_notes for all to authenticated using (user_id = public.ar_me() or public.is_teacher()) with check (user_id = public.ar_me());
grant select, insert, update, delete on public.ar_notes to authenticated;
-- words each student has got right: in your exercises and tests (and the lesson practice)
create table if not exists public.ar_words (
  user_id text not null, word text not null, ok int not null default 0, bad int not null default 0,
  last_ok date, learned_at timestamptz, updated_at timestamptz not null default now(), primary key (user_id, word));
alter table public.ar_words enable row level security;
drop policy if exists "own words" on public.ar_words;
create policy "own words" on public.ar_words for all to authenticated using (user_id = public.ar_me() or public.is_teacher()) with check (user_id = public.ar_me() or public.is_teacher());
grant select, insert, update, delete on public.ar_words to authenticated;
do $$
begin
  alter publication supabase_realtime add table public.ar_lessons;
exception when duplicate_object or undefined_object then null;
end
$$;

-- books: a real book, its pages exactly as printed (and the PDF to download), to teach from and for students to read
create table if not exists public.books (
  id text primary key default 'b' || replace(gen_random_uuid()::text, '-', ''),
  course text not null default 'ar',
  ord real not null default 0,
  title text not null default 'Book',
  pages jsonb not null default '[]'::jsonb,
  file text,
  shared boolean not null default false,
  updated_at timestamptz not null default now()
);
alter table public.books enable row level security;
drop policy if exists "class reads shared books" on public.books;
create policy "class reads shared books" on public.books for select to authenticated using (
  public.is_teacher() or (shared and public.is_member() and course = coalesce((select st.course from public.students st where st.id = public.my_student()), 'read')));
drop policy if exists "teacher writes books" on public.books;
create policy "teacher writes books" on public.books for all to authenticated using (public.is_teacher()) with check (public.is_teacher());
grant select, insert, update, delete on public.books to authenticated;
do $$
begin
  alter publication supabase_realtime add table public.books;
exception when duplicate_object or undefined_object then null;
end
$$;

-- Version 13: academies. Other teachers and schools you invite bring their own students, classes, books and looks.
-- Each academy sees only its own things; their students see only their own class. You (the owner) can look inside any of them.
create table if not exists public.orgs (
  id text primary key default 'o' || replace(gen_random_uuid()::text, '-', ''),
  name text not null default 'Academy',
  theme jsonb not null default '{}'::jsonb,
  active boolean not null default true,
  created_at timestamptz not null default now()
);
insert into public.orgs (id, name) values ('main', 'My classes') on conflict (id) do nothing;
create table if not exists public.staff (
  user_id uuid primary key references auth.users(id) on delete cascade,
  org text not null references public.orgs(id) on delete cascade,
  role text not null default 'teacher' check (role in ('head', 'teacher')),
  name text not null default '',
  email text not null default '',
  created_at timestamptz not null default now()
);
create table if not exists public.org_invites (
  code text primary key default replace(gen_random_uuid()::text, '-', ''),
  org text not null references public.orgs(id) on delete cascade,
  role text not null default 'teacher' check (role in ('head', 'teacher')),
  made_by uuid default auth.uid(),
  used_by uuid,
  used_at timestamptz,
  created_at timestamptz not null default now()
);
-- an academy's classes, under their subjects (Aqidah, Arabic, Maths…): each with its language and its own look
create table if not exists public.classes (
  id text primary key default 'c' || replace(gen_random_uuid()::text, '-', ''),
  org text not null references public.orgs(id) on delete cascade,
  subject text not null default '',
  name text not null default 'Class',
  ord real not null default 0,
  lang text not null default 'en',
  look jsonb not null default '{}'::jsonb,
  created_at timestamptz not null default now()
);
-- every class thing belongs to one academy ("main" is yours)
do $$
declare t text;
begin
  foreach t in array array['lessons', 'recs', 'explains', 'students', 'msgs', 'live', 'views', 'devices', 'test_invites', 'ar_lessons', 'ar_notes', 'ar_words', 'books', 'push_subs'] loop
    execute format('alter table public.%I add column if not exists org text not null default %L', t, 'main');
    execute format('create index if not exists %I on public.%I (org)', t || '_org_idx', t);
  end loop;
end
$$;
alter table public.students drop constraint if exists students_course_check;
alter table public.ar_lessons add column if not exists course text not null default 'ar';
alter table public.ar_lessons add column if not exists nb jsonb not null default '[]'::jsonb;
alter table public.lessons add column if not exists nb jsonb not null default '[]'::jsonb;
alter table public.books add column if not exists kind text not null default 'book';

-- who is who
create or replace function public.is_owner() returns boolean
language sql stable security definer set search_path = public as $$
  select exists (select 1 from public.teachers where user_id = auth.uid())
$$;
create or replace function public.staff_org() returns text
language sql stable security definer set search_path = public as $$
  select org from public.staff where user_id = auth.uid()
$$;
create or replace function public.staff_head() returns boolean
language sql stable security definer set search_path = public as $$
  select coalesce((select role = 'head' from public.staff where user_id = auth.uid()), false)
$$;
create or replace function public.student_org(sid text) returns text
language sql stable security definer set search_path = public as $$
  select org from public.students where id = sid
$$;
create or replace function public.my_org() returns text
language sql stable security definer set search_path = public as $$
  select coalesce(public.staff_org(), case when public.is_owner() then 'main' end, public.student_org(public.my_student()))
$$;
create or replace function public.can_teach(o text) returns boolean
language sql stable security definer set search_path = public as $$
  select public.is_owner() or (o is not null and o = public.staff_org())
$$;
create or replace function public.in_org(o text) returns boolean
language sql stable security definer set search_path = public as $$
  select public.can_teach(o) or (o is not null and o = public.student_org(public.my_student()))
$$;
-- "the teacher" now means anyone who teaches here: you, or an academy's staff (each only in their own academy)
create or replace function public.is_teacher() returns boolean
language sql stable security definer set search_path = public as $$
  select public.is_owner() or public.staff_org() is not null
$$;
create or replace function public.is_member() returns boolean
language sql stable security definer set search_path = public as $$
  select public.is_teacher() or public.my_student() is not null
$$;
grant execute on function public.is_owner() to authenticated;
grant execute on function public.my_org() to authenticated;
grant execute on function public.can_teach(text) to authenticated;
grant execute on function public.in_org(text) to authenticated;
create or replace function public.whoami() returns json
language sql stable security definer set search_path = public as $$
  select json_build_object('teacher', public.is_teacher(), 'owner', public.is_owner(), 'org', public.my_org(),
    'head', public.is_owner() or public.staff_head(), 'student', public.my_student(), 'test', public.my_test())
$$;
grant execute on function public.whoami() to anon, authenticated;

-- new rows land in the right academy: content in the teacher's own, anything about a student in that student's
do $$
declare t text;
begin
  foreach t in array array['lessons', 'recs', 'explains', 'students', 'ar_lessons', 'books', 'classes'] loop
    execute format('alter table public.%I alter column org set default coalesce(public.my_org(), %L)', t, 'main');
  end loop;
end
$$;
create or replace function public.org_from_student() returns trigger
language plpgsql security definer set search_path = public as $$
declare j jsonb := to_jsonb(new); sid text;
begin
  sid := case tg_table_name when 'live' then j ->> 'id' when 'ar_notes' then regexp_replace(j ->> 'user_id', '^test-', '') when 'ar_words' then regexp_replace(j ->> 'user_id', '^test-', '') else j ->> 'student' end;
  new.org := coalesce(public.student_org(sid), case when tg_table_name in ('ar_notes', 'ar_words') then public.my_org() end, new.org, 'main');
  return new;
end
$$;
do $$
declare t text;
begin
  foreach t in array array['msgs', 'live', 'views', 'devices', 'test_invites', 'ar_notes', 'ar_words'] loop
    execute format('drop trigger if exists org_from_student on public.%I', t);
    execute format('create trigger org_from_student before insert on public.%I for each row execute function public.org_from_student()', t);
  end loop;
end
$$;
-- a student moved into another academy is impossible: their org never changes once made
create or replace function public.org_stays() returns trigger
language plpgsql as $$
begin
  if new.org is distinct from old.org and not public.is_owner() then new.org := old.org; end if;
  return new;
end
$$;
do $$
declare t text;
begin
  foreach t in array array['lessons', 'recs', 'explains', 'students', 'ar_lessons', 'books', 'classes', 'msgs', 'live', 'views'] loop
    execute format('drop trigger if exists org_stays on public.%I', t);
    execute format('create trigger org_stays before update on public.%I for each row execute function public.org_stays()', t);
  end loop;
end
$$;
-- the teacher's own word list (when they try the practice) is kept per academy
create or replace function public.ar_me() returns text
language sql stable security definer set search_path = public as $$
  select case when public.is_owner() then 'teacher' when public.staff_org() is not null then 'teacher-' || public.staff_org()
    when public.my_test() then 'test-' || public.my_student() else public.my_student() end
$$;

-- row level security: each academy only ever reaches its own rows
alter table public.orgs enable row level security;
alter table public.staff enable row level security;
alter table public.org_invites enable row level security;
alter table public.classes enable row level security;
grant select, insert, update, delete on public.orgs, public.staff, public.org_invites, public.classes to authenticated;
drop policy if exists "see own academy" on public.orgs;
create policy "see own academy" on public.orgs for select to authenticated using (public.is_owner() or id = public.my_org());
drop policy if exists "owner makes academies" on public.orgs;
create policy "owner makes academies" on public.orgs for insert to authenticated with check (public.is_owner());
drop policy if exists "heads style academy" on public.orgs;
create policy "heads style academy" on public.orgs for update to authenticated using (public.is_owner() or (id = public.staff_org() and public.staff_head())) with check (public.is_owner() or (id = public.staff_org() and public.staff_head()));
drop policy if exists "owner removes academies" on public.orgs;
create policy "owner removes academies" on public.orgs for delete to authenticated using (public.is_owner() and id <> 'main');
drop policy if exists "see staff" on public.staff;
create policy "see staff" on public.staff for select to authenticated using (public.is_owner() or org = public.staff_org());
drop policy if exists "heads manage staff" on public.staff;
create policy "heads manage staff" on public.staff for delete to authenticated using (public.is_owner() or (org = public.staff_org() and public.staff_head() and user_id <> auth.uid()));
drop policy if exists "staff names" on public.staff;
create policy "staff names" on public.staff for update to authenticated using (user_id = auth.uid()) with check (user_id = auth.uid());
revoke update on public.staff from authenticated;
grant update (name) on public.staff to authenticated;
drop policy if exists "heads see invites" on public.org_invites;
create policy "heads see invites" on public.org_invites for select to authenticated using (public.is_owner() or (org = public.staff_org() and public.staff_head()));
drop policy if exists "heads drop invites" on public.org_invites;
create policy "heads drop invites" on public.org_invites for delete to authenticated using (public.is_owner() or (org = public.staff_org() and public.staff_head()));
drop policy if exists "read classes" on public.classes;
create policy "read classes" on public.classes for select to authenticated using (public.in_org(org));
drop policy if exists "teachers write classes" on public.classes;
create policy "teachers write classes" on public.classes for all to authenticated using (public.can_teach(org)) with check (public.can_teach(org));

drop policy if exists "members read lessons" on public.lessons;
create policy "members read lessons" on public.lessons for select to authenticated using (public.in_org(org));
drop policy if exists "teacher writes lessons" on public.lessons;
create policy "teacher writes lessons" on public.lessons for all to authenticated using (public.can_teach(org)) with check (public.can_teach(org));
drop policy if exists "members read recs" on public.recs;
create policy "members read recs" on public.recs for select to authenticated using (public.in_org(org));
drop policy if exists "teacher writes recs" on public.recs;
create policy "teacher writes recs" on public.recs for all to authenticated using (public.can_teach(org)) with check (public.can_teach(org));
drop policy if exists "members read explains" on public.explains;
create policy "members read explains" on public.explains for select to authenticated using (public.in_org(org));
drop policy if exists "teacher writes explains" on public.explains;
create policy "teacher writes explains" on public.explains for all to authenticated using (public.can_teach(org)) with check (public.can_teach(org));
drop policy if exists "read students" on public.students;
create policy "read students" on public.students for select to authenticated using (public.can_teach(org) or id = public.my_student());
drop policy if exists "teacher writes students" on public.students;
create policy "teacher writes students" on public.students for all to authenticated using (public.can_teach(org)) with check (public.can_teach(org));
drop policy if exists "teacher manages devices" on public.devices;
create policy "teacher manages devices" on public.devices for all to authenticated using (public.can_teach(public.student_org(student))) with check (public.can_teach(public.student_org(student)));
drop policy if exists "read msgs" on public.msgs;
create policy "read msgs" on public.msgs for select to authenticated using (public.can_teach(org) or student = public.my_student());
drop policy if exists "send msgs" on public.msgs;
create policy "send msgs" on public.msgs for insert to authenticated with check (
  public.can_teach(public.student_org(student)) or (student = public.my_student() and sender = 'student' and (kind in ('voice', 'photo', 'text', 'hwans') or (kind = 'demo' and public.my_test())))
);
drop policy if exists "mark msgs seen" on public.msgs;
create policy "mark msgs seen" on public.msgs for update to authenticated
  using (public.can_teach(org) or student = public.my_student())
  with check (public.can_teach(org) or student = public.my_student());
drop policy if exists "teacher deletes msgs" on public.msgs;
create policy "teacher deletes msgs" on public.msgs for delete to authenticated using (public.can_teach(org));
alter table public.msgs drop constraint if exists msgs_kind_check;
alter table public.msgs add constraint msgs_kind_check check (kind in ('voice', 'photo', 'text', 'pass', 'hw', 'hwans', 'hwmark', 'demo'));
drop policy if exists "read live" on public.live;
create policy "read live" on public.live for select to authenticated using (public.can_teach(org) or id = public.my_student());
drop policy if exists "teacher runs live" on public.live;
create policy "teacher runs live" on public.live for all to authenticated using (public.can_teach(public.student_org(id))) with check (public.can_teach(public.student_org(id)));
drop policy if exists "read views" on public.views;
create policy "read views" on public.views for select to authenticated using (public.can_teach(org) or dev = auth.uid());
drop policy if exists "teacher deletes views" on public.views;
create policy "teacher deletes views" on public.views for delete to authenticated using (public.can_teach(org));
drop policy if exists "teacher test links" on public.test_invites;
create policy "teacher test links" on public.test_invites for all to authenticated using (public.can_teach(public.student_org(student))) with check (public.can_teach(public.student_org(student)));
drop policy if exists "class reads arabic lessons" on public.ar_lessons;
create policy "class reads arabic lessons" on public.ar_lessons for select to authenticated using (public.in_org(org));
drop policy if exists "teacher writes arabic lessons" on public.ar_lessons;
create policy "teacher writes arabic lessons" on public.ar_lessons for all to authenticated using (public.can_teach(org)) with check (public.can_teach(org));
drop policy if exists "own notebook" on public.ar_notes;
create policy "own notebook" on public.ar_notes for all to authenticated using (user_id = public.ar_me() or public.can_teach(org)) with check (user_id = public.ar_me());
drop policy if exists "own words" on public.ar_words;
create policy "own words" on public.ar_words for all to authenticated using (user_id = public.ar_me() or public.can_teach(org)) with check (user_id = public.ar_me() or public.can_teach(public.student_org(regexp_replace(user_id, '^test-', ''))));
drop policy if exists "class reads shared books" on public.books;
create policy "class reads shared books" on public.books for select to authenticated using (
  public.can_teach(org) or (shared and org = public.student_org(public.my_student()) and course = coalesce((select st.course from public.students st where st.id = public.my_student()), 'read')));
drop policy if exists "teacher writes books" on public.books;
create policy "teacher writes books" on public.books for all to authenticated using (public.can_teach(org)) with check (public.can_teach(org));
-- your audience's questions stay yours alone
drop policy if exists "teacher reads asks" on public.asks;
create policy "teacher reads asks" on public.asks for select to authenticated using (public.is_owner());
drop policy if exists "teacher tidies asks" on public.asks;
create policy "teacher tidies asks" on public.asks for update to authenticated using (public.is_owner()) with check (public.is_owner());
drop policy if exists "teacher deletes asks" on public.asks;
create policy "teacher deletes asks" on public.asks for delete to authenticated using (public.is_owner());
-- files: anyone in a class may upload; only the one who put a file there (or you) may delete it
drop policy if exists "teacher deletes files" on storage.objects;
create policy "teacher deletes files" on storage.objects for delete to authenticated
  using (bucket_id = 'class' and (public.is_owner() or (public.is_teacher() and owner = auth.uid())));
-- notifications: a student buzzes their own academy's teachers; teachers buzz only their own students
alter table public.push_subs alter column org set default coalesce(public.my_org(), 'main');
drop policy if exists "own push subs" on public.push_subs;
create policy "own push subs" on public.push_subs for all to authenticated
  using (user_id = auth.uid())
  with check (user_id = auth.uid() and ((student is null and public.is_teacher()) or student = public.my_student()));
create or replace function public.push_targets(p_to text, p_student text)
returns table (endpoint text, p256dh text, auth text) language sql stable security definer set search_path = public as $$
  select s.endpoint, s.p256dh, s.auth from public.push_subs s
  where (p_to = 'teacher' and public.my_student() is not null and not public.my_test() and s.student is null and s.org = public.my_org())
     or (p_to = 'student' and public.can_teach(public.student_org(p_student)) and s.student = p_student);
$$;
-- your test phone and a student's link: only for that student's own teachers
create or replace function public.test_link(sid text) returns text
language plpgsql security definer set search_path = public as $$
declare c text;
begin
  if not public.can_teach(public.student_org(sid)) then raise exception 'teacher only'; end if;
  insert into public.test_invites (student) values (sid) on conflict (student) do nothing;
  select code into c from public.test_invites where student = sid;
  return c;
end
$$;
create or replace function public.reset_invite(sid text) returns text
language plpgsql security definer set search_path = public as $$
declare
  code text := replace(gen_random_uuid()::text, '-', '');
begin
  if not public.can_teach(public.student_org(sid)) then
    raise exception 'teacher only';
  end if;
  update public.students set invite = code where id = sid;
  delete from public.devices where student = sid and not test;
  return code;
end
$$;

-- only people you (or an academy's head) invite can make an account: nobody else
create or replace function public.private_signups() returns trigger
language plpgsql security definer set search_path = public as $$
begin
  if coalesce(new.is_anonymous, false) then
    return new;   -- a student's phone opening a join link (it gets nothing until the link is checked)
  end if;
  if not exists (select 1 from public.teachers) then
    return new;   -- the very first account: you
  end if;
  if exists (select 1 from public.org_invites i where i.code = coalesce(new.raw_user_meta_data ->> 'invite', '') and i.used_by is null) then
    return new;   -- someone with an academy invite
  end if;
  raise exception 'This class is private. Ask the teacher for a join link.';
end
$$;
-- you make an academy; its head gets a private link to make their account
create or replace function public.new_academy(p_name text) returns json
language plpgsql security definer set search_path = public as $$
declare o text; c text;
begin
  if not public.is_owner() then raise exception 'owner only'; end if;
  insert into public.orgs (name) values (left(coalesce(nullif(trim(p_name), ''), 'Academy'), 80)) returning id into o;
  insert into public.org_invites (org, role) values (o, 'head') returning code into c;
  return json_build_object('org', o, 'code', c);
end
$$;
-- a new invite for an academy (you, or its head for their teachers)
create or replace function public.academy_invite(p_org text, p_role text) returns text
language plpgsql security definer set search_path = public as $$
declare c text;
begin
  if p_org is null or not coalesce(public.is_owner() or (p_org = public.staff_org() and public.staff_head()), false) then raise exception 'not allowed'; end if;
  if p_role not in ('head', 'teacher') or (p_role = 'head' and not public.is_owner() and not public.staff_head()) then raise exception 'bad role'; end if;
  insert into public.org_invites (org, role) values (p_org, p_role) returning code into c;
  return c;
end
$$;
-- someone signs in with an academy invite: they join that academy (once; the invite is used up)
create or replace function public.claim_staff(code text) returns text
language plpgsql security definer set search_path = public as $$
declare i public.org_invites;
begin
  if auth.uid() is null or coalesce((auth.jwt() ->> 'is_anonymous')::boolean, false) then raise exception 'sign in first'; end if;
  if public.is_owner() then raise exception 'you are the owner'; end if;
  select * into i from public.org_invites where org_invites.code = claim_staff.code for update;
  if i.code is null or (i.used_by is not null and i.used_by <> auth.uid()) then raise exception 'invalid invite'; end if;
  if exists (select 1 from public.staff where user_id = auth.uid() and org <> i.org) then raise exception 'already in another academy'; end if;
  update public.org_invites set used_by = auth.uid(), used_at = now() where org_invites.code = i.code;
  insert into public.staff (user_id, org, role, email) values (auth.uid(), i.org, i.role, coalesce(auth.jwt() ->> 'email', ''))
  on conflict (user_id) do update set role = case when excluded.role = 'head' then 'head' else staff.role end;
  return i.org;
end
$$;
revoke all on function public.new_academy(text) from public;
revoke all on function public.academy_invite(text, text) from public;
revoke all on function public.claim_staff(text) from public;
grant execute on function public.new_academy(text) to authenticated;
grant execute on function public.academy_invite(text, text) to authenticated;
grant execute on function public.claim_staff(text) to authenticated;
-- the owner's overview: each academy and how big it is (names and numbers only)
create or replace function public.academies() returns table (id text, name text, active boolean, teachers bigint, students bigint, created_at timestamptz)
language sql stable security definer set search_path = public as $$
  select o.id, o.name, o.active, (select count(*) from public.staff s where s.org = o.id), (select count(*) from public.students st where st.org = o.id), o.created_at
  from public.orgs o where public.is_owner() and o.id <> 'main' order by o.created_at;
$$;
revoke all on function public.academies() from public;
grant execute on function public.academies() to authenticated;
do $$
declare t text;
begin
  foreach t in array array['classes', 'orgs'] loop
    begin
      execute format('alter publication supabase_realtime add table public.%I', t);
    exception when duplicate_object or undefined_object then null;
    end;
  end loop;
end
$$;

-- Version 14: the school's day. A timetable (with a reminder on everyone's phone before each class), announcements
-- to a whole class, attendance from live classes, and a teacher's comment for the report card.
create table if not exists public.timetable (
  id text primary key default 't' || replace(gen_random_uuid()::text, '-', ''),
  org text not null default coalesce(public.my_org(), 'main'),
  course text not null,
  dow int not null check (dow between 0 and 6),
  at_time time not null,
  mins int not null default 60,
  tz text not null default 'Africa/Lusaka',
  note text not null default '',
  created_at timestamptz not null default now()
);
create table if not exists public.notices (
  id text primary key default 'n' || replace(gen_random_uuid()::text, '-', ''),
  org text not null default coalesce(public.my_org(), 'main'),
  course text not null,
  title text not null default '',
  body text not null default '',
  created_at timestamptz not null default now()
);
create table if not exists public.attendance (
  id text primary key,
  org text not null default 'main',
  student text not null references public.students(id) on delete cascade,
  lesson text,
  started_at timestamptz not null default now(),
  ended_at timestamptz,
  joined boolean not null default false,
  secs real not null default 0
);
create index if not exists attendance_student_idx on public.attendance (student, started_at desc);
alter table public.students add column if not exists comment text not null default '';
drop trigger if exists org_from_student on public.attendance;
create trigger org_from_student before insert on public.attendance for each row execute function public.org_from_student();
create or replace function public.my_course() returns text
language sql stable security definer set search_path = public as $$
  select course from public.students where id = public.my_student()
$$;
alter table public.timetable enable row level security;
alter table public.notices enable row level security;
alter table public.attendance enable row level security;
grant select, insert, update, delete on public.timetable, public.notices, public.attendance to authenticated;
drop policy if exists "read timetable" on public.timetable;
create policy "read timetable" on public.timetable for select to authenticated using (public.can_teach(org) or (org = public.student_org(public.my_student()) and course = public.my_course()));
drop policy if exists "teachers write timetable" on public.timetable;
create policy "teachers write timetable" on public.timetable for all to authenticated using (public.can_teach(org)) with check (public.can_teach(org));
drop policy if exists "read notices" on public.notices;
create policy "read notices" on public.notices for select to authenticated using (public.can_teach(org) or (org = public.student_org(public.my_student()) and course = public.my_course()));
drop policy if exists "teachers write notices" on public.notices;
create policy "teachers write notices" on public.notices for all to authenticated using (public.can_teach(org)) with check (public.can_teach(org));
drop policy if exists "read attendance" on public.attendance;
create policy "read attendance" on public.attendance for select to authenticated using (public.can_teach(org) or student = public.my_student());
drop policy if exists "teachers take attendance" on public.attendance;
create policy "teachers take attendance" on public.attendance for all to authenticated using (public.can_teach(public.student_org(student))) with check (public.can_teach(public.student_org(student)));
-- a whole class can be told something at once (only by its own teachers)
create or replace function public.push_targets(p_to text, p_student text)
returns table (endpoint text, p256dh text, auth text) language sql stable security definer set search_path = public as $$
  select s.endpoint, s.p256dh, s.auth from public.push_subs s
  where (p_to = 'teacher' and public.my_student() is not null and not public.my_test() and s.student is null and s.org = public.my_org())
     or (p_to = 'student' and public.can_teach(public.student_org(p_student)) and s.student = p_student)
     or (p_to = 'class' and s.student in (select st.id from public.students st where st.course = p_student and public.can_teach(st.org)));
$$;
-- class reminders: the website's clock asks every few minutes which classes start soon, and tells those phones.
-- Only the website knows its key (it sets it the first time it asks).
create table if not exists public.app_keys (k text primary key, v text not null);
alter table public.app_keys enable row level security;
revoke all on public.app_keys from anon, authenticated;
create table if not exists public.reminders_sent (slot text not null, day date not null, primary key (slot, day));
alter table public.reminders_sent enable row level security;
revoke all on public.reminders_sent from anon, authenticated;
create or replace function public.reminders_due(p_key text)
returns table (endpoint text, p256dh text, auth text, title text, body text, tag text)
language plpgsql security definer set search_path = public as $$
declare k text; r record;
begin
  if coalesce(length(p_key), 0) < 24 then raise exception 'bad key'; end if;
  select v into k from public.app_keys where app_keys.k = 'reminder';
  if k is null then insert into public.app_keys (k, v) values ('reminder', p_key) on conflict do nothing; select v into k from public.app_keys where app_keys.k = 'reminder'; end if;
  if k <> p_key then raise exception 'bad key'; end if;
  for r in
    select t.*, (now() at time zone t.tz) as loc from public.timetable t
    where extract(dow from (now() at time zone t.tz)) = t.dow
      and t.at_time > (now() at time zone t.tz)::time
      and t.at_time <= ((now() at time zone t.tz) + interval '20 minutes')::time
      and not exists (select 1 from public.reminders_sent x where x.slot = t.id and x.day = (now() at time zone t.tz)::date)
  loop
    insert into public.reminders_sent (slot, day) values (r.id, (r.loc)::date) on conflict do nothing;
    return query
      select s.endpoint, s.p256dh, s.auth,
        ('Class at ' || to_char(r.at_time, 'HH24:MI'))::text,
        coalesce((select c.name from public.classes c where c.id = r.course), case r.course when 'ar' then 'Arabic class' else 'Reading class' end) || case when r.note <> '' then ' · ' || r.note else '' end,
        ('class-' || r.id)::text
      from public.push_subs s
      where (s.student in (select st.id from public.students st where st.course = r.course and st.org = r.org))
         or (s.student is null and s.org = r.org);
  end loop;
end
$$;
revoke all on function public.reminders_due(text) from public;
grant execute on function public.reminders_due(text) to anon, authenticated;
do $$
declare t text;
begin
  foreach t in array array['timetable', 'notices', 'attendance'] loop
    begin
      execute format('alter publication supabase_realtime add table public.%I', t);
    exception when duplicate_object or undefined_object then null;
    end;
  end loop;
end
$$;

-- Version 15: Al-Halaqa. Courses in units, YouTube lessons, learning plans, timed exams written in ink,
-- certificates, a public Q&A, short academy addresses and join codes. Adds new tables only; nothing is deleted.
create table if not exists public.units (
  id text primary key default 'u' || replace(gen_random_uuid()::text, '-', ''),
  org text not null default coalesce(public.my_org(), 'main'),
  course text not null,
  title text not null default 'Unit',
  book text,
  ord real not null default 0,
  created_at timestamptz not null default now()
);
create index if not exists units_course_idx on public.units (org, course);
alter table public.ar_lessons add column if not exists unit text;
alter table public.ar_lessons add column if not exists kind text not null default 'board';
alter table public.ar_lessons add column if not exists yt text not null default '';
alter table public.ar_lessons add column if not exists yt_secs real not null default 0;
alter table public.ar_lessons add column if not exists draft boolean not null default false;
alter table public.ar_lessons add column if not exists res jsonb not null default '[]'::jsonb;
alter table public.lessons add column if not exists yt text not null default '';
alter table public.msgs add column if not exists vt real;
alter table public.msgs add column if not exists vpt jsonb;
alter table public.timetable add column if not exists kind text not null default 'class';
alter table public.timetable add column if not exists host text not null default '';
alter table public.books add column if not exists status text not null default 'current';
alter table public.books add column if not exists unit text;
alter table public.orgs add column if not exists slug text;
alter table public.orgs add column if not exists logo text;
alter table public.orgs add column if not exists about text not null default '';
alter table public.orgs add column if not exists settings jsonb not null default '{}'::jsonb;
create unique index if not exists orgs_slug_idx on public.orgs (lower(slug)) where slug is not null;
do $$ begin
  alter table public.orgs add constraint orgs_slug_ok check (slug is null or slug ~ '^[a-z0-9][a-z0-9-]{1,30}$');
exception when duplicate_object then null; end $$;
alter table public.classes add column if not exists about text not null default '';
alter table public.classes add column if not exists teacher text not null default '';
alter table public.classes add column if not exists art text not null default '';

-- the learning plan: which subjects on which days, rest days, the pace, and when tests open
create table if not exists public.plans (
  id text primary key default 'p' || replace(gen_random_uuid()::text, '-', ''),
  org text not null default coalesce(public.my_org(), 'main'),
  course text not null default '',
  days jsonb not null default '{}'::jsonb,
  rest int[] not null default '{5}',
  pace int not null default 1,
  behind int not null default 5,
  by_progress boolean not null default true,
  retake_days int not null default 3,
  updated_at timestamptz not null default now()
);
create unique index if not exists plans_one_idx on public.plans (org, course);

-- exams: when each opens and closes, how long it lasts, and the rules (the paper itself is kept apart)
create table if not exists public.exams (
  id text primary key default 'e' || replace(gen_random_uuid()::text, '-', ''),
  org text not null default coalesce(public.my_org(), 'main'),
  course text not null,
  unit text,
  title text not null default 'Test',
  intro text not null default '',
  qn int not null default 0,
  opens_at timestamptz,
  closes_at timestamptz,
  mins int not null default 45,
  total real not null default 0,
  after_lessons int,
  attempts int not null default 1,
  retake_days int not null default 3,
  release text not null default 'marked' check (release in ('marked', 'now', 'at')),
  release_at timestamptz,
  draft boolean not null default true,
  created_at timestamptz not null default now()
);
create index if not exists exams_course_idx on public.exams (org, course);
-- the paper itself (and the answers) only the teachers can read; a student gets it when they start
create table if not exists public.exam_papers (
  exam text primary key references public.exams(id) on delete cascade,
  org text not null default coalesce(public.my_org(), 'main'),
  paper jsonb not null default '{"qs":[]}'::jsonb,
  paper_b jsonb,
  keys jsonb not null default '{}'::jsonb
);
create table if not exists public.exam_deferrals (
  id text primary key default 'd' || replace(gen_random_uuid()::text, '-', ''),
  exam text not null references public.exams(id) on delete cascade,
  student text not null references public.students(id) on delete cascade,
  org text not null default 'main',
  opens_at timestamptz not null default now(),
  closes_at timestamptz not null default now() + interval '7 days',
  version text not null default 'a' check (version in ('a', 'b')),
  reason text not null default '',
  made_at timestamptz not null default now(),
  unique (exam, student)
);
create table if not exists public.exam_attempts (
  id text primary key default 'x' || replace(gen_random_uuid()::text, '-', ''),
  exam text not null references public.exams(id) on delete cascade,
  student text not null references public.students(id) on delete cascade,
  org text not null default 'main',
  n int not null default 1,
  version text not null default 'a',
  started_at timestamptz not null default now(),
  due_at timestamptz not null,
  submitted_at timestamptz,
  answers jsonb not null default '{}'::jsonb,
  status text not null default 'open' check (status in ('open', 'submitted')),
  test boolean not null default false,
  unique (exam, student, n)
);
create index if not exists exam_attempts_student_idx on public.exam_attempts (student);
-- the teacher's marks live apart from the answers, so a student only sees them once they're released
create table if not exists public.exam_marks (
  attempt text primary key references public.exam_attempts(id) on delete cascade,
  student text not null references public.students(id) on delete cascade,
  org text not null default 'main',
  marks jsonb not null default '{}'::jsonb,
  notes jsonb not null default '{}'::jsonb,
  score real,
  out_of real,
  released boolean not null default false,
  history jsonb not null default '[]'::jsonb,
  updated_at timestamptz not null default now()
);

-- certificates (an ijazah only when the teacher who grants it issues it)
create table if not exists public.certificates (
  id text primary key default 'z' || replace(gen_random_uuid()::text, '-', ''),
  org text not null default 'main',
  student text not null references public.students(id) on delete cascade,
  course text not null default '',
  kind text not null default 'completion' check (kind in ('completion', 'attendance', 'ijazah')),
  title text not null default 'Certificate of Completion',
  body text not null default '',
  no text not null unique,
  issued_by text not null default '',
  issued_on date not null default current_date,
  data jsonb not null default '{}'::jsonb,
  created_at timestamptz not null default now()
);

-- the public Q&A: questions, and who asked (kept apart: nobody but the asker ever reads it)
create table if not exists public.qa_questions (
  id text primary key default 'q' || replace(gen_random_uuid()::text, '-', ''),
  org text not null default 'main',
  topic text not null default '',
  body text not null default '',
  audio text,
  secs real not null default 0,
  ident text not null default 'shaykh' check (ident in ('shaykh', 'none')),
  student text,
  voice_public boolean not null default false,
  status text not null default 'new' check (status in ('new', 'answered', 'private', 'hidden')),
  created_at timestamptz not null default now()
);
create index if not exists qa_questions_org_idx on public.qa_questions (org, status, created_at desc);
create table if not exists public.qa_askers (
  question text primary key references public.qa_questions(id) on delete cascade,
  student text not null references public.students(id) on delete cascade,
  org text not null default 'main',
  seen boolean not null default true
);
create table if not exists public.qa_answers (
  id text primary key default 'r' || replace(gen_random_uuid()::text, '-', ''),
  question text not null references public.qa_questions(id) on delete cascade,
  org text not null default coalesce(public.my_org(), 'main'),
  body text not null default '',
  audio text,
  secs real not null default 0,
  public boolean not null default true,
  refs text not null default '',
  by_name text not null default '',
  created_at timestamptz not null default now()
);
create unique index if not exists qa_answers_one_idx on public.qa_answers (question);

-- join codes: a short code (or /j/CODE) puts a new student straight into one class of one academy
create table if not exists public.join_codes (
  code text primary key,
  org text not null default coalesce(public.my_org(), 'main'),
  course text not null,
  expires_at timestamptz,
  max_uses int,
  uses int not null default 0,
  revoked boolean not null default false,
  made_by uuid default auth.uid(),
  created_at timestamptz not null default now()
);

-- every new thing lands in the right academy and stays there
drop trigger if exists org_from_student on public.exam_deferrals;
create trigger org_from_student before insert on public.exam_deferrals for each row execute function public.org_from_student();
drop trigger if exists org_from_student on public.exam_marks;
create trigger org_from_student before insert on public.exam_marks for each row execute function public.org_from_student();
drop trigger if exists org_from_student on public.certificates;
create trigger org_from_student before insert on public.certificates for each row execute function public.org_from_student();
do $$
declare t text;
begin
  foreach t in array array['units', 'plans', 'exams', 'exam_papers', 'exam_deferrals', 'exam_attempts', 'exam_marks', 'certificates', 'qa_questions', 'qa_answers', 'join_codes'] loop
    execute format('drop trigger if exists org_stays on public.%I', t);
    execute format('create trigger org_stays before update on public.%I for each row execute function public.org_stays()', t);
  end loop;
end
$$;
create or replace function public.exam_org() returns trigger
language plpgsql security definer set search_path = public as $$
begin
  new.org := coalesce((select org from public.exams where id = new.exam), new.org);
  return new;
end
$$;
drop trigger if exists exam_org on public.exam_papers;
create trigger exam_org before insert on public.exam_papers for each row execute function public.exam_org();
create or replace function public.marks_history() returns trigger
language plpgsql as $$
begin
  if tg_op = 'UPDATE' and (new.marks is distinct from old.marks or new.score is distinct from old.score) then
    new.history := coalesce(old.history, '[]'::jsonb) || jsonb_build_array(jsonb_build_object('at', now(), 'by', auth.uid(), 'marks', old.marks, 'score', old.score));
  end if;
  new.updated_at := now();
  return new;
end
$$;
drop trigger if exists marks_history on public.exam_marks;
create trigger marks_history before update on public.exam_marks for each row execute function public.marks_history();

alter table public.units enable row level security;
alter table public.plans enable row level security;
alter table public.exams enable row level security;
alter table public.exam_papers enable row level security;
alter table public.exam_deferrals enable row level security;
alter table public.exam_attempts enable row level security;
alter table public.exam_marks enable row level security;
alter table public.certificates enable row level security;
alter table public.qa_questions enable row level security;
alter table public.qa_askers enable row level security;
alter table public.qa_answers enable row level security;
alter table public.join_codes enable row level security;
grant select, insert, update, delete on public.units, public.plans, public.exams, public.exam_papers, public.exam_deferrals, public.exam_attempts, public.exam_marks, public.certificates, public.qa_questions, public.qa_answers, public.join_codes to authenticated;
revoke all on public.qa_askers from anon, authenticated;

drop policy if exists "read units" on public.units;
create policy "read units" on public.units for select to authenticated using (public.in_org(org));
drop policy if exists "teachers write units" on public.units;
create policy "teachers write units" on public.units for all to authenticated using (public.can_teach(org)) with check (public.can_teach(org));
drop policy if exists "read plans" on public.plans;
create policy "read plans" on public.plans for select to authenticated using (public.in_org(org));
drop policy if exists "teachers write plans" on public.plans;
create policy "teachers write plans" on public.plans for all to authenticated using (public.can_teach(org)) with check (public.can_teach(org));
drop policy if exists "read exams" on public.exams;
create policy "read exams" on public.exams for select to authenticated using (public.can_teach(org) or (not draft and org = public.student_org(public.my_student()) and course = public.my_course()));
drop policy if exists "teachers write exams" on public.exams;
create policy "teachers write exams" on public.exams for all to authenticated using (public.can_teach(org)) with check (public.can_teach(org));
drop policy if exists "teachers keep papers" on public.exam_papers;
create policy "teachers keep papers" on public.exam_papers for all to authenticated using (public.can_teach(org)) with check (public.can_teach(org));
drop policy if exists "read deferrals" on public.exam_deferrals;
create policy "read deferrals" on public.exam_deferrals for select to authenticated using (public.can_teach(org) or student = public.my_student());
drop policy if exists "teachers defer" on public.exam_deferrals;
create policy "teachers defer" on public.exam_deferrals for all to authenticated using (public.can_teach(org)) with check (public.can_teach(public.student_org(student)));
drop policy if exists "read attempts" on public.exam_attempts;
create policy "read attempts" on public.exam_attempts for select to authenticated using (public.can_teach(org) or student = public.my_student());
drop policy if exists "teachers clear attempts" on public.exam_attempts;
create policy "teachers clear attempts" on public.exam_attempts for delete to authenticated using (public.can_teach(org));
drop policy if exists "read marks" on public.exam_marks;
create policy "read marks" on public.exam_marks for select to authenticated using (public.can_teach(org) or (released and student = public.my_student()));
drop policy if exists "teachers mark" on public.exam_marks;
create policy "teachers mark" on public.exam_marks for all to authenticated using (public.can_teach(org)) with check (public.can_teach(public.student_org(student)));
drop policy if exists "read certificates" on public.certificates;
create policy "read certificates" on public.certificates for select to authenticated using (public.can_teach(org) or student = public.my_student());
drop policy if exists "teachers issue certificates" on public.certificates;
create policy "teachers issue certificates" on public.certificates for all to authenticated using (public.can_teach(org)) with check (public.can_teach(public.student_org(student)));
drop policy if exists "teachers read questions" on public.qa_questions;
create policy "teachers read questions" on public.qa_questions for select to authenticated using (public.can_teach(org));
drop policy if exists "teachers sort questions" on public.qa_questions;
create policy "teachers sort questions" on public.qa_questions for update to authenticated using (public.can_teach(org)) with check (public.can_teach(org));
drop policy if exists "teachers remove questions" on public.qa_questions;
create policy "teachers remove questions" on public.qa_questions for delete to authenticated using (public.can_teach(org));
drop policy if exists "teachers answer" on public.qa_answers;
create policy "teachers answer" on public.qa_answers for all to authenticated using (public.can_teach(org)) with check (public.can_teach(org));
drop policy if exists "teachers make codes" on public.join_codes;
create policy "teachers make codes" on public.join_codes for all to authenticated using (public.can_teach(org)) with check (public.can_teach(org));
-- (students never write exams, attempts or questions directly: the functions below check the rules)

-- ---- exams: start, save, hand in (the server keeps the time) ----
create or replace function public.lessons_done(p_student text, p_course text) returns int
language sql stable security definer set search_path = public as $$
  select count(distinct v.lesson)::int from public.views v
  where v.student = p_student and v.kind = 'lesson' and not v.test
    and (v.dur <= 0 or (select coalesce(sum(greatest(0, (r ->> 1)::real - (r ->> 0)::real)), 0) from jsonb_array_elements(v.watched) r) >= v.dur * 0.6)
    and v.lesson in (select id from public.ar_lessons where coalesce(course, 'ar') = p_course union select id from public.lessons where p_course = 'read')
$$;
create or replace function public.exam_start(p_exam text) returns json
language plpgsql security definer set search_path = public as $$
declare e public.exams; sid text := public.my_student(); d public.exam_deferrals; a public.exam_attempts; nn int; opens timestamptz; closes timestamptz; ver text := 'a'; due timestamptz; pp public.exam_papers;
begin
  if sid is null then raise exception 'students only'; end if;
  select * into e from public.exams where id = p_exam;
  if e.id is null or e.draft or e.org <> public.student_org(sid) or e.course not in (select public.my_courses()) then raise exception 'no such exam'; end if;
  select * into a from public.exam_attempts where exam = p_exam and student = sid and status = 'open' order by n desc limit 1;
  if a.id is not null then
    select * into pp from public.exam_papers where exam = p_exam;
    if now() <= a.due_at then return json_build_object('attempt', a.id, 'due', a.due_at, 'version', a.version, 'answers', a.answers, 'paper', case when a.version = 'b' and pp.paper_b is not null then pp.paper_b else pp.paper end); end if;
    update public.exam_attempts set status = 'submitted', submitted_at = a.due_at where id = a.id;
  end if;
  select * into d from public.exam_deferrals where exam = p_exam and student = sid;
  opens := coalesce(d.opens_at, e.opens_at); closes := coalesce(d.closes_at, e.closes_at); if d.id is not null then ver := d.version; end if;
  if opens is not null and now() < opens then raise exception 'not open yet'; end if;
  if closes is not null and now() > closes then raise exception 'closed'; end if;
  if e.after_lessons is not null and d.id is null and public.lessons_done(sid, e.course) < e.after_lessons then raise exception 'lessons first'; end if;
  select coalesce(max(x.n), 0) into nn from public.exam_attempts x where x.exam = p_exam and x.student = sid;
  if nn >= e.attempts and d.id is null then
    if not exists (select 1 from public.exam_marks m join public.exam_attempts x on x.id = m.attempt where x.exam = p_exam and x.student = sid and x.n = nn and m.released and m.out_of > 0 and m.score < m.out_of * 0.5 and now() >= x.submitted_at + make_interval(days => e.retake_days)) or nn >= e.attempts + 1 then
      raise exception 'no attempts left';
    end if;
  end if;
  due := now() + make_interval(mins => e.mins); if closes is not null and closes < due then due := closes; end if;
  insert into public.exam_attempts (exam, student, org, n, version, due_at, test) values (p_exam, sid, e.org, nn + 1, ver, due, public.my_test()) returning * into a;
  select * into pp from public.exam_papers where exam = p_exam;
  return json_build_object('attempt', a.id, 'due', a.due_at, 'version', a.version, 'answers', a.answers, 'paper', case when ver = 'b' and pp.paper_b is not null then pp.paper_b else pp.paper end);
end
$$;
create or replace function public.exam_save(p_attempt text, p_answers jsonb, p_done boolean) returns json
language plpgsql security definer set search_path = public as $$
declare a public.exam_attempts;
begin
  select * into a from public.exam_attempts where id = p_attempt and student = public.my_student();
  if a.id is null then raise exception 'not yours'; end if;
  if a.status <> 'open' then raise exception 'already handed in'; end if;
  if now() > a.due_at + interval '2 minutes' then
    update public.exam_attempts set status = 'submitted', submitted_at = a.due_at where id = a.id;
    raise exception 'time is up';
  end if;
  update public.exam_attempts set answers = coalesce(p_answers, answers), status = case when p_done then 'submitted' else 'open' end,
    submitted_at = case when p_done then now() else null end where id = a.id;
  return json_build_object('ok', true, 'saved', now());
end
$$;
-- after marking: the paper, what they wrote and the marks, once the teacher releases them
create or replace function public.exam_review(p_attempt text) returns json
language sql stable security definer set search_path = public as $$
  select json_build_object('paper', case when a.version = 'b' and p.paper_b is not null then p.paper_b else p.paper end, 'answers', a.answers, 'marks', m.marks, 'notes', m.notes, 'score', m.score, 'out_of', m.out_of)
  from public.exam_attempts a join public.exam_papers p on p.exam = a.exam join public.exam_marks m on m.attempt = a.id
  where a.id = p_attempt and a.student = public.my_student() and m.released
$$;
revoke all on function public.exam_review(text) from public;
grant execute on function public.exam_review(text) to authenticated;
revoke all on function public.exam_start(text) from public;
revoke all on function public.exam_save(text, jsonb, boolean) from public;
revoke all on function public.lessons_done(text, text) from public;
grant execute on function public.exam_start(text) to authenticated;
grant execute on function public.exam_save(text, jsonb, boolean) to authenticated;
grant execute on function public.lessons_done(text, text) to authenticated;

-- ---- certificates: anyone can check a certificate number is real ----
create or replace function public.cert_check(p_no text) returns json
language sql stable security definer set search_path = public as $$
  select json_build_object('name', s.name, 'kind', c.kind, 'title', c.title, 'on', c.issued_on, 'by', c.issued_by, 'academy', o.name)
  from public.certificates c join public.students s on s.id = c.student join public.orgs o on o.id = c.org where c.no = p_no
$$;
revoke all on function public.cert_check(text) from public;
grant execute on function public.cert_check(text) to anon, authenticated;

-- ---- Q&A ----
create or replace function public.qa_ask(p_body text, p_audio text, p_secs real, p_topic text, p_ident text, p_voice_public boolean) returns text
language plpgsql security definer set search_path = public as $$
declare sid text := public.my_student(); o text; qid text;
begin
  if sid is null then raise exception 'students only'; end if;
  if coalesce(length(trim(p_body)), 0) = 0 and p_audio is null then raise exception 'empty'; end if;
  o := public.student_org(sid);
  insert into public.qa_questions (org, topic, body, audio, secs, ident, student, voice_public)
    values (o, left(coalesce(p_topic, ''), 40), left(coalesce(p_body, ''), 4000), p_audio, coalesce(p_secs, 0), case when p_ident = 'none' then 'none' else 'shaykh' end,
      case when p_ident = 'none' then null else sid end, coalesce(p_voice_public, false) and p_audio is not null)
    returning id into qid;
  insert into public.qa_askers (question, student, org, seen) values (qid, sid, o, true);
  return qid;
end
$$;
-- the public archive: answered and published, never who asked; a private voice stays out
create or replace function public.qa_public(p_q text, p_topic text) returns table (id text, topic text, body text, audio text, secs real, answer text, answer_audio text, answer_secs real, refs text, by_name text, answered_at timestamptz, asked_at timestamptz)
language sql stable security definer set search_path = public as $$
  select q.id, q.topic, q.body, case when q.voice_public then q.audio end, case when q.voice_public then q.secs else 0 end, a.body, a.audio, a.secs, a.refs, a.by_name, a.created_at, q.created_at
  from public.qa_questions q join public.qa_answers a on a.question = q.id
  where q.org = public.my_org() and q.status = 'answered' and a.public
    and (coalesce(p_topic, '') = '' or q.topic = p_topic)
    and (coalesce(p_q, '') = '' or q.body ilike '%' || p_q || '%' or a.body ilike '%' || p_q || '%')
  order by a.created_at desc limit 200
$$;
create or replace function public.qa_mine() returns table (id text, topic text, body text, audio text, ident text, status text, asked_at timestamptz, answer text, answer_audio text, answer_secs real, refs text, by_name text, public boolean, answered_at timestamptz)
language sql stable security definer set search_path = public as $$
  select q.id, q.topic, q.body, q.audio, q.ident, q.status, q.created_at, a.body, a.audio, a.secs, a.refs, a.by_name, a.public, a.created_at
  from public.qa_askers k join public.qa_questions q on q.id = k.question left join public.qa_answers a on a.question = q.id
  where k.student = public.my_student() order by q.created_at desc
$$;
revoke all on function public.qa_ask(text, text, real, text, text, boolean) from public;
revoke all on function public.qa_public(text, text) from public;
revoke all on function public.qa_mine() from public;
grant execute on function public.qa_ask(text, text, real, text, text, boolean) to authenticated;
grant execute on function public.qa_public(text, text) to authenticated;
grant execute on function public.qa_mine() to authenticated;

-- notifications: a whole class, a student, or whoever asked a Q&A question (the teacher never learns who)
create or replace function public.push_targets(p_to text, p_student text)
returns table (endpoint text, p256dh text, auth text) language sql stable security definer set search_path = public as $$
  select s.endpoint, s.p256dh, s.auth from public.push_subs s
  where (p_to = 'teacher' and public.my_student() is not null and not public.my_test() and s.student is null and s.org = public.my_org())
     or (p_to = 'student' and public.can_teach(public.student_org(p_student)) and s.student = p_student)
     or (p_to = 'class' and s.student in (select st.id from public.students st where st.course = p_student and public.can_teach(st.org)))
     or (p_to = 'qa' and s.student in (select k.student from public.qa_askers k where k.question = p_student and public.can_teach(k.org)));
$$;

-- ---- academy addresses and join codes ----
create or replace function public.academy_public(p_slug text) returns json
language sql stable security definer set search_path = public as $$
  select json_build_object('id', o.id, 'name', o.name, 'logo', o.logo, 'about', o.about, 'theme', o.theme, 'slug', o.slug,
    'classes', coalesce((select json_agg(json_build_object('subject', c.subject, 'name', c.name, 'lang', c.lang) order by c.subject, c.ord) from public.classes c where c.org = o.id), '[]'::json))
  from public.orgs o where o.active and o.slug is not null and lower(o.slug) = lower(p_slug)
$$;
revoke all on function public.academy_public(text) from public;
grant execute on function public.academy_public(text) to anon, authenticated;
create or replace function public.join_code_new(p_course text, p_days int, p_max int) returns text
language plpgsql security definer set search_path = public as $$
declare o text; c text; abc text := 'ABCDEFGHJKLMNPQRSTUVWXYZ23456789'; i int; tries int := 0;
begin
  o := coalesce((select org from public.classes where id = p_course), case when p_course in ('read', 'ar') then 'main' end);
  if o is null or not public.can_teach(o) then raise exception 'not your class'; end if;
  loop
    c := ''; for i in 1..6 loop c := c || substr(abc, 1 + floor(random() * length(abc))::int, 1); end loop;
    begin
      insert into public.join_codes (code, org, course, expires_at, max_uses) values (c, o, p_course, case when coalesce(p_days, 0) > 0 then now() + make_interval(days => p_days) end, nullif(p_max, 0));
      return c;
    exception when unique_violation then tries := tries + 1; if tries > 20 then raise; end if; end;
  end loop;
end
$$;
create or replace function public.join_with_code(p_code text, p_name text) returns json
language plpgsql security definer set search_path = public as $$
declare j public.join_codes; sid text; cur text; nm text := left(trim(coalesce(p_name, '')), 60);
  cols text[] := array['#2E7D5B', '#1E6BFF', '#7652C8', '#D9622B', '#C2185B', '#0F766E', '#B45309'];
begin
  if auth.uid() is null then raise exception 'not signed in'; end if;
  if public.is_teacher() then raise exception 'teachers sign in instead'; end if;
  select * into j from public.join_codes where code = upper(regexp_replace(coalesce(p_code, ''), '[^A-Za-z0-9]', '', 'g')) for update;
  if j.code is null or j.revoked or (j.expires_at is not null and now() > j.expires_at) or (j.max_uses is not null and j.uses >= j.max_uses) then raise exception 'invalid code'; end if;
  cur := public.my_student();
  if cur is not null and exists (select 1 from public.students where id = cur and org = j.org and course = j.course) then
    return json_build_object('student', cur, 'org', j.org, 'again', true);
  end if;
  if nm = '' then return json_build_object('need_name', true, 'academy', (select name from public.orgs where id = j.org), 'class', coalesce((select name from public.classes where id = j.course), case j.course when 'ar' then 'Arabic class' else 'Reading class' end)); end if;
  insert into public.students (name, color, course, org) values (nm, cols[1 + floor(random() * array_length(cols, 1))::int], j.course, j.org) returning id into sid;
  insert into public.devices (user_id, student, test) values (auth.uid(), sid, false)
    on conflict (user_id) do update set student = excluded.student, test = false, created_at = now();
  update public.join_codes set uses = uses + 1 where code = j.code;
  return json_build_object('student', sid, 'org', j.org);
end
$$;
revoke all on function public.join_code_new(text, int, int) from public;
revoke all on function public.join_with_code(text, text) from public;
grant execute on function public.join_code_new(text, int, int) to authenticated;
grant execute on function public.join_with_code(text, text) to authenticated;

do $$
declare t text;
begin
  foreach t in array array['units', 'plans', 'exams', 'exam_marks', 'exam_deferrals', 'certificates', 'qa_questions', 'qa_answers'] loop
    begin
      execute format('alter publication supabase_realtime add table public.%I', t);
    exception when duplicate_object or undefined_object then null;
    end;
  end loop;
end
$$;

-- Version 16: one student, several classes. A student who joins a second class of their academy (with its code)
-- keeps one name and one phone, and studies every subject they're in. Each class keeps its own progress.
create table if not exists public.enrolments (
  id text primary key default 'n' || replace(gen_random_uuid()::text, '-', ''),
  student text not null references public.students(id) on delete cascade,
  course text not null,
  org text not null default 'main',
  unlocked text,
  created_at timestamptz not null default now(),
  unique (student, course)
);
drop trigger if exists org_from_student on public.enrolments;
create trigger org_from_student before insert on public.enrolments for each row execute function public.org_from_student();
drop trigger if exists org_stays on public.enrolments;
create trigger org_stays before update on public.enrolments for each row execute function public.org_stays();
alter table public.enrolments enable row level security;
grant select, insert, update, delete on public.enrolments to authenticated;
drop policy if exists "read enrolments" on public.enrolments;
create policy "read enrolments" on public.enrolments for select to authenticated using (public.can_teach(org) or student = public.my_student());
drop policy if exists "teachers enrol" on public.enrolments;
create policy "teachers enrol" on public.enrolments for all to authenticated using (public.can_teach(org)) with check (public.can_teach(public.student_org(student)));
create or replace function public.my_courses() returns setof text
language sql stable security definer set search_path = public as $$
  select course from public.students where id = public.my_student()
  union select course from public.enrolments where student = public.my_student()
$$;
revoke all on function public.my_courses() from public;
grant execute on function public.my_courses() to authenticated;
drop policy if exists "read timetable" on public.timetable;
create policy "read timetable" on public.timetable for select to authenticated using (public.can_teach(org) or (org = public.student_org(public.my_student()) and course in (select public.my_courses())));
drop policy if exists "read notices" on public.notices;
create policy "read notices" on public.notices for select to authenticated using (public.can_teach(org) or (org = public.student_org(public.my_student()) and course in (select public.my_courses())));
drop policy if exists "read exams" on public.exams;
create policy "read exams" on public.exams for select to authenticated using (public.can_teach(org) or (not draft and org = public.student_org(public.my_student()) and course in (select public.my_courses())));
drop policy if exists "class reads shared books" on public.books;
create policy "class reads shared books" on public.books for select to authenticated using (
  public.can_teach(org) or (shared and org = public.student_org(public.my_student()) and course in (select public.my_courses())));
-- a second code from the same academy adds the class instead of making a new student
create or replace function public.join_with_code(p_code text, p_name text) returns json
language plpgsql security definer set search_path = public as $$
declare j public.join_codes; sid text; cur text; nm text := left(trim(coalesce(p_name, '')), 60);
  cols text[] := array['#2E7D5B', '#1E6BFF', '#7652C8', '#D9622B', '#C2185B', '#0F766E', '#B45309'];
begin
  if auth.uid() is null then raise exception 'not signed in'; end if;
  if public.is_teacher() then raise exception 'teachers sign in instead'; end if;
  select * into j from public.join_codes where code = upper(regexp_replace(coalesce(p_code, ''), '[^A-Za-z0-9]', '', 'g')) for update;
  if j.code is null or j.revoked or (j.expires_at is not null and now() > j.expires_at) or (j.max_uses is not null and j.uses >= j.max_uses) then raise exception 'invalid code'; end if;
  cur := public.my_student();
  if cur is not null and exists (select 1 from public.students where id = cur and org = j.org) then
    if not exists (select 1 from public.students where id = cur and course = j.course) then
      insert into public.enrolments (student, course, org) values (cur, j.course, j.org) on conflict (student, course) do nothing;
      update public.join_codes set uses = uses + 1 where code = j.code;
    end if;
    return json_build_object('student', cur, 'org', j.org, 'again', true);
  end if;
  if nm = '' then return json_build_object('need_name', true, 'academy', (select name from public.orgs where id = j.org), 'class', coalesce((select name from public.classes where id = j.course), case j.course when 'ar' then 'Arabic class' else 'Reading class' end)); end if;
  insert into public.students (name, color, course, org) values (nm, cols[1 + floor(random() * array_length(cols, 1))::int], j.course, j.org) returning id into sid;
  insert into public.devices (user_id, student, test) values (auth.uid(), sid, false)
    on conflict (user_id) do update set student = excluded.student, test = false, created_at = now();
  update public.join_codes set uses = uses + 1 where code = j.code;
  return json_build_object('student', sid, 'org', j.org);
end
$$;
do $$
begin
  alter publication supabase_realtime add table public.enrolments;
exception when duplicate_object or undefined_object then null;
end
$$;

-- Version 17: exams sat with cameras on, and Qur'an recitation sessions. Adds new things only; nothing is deleted.
alter table public.exams add column if not exists watch text not null default 'none';
do $$ begin alter table public.exams add constraint exams_watch_ok check (watch in ('none', 'cam')); exception when duplicate_object then null; end $$;

-- the times a helper is free to listen
create table if not exists public.recite_slots (
  id text primary key default 'rs' || replace(gen_random_uuid()::text, '-', ''),
  org text not null default coalesce(public.my_org(), 'main'),
  course text not null,
  helper text not null default '',
  helper_uid uuid default auth.uid(),
  starts_at timestamptz not null,
  mins int not null default 15 check (mins between 5 and 180),
  seats int not null default 1 check (seats between 1 and 50),
  note text not null default '',
  created_at timestamptz not null default now()
);
create index if not exists recite_slots_idx on public.recite_slots (org, course, starts_at);
-- a student's place in a session, and how it went
create table if not exists public.recite_bookings (
  id text primary key default 'rb' || replace(gen_random_uuid()::text, '-', ''),
  slot text not null references public.recite_slots(id) on delete cascade,
  student text not null references public.students(id) on delete cascade,
  org text not null default 'main',
  what text not null default '',
  status text not null default 'booked' check (status in ('booked', 'done', 'missed', 'cancelled')),
  result text check (result in ('approved', 'corrected', 'repeat')),
  notes text not null default '',
  created_at timestamptz not null default now(),
  unique (slot, student)
);
-- what a student has recited, surah by surah (and pages)
create table if not exists public.recite_progress (
  id text primary key default 'rp' || replace(gen_random_uuid()::text, '-', ''),
  student text not null references public.students(id) on delete cascade,
  org text not null default 'main',
  surah int not null check (surah between 1 and 114),
  from_ayah int,
  to_ayah int,
  page_from int,
  page_to int,
  status text not null default 'approved' check (status in ('approved', 'corrected', 'repeat')),
  by_name text not null default '',
  booking text,
  notes text not null default '',
  created_at timestamptz not null default now()
);
create index if not exists recite_progress_idx on public.recite_progress (student, surah);
drop trigger if exists org_from_student on public.recite_bookings;
create trigger org_from_student before insert on public.recite_bookings for each row execute function public.org_from_student();
drop trigger if exists org_from_student on public.recite_progress;
create trigger org_from_student before insert on public.recite_progress for each row execute function public.org_from_student();
drop trigger if exists org_stays on public.recite_slots;
create trigger org_stays before update on public.recite_slots for each row execute function public.org_stays();
drop trigger if exists org_stays on public.recite_bookings;
create trigger org_stays before update on public.recite_bookings for each row execute function public.org_stays();
drop trigger if exists org_stays on public.recite_progress;
create trigger org_stays before update on public.recite_progress for each row execute function public.org_stays();
alter table public.recite_slots enable row level security;
alter table public.recite_bookings enable row level security;
alter table public.recite_progress enable row level security;
grant select, insert, update, delete on public.recite_slots, public.recite_bookings, public.recite_progress to authenticated;
drop policy if exists "read recite slots" on public.recite_slots;
create policy "read recite slots" on public.recite_slots for select to authenticated using (public.can_teach(org) or (org = public.student_org(public.my_student()) and course in (select public.my_courses())));
drop policy if exists "teachers set recite slots" on public.recite_slots;
create policy "teachers set recite slots" on public.recite_slots for all to authenticated using (public.can_teach(org)) with check (public.can_teach(org));
drop policy if exists "read recite bookings" on public.recite_bookings;
create policy "read recite bookings" on public.recite_bookings for select to authenticated using (public.can_teach(org) or student = public.my_student());
drop policy if exists "teachers mark recite bookings" on public.recite_bookings;
create policy "teachers mark recite bookings" on public.recite_bookings for all to authenticated using (public.can_teach(org)) with check (public.can_teach(org));
drop policy if exists "read recite progress" on public.recite_progress;
create policy "read recite progress" on public.recite_progress for select to authenticated using (public.can_teach(org) or student = public.my_student());
drop policy if exists "teachers record recite progress" on public.recite_progress;
create policy "teachers record recite progress" on public.recite_progress for all to authenticated using (public.can_teach(org)) with check (public.can_teach(org) and public.can_teach(public.student_org(student)));
-- a student takes a place in a session (the server checks the class, the seats and the time); and gives it up
create or replace function public.recite_book(p_slot text, p_what text) returns text
language plpgsql security definer set search_path = public as $$
declare sid text := public.my_student(); s public.recite_slots; n int; bid text;
begin
  if sid is null then raise exception 'students only'; end if;
  select * into s from public.recite_slots where id = p_slot for update;
  if s.id is null or s.org <> public.student_org(sid) or s.course not in (select public.my_courses()) then raise exception 'not your class'; end if;
  if s.starts_at + make_interval(mins => s.mins) < now() then raise exception 'over'; end if;
  if exists (select 1 from public.recite_bookings where slot = p_slot and student = sid and status = 'booked') then
    select id into bid from public.recite_bookings where slot = p_slot and student = sid; return bid;
  end if;
  select count(*) into n from public.recite_bookings where slot = p_slot and status in ('booked', 'done');
  if n >= s.seats then raise exception 'full'; end if;
  insert into public.recite_bookings (slot, student, org, what) values (p_slot, sid, s.org, left(coalesce(p_what, ''), 200))
    on conflict (slot, student) do update set status = 'booked', what = excluded.what returning id into bid;
  return bid;
end
$$;
create or replace function public.recite_cancel(p_booking text) returns void
language sql security definer set search_path = public as $$
  update public.recite_bookings set status = 'cancelled' where id = p_booking and student = public.my_student() and status = 'booked'
$$;
-- how many places are left in each session students can see (never who took them)
create or replace function public.recite_free() returns table (slot text, taken int)
language sql stable security definer set search_path = public as $$
  select b.slot, count(*)::int from public.recite_bookings b join public.recite_slots s on s.id = b.slot
  where b.status in ('booked', 'done') and (public.can_teach(s.org) or (s.org = public.student_org(public.my_student()) and s.course in (select public.my_courses())))
  group by b.slot
$$;
revoke all on function public.recite_book(text, text) from public;
revoke all on function public.recite_cancel(text) from public;
revoke all on function public.recite_free() from public;
grant execute on function public.recite_book(text, text) to authenticated;
grant execute on function public.recite_cancel(text) to authenticated;
grant execute on function public.recite_free() to authenticated;
do $$
declare t text;
begin
  foreach t in array array['recite_slots', 'recite_bookings', 'recite_progress'] loop
    begin execute format('alter publication supabase_realtime add table public.%I', t); exception when duplicate_object or undefined_object then null; end;
  end loop;
end
$$;
-- only you (the owner) switch games on for an academy; its head can't
create or replace function public.org_games_owner() returns trigger
language plpgsql security definer set search_path = public as $$
begin
  if not public.is_owner() and coalesce(new.settings->'games', 'null'::jsonb) is distinct from coalesce(old.settings->'games', 'null'::jsonb) then
    new.settings := jsonb_set(coalesce(new.settings, '{}'::jsonb), '{games}', coalesce(old.settings->'games', 'false'::jsonb));
  end if;
  return new;
end
$$;
drop trigger if exists org_games_owner on public.orgs;
create trigger org_games_owner before update on public.orgs for each row execute function public.org_games_owner();
-- Version 18: a media team (an editor and social media manager, invited like a teacher) and a switch for Q&A.
-- A media manager sees the lessons and published answers, never the students, their messages or their marks.
-- Adds new things only; nothing is deleted.
alter table public.staff drop constraint if exists staff_role_check;
alter table public.staff add constraint staff_role_check check (role in ('head', 'teacher', 'media'));
alter table public.org_invites drop constraint if exists org_invites_role_check;
alter table public.org_invites add constraint org_invites_role_check check (role in ('head', 'teacher', 'media'));
-- a media manager is not a teacher: every teacher's right stays with heads and teachers
create or replace function public.staff_org() returns text
language sql stable security definer set search_path = public as $$
  select org from public.staff where user_id = auth.uid() and role <> 'media'
$$;
create or replace function public.media_org() returns text
language sql stable security definer set search_path = public as $$
  select org from public.staff where user_id = auth.uid() and role = 'media'
$$;
create or replace function public.media_in(o text) returns boolean
language sql stable security definer set search_path = public as $$
  select o is not null and o = public.media_org()
$$;
create or replace function public.my_org() returns text
language sql stable security definer set search_path = public as $$
  select coalesce(public.staff_org(), case when public.is_owner() then 'main' end, public.media_org(), public.student_org(public.my_student()))
$$;
grant execute on function public.media_org() to authenticated;
grant execute on function public.media_in(text) to authenticated;
-- the paid tools (captions, voice cleanup): you, and your own media manager only when you allow it
create or replace function public.can_pay() returns boolean
language sql stable security definer set search_path = public as $$
  select public.is_owner() or (public.media_org() = 'main' and coalesce((select (settings ->> 'media_paid')::boolean from public.orgs where id = 'main'), false))
$$;
-- Q&A: you can switch it off everywhere; you or an academy's head can switch it off in one academy
create or replace function public.qa_open() returns boolean
language sql stable security definer set search_path = public as $$
  select not coalesce((select (settings ->> 'qa_off_all')::boolean from public.orgs where id = 'main'), false)
     and not coalesce((select (settings ->> 'qa_off')::boolean from public.orgs where id = public.my_org()), false)
$$;
grant execute on function public.can_pay() to authenticated;
grant execute on function public.qa_open() to authenticated;
create or replace function public.whoami() returns json
language sql stable security definer set search_path = public as $$
  select json_build_object('teacher', public.is_teacher(), 'owner', public.is_owner(), 'org', public.my_org(),
    'head', public.is_owner() or public.staff_head(), 'student', public.my_student(), 'test', public.my_test(),
    'media', public.media_org() is not null, 'paid', public.can_pay(), 'qa', public.qa_open(),
    'qa_all_off', coalesce((select (settings ->> 'qa_off_all')::boolean from public.orgs where id = 'main'), false))
$$;
grant execute on function public.whoami() to anon, authenticated;
-- only you change these academy switches: games, the Q&A lock, the paid tools, Q&A everywhere
create or replace function public.org_games_owner() returns trigger
language plpgsql security definer set search_path = public as $$
declare k text;
begin
  if not public.is_owner() then
    foreach k in array array['games', 'qa_lock', 'media_paid', 'qa_off_all'] loop
      if coalesce(new.settings -> k, 'null'::jsonb) is distinct from coalesce(old.settings -> k, 'null'::jsonb) then
        new.settings := case when old.settings ? k then jsonb_set(coalesce(new.settings, '{}'::jsonb), array[k], old.settings -> k) else coalesce(new.settings, '{}'::jsonb) - k end;
      end if;
    end loop;
    -- when you switched Q&A off for an academy, its head can't switch it back on
    if coalesce((old.settings ->> 'qa_lock')::boolean, false) and coalesce((new.settings ->> 'qa_off')::boolean, false) is distinct from true then
      new.settings := jsonb_set(new.settings, '{qa_off}', 'true'::jsonb);
    end if;
  end if;
  return new;
end
$$;
drop trigger if exists org_games_owner on public.orgs;
create trigger org_games_owner before update on public.orgs for each row execute function public.org_games_owner();
-- invites: a head (or you) can invite a media manager too
create or replace function public.academy_invite(p_org text, p_role text) returns text
language plpgsql security definer set search_path = public as $$
declare c text;
begin
  if p_org is null or not coalesce(public.is_owner() or (p_org = public.staff_org() and public.staff_head()), false) then raise exception 'not allowed'; end if;
  if p_role not in ('head', 'teacher', 'media') or (p_role = 'head' and not public.is_owner() and not public.staff_head()) then raise exception 'bad role'; end if;
  insert into public.org_invites (org, role) values (p_org, p_role) returning code into c;
  return c;
end
$$;
create or replace function public.claim_staff(code text) returns text
language plpgsql security definer set search_path = public as $$
declare i public.org_invites;
begin
  if auth.uid() is null or coalesce((auth.jwt() ->> 'is_anonymous')::boolean, false) then raise exception 'sign in first'; end if;
  if public.is_owner() then raise exception 'you are the owner'; end if;
  select * into i from public.org_invites where org_invites.code = claim_staff.code for update;
  if i.code is null or (i.used_by is not null and i.used_by <> auth.uid()) then raise exception 'invalid invite'; end if;
  if exists (select 1 from public.staff where user_id = auth.uid() and org <> i.org) then raise exception 'already in another academy'; end if;
  update public.org_invites set used_by = auth.uid(), used_at = now() where org_invites.code = i.code;
  insert into public.staff (user_id, org, role, email) values (auth.uid(), i.org, i.role, coalesce(auth.jwt() ->> 'email', ''))
  on conflict (user_id) do update set role = case when excluded.role = 'head' or staff.role = 'head' then 'head' when excluded.role = 'teacher' or staff.role = 'teacher' then 'teacher' else 'media' end;
  return i.org;
end
$$;
revoke all on function public.academy_invite(text, text) from public;
revoke all on function public.claim_staff(text) from public;
grant execute on function public.academy_invite(text, text) to authenticated;
grant execute on function public.claim_staff(text) to authenticated;
-- the owner's overview counts teachers and media managers apart
create or replace function public.academies() returns table (id text, name text, active boolean, teachers bigint, students bigint, created_at timestamptz)
language sql stable security definer set search_path = public as $$
  select o.id, o.name, o.active, (select count(*) from public.staff s where s.org = o.id and s.role <> 'media'), (select count(*) from public.students st where st.org = o.id), o.created_at
  from public.orgs o where public.is_owner() and o.id <> 'main' order by o.created_at;
$$;
revoke all on function public.academies() from public;
grant execute on function public.academies() to authenticated;
-- what a media manager may read: the academy's lessons and their recordings, its books and classes. Nothing about students.
drop policy if exists "media reads lessons" on public.lessons;
create policy "media reads lessons" on public.lessons for select to authenticated using (public.media_in(org));
drop policy if exists "media reads recs" on public.recs;
create policy "media reads recs" on public.recs for select to authenticated using (public.media_in(org));
drop policy if exists "media reads explains" on public.explains;
create policy "media reads explains" on public.explains for select to authenticated using (public.media_in(org));
drop policy if exists "media reads arabic lessons" on public.ar_lessons;
create policy "media reads arabic lessons" on public.ar_lessons for select to authenticated using (public.media_in(org) and not draft);
drop policy if exists "media reads books" on public.books;
create policy "media reads books" on public.books for select to authenticated using (public.media_in(org));
drop policy if exists "media reads classes" on public.classes;
create policy "media reads classes" on public.classes for select to authenticated using (public.media_in(org));
drop policy if exists "media reads units" on public.units;
create policy "media reads units" on public.units for select to authenticated using (public.media_in(org));
-- the media team's work: requests from the teachers, and what the media manager hands in
create table if not exists public.media_jobs (
  id text primary key default 'mj' || replace(gen_random_uuid()::text, '-', ''),
  org text not null default coalesce(public.my_org(), 'main'),
  kind text not null default 'clip' check (kind in ('clip', 'video', 'post', 'short', 'thumb', 'other')),
  title text not null default '',
  note text not null default '',
  src jsonb not null default '[]'::jsonb,
  status text not null default 'new' check (status in ('new', 'doing', 'review', 'changes', 'approved', 'done')),
  due date,
  made_by uuid default auth.uid(),
  by_name text not null default '',
  by_media boolean not null default false,
  result jsonb not null default '[]'::jsonb,
  feedback text not null default '',
  posted jsonb not null default '[]'::jsonb,
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now()
);
create index if not exists media_jobs_org_idx on public.media_jobs (org, status, created_at desc);
create or replace function public.media_job_touch() returns trigger
language plpgsql security definer set search_path = public as $$
begin
  if tg_op = 'INSERT' then
    new.by_media := public.media_org() is not null and not public.is_teacher();
    new.made_by := auth.uid();
    if not coalesce(public.can_teach(new.org), false) and new.status not in ('new', 'doing') then new.status := 'doing'; end if;
  else
    new.made_by := old.made_by; new.by_media := old.by_media; new.created_at := old.created_at;
    -- a media manager can't approve their own work: only a teacher approves; posted (done) comes after approval
    if not coalesce(public.can_teach(old.org), false) and ((new.status = 'approved' and old.status <> 'approved') or (new.status = 'done' and old.status not in ('approved', 'done'))) then new.status := old.status; end if;
  end if;
  new.updated_at := now();
  return new;
end
$$;
drop trigger if exists media_job_touch on public.media_jobs;
create trigger media_job_touch before insert or update on public.media_jobs for each row execute function public.media_job_touch();
drop trigger if exists org_stays on public.media_jobs;
create trigger org_stays before update on public.media_jobs for each row execute function public.org_stays();
alter table public.media_jobs enable row level security;
grant select, insert, update, delete on public.media_jobs to authenticated;
drop policy if exists "team reads media jobs" on public.media_jobs;
create policy "team reads media jobs" on public.media_jobs for select to authenticated using (public.can_teach(org) or public.media_in(org));
drop policy if exists "team makes media jobs" on public.media_jobs;
create policy "team makes media jobs" on public.media_jobs for insert to authenticated with check (public.can_teach(org) or public.media_in(org));
drop policy if exists "team works media jobs" on public.media_jobs;
create policy "team works media jobs" on public.media_jobs for update to authenticated using (public.can_teach(org) or public.media_in(org)) with check (public.can_teach(org) or public.media_in(org));
drop policy if exists "team removes media jobs" on public.media_jobs;
create policy "team removes media jobs" on public.media_jobs for delete to authenticated using (public.can_teach(org) or (public.media_in(org) and made_by = auth.uid()));
-- files: a media manager can read and hand in files; files sent to the media team (mj/<academy>/…) can be cleared by its teachers
drop policy if exists "class members read files" on storage.objects;
create policy "class members read files" on storage.objects for select to authenticated
  using (bucket_id = 'class' and (public.is_member() or public.media_org() is not null));
drop policy if exists "class members upload files" on storage.objects;
create policy "class members upload files" on storage.objects for insert to authenticated
  with check (bucket_id = 'class' and (public.is_member() or (public.media_org() is not null and (storage.foldername(name))[1] = 'mj' and (storage.foldername(name))[2] = public.media_org())));
drop policy if exists "teacher deletes files" on storage.objects;
create policy "teacher deletes files" on storage.objects for delete to authenticated
  using (bucket_id = 'class' and (public.is_owner() or (public.is_teacher() and owner = auth.uid())
    or (public.media_org() is not null and owner = auth.uid())
    or ((storage.foldername(name))[1] = 'mj' and public.can_teach((storage.foldername(name))[2]))));
-- notifications: the media team hears about new requests; the teachers hear when work is handed in
drop policy if exists "own push subs" on public.push_subs;
create policy "own push subs" on public.push_subs for all to authenticated
  using (user_id = auth.uid())
  with check (user_id = auth.uid() and ((student is null and (public.is_teacher() or public.media_org() is not null)) or student = public.my_student()));
create or replace function public.push_targets(p_to text, p_student text)
returns table (endpoint text, p256dh text, auth text) language sql stable security definer set search_path = public as $$
  select s.endpoint, s.p256dh, s.auth from public.push_subs s
  where (p_to = 'teacher' and public.my_student() is not null and not public.my_test() and s.student is null and s.org = public.my_org()
         and not exists (select 1 from public.staff x where x.user_id = s.user_id and x.role = 'media'))
     or (p_to = 'student' and public.can_teach(public.student_org(p_student)) and s.student = p_student)
     or (p_to = 'class' and s.student in (select st.id from public.students st where st.course = p_student and public.can_teach(st.org)))
     or (p_to = 'qa' and s.student in (select k.student from public.qa_askers k where k.question = p_student and public.can_teach(k.org)))
     or (p_to = 'media' and public.can_teach(p_student) and s.student is null and s.org = p_student
         and exists (select 1 from public.staff x where x.user_id = s.user_id and x.role = 'media' and x.org = p_student))
     or (p_to = 'team' and public.media_org() is not null and s.student is null and s.org = public.media_org() and s.user_id <> auth.uid()
         and not exists (select 1 from public.staff x where x.user_id = s.user_id and x.role = 'media'));
$$;
revoke all on function public.push_targets(text, text) from public;
grant execute on function public.push_targets(text, text) to authenticated;
-- Q&A obeys the switch on the server too
create or replace function public.qa_ask(p_body text, p_audio text, p_secs real, p_topic text, p_ident text, p_voice_public boolean) returns text
language plpgsql security definer set search_path = public as $$
declare sid text := public.my_student(); o text; qid text;
begin
  if sid is null then raise exception 'students only'; end if;
  if not public.qa_open() then raise exception 'Q&A is switched off'; end if;
  if coalesce(length(trim(p_body)), 0) = 0 and p_audio is null then raise exception 'empty'; end if;
  o := public.student_org(sid);
  insert into public.qa_questions (org, topic, body, audio, secs, ident, student, voice_public)
    values (o, left(coalesce(p_topic, ''), 40), left(coalesce(p_body, ''), 4000), p_audio, coalesce(p_secs, 0), case when p_ident = 'none' then 'none' else 'shaykh' end,
      case when p_ident = 'none' then null else sid end, coalesce(p_voice_public, false) and p_audio is not null)
    returning id into qid;
  insert into public.qa_askers (question, student, org, seen) values (qid, sid, o, true);
  return qid;
end
$$;
create or replace function public.qa_public(p_q text, p_topic text) returns table (id text, topic text, body text, audio text, secs real, answer text, answer_audio text, answer_secs real, refs text, by_name text, answered_at timestamptz, asked_at timestamptz)
language sql stable security definer set search_path = public as $$
  select q.id, q.topic, q.body, case when q.voice_public then q.audio end, case when q.voice_public then q.secs else 0 end, a.body, a.audio, a.secs, a.refs, a.by_name, a.created_at, q.created_at
  from public.qa_questions q join public.qa_answers a on a.question = q.id
  where q.org = public.my_org() and q.status = 'answered' and a.public
    and (public.qa_open() or public.is_teacher() or public.media_org() is not null)
    and (coalesce(p_topic, '') = '' or q.topic = p_topic)
    and (coalesce(p_q, '') = '' or q.body ilike '%' || p_q || '%' or a.body ilike '%' || p_q || '%')
  order by a.created_at desc limit 200
$$;
revoke all on function public.qa_ask(text, text, real, text, text, boolean) from public;
revoke all on function public.qa_public(text, text) from public;
grant execute on function public.qa_ask(text, text, real, text, text, boolean) to authenticated;
grant execute on function public.qa_public(text, text) to authenticated;
do $$
begin
  alter publication supabase_realtime add table public.media_jobs;
exception when duplicate_object or undefined_object then null;
end
$$;
-- Version 19: the school's records. Terms and the calendar, the attendance register, marks for everything (the gradebook),
-- term reports, and each student's details with an admission number. Adds new things only; nothing is deleted.
create or replace function public.can_head(o text) returns boolean
language sql stable security definer set search_path = public as $$
  select public.is_owner() or (o is not null and o = public.staff_org() and public.staff_head())
$$;
grant execute on function public.can_head(text) to authenticated;
-- terms (the school year in parts), and the calendar: holidays, events, exam weeks, meetings
create table if not exists public.terms (
  id text primary key default 'tm' || replace(gen_random_uuid()::text, '-', ''),
  org text not null default coalesce(public.my_org(), 'main'),
  name text not null default 'Term 1',
  starts_on date not null,
  ends_on date not null,
  created_at timestamptz not null default now(),
  constraint terms_dates check (ends_on >= starts_on)
);
create index if not exists terms_org_idx on public.terms (org, starts_on);
create table if not exists public.events (
  id text primary key default 'ev' || replace(gen_random_uuid()::text, '-', ''),
  org text not null default coalesce(public.my_org(), 'main'),
  course text,
  kind text not null default 'event' check (kind in ('holiday', 'event', 'exam', 'meeting')),
  title text not null default '',
  starts_on date not null,
  ends_on date,
  note text not null default '',
  created_at timestamptz not null default now()
);
create index if not exists events_org_idx on public.events (org, starts_on);
-- the register: one mark per student, class and day
create table if not exists public.register (
  id text primary key,
  org text not null default 'main',
  student text not null references public.students(id) on delete cascade,
  course text not null,
  day date not null,
  status text not null check (status in ('present', 'late', 'absent', 'excused')),
  note text not null default '',
  by_uid uuid default auth.uid(),
  updated_at timestamptz not null default now(),
  unique (student, course, day)
);
create index if not exists register_course_idx on public.register (org, course, day);
-- the gradebook: a mark column (an oral test, a project, a test on paper), and each student's mark in it
create table if not exists public.assessments (
  id text primary key default 'as' || replace(gen_random_uuid()::text, '-', ''),
  org text not null default coalesce(public.my_org(), 'main'),
  course text not null,
  term text,
  title text not null default 'Test',
  kind text not null default 'test' check (kind in ('test', 'oral', 'project', 'homework', 'other')),
  out_of real not null default 100 check (out_of > 0),
  weight real not null default 1 check (weight >= 0),
  on_day date not null default current_date,
  released boolean not null default false,
  created_at timestamptz not null default now()
);
create index if not exists assessments_course_idx on public.assessments (org, course);
create table if not exists public.scores (
  id text primary key,
  org text not null default 'main',
  assessment text not null references public.assessments(id) on delete cascade,
  student text not null references public.students(id) on delete cascade,
  score real,
  note text not null default '',
  updated_at timestamptz not null default now(),
  unique (assessment, student)
);
-- a term report: the teachers' comments (one per class), the head's comment and conduct; the student sees it once it's released
create table if not exists public.reports (
  id text primary key,
  org text not null default 'main',
  student text not null references public.students(id) on delete cascade,
  term text not null references public.terms(id) on delete cascade,
  comments jsonb not null default '{}'::jsonb,
  head_comment text not null default '',
  conduct text not null default '',
  released boolean not null default false,
  data jsonb not null default '{}'::jsonb,
  updated_at timestamptz not null default now(),
  unique (student, term)
);
-- each student: an admission number, and details only the academy's teachers keep (and the student sees their own)
alter table public.students add column if not exists adm_no text;
alter table public.students add column if not exists details jsonb not null default '{}'::jsonb;
create table if not exists public.org_counters (org text primary key references public.orgs(id) on delete cascade, n int not null default 0);
alter table public.org_counters enable row level security;
revoke all on public.org_counters from anon, authenticated;
create or replace function public.adm_no_new() returns trigger
language plpgsql security definer set search_path = public as $$
declare k int; pre text;
begin
  if new.adm_no is null or new.adm_no = '' then
    insert into public.org_counters (org, n) values (new.org, 1) on conflict (org) do update set n = org_counters.n + 1 returning n into k;
    pre := upper(left(regexp_replace(coalesce((select name from public.orgs where id = new.org), 'AH'), '[^A-Za-z]', '', 'g'), 3));
    if new.org = 'main' or coalesce(pre, '') = '' or pre = 'MYC' then pre := 'AH'; end if;
    new.adm_no := pre || '-' || to_char(now(), 'YY') || lpad(k::text, 4, '0');
  end if;
  return new;
end
$$;
drop trigger if exists adm_no_new on public.students;
create trigger adm_no_new before insert on public.students for each row execute function public.adm_no_new();
-- students already here get their numbers, in the order they joined
do $$
declare r record; k int; pre text;
begin
  for r in select id, org from public.students where adm_no is null order by created_at loop
    insert into public.org_counters (org, n) values (r.org, 1) on conflict (org) do update set n = org_counters.n + 1 returning n into k;
    pre := upper(left(regexp_replace(coalesce((select name from public.orgs where id = r.org), 'AH'), '[^A-Za-z]', '', 'g'), 3));
    if r.org = 'main' or coalesce(pre, '') = '' or pre = 'MYC' then pre := 'AH'; end if;
    update public.students set adm_no = pre || '-' || to_char(now(), 'YY') || lpad(k::text, 4, '0') where id = r.id;
  end loop;
end
$$;
-- every new row lands in the right academy and stays there
drop trigger if exists org_from_student on public.register;
create trigger org_from_student before insert on public.register for each row execute function public.org_from_student();
drop trigger if exists org_from_student on public.scores;
create trigger org_from_student before insert on public.scores for each row execute function public.org_from_student();
drop trigger if exists org_from_student on public.reports;
create trigger org_from_student before insert on public.reports for each row execute function public.org_from_student();
do $$
declare t text;
begin
  foreach t in array array['terms', 'events', 'register', 'assessments', 'scores', 'reports'] loop
    execute format('drop trigger if exists org_stays on public.%I', t);
    execute format('create trigger org_stays before update on public.%I for each row execute function public.org_stays()', t);
  end loop;
end
$$;
create or replace function public.stamp_updated() returns trigger language plpgsql as $$ begin new.updated_at := now(); return new; end $$;
drop trigger if exists stamp_updated on public.register;
create trigger stamp_updated before update on public.register for each row execute function public.stamp_updated();
drop trigger if exists stamp_updated on public.scores;
create trigger stamp_updated before update on public.scores for each row execute function public.stamp_updated();
drop trigger if exists stamp_updated on public.reports;
create trigger stamp_updated before update on public.reports for each row execute function public.stamp_updated();
alter table public.terms enable row level security;
alter table public.events enable row level security;
alter table public.register enable row level security;
alter table public.assessments enable row level security;
alter table public.scores enable row level security;
alter table public.reports enable row level security;
grant select, insert, update, delete on public.terms, public.events, public.register, public.assessments, public.scores, public.reports to authenticated;
drop policy if exists "read terms" on public.terms;
create policy "read terms" on public.terms for select to authenticated using (public.in_org(org));
drop policy if exists "heads set terms" on public.terms;
create policy "heads set terms" on public.terms for all to authenticated using (public.can_head(org)) with check (public.can_head(org));
drop policy if exists "read events" on public.events;
create policy "read events" on public.events for select to authenticated using (public.can_teach(org) or (org = public.student_org(public.my_student()) and (course is null or course in (select public.my_courses()))));
drop policy if exists "teachers set events" on public.events;
create policy "teachers set events" on public.events for all to authenticated using (public.can_teach(org)) with check (public.can_teach(org) and (course is not null or public.can_head(org)));
drop policy if exists "read register" on public.register;
create policy "read register" on public.register for select to authenticated using (public.can_teach(org) or student = public.my_student());
drop policy if exists "teachers keep the register" on public.register;
create policy "teachers keep the register" on public.register for all to authenticated using (public.can_teach(org)) with check (public.can_teach(public.student_org(student)));
drop policy if exists "read assessments" on public.assessments;
create policy "read assessments" on public.assessments for select to authenticated using (public.can_teach(org) or (released and org = public.student_org(public.my_student()) and course in (select public.my_courses())));
drop policy if exists "teachers set assessments" on public.assessments;
create policy "teachers set assessments" on public.assessments for all to authenticated using (public.can_teach(org)) with check (public.can_teach(org));
drop policy if exists "read scores" on public.scores;
create policy "read scores" on public.scores for select to authenticated using (public.can_teach(org) or (student = public.my_student() and exists (select 1 from public.assessments a where a.id = assessment and a.released)));
drop policy if exists "teachers give scores" on public.scores;
create policy "teachers give scores" on public.scores for all to authenticated using (public.can_teach(org)) with check (public.can_teach(public.student_org(student)));
drop policy if exists "read reports" on public.reports;
create policy "read reports" on public.reports for select to authenticated using (public.can_teach(org) or (student = public.my_student() and released));
drop policy if exists "teachers write reports" on public.reports;
create policy "teachers write reports" on public.reports for all to authenticated using (public.can_teach(org)) with check (public.can_teach(public.student_org(student)));
do $$
declare t text;
begin
  foreach t in array array['terms', 'events', 'register', 'assessments', 'scores', 'reports'] loop
    begin execute format('alter publication supabase_realtime add table public.%I', t); exception when duplicate_object or undefined_object then null; end;
  end loop;
end
$$;
-- Version 20: fees and receipts, a parent's own view of their children, and applications to join. Adds new things only; nothing is deleted.
-- ---- fees: what is charged (to a class, or to everyone), a student's discount or extra, and what was paid (with a receipt number) ----
create table if not exists public.fee_items (
  id text primary key default 'fi' || replace(gen_random_uuid()::text, '-', ''),
  org text not null default coalesce(public.my_org(), 'main'),
  course text,
  term text,
  title text not null default 'Fees',
  amount numeric(12, 2) not null default 0 check (amount >= 0),
  due_on date,
  created_at timestamptz not null default now()
);
create index if not exists fee_items_org_idx on public.fee_items (org);
create table if not exists public.fee_adjust (
  id text primary key,
  org text not null default 'main',
  student text not null references public.students(id) on delete cascade,
  item text references public.fee_items(id) on delete cascade,
  amount numeric(12, 2) not null default 0,
  note text not null default '',
  created_at timestamptz not null default now()
);
create table if not exists public.payments (
  id text primary key default 'py' || replace(gen_random_uuid()::text, '-', ''),
  org text not null default 'main',
  student text not null references public.students(id) on delete cascade,
  amount numeric(12, 2) not null check (amount > 0),
  method text not null default 'cash' check (method in ('cash', 'mobile', 'bank', 'card', 'other')),
  ref text not null default '',
  paid_on date not null default current_date,
  note text not null default '',
  receipt_no text,
  by_name text not null default '',
  created_at timestamptz not null default now()
);
create index if not exists payments_student_idx on public.payments (student, paid_on desc);
alter table public.org_counters add column if not exists r int not null default 0;
create or replace function public.receipt_no_new() returns trigger
language plpgsql security definer set search_path = public as $$
declare k int;
begin
  if new.receipt_no is null or new.receipt_no = '' then
    insert into public.org_counters (org, n, r) values (new.org, 0, 1) on conflict (org) do update set r = org_counters.r + 1 returning r into k;
    new.receipt_no := 'R' || to_char(coalesce(new.paid_on, current_date), 'YY') || '-' || lpad(k::text, 5, '0');
  end if;
  return new;
end
$$;
-- ---- parents: a private link per parent; their phone sees their own children only, and never changes anything ----
create table if not exists public.guardians (
  id text primary key default 'gd' || replace(gen_random_uuid()::text, '-', ''),
  org text not null default 'main',
  student text not null references public.students(id) on delete cascade,
  name text not null default '',
  phone text not null default '',
  relation text not null default '',
  invite text not null unique default replace(gen_random_uuid()::text, '-', ''),
  created_at timestamptz not null default now()
);
create index if not exists guardians_student_idx on public.guardians (student);
create table if not exists public.guardian_devices (
  user_id uuid not null references auth.users(id) on delete cascade,
  guardian text not null references public.guardians(id) on delete cascade,
  label text not null default '',
  created_at timestamptz not null default now(),
  primary key (user_id, guardian)
);
create or replace function public.my_kids() returns setof text
language sql stable security definer set search_path = public as $$
  select g.student from public.guardian_devices d join public.guardians g on g.id = d.guardian where d.user_id = auth.uid()
$$;
create or replace function public.is_kid(sid text) returns boolean
language sql stable security definer set search_path = public as $$
  select sid is not null and exists (select 1 from public.guardian_devices d join public.guardians g on g.id = d.guardian where d.user_id = auth.uid() and g.student = sid)
$$;
create or replace function public.kid_orgs() returns setof text
language sql stable security definer set search_path = public as $$
  select distinct st.org from public.students st where st.id in (select public.my_kids())
$$;
create or replace function public.kid_courses() returns setof text
language sql stable security definer set search_path = public as $$
  select st.course from public.students st where st.id in (select public.my_kids())
  union select e.course from public.enrolments e where e.student in (select public.my_kids())
$$;
create or replace function public.my_guardian_ids() returns setof text
language sql stable security definer set search_path = public as $$
  select guardian from public.guardian_devices where user_id = auth.uid()
$$;
create or replace function public.guardian_org(p_guardian text) returns text
language sql stable security definer set search_path = public as $$
  select org from public.guardians where id = p_guardian
$$;
revoke all on function public.my_guardian_ids() from public;
revoke all on function public.guardian_org(text) from public;
grant execute on function public.my_guardian_ids() to authenticated;
grant execute on function public.guardian_org(text) to authenticated;
revoke all on function public.my_kids() from public;
revoke all on function public.is_kid(text) from public;
revoke all on function public.kid_orgs() from public;
revoke all on function public.kid_courses() from public;
grant execute on function public.my_kids() to authenticated;
grant execute on function public.is_kid(text) to authenticated;
grant execute on function public.kid_orgs() to authenticated;
grant execute on function public.kid_courses() to authenticated;
-- a parent opens their link: this phone now sees that child (a student's own phone can't become a parent's)
create or replace function public.claim_guardian(code text) returns text
language plpgsql security definer set search_path = public as $$
declare g public.guardians;
begin
  if auth.uid() is null then raise exception 'not signed in'; end if;
  if public.my_student() is not null then raise exception 'this is a student''s phone'; end if;
  if public.is_teacher() or public.media_org() is not null then raise exception 'staff sign in instead'; end if;
  select * into g from public.guardians where invite = claim_guardian.code;
  if g.id is null then raise exception 'invalid link'; end if;
  insert into public.guardian_devices (user_id, guardian) values (auth.uid(), g.id) on conflict do nothing;
  return g.student;
end
$$;
create or replace function public.guardian_link(p_guardian text) returns text
language plpgsql security definer set search_path = public as $$
declare c text := replace(gen_random_uuid()::text, '-', ''); g public.guardians;
begin
  select * into g from public.guardians where id = p_guardian;
  if g.id is null or not public.can_teach(public.student_org(g.student)) then raise exception 'teacher only'; end if;
  update public.guardians set invite = c where id = p_guardian;
  delete from public.guardian_devices where guardian = p_guardian;
  return c;
end
$$;
revoke all on function public.claim_guardian(text) from public;
revoke all on function public.guardian_link(text) from public;
grant execute on function public.claim_guardian(text) to authenticated;
grant execute on function public.guardian_link(text) to authenticated;
create or replace function public.whoami() returns json
language sql stable security definer set search_path = public as $$
  select json_build_object('teacher', public.is_teacher(), 'owner', public.is_owner(), 'org', public.my_org(),
    'head', public.is_owner() or public.staff_head(), 'student', public.my_student(), 'test', public.my_test(),
    'media', public.media_org() is not null, 'paid', public.can_pay(), 'qa', public.qa_open(),
    'qa_all_off', coalesce((select (settings ->> 'qa_off_all')::boolean from public.orgs where id = 'main'), false),
    'guardian', exists (select 1 from public.guardian_devices where user_id = auth.uid()))
$$;
grant execute on function public.whoami() to anon, authenticated;
-- ---- applications: someone applies on the academy's page; a teacher accepts (a student and their link are made) or declines ----
create table if not exists public.applications (
  id text primary key default 'ap' || replace(gen_random_uuid()::text, '-', ''),
  org text not null references public.orgs(id) on delete cascade,
  course text,
  name text not null default '',
  phone text not null default '',
  guardian text not null default '',
  note text not null default '',
  status text not null default 'new' check (status in ('new', 'accepted', 'declined')),
  student text,
  created_at timestamptz not null default now()
);
create index if not exists applications_org_idx on public.applications (org, status, created_at desc);
create or replace function public.apply_to(p_slug text, p_course text, p_name text, p_phone text, p_guardian text, p_note text) returns text
language plpgsql security definer set search_path = public as $$
declare o public.orgs; nm text := left(trim(coalesce(p_name, '')), 80); ph text := left(regexp_replace(coalesce(p_phone, ''), '[^0-9+ ]', '', 'g'), 30);
begin
  select * into o from public.orgs where active and slug is not null and lower(slug) = lower(p_slug);
  if o.id is null or not coalesce((o.settings ->> 'apply')::boolean, false) then raise exception 'applications are closed'; end if;
  if length(nm) < 2 or length(regexp_replace(ph, '[^0-9]', '', 'g')) < 7 then raise exception 'a name and a phone number'; end if;
  if p_course is not null and p_course <> '' and not exists (select 1 from public.classes where id = p_course and org = o.id) then raise exception 'no such class'; end if;
  if (select count(*) from public.applications where org = o.id and created_at > now() - interval '1 day') >= 200 then raise exception 'too many today'; end if;
  if (select count(*) from public.applications where org = o.id and phone = ph and created_at > now() - interval '1 day') >= 3 then raise exception 'already sent'; end if;
  insert into public.applications (org, course, name, phone, guardian, note) values (o.id, nullif(p_course, ''), nm, ph, left(trim(coalesce(p_guardian, '')), 80), left(trim(coalesce(p_note, '')), 600));
  return 'ok';
end
$$;
create or replace function public.application_accept(p_id text, p_course text) returns json
language plpgsql security definer set search_path = public as $$
declare a public.applications; sid text; inv text; c text;
  cols text[] := array['#2E7D5B', '#1E6BFF', '#7652C8', '#D9622B', '#C2185B', '#0F766E', '#B45309'];
begin
  select * into a from public.applications where id = p_id for update;
  if a.id is null or not public.can_teach(a.org) then raise exception 'not allowed'; end if;
  if a.status = 'accepted' and a.student is not null then select invite into inv from public.students where id = a.student; return json_build_object('student', a.student, 'invite', inv); end if;
  c := coalesce(nullif(p_course, ''), a.course);
  if c is null or not exists (select 1 from public.classes where id = c and org = a.org) and not (a.org = 'main' and c in ('read', 'ar')) then raise exception 'choose a class'; end if;
  insert into public.students (name, color, course, org, details) values (a.name, cols[1 + floor(random() * array_length(cols, 1))::int], c, a.org, jsonb_build_object('phone', a.phone, 'guardian', a.guardian)) returning id, invite into sid, inv;
  update public.applications set status = 'accepted', student = sid, course = c where id = a.id;
  return json_build_object('student', sid, 'invite', inv);
end
$$;
revoke all on function public.apply_to(text, text, text, text, text, text) from public;
revoke all on function public.application_accept(text, text) from public;
grant execute on function public.apply_to(text, text, text, text, text, text) to anon, authenticated;
grant execute on function public.application_accept(text, text) to authenticated;
-- the academy's page says whether it takes applications, and lists its classes with their ids for the form
create or replace function public.academy_public(p_slug text) returns json
language sql stable security definer set search_path = public as $$
  select json_build_object('id', o.id, 'name', o.name, 'logo', o.logo, 'about', o.about, 'theme', o.theme, 'slug', o.slug, 'apply', coalesce((o.settings ->> 'apply')::boolean, false),
    'classes', coalesce((select json_agg(json_build_object('id', c.id, 'subject', c.subject, 'name', c.name, 'lang', c.lang) order by c.subject, c.ord) from public.classes c where c.org = o.id), '[]'::json))
  from public.orgs o where o.active and o.slug is not null and lower(o.slug) = lower(p_slug)
$$;
revoke all on function public.academy_public(text) from public;
grant execute on function public.academy_public(text) to anon, authenticated;
-- ---- every new row lands in the right academy and stays there ----
drop trigger if exists org_from_student on public.fee_adjust;
create trigger org_from_student before insert on public.fee_adjust for each row execute function public.org_from_student();
drop trigger if exists org_from_student on public.payments;
create trigger org_from_student before insert on public.payments for each row execute function public.org_from_student();
drop trigger if exists org_from_student on public.guardians;
create trigger org_from_student before insert on public.guardians for each row execute function public.org_from_student();
drop trigger if exists receipt_no_new on public.payments;
create trigger receipt_no_new before insert on public.payments for each row execute function public.receipt_no_new();
do $$
declare t text;
begin
  foreach t in array array['fee_items', 'fee_adjust', 'payments', 'guardians', 'applications'] loop
    execute format('drop trigger if exists org_stays on public.%I', t);
    execute format('create trigger org_stays before update on public.%I for each row execute function public.org_stays()', t);
  end loop;
end
$$;
alter table public.fee_items enable row level security;
alter table public.fee_adjust enable row level security;
alter table public.payments enable row level security;
alter table public.guardians enable row level security;
alter table public.guardian_devices enable row level security;
alter table public.applications enable row level security;
grant select, insert, update, delete on public.fee_items, public.fee_adjust, public.payments, public.guardians, public.guardian_devices, public.applications to authenticated;
-- fees: the head (and you) keep them; a student and their parents see their own
drop policy if exists "read fee items" on public.fee_items;
create policy "read fee items" on public.fee_items for select to authenticated using (public.can_head(org)
  or (org = public.student_org(public.my_student()) and (course is null or course in (select public.my_courses())))
  or (org in (select public.kid_orgs()) and (course is null or course in (select public.kid_courses()))));
drop policy if exists "heads set fee items" on public.fee_items;
create policy "heads set fee items" on public.fee_items for all to authenticated using (public.can_head(org)) with check (public.can_head(org));
drop policy if exists "read fee adjust" on public.fee_adjust;
create policy "read fee adjust" on public.fee_adjust for select to authenticated using (public.can_head(org) or student = public.my_student() or public.is_kid(student));
drop policy if exists "heads adjust fees" on public.fee_adjust;
create policy "heads adjust fees" on public.fee_adjust for all to authenticated using (public.can_head(org)) with check (public.can_head(public.student_org(student)));
drop policy if exists "read payments" on public.payments;
create policy "read payments" on public.payments for select to authenticated using (public.can_head(org) or student = public.my_student() or public.is_kid(student));
drop policy if exists "heads record payments" on public.payments;
create policy "heads record payments" on public.payments for all to authenticated using (public.can_head(org)) with check (public.can_head(public.student_org(student)));
-- parents: teachers add them; a parent's phone reads its own parent records
drop policy if exists "read guardians" on public.guardians;
create policy "read guardians" on public.guardians for select to authenticated using (public.can_teach(org) or id in (select public.my_guardian_ids()));
drop policy if exists "teachers add guardians" on public.guardians;
create policy "teachers add guardians" on public.guardians for all to authenticated using (public.can_teach(org)) with check (public.can_teach(public.student_org(student)));
drop policy if exists "read guardian devices" on public.guardian_devices;
create policy "read guardian devices" on public.guardian_devices for select to authenticated using (user_id = auth.uid() or public.can_teach(public.guardian_org(guardian)));
drop policy if exists "teachers remove guardian devices" on public.guardian_devices;
create policy "teachers remove guardian devices" on public.guardian_devices for delete to authenticated using (user_id = auth.uid() or public.can_teach(public.guardian_org(guardian)));
revoke insert, update on public.guardian_devices from authenticated;
drop policy if exists "teachers see applications" on public.applications;
create policy "teachers see applications" on public.applications for select to authenticated using (public.can_teach(org));
drop policy if exists "teachers sort applications" on public.applications;
create policy "teachers sort applications" on public.applications for update to authenticated using (public.can_teach(org)) with check (public.can_teach(org));
drop policy if exists "teachers remove applications" on public.applications;
create policy "teachers remove applications" on public.applications for delete to authenticated using (public.can_teach(org));
-- what a parent's phone may read: their own children's school life, nothing else (and nothing about other children)
drop policy if exists "parents read students" on public.students;
create policy "parents read students" on public.students for select to authenticated using (public.is_kid(id));
drop policy if exists "parents read academy" on public.orgs;
create policy "parents read academy" on public.orgs for select to authenticated using (id in (select public.kid_orgs()));
drop policy if exists "parents read classes" on public.classes;
create policy "parents read classes" on public.classes for select to authenticated using (id in (select public.kid_courses()));
drop policy if exists "parents read enrolments" on public.enrolments;
create policy "parents read enrolments" on public.enrolments for select to authenticated using (public.is_kid(student));
drop policy if exists "parents read timetable" on public.timetable;
create policy "parents read timetable" on public.timetable for select to authenticated using (org in (select public.kid_orgs()) and course in (select public.kid_courses()));
drop policy if exists "parents read notices" on public.notices;
create policy "parents read notices" on public.notices for select to authenticated using (org in (select public.kid_orgs()) and course in (select public.kid_courses()));
drop policy if exists "parents read events" on public.events;
create policy "parents read events" on public.events for select to authenticated using (org in (select public.kid_orgs()) and (course is null or course in (select public.kid_courses())));
drop policy if exists "parents read terms" on public.terms;
create policy "parents read terms" on public.terms for select to authenticated using (org in (select public.kid_orgs()));
drop policy if exists "parents read exams" on public.exams;
create policy "parents read exams" on public.exams for select to authenticated using (not draft and org in (select public.kid_orgs()) and course in (select public.kid_courses()));
drop policy if exists "parents read attempts" on public.exam_attempts;
create policy "parents read attempts" on public.exam_attempts for select to authenticated using (public.is_kid(student));
drop policy if exists "parents read marks" on public.exam_marks;
create policy "parents read marks" on public.exam_marks for select to authenticated using (released and public.is_kid(student));
drop policy if exists "parents read certificates" on public.certificates;
create policy "parents read certificates" on public.certificates for select to authenticated using (public.is_kid(student));
drop policy if exists "parents read register" on public.register;
create policy "parents read register" on public.register for select to authenticated using (public.is_kid(student));
drop policy if exists "parents read assessments" on public.assessments;
create policy "parents read assessments" on public.assessments for select to authenticated using (released and org in (select public.kid_orgs()) and course in (select public.kid_courses()));
drop policy if exists "parents read scores" on public.scores;
create policy "parents read scores" on public.scores for select to authenticated using (public.is_kid(student) and exists (select 1 from public.assessments a where a.id = assessment and a.released));
drop policy if exists "parents read reports" on public.reports;
create policy "parents read reports" on public.reports for select to authenticated using (released and public.is_kid(student));
drop policy if exists "parents read recitation" on public.recite_progress;
create policy "parents read recitation" on public.recite_progress for select to authenticated using (public.is_kid(student));
drop policy if exists "parents read views" on public.views;
create policy "parents read views" on public.views for select to authenticated using (public.is_kid(student) and not test);
drop policy if exists "parents read arabic lessons" on public.ar_lessons;
create policy "parents read arabic lessons" on public.ar_lessons for select to authenticated using (not draft and org in (select public.kid_orgs()) and course in (select public.kid_courses()));
drop policy if exists "parents read lessons" on public.lessons;
create policy "parents read lessons" on public.lessons for select to authenticated using (org in (select public.kid_orgs()) and 'read' in (select public.kid_courses()));
-- notifications: a parent's phone hears what their child hears (class notices, absences, reports, fees), never the child's private Q&A
alter table public.push_subs add column if not exists guardian boolean not null default false;
drop policy if exists "own push subs" on public.push_subs;
create policy "own push subs" on public.push_subs for all to authenticated
  using (user_id = auth.uid())
  with check (user_id = auth.uid() and ((student is null and (public.is_teacher() or public.media_org() is not null)) or student = public.my_student() or (guardian and public.is_kid(student))));
create or replace function public.push_targets(p_to text, p_student text)
returns table (endpoint text, p256dh text, auth text) language sql stable security definer set search_path = public as $$
  select s.endpoint, s.p256dh, s.auth from public.push_subs s
  where (p_to = 'teacher' and public.my_student() is not null and not public.my_test() and s.student is null and s.org = public.my_org()
         and not exists (select 1 from public.staff x where x.user_id = s.user_id and x.role = 'media'))
     or (p_to = 'student' and public.can_teach(public.student_org(p_student)) and s.student = p_student)
     or (p_to = 'class' and s.student in (select st.id from public.students st where st.course = p_student and public.can_teach(st.org)))
     or (p_to = 'qa' and not s.guardian and s.student in (select k.student from public.qa_askers k where k.question = p_student and public.can_teach(k.org)))
     or (p_to = 'media' and public.can_teach(p_student) and s.student is null and s.org = p_student
         and exists (select 1 from public.staff x where x.user_id = s.user_id and x.role = 'media' and x.org = p_student))
     or (p_to = 'team' and public.media_org() is not null and s.student is null and s.org = public.media_org() and s.user_id <> auth.uid()
         and not exists (select 1 from public.staff x where x.user_id = s.user_id and x.role = 'media'))
     or (p_to = 'parents' and s.guardian and public.can_teach(public.student_org(p_student)) and s.student = p_student);
$$;
revoke all on function public.push_targets(text, text) from public;
grant execute on function public.push_targets(text, text) to authenticated;
do $$
declare t text;
begin
  foreach t in array array['fee_items', 'fee_adjust', 'payments', 'guardians', 'applications'] loop
    begin execute format('alter publication supabase_realtime add table public.%I', t); exception when duplicate_object or undefined_object then null; end;
  end loop;
end
$$;
-- Version 21: roles (one person can hold several), and notifications each person chooses. Adds new things only; nothing is deleted.
-- ---- roles: head, teacher, registrar, secretary, bursar, site manager; and the media team's video editor and social media manager ----
alter table public.staff add column if not exists roles text[] not null default '{}';
alter table public.org_invites add column if not exists roles text[] not null default '{}';
update public.staff set roles = array[role] where cardinality(roles) = 0;
create or replace function public.staff_roles() returns text[]
language sql stable security definer set search_path = public as $$
  select coalesce((select case when cardinality(roles) > 0 then roles else array[role] end from public.staff where user_id = auth.uid()), '{}'::text[])
$$;
-- anyone with a school role is staff of the school (sees its students); someone with only media roles is not
create or replace function public.staff_org() returns text
language sql stable security definer set search_path = public as $$
  select org from public.staff where user_id = auth.uid()
    and (case when cardinality(roles) > 0 then roles else array[role] end) && array['head', 'teacher', 'registrar', 'secretary', 'bursar', 'site']
$$;
create or replace function public.media_org() returns text
language sql stable security definer set search_path = public as $$
  select org from public.staff where user_id = auth.uid()
    and (case when cardinality(roles) > 0 then roles else array[role] end) && array['media', 'editor', 'social']
$$;
create or replace function public.staff_head() returns boolean
language sql stable security definer set search_path = public as $$
  select 'head' = any(public.staff_roles()) and public.staff_org() is not null
$$;
create or replace function public.has_role(o text, want text[]) returns boolean
language sql stable security definer set search_path = public as $$
  select public.is_owner() or (o is not null and o = public.staff_org() and public.staff_roles() && (want || array['head']))
$$;
create or replace function public.can_fees(o text) returns boolean language sql stable security definer set search_path = public as $$ select public.has_role(o, array['bursar']) $$;
create or replace function public.can_office(o text) returns boolean language sql stable security definer set search_path = public as $$ select public.has_role(o, array['secretary', 'registrar']) $$;
create or replace function public.can_site(o text) returns boolean language sql stable security definer set search_path = public as $$ select public.has_role(o, array['site']) $$;
grant execute on function public.staff_roles() to authenticated;
grant execute on function public.has_role(text, text[]) to authenticated;
grant execute on function public.can_fees(text) to authenticated;
grant execute on function public.can_office(text) to authenticated;
grant execute on function public.can_site(text) to authenticated;
create or replace function public.whoami() returns json
language sql stable security definer set search_path = public as $$
  select json_build_object('teacher', public.is_teacher(), 'owner', public.is_owner(), 'org', public.my_org(),
    'head', public.is_owner() or public.staff_head(), 'student', public.my_student(), 'test', public.my_test(),
    'media', public.media_org() is not null, 'paid', public.can_pay(), 'qa', public.qa_open(),
    'qa_all_off', coalesce((select (settings ->> 'qa_off_all')::boolean from public.orgs where id = 'main'), false),
    'guardian', exists (select 1 from public.guardian_devices where user_id = auth.uid()),
    'roles', case when public.is_owner() then array['head'] else public.staff_roles() end)
$$;
grant execute on function public.whoami() to anon, authenticated;
-- the main role (for older screens): head, else teacher, else media
create or replace function public.role_main(r text[]) returns text language sql immutable as $$
  select case when 'head' = any(r) then 'head' when r && array['teacher', 'registrar', 'secretary', 'bursar', 'site'] then 'teacher' else 'media' end
$$;
-- an invite with roles (you or the head); only you can make a head
create or replace function public.academy_invite_roles(p_org text, p_roles text[]) returns text
language plpgsql security definer set search_path = public as $$
declare c text; r text[];
begin
  select array(select distinct x from unnest(coalesce(p_roles, '{}')) x where x in ('head', 'teacher', 'registrar', 'secretary', 'bursar', 'site', 'editor', 'social')) into r;
  if cardinality(r) = 0 then raise exception 'choose a role'; end if;
  if p_org is null or not coalesce(public.is_owner() or (p_org = public.staff_org() and public.staff_head()), false) then raise exception 'not allowed'; end if;
  if 'head' = any(r) and not public.is_owner() then raise exception 'only the owner makes a head'; end if;
  insert into public.org_invites (org, role, roles) values (p_org, public.role_main(r), r) returning code into c;
  return c;
end
$$;
create or replace function public.claim_staff(code text) returns text
language plpgsql security definer set search_path = public as $$
declare i public.org_invites; add text[]; cur text[];
begin
  if auth.uid() is null or coalesce((auth.jwt() ->> 'is_anonymous')::boolean, false) then raise exception 'sign in first'; end if;
  if public.is_owner() then raise exception 'you are the owner'; end if;
  select * into i from public.org_invites where org_invites.code = claim_staff.code for update;
  if i.code is null or (i.used_by is not null and i.used_by <> auth.uid()) then raise exception 'invalid invite'; end if;
  if exists (select 1 from public.staff where user_id = auth.uid() and org <> i.org) then raise exception 'already in another academy'; end if;
  update public.org_invites set used_by = auth.uid(), used_at = now() where org_invites.code = i.code;
  add := case when cardinality(i.roles) > 0 then i.roles when i.role = 'media' then array['editor', 'social'] else array[i.role] end;
  select case when cardinality(roles) > 0 then roles else array[role] end into cur from public.staff where user_id = auth.uid();
  cur := array(select distinct x from unnest(coalesce(cur, '{}') || add) x);
  insert into public.staff (user_id, org, role, roles, email) values (auth.uid(), i.org, public.role_main(cur), cur, coalesce(auth.jwt() ->> 'email', ''))
  on conflict (user_id) do update set roles = excluded.roles, role = excluded.role;
  return i.org;
end
$$;
-- the head (or you) sets someone's roles; nobody can take away their own headship, and only you make heads
create or replace function public.staff_set_roles(p_user uuid, p_roles text[]) returns text[]
language plpgsql security definer set search_path = public as $$
declare st public.staff; r text[]; had text[];
begin
  select * into st from public.staff where user_id = p_user for update;
  if st.user_id is null or not coalesce(public.is_owner() or (st.org = public.staff_org() and public.staff_head()), false) then raise exception 'not allowed'; end if;
  select array(select distinct x from unnest(coalesce(p_roles, '{}')) x where x in ('head', 'teacher', 'registrar', 'secretary', 'bursar', 'site', 'editor', 'social')) into r;
  if cardinality(r) = 0 then raise exception 'choose a role'; end if;
  had := case when cardinality(st.roles) > 0 then st.roles else array[st.role] end;
  if not public.is_owner() and (('head' = any(r)) <> ('head' = any(had))) then raise exception 'only the owner changes who is head'; end if;
  update public.staff set roles = r, role = public.role_main(r) where user_id = p_user;
  return r;
end
$$;
revoke all on function public.academy_invite_roles(text, text[]) from public;
revoke all on function public.claim_staff(text) from public;
revoke all on function public.staff_set_roles(uuid, text[]) from public;
grant execute on function public.academy_invite_roles(text, text[]) to authenticated;
grant execute on function public.claim_staff(text) to authenticated;
grant execute on function public.staff_set_roles(uuid, text[]) to authenticated;
create or replace function public.academies() returns table (id text, name text, active boolean, teachers bigint, students bigint, created_at timestamptz)
language sql stable security definer set search_path = public as $$
  select o.id, o.name, o.active, (select count(*) from public.staff s where s.org = o.id and public.role_main(case when cardinality(s.roles) > 0 then s.roles else array[s.role] end) <> 'media'), (select count(*) from public.students st where st.org = o.id), o.created_at
  from public.orgs o where public.is_owner() and o.id <> 'main' order by o.created_at;
$$;
revoke all on function public.academies() from public;
grant execute on function public.academies() to authenticated;
-- what each role may change: fees (bursar), the calendar and terms (secretary, registrar), the academy's page and look (site manager)
drop policy if exists "read fee items" on public.fee_items;
create policy "read fee items" on public.fee_items for select to authenticated using (public.can_fees(org) or public.can_head(org)
  or (org = public.student_org(public.my_student()) and (course is null or course in (select public.my_courses())))
  or (org in (select public.kid_orgs()) and (course is null or course in (select public.kid_courses()))));
drop policy if exists "heads set fee items" on public.fee_items;
create policy "heads set fee items" on public.fee_items for all to authenticated using (public.can_fees(org)) with check (public.can_fees(org));
drop policy if exists "read fee adjust" on public.fee_adjust;
create policy "read fee adjust" on public.fee_adjust for select to authenticated using (public.can_fees(org) or student = public.my_student() or public.is_kid(student));
drop policy if exists "heads adjust fees" on public.fee_adjust;
create policy "heads adjust fees" on public.fee_adjust for all to authenticated using (public.can_fees(org)) with check (public.can_fees(public.student_org(student)));
drop policy if exists "read payments" on public.payments;
create policy "read payments" on public.payments for select to authenticated using (public.can_fees(org) or student = public.my_student() or public.is_kid(student));
drop policy if exists "heads record payments" on public.payments;
create policy "heads record payments" on public.payments for all to authenticated using (public.can_fees(org)) with check (public.can_fees(public.student_org(student)));
drop policy if exists "heads set terms" on public.terms;
create policy "heads set terms" on public.terms for all to authenticated using (public.can_office(org)) with check (public.can_office(org));
drop policy if exists "teachers set events" on public.events;
create policy "teachers set events" on public.events for all to authenticated using (public.can_teach(org)) with check (public.can_teach(org) and (course is not null or public.can_office(org)));
drop policy if exists "heads style academy" on public.orgs;
create policy "heads style academy" on public.orgs for update to authenticated using (public.is_owner() or (id = public.staff_org() and (public.staff_head() or public.can_site(id)))) with check (public.is_owner() or (id = public.staff_org() and (public.staff_head() or public.can_site(id))));
-- ---- notifications each person chooses: a phone keeps the kinds it doesn't want ----
alter table public.push_subs add column if not exists off text[] not null default '{}';
-- who hears what, by role: questions go to teachers and the head (not the bursar or the media team); media requests go to the media team
create or replace function public.roles_of(u uuid) returns text[]
language sql stable security definer set search_path = public as $$
  select (select case when cardinality(roles) > 0 then roles else array[role] end from public.staff where user_id = u)
$$;
revoke all on function public.roles_of(uuid) from public;
create or replace function public.push_targets(p_to text, p_student text)
returns table (endpoint text, p256dh text, auth text) language sql stable security definer set search_path = public as $$
  select s.endpoint, s.p256dh, s.auth from public.push_subs s
  where (p_to = 'teacher' and public.my_student() is not null and not public.my_test() and s.student is null and s.org = public.my_org()
         and (coalesce(public.roles_of(s.user_id) && array['teacher', 'head'], false) or exists (select 1 from public.teachers o where o.user_id = s.user_id)))
     or (p_to = 'student' and public.can_teach(public.student_org(p_student)) and s.student = p_student)
     or (p_to = 'class' and s.student in (select st.id from public.students st where st.course = p_student and public.can_teach(st.org)))
     or (p_to = 'qa' and not s.guardian and s.student in (select k.student from public.qa_askers k where k.question = p_student and public.can_teach(k.org)))
     or (p_to = 'media' and public.can_teach(p_student) and s.student is null and s.org = p_student
         and coalesce(public.roles_of(s.user_id) && array['media', 'editor', 'social'], false))
     or (p_to = 'team' and public.media_org() is not null and s.student is null and s.org = public.media_org() and s.user_id <> auth.uid()
         and (coalesce(public.roles_of(s.user_id) && array['teacher', 'head'], false) or exists (select 1 from public.teachers o where o.user_id = s.user_id)))
     or (p_to = 'parents' and s.guardian and public.can_teach(public.student_org(p_student)) and s.student = p_student);
$$;
revoke all on function public.push_targets(text, text) from public;
grant execute on function public.push_targets(text, text) to authenticated;
create or replace function public.push_targets2(p_to text, p_student text, p_topic text)
returns table (endpoint text, p256dh text, auth text) language sql stable security definer set search_path = public as $$
  select t.endpoint, t.p256dh, t.auth from public.push_targets(p_to, p_student) t join public.push_subs s on s.endpoint = t.endpoint
  where p_topic is null or p_topic = '' or not (p_topic = any(s.off))
$$;
revoke all on function public.push_targets2(text, text, text) from public;
grant execute on function public.push_targets2(text, text, text) to authenticated;
create or replace function public.reminders_due(p_key text)
returns table (endpoint text, p256dh text, auth text, title text, body text, tag text)
language plpgsql security definer set search_path = public as $$
declare k text; r record;
begin
  if coalesce(length(p_key), 0) < 24 then raise exception 'bad key'; end if;
  select v into k from public.app_keys where app_keys.k = 'reminder';
  if k is null then insert into public.app_keys (k, v) values ('reminder', p_key) on conflict do nothing; select v into k from public.app_keys where app_keys.k = 'reminder'; end if;
  if k <> p_key then raise exception 'bad key'; end if;
  for r in
    select t.*, (now() at time zone t.tz) as loc from public.timetable t
    where extract(dow from (now() at time zone t.tz)) = t.dow
      and t.at_time > (now() at time zone t.tz)::time
      and t.at_time <= ((now() at time zone t.tz) + interval '20 minutes')::time
      and not exists (select 1 from public.reminders_sent x where x.slot = t.id and x.day = (now() at time zone t.tz)::date)
  loop
    insert into public.reminders_sent (slot, day) values (r.id, (r.loc)::date) on conflict do nothing;
    return query
      select s.endpoint, s.p256dh, s.auth,
        ('Class at ' || to_char(r.at_time, 'HH24:MI'))::text,
        coalesce((select c.name from public.classes c where c.id = r.course), case r.course when 'ar' then 'Arabic class' else 'Reading class' end) || case when r.note <> '' then ' · ' || r.note else '' end,
        ('class-' || r.id)::text
      from public.push_subs s
      where not ('reminder' = any(s.off))
        and ((s.student in (select st.id from public.students st where st.course = r.course and st.org = r.org)
          or s.student in (select e.student from public.enrolments e where e.course = r.course and e.org = r.org))
         or (s.student is null and s.org = r.org and not exists (select 1 from public.staff x where x.user_id = s.user_id and public.role_main(case when cardinality(x.roles) > 0 then x.roles else array[x.role] end) = 'media')));
  end loop;
end
$$;
revoke all on function public.reminders_due(text) from public;
grant execute on function public.reminders_due(text) to anon, authenticated;
-- students' messages to their teachers, and their Q&A questions: only teachers (and the head) read them, not the office or the bursar
create or replace function public.can_class(o text) returns boolean language sql stable security definer set search_path = public as $$ select public.has_role(o, array['teacher']) $$;
grant execute on function public.can_class(text) to authenticated;
drop policy if exists "read msgs" on public.msgs;
create policy "read msgs" on public.msgs for select to authenticated using (public.can_class(org) or student = public.my_student());
drop policy if exists "send msgs" on public.msgs;
create policy "send msgs" on public.msgs for insert to authenticated with check (
  public.can_class(public.student_org(student)) or (student = public.my_student() and sender = 'student' and (kind in ('voice', 'photo', 'text', 'hwans') or (kind = 'demo' and public.my_test())))
);
drop policy if exists "mark msgs seen" on public.msgs;
create policy "mark msgs seen" on public.msgs for update to authenticated
  using (public.can_class(org) or student = public.my_student())
  with check (public.can_class(org) or student = public.my_student());
drop policy if exists "teacher deletes msgs" on public.msgs;
create policy "teacher deletes msgs" on public.msgs for delete to authenticated using (public.can_class(org));
drop policy if exists "teachers read questions" on public.qa_questions;
create policy "teachers read questions" on public.qa_questions for select to authenticated using (public.can_class(org));
drop policy if exists "teachers sort questions" on public.qa_questions;
create policy "teachers sort questions" on public.qa_questions for update to authenticated using (public.can_class(org)) with check (public.can_class(org));
drop policy if exists "teachers remove questions" on public.qa_questions;
create policy "teachers remove questions" on public.qa_questions for delete to authenticated using (public.can_class(org));
drop policy if exists "teachers answer" on public.qa_answers;
create policy "teachers answer" on public.qa_answers for all to authenticated using (public.can_class(org)) with check (public.can_class(org));
-- the site manager looks after the page and the look; the head alone sets when students may message, and Q&A on or off
create or replace function public.org_head_keys() returns trigger
language plpgsql security definer set search_path = public as $$
declare k text;
begin
  if not (public.is_owner() or public.staff_head()) then
    foreach k in array array['msgHours', 'qa_off'] loop
      if coalesce(new.settings -> k, 'null'::jsonb) is distinct from coalesce(old.settings -> k, 'null'::jsonb) then
        new.settings := case when old.settings ? k then jsonb_set(coalesce(new.settings, '{}'::jsonb), array[k], old.settings -> k) else coalesce(new.settings, '{}'::jsonb) - k end;
      end if;
    end loop;
    if new.active is distinct from old.active then new.active := old.active; end if;
  end if;
  return new;
end
$$;
drop trigger if exists org_head_keys on public.orgs;
create trigger org_head_keys before update on public.orgs for each row execute function public.org_head_keys();
-- Version 22: the studio's plan (long videos and Shorts: your ideas, scripts, what's planned and posted). Adds new things only; nothing is deleted.
create table if not exists public.studio_ideas (
  id text primary key,
  title text not null default '',
  notes text not null default '',
  script text not null default '',
  status text not null default 'idea' check (status in ('idea', 'script', 'made', 'posted')),
  fmt text not null default 'short' check (fmt in ('short', 'long')),
  plan_on date,
  posted_on date,
  url text not null default '',
  by_user uuid default auth.uid(),
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now()
);
alter table public.studio_ideas enable row level security;
grant select, insert, update, delete on public.studio_ideas to authenticated;
-- the studio is yours: you, and your own media team (not an academy's)
drop policy if exists "my studio plan" on public.studio_ideas;
create policy "my studio plan" on public.studio_ideas for all to authenticated
  using (public.is_owner() or public.media_org() = 'main')
  with check (public.is_owner() or public.media_org() = 'main');
create or replace function public.studio_ideas_touch() returns trigger language plpgsql as $$ begin new.updated_at := now(); return new; end $$;
drop trigger if exists studio_ideas_touch on public.studio_ideas;
create trigger studio_ideas_touch before update on public.studio_ideas for each row execute function public.studio_ideas_touch();
-- Version 23: each academy's own roles. The eight roles are only a starting point: an academy can rename them,
-- hide the ones it doesn't use, and make its own (a Hifz supervisor, an exams officer…) by ticking what each can do.
-- Adds new things only; nothing is deleted.
create table if not exists public.org_roles (
  org text not null references public.orgs(id) on delete cascade,
  key text not null,
  name text not null default '',
  about text not null default '',
  perms text[] not null default '{}',
  hidden boolean not null default false,
  created_at timestamptz not null default now(),
  primary key (org, key)
);
alter table public.org_roles enable row level security;
grant select, insert, update, delete on public.org_roles to authenticated;
-- what a list of role keys can actually do in an academy: the built-in ones as they are, an academy's own ones as what was ticked
create or replace function public.roles_eff(o text, r text[]) returns text[]
language sql stable security definer set search_path = public as $$
  select coalesce(array(select distinct x from (
    select k as x from unnest(coalesce(r, '{}')) k where k in ('head', 'teacher', 'registrar', 'secretary', 'bursar', 'site', 'editor', 'social', 'media')
    union all
    select p from public.org_roles g, unnest(g.perms) p where g.org = o and g.key = any(coalesce(r, '{}')) and g.key like 'c\_%' and p in ('teacher', 'registrar', 'secretary', 'bursar', 'site', 'editor', 'social')
  ) z), '{}'::text[])
$$;
create or replace function public.staff_roles() returns text[]
language sql stable security definer set search_path = public as $$
  select coalesce((select public.roles_eff(org, case when cardinality(roles) > 0 then roles else array[role] end) from public.staff where user_id = auth.uid()), '{}'::text[])
$$;
create or replace function public.staff_org() returns text
language sql stable security definer set search_path = public as $$
  select org from public.staff where user_id = auth.uid()
    and public.roles_eff(org, case when cardinality(roles) > 0 then roles else array[role] end) && array['head', 'teacher', 'registrar', 'secretary', 'bursar', 'site']
$$;
create or replace function public.media_org() returns text
language sql stable security definer set search_path = public as $$
  select org from public.staff where user_id = auth.uid()
    and public.roles_eff(org, case when cardinality(roles) > 0 then roles else array[role] end) && array['media', 'editor', 'social']
$$;
create or replace function public.roles_of(u uuid) returns text[]
language sql stable security definer set search_path = public as $$
  select (select public.roles_eff(org, case when cardinality(roles) > 0 then roles else array[role] end) from public.staff where user_id = u)
$$;
revoke all on function public.roles_of(uuid) from public;
-- the academy's role list: everyone who works there reads it; the head (or you) changes it
drop policy if exists "read academy roles" on public.org_roles;
create policy "read academy roles" on public.org_roles for select to authenticated using (public.is_owner() or org = public.staff_org() or org = public.media_org());
drop policy if exists "heads set academy roles" on public.org_roles;
create policy "heads set academy roles" on public.org_roles for all to authenticated
  using (public.is_owner() or (org = public.staff_org() and public.staff_head()))
  with check ((public.is_owner() or (org = public.staff_org() and public.staff_head()))
    and (key in ('teacher', 'registrar', 'secretary', 'bursar', 'site', 'editor', 'social') or key like 'c\_%')
    and perms <@ array['teacher', 'registrar', 'secretary', 'bursar', 'site', 'editor', 'social']
    and length(name) <= 60);
-- the keys that may be given in an academy: the built-in ones (not hidden there) and its own
create or replace function public.role_keys_ok(o text, r text[]) returns text[]
language sql stable security definer set search_path = public as $$
  select array(select distinct x from unnest(coalesce(r, '{}')) x
    where (x = 'head' or (x in ('teacher', 'registrar', 'secretary', 'bursar', 'site', 'editor', 'social')))
       or exists (select 1 from public.org_roles g where g.org = o and g.key = x and x like 'c\_%'))
$$;
-- the main role (for older screens): head, else teacher, else media (an academy's own roles count by what they can do)
create or replace function public.role_main_in(o text, r text[]) returns text language sql stable security definer set search_path = public as $$
  select public.role_main(public.roles_eff(o, r))
$$;
create or replace function public.academy_invite_roles(p_org text, p_roles text[]) returns text
language plpgsql security definer set search_path = public as $$
declare c text; r text[];
begin
  r := public.role_keys_ok(p_org, p_roles);
  if cardinality(r) = 0 then raise exception 'choose a role'; end if;
  if p_org is null or not coalesce(public.is_owner() or (p_org = public.staff_org() and public.staff_head()), false) then raise exception 'not allowed'; end if;
  if 'head' = any(r) and not public.is_owner() then raise exception 'only the owner makes a head'; end if;
  insert into public.org_invites (org, role, roles) values (p_org, public.role_main_in(p_org, r), r) returning code into c;
  return c;
end
$$;
create or replace function public.claim_staff(code text) returns text
language plpgsql security definer set search_path = public as $$
declare i public.org_invites; add text[]; cur text[];
begin
  if auth.uid() is null or coalesce((auth.jwt() ->> 'is_anonymous')::boolean, false) then raise exception 'sign in first'; end if;
  if public.is_owner() then raise exception 'you are the owner'; end if;
  select * into i from public.org_invites where org_invites.code = claim_staff.code for update;
  if i.code is null or (i.used_by is not null and i.used_by <> auth.uid()) then raise exception 'invalid invite'; end if;
  if exists (select 1 from public.staff where user_id = auth.uid() and org <> i.org) then raise exception 'already in another academy'; end if;
  update public.org_invites set used_by = auth.uid(), used_at = now() where org_invites.code = i.code;
  add := case when cardinality(i.roles) > 0 then i.roles when i.role = 'media' then array['editor', 'social'] else array[i.role] end;
  select case when cardinality(roles) > 0 then roles else array[role] end into cur from public.staff where user_id = auth.uid();
  cur := array(select distinct x from unnest(coalesce(cur, '{}') || add) x);
  insert into public.staff (user_id, org, role, roles, email) values (auth.uid(), i.org, public.role_main_in(i.org, cur), cur, coalesce(auth.jwt() ->> 'email', ''))
  on conflict (user_id) do update set roles = excluded.roles, role = excluded.role;
  return i.org;
end
$$;
create or replace function public.staff_set_roles(p_user uuid, p_roles text[]) returns text[]
language plpgsql security definer set search_path = public as $$
declare st public.staff; r text[]; had text[];
begin
  select * into st from public.staff where user_id = p_user for update;
  if st.user_id is null or not coalesce(public.is_owner() or (st.org = public.staff_org() and public.staff_head()), false) then raise exception 'not allowed'; end if;
  r := public.role_keys_ok(st.org, p_roles);
  if cardinality(r) = 0 then raise exception 'choose a role'; end if;
  had := case when cardinality(st.roles) > 0 then st.roles else array[st.role] end;
  if not public.is_owner() and (('head' = any(r)) <> ('head' = any(had))) then raise exception 'only the owner changes who is head'; end if;
  update public.staff set roles = r, role = public.role_main_in(st.org, r) where user_id = p_user;
  return r;
end
$$;
revoke all on function public.academy_invite_roles(text, text[]) from public;
revoke all on function public.claim_staff(text) from public;
revoke all on function public.staff_set_roles(uuid, text[]) from public;
grant execute on function public.academy_invite_roles(text, text[]) to authenticated;
grant execute on function public.claim_staff(text) to authenticated;
grant execute on function public.staff_set_roles(uuid, text[]) to authenticated;
-- whoami: what you can do (roles) and the roles you were given (role_keys, to show their names)
create or replace function public.whoami() returns json
language sql stable security definer set search_path = public as $$
  select json_build_object('teacher', public.is_teacher(), 'owner', public.is_owner(), 'org', public.my_org(),
    'head', public.is_owner() or public.staff_head(), 'student', public.my_student(), 'test', public.my_test(),
    'media', public.media_org() is not null, 'paid', public.can_pay(), 'qa', public.qa_open(),
    'qa_all_off', coalesce((select (settings ->> 'qa_off_all')::boolean from public.orgs where id = 'main'), false),
    'guardian', exists (select 1 from public.guardian_devices where user_id = auth.uid()),
    'roles', case when public.is_owner() then array['head'] else public.staff_roles() end,
    'role_keys', (select case when cardinality(roles) > 0 then roles else array[role] end from public.staff where user_id = auth.uid()))
$$;
grant execute on function public.whoami() to anon, authenticated;
-- when an academy deletes one of its own roles, it's taken off everyone who had it
create or replace function public.org_roles_gone() returns trigger language plpgsql security definer set search_path = public as $$
begin
  -- (someone left with no role can do nothing until the head gives them one)
  update public.staff set roles = case when cardinality(array_remove(roles, old.key)) = 0 then array['none'] else array_remove(roles, old.key) end
  where org = old.org and old.key = any(roles);
  return old;
end $$;
drop trigger if exists org_roles_gone on public.org_roles;
create trigger org_roles_gone after delete on public.org_roles for each row when (old.key like 'c\_%') execute function public.org_roles_gone();
-- Version 24: attendance that takes itself (studying a lesson, or being in a live class, marks a student present;
-- the teacher only changes it for an excuse or a mistake), and each academy's own landing page. Adds new things only.
alter table public.register add column if not exists auto boolean not null default false;
-- a row the system wrote stays "automatic" until a person changes it
create or replace function public.register_auto_flag() returns trigger language plpgsql as $$
begin
  if coalesce(current_setting('app.auto_register', true), '') <> '1' then new.auto := false; end if;
  return new;
end $$;
drop trigger if exists register_auto_flag on public.register;
create trigger register_auto_flag before insert or update on public.register for each row execute function public.register_auto_flag();
-- present today, in the academy's own time zone; never over a mark a teacher made
create or replace function public.attend_auto(p_student text, p_course text, p_note text) returns void
language plpgsql security definer set search_path = public as $$
declare o text; tz text; d date; rid text;
begin
  if p_student is null or p_course is null then return; end if;
  o := public.student_org(p_student); if o is null then return; end if;
  tz := coalesce((select t.tz from public.timetable t where t.course = p_course and t.org = o order by t.created_at limit 1), 'Africa/Lusaka');
  begin d := (now() at time zone tz)::date; exception when others then d := (now() at time zone 'Africa/Lusaka')::date; end;
  perform set_config('app.auto_register', '1', true);
  if exists (select 1 from public.register r where r.student = p_student and r.course = p_course and r.day = d) then
    update public.register set note = p_note where student = p_student and course = p_course and day = d and auto and status = 'present' and note <> p_note;
  else
    rid := p_student || '|' || p_course || '|' || d::text;
    insert into public.register (id, org, student, course, day, status, note, auto) values (rid, o, p_student, p_course, d, 'present', p_note, true) on conflict do nothing;
  end if;
  perform set_config('app.auto_register', '', true);
end
$$;
revoke all on function public.attend_auto(text, text, text) from public;
-- which class a lesson belongs to (a reading lesson, or a board class's lesson)
create or replace function public.lesson_course(p_lesson text, p_student text) returns text
language sql stable security definer set search_path = public as $$
  select coalesce((select a.course from public.ar_lessons a where a.id = p_lesson), case when exists (select 1 from public.lessons l where l.id = p_lesson) then 'read' end, (select s.course from public.students s where s.id = p_student), 'read')
$$;
revoke all on function public.lesson_course(text, text) from public;
-- studying on their own: a lesson, homework or a game for more than a minute and a half
create or replace function public.views_attend() returns trigger
language plpgsql security definer set search_path = public as $$
begin
  if new.test or new.secs < 90 then return new; end if;
  if tg_op = 'UPDATE' and old.secs >= 90 and not (old.secs < 900 and new.secs >= 900) then return new; end if;
  perform public.attend_auto(new.student, public.lesson_course(new.lesson, new.student),
    case new.kind when 'hw' then 'Did homework' when 'game' then 'Practised (games)' else 'Studied on their own' end || ' · ' || greatest(1, round(new.secs / 60))::int || ' min');
  return new;
end
$$;
drop trigger if exists views_attend on public.views;
create trigger views_attend after insert or update of secs on public.views for each row execute function public.views_attend();
-- a live class: the teacher's phone records who joined
create or replace function public.live_attend() returns trigger
language plpgsql security definer set search_path = public as $$
begin
  if not new.joined then return new; end if;
  if tg_op = 'UPDATE' and old.joined then return new; end if;
  perform public.attend_auto(new.student, public.lesson_course(new.lesson, new.student), 'Joined the live class');
  return new;
end
$$;
drop trigger if exists live_attend on public.attendance;
create trigger live_attend after insert or update of joined on public.attendance for each row execute function public.live_attend();
-- ---- the academy's landing page: what's in it lives in its settings (page), the timetable shows by itself ----
create or replace function public.academy_public(p_slug text) returns json
language sql stable security definer set search_path = public as $$
  select json_build_object('id', o.id, 'name', o.name, 'logo', o.logo, 'about', o.about, 'theme', o.theme, 'slug', o.slug, 'apply', coalesce((o.settings ->> 'apply')::boolean, false),
    'page', coalesce(o.settings -> 'page', '{}'::jsonb),
    'classes', coalesce((select json_agg(json_build_object('id', c.id, 'subject', c.subject, 'name', c.name, 'lang', c.lang) order by c.subject, c.ord) from public.classes c where c.org = o.id), '[]'::json),
    'times', coalesce((select json_agg(json_build_object('course', t.course, 'name', coalesce(c.name, case t.course when 'ar' then 'Arabic class' when 'read' then 'Reading class' else t.course end), 'dow', t.dow, 'at', to_char(t.at_time, 'HH24:MI'), 'mins', t.mins) order by t.dow, t.at_time)
      from public.timetable t left join public.classes c on c.id = t.course where t.org = o.id), '[]'::json),
    'students', (select count(*) from public.students s where s.org = o.id))
  from public.orgs o where o.active and o.slug is not null and lower(o.slug) = lower(p_slug)
$$;
revoke all on function public.academy_public(text) from public;
grant execute on function public.academy_public(text) to anon, authenticated;
-- Version 25: the app in every language. Words the AI translated once are kept here for everyone (only the app's
-- own words: lessons, names and messages are never sent). Adds new things only; nothing is deleted.
create table if not exists public.i18n (
  lang text not null,
  src text not null,
  txt text not null,
  created_at timestamptz not null default now(),
  primary key (lang, src)
);
alter table public.i18n enable row level security;
grant select on public.i18n to anon, authenticated;
drop policy if exists "anyone reads translations" on public.i18n;
create policy "anyone reads translations" on public.i18n for select to anon, authenticated using (true);
-- only the website's own helper saves them: its key comes from your AI key, and only you (the owner) can register it
create or replace function public.i18n_claim(p_key text) returns boolean
language plpgsql security definer set search_path = public as $$
begin
  if not public.is_owner() or coalesce(length(p_key), 0) < 24 then raise exception 'not allowed'; end if;
  insert into public.app_keys (k, v) values ('i18n', p_key) on conflict (k) do update set v = excluded.v;
  return true;
end
$$;
revoke all on function public.i18n_claim(text) from public;
grant execute on function public.i18n_claim(text) to authenticated;
create or replace function public.i18n_save(p_key text, p_lang text, p_rows json) returns int
language plpgsql security definer set search_path = public as $$
declare k text; n int := 0; r json;
begin
  if coalesce(length(p_key), 0) < 24 or p_lang !~ '^[a-z]{2,3}$' then raise exception 'bad key'; end if;
  select v into k from public.app_keys where app_keys.k = 'i18n';
  if k is null or k <> p_key then raise exception 'bad key'; end if;
  for r in select * from json_array_elements(p_rows) loop
    if length(r ->> 's') between 2 and 400 and length(r ->> 't') between 1 and 800 then
      insert into public.i18n (lang, src, txt) values (p_lang, r ->> 's', r ->> 't') on conflict (lang, src) do update set txt = excluded.txt;
      n := n + 1;
    end if;
  end loop;
  return n;
end
$$;
revoke all on function public.i18n_save(text, text, json) from public;
grant execute on function public.i18n_save(text, text, json) to anon, authenticated;
-- Version 26: online class links, what students really say, and notifications for every class a student is in.
-- Adds new things only; nothing is deleted.
-- a class time can carry its own link (Zoom, Google Meet…): students tap Join when it's time
alter table public.timetable add column if not exists link text not null default '';
-- words students write themselves about their academy; the head chooses which ones show on the academy's page
create table if not exists public.testimonials (
  id text primary key default 'tm' || replace(gen_random_uuid()::text, '-', ''),
  org text not null default 'main',
  student text references public.students(id) on delete cascade,
  name text not null default '',
  body text not null check (length(body) between 3 and 600),
  status text not null default 'new' check (status in ('new', 'shown', 'hidden')),
  created_at timestamptz not null default now()
);
create index if not exists testimonials_org_idx on public.testimonials (org, status, created_at desc);
drop trigger if exists org_from_student on public.testimonials;
create trigger org_from_student before insert on public.testimonials for each row execute function public.org_from_student();
drop trigger if exists org_stays on public.testimonials;
create trigger org_stays before update on public.testimonials for each row execute function public.org_stays();
alter table public.testimonials enable row level security;
grant select, insert, update, delete on public.testimonials to authenticated;
drop policy if exists "read testimonials" on public.testimonials;
create policy "read testimonials" on public.testimonials for select to authenticated using (public.can_site(org) or student = public.my_student());
drop policy if exists "students write testimonials" on public.testimonials;
create policy "students write testimonials" on public.testimonials for insert to authenticated with check (student = public.my_student() and status = 'new' and not public.my_test());
drop policy if exists "head shows testimonials" on public.testimonials;
create policy "head shows testimonials" on public.testimonials for update to authenticated using (public.can_site(org)) with check (public.can_site(org));
drop policy if exists "remove testimonials" on public.testimonials;
create policy "remove testimonials" on public.testimonials for delete to authenticated using (public.can_site(org) or student = public.my_student());
-- the academy's page shows only the words the head chose
create or replace function public.academy_public(p_slug text) returns json
language sql stable security definer set search_path = public as $$
  select json_build_object('id', o.id, 'name', o.name, 'logo', o.logo, 'about', o.about, 'theme', o.theme, 'slug', o.slug, 'apply', coalesce((o.settings ->> 'apply')::boolean, false),
    'page', coalesce(o.settings -> 'page', '{}'::jsonb),
    'classes', coalesce((select json_agg(json_build_object('id', c.id, 'subject', c.subject, 'name', c.name, 'lang', c.lang) order by c.subject, c.ord) from public.classes c where c.org = o.id), '[]'::json),
    'times', coalesce((select json_agg(json_build_object('course', t.course, 'name', coalesce(c.name, case t.course when 'ar' then 'Arabic class' when 'read' then 'Reading class' else t.course end), 'dow', t.dow, 'at', to_char(t.at_time, 'HH24:MI'), 'mins', t.mins) order by t.dow, t.at_time)
      from public.timetable t left join public.classes c on c.id = t.course where t.org = o.id), '[]'::json),
    'words', coalesce((select json_agg(json_build_object('text', w.body, 'name', w.name) order by w.created_at desc) from (select * from public.testimonials w where w.org = o.id and w.status = 'shown' order by w.created_at desc limit 12) w), '[]'::json),
    'students', (select count(*) from public.students s where s.org = o.id))
  from public.orgs o where o.active and o.slug is not null and lower(o.slug) = lower(p_slug)
$$;
revoke all on function public.academy_public(text) from public;
grant execute on function public.academy_public(text) to anon, authenticated;
-- a class's notices, and its live class, reach every student in it: those who joined it as a second subject too
create or replace function public.push_targets(p_to text, p_student text)
returns table (endpoint text, p256dh text, auth text) language sql stable security definer set search_path = public as $$
  select s.endpoint, s.p256dh, s.auth from public.push_subs s
  where (p_to = 'teacher' and public.my_student() is not null and not public.my_test() and s.student is null and s.org = public.my_org()
         and (coalesce(public.roles_of(s.user_id) && array['teacher', 'head'], false) or exists (select 1 from public.teachers o where o.user_id = s.user_id)))
     or (p_to = 'student' and public.can_teach(public.student_org(p_student)) and s.student = p_student)
     or (p_to = 'class' and s.student in (select st.id from public.students st where public.can_teach(st.org)
         and (st.course = p_student or exists (select 1 from public.enrolments e where e.student = st.id and e.course = p_student))))
     or (p_to = 'qa' and not s.guardian and s.student in (select k.student from public.qa_askers k where k.question = p_student and public.can_teach(k.org)))
     or (p_to = 'media' and public.can_teach(p_student) and s.student is null and s.org = p_student
         and coalesce(public.roles_of(s.user_id) && array['media', 'editor', 'social'], false))
     or (p_to = 'team' and public.media_org() is not null and s.student is null and s.org = public.media_org() and s.user_id <> auth.uid()
         and (coalesce(public.roles_of(s.user_id) && array['teacher', 'head'], false) or exists (select 1 from public.teachers o where o.user_id = s.user_id)))
     or (p_to = 'parents' and s.guardian and public.can_teach(public.student_org(p_student)) and s.student = p_student);
$$;
revoke all on function public.push_targets(text, text) from public;
grant execute on function public.push_targets(text, text) to authenticated;
-- class reminders 15 minutes before: every student of the class (second subjects too), and the class's own staff
create or replace function public.reminders_due(p_key text)
returns table (endpoint text, p256dh text, auth text, title text, body text, tag text)
language plpgsql security definer set search_path = public as $$
declare k text; r record;
begin
  if coalesce(length(p_key), 0) < 24 then raise exception 'bad key'; end if;
  select v into k from public.app_keys where app_keys.k = 'reminder';
  if k is null then insert into public.app_keys (k, v) values ('reminder', p_key) on conflict do nothing; select v into k from public.app_keys where app_keys.k = 'reminder'; end if;
  if k <> p_key then raise exception 'bad key'; end if;
  for r in
    select t.*, (now() at time zone t.tz) as loc from public.timetable t
    where extract(dow from (now() at time zone t.tz)) = t.dow
      and t.at_time > (now() at time zone t.tz)::time
      and t.at_time <= ((now() at time zone t.tz) + interval '20 minutes')::time
      and not exists (select 1 from public.reminders_sent x where x.slot = t.id and x.day = (now() at time zone t.tz)::date)
  loop
    insert into public.reminders_sent (slot, day) values (r.id, (r.loc)::date) on conflict do nothing;
    return query
      select s.endpoint, s.p256dh, s.auth,
        ('Class at ' || to_char(r.at_time, 'HH24:MI'))::text,
        coalesce((select c.name from public.classes c where c.id = r.course), case r.course when 'ar' then 'Arabic class' else 'Reading class' end) || case when r.note <> '' then ' · ' || r.note else '' end,
        ('class-' || r.id)::text
      from public.push_subs s
      where ((s.student in (select st.id from public.students st where st.org = r.org
               and (st.course = r.course or exists (select 1 from public.enrolments e where e.student = st.id and e.course = r.course))))
         or (s.student is null and s.org = r.org))
         and not ('reminder' = any(s.off));
  end loop;
end
$$;
revoke all on function public.reminders_due(text) from public;
grant execute on function public.reminders_due(text) to anon, authenticated;
-- recitation: the teacher appoints students to listen; a listener says when they're free and for how long, and the time is shared equally by the students who take it
create table if not exists public.recite_helpers (
  id text primary key default 'rh' || replace(gen_random_uuid()::text, '-', ''),
  org text not null default 'main',
  course text not null,
  student text not null references public.students(id) on delete cascade,
  created_at timestamptz not null default now(),
  unique (course, student)
);
drop trigger if exists org_from_student on public.recite_helpers;
create trigger org_from_student before insert on public.recite_helpers for each row execute function public.org_from_student();
drop trigger if exists org_stays on public.recite_helpers;
create trigger org_stays before update on public.recite_helpers for each row execute function public.org_stays();
alter table public.recite_helpers enable row level security;
grant select, insert, update, delete on public.recite_helpers to authenticated;
drop policy if exists "read recite helpers" on public.recite_helpers;
create policy "read recite helpers" on public.recite_helpers for select to authenticated using (public.can_teach(org) or student = public.my_student());
drop policy if exists "teachers appoint recite helpers" on public.recite_helpers;
create policy "teachers appoint recite helpers" on public.recite_helpers for all to authenticated using (public.can_teach(org)) with check (public.can_teach(org) and public.can_teach(public.student_org(student)));
-- a listening time: who listens (a student listener, or staff), the meeting link if it's not in the app, and the shortest turn
alter table public.recite_slots add column if not exists helper_student text references public.students(id) on delete cascade;
alter table public.recite_slots add column if not exists link text not null default '';
alter table public.recite_slots add column if not exists turn_min int not null default 10;
do $$ begin alter table public.recite_slots add constraint recite_slots_turn_ok check (turn_min between 3 and 180); exception when duplicate_object then null; end $$;
-- a listener offers a time (only for a class they listen in, in their own academy)
create or replace function public.recite_offer(p_course text, p_starts timestamptz, p_mins int, p_turn int, p_link text, p_weeks int) returns int
language plpgsql security definer set search_path = public as $$
declare sid text := public.my_student(); o text; nm text; w int; n int := 0;
begin
  if sid is null or public.my_test() then raise exception 'students only'; end if;
  select st.org, st.name into o, nm from public.students st where st.id = sid;
  if not exists (select 1 from public.recite_helpers h where h.student = sid and h.course = p_course and h.org = o) then raise exception 'not a listener'; end if;
  if coalesce(p_mins, 0) < 5 or p_mins > 180 or coalesce(p_turn, 0) < 3 or p_turn > p_mins then raise exception 'bad time'; end if;
  if coalesce(p_link, '') !~ '^https://' then raise exception 'link'; end if;
  if p_starts < now() - interval '5 minutes' then raise exception 'over'; end if;
  for w in 0 .. least(greatest(coalesce(p_weeks, 1), 1), 12) - 1 loop
    insert into public.recite_slots (org, course, helper, helper_uid, helper_student, starts_at, mins, seats, turn_min, link)
      values (o, p_course, coalesce(nm, ''), auth.uid(), sid, p_starts + make_interval(weeks => w), p_mins, greatest(1, least(50, p_mins / p_turn)), p_turn, left(p_link, 500));
    n := n + 1;
  end loop;
  return n;
end
$$;
-- a listener takes back one of their times (the students who took it lose their place)
create or replace function public.recite_unoffer(p_slot text) returns void
language sql security definer set search_path = public as $$
  delete from public.recite_slots where id = p_slot and helper_student is not null and helper_student = public.my_student()
$$;
-- a listener's own times: who's coming, what they'll recite, in the order they booked
create or replace function public.recite_listening() returns table (booking text, slot text, name text, what text, status text, result text, created_at timestamptz)
language sql stable security definer set search_path = public as $$
  select b.id, b.slot, st.name, b.what, b.status, b.result, b.created_at from public.recite_bookings b
  join public.recite_slots s on s.id = b.slot join public.students st on st.id = b.student
  where s.helper_student is not null and s.helper_student = public.my_student() and b.status <> 'cancelled' and s.starts_at > now() - interval '2 days'
  order by b.created_at, b.id
$$;
-- a listener marks a turn: how it went (added to the student's progress), or that they didn't come
create or replace function public.recite_mark(p_booking text, p_result text, p_notes text, p_surah int, p_from int, p_to int) returns void
language plpgsql security definer set search_path = public as $$
declare b public.recite_bookings; s public.recite_slots;
begin
  select * into b from public.recite_bookings where id = p_booking;
  select * into s from public.recite_slots where id = b.slot;
  if b.id is null or s.helper_student is null or s.helper_student <> public.my_student() then raise exception 'not yours'; end if;
  if p_result = 'missed' then update public.recite_bookings set status = 'missed' where id = b.id; return; end if;
  if p_result not in ('approved', 'corrected', 'repeat') or p_surah not between 1 and 114 then raise exception 'bad mark'; end if;
  update public.recite_bookings set status = 'done', result = p_result, notes = left(coalesce(p_notes, ''), 500) where id = b.id;
  insert into public.recite_progress (student, org, surah, from_ayah, to_ayah, status, by_name, booking, notes)
    values (b.student, b.org, p_surah, p_from, p_to, p_result, s.helper, b.id, left(coalesce(p_notes, ''), 500));
end
$$;
-- a student's turn in each time they took: they're the pos-th of n, so the time is shared equally
create or replace function public.recite_turns() returns table (booking text, pos int, n int)
language sql stable security definer set search_path = public as $$
  select x.id, x.pos::int, x.n::int from (
    select b.id, b.student, row_number() over (partition by b.slot order by b.created_at, b.id) as pos, count(*) over (partition by b.slot) as n
    from public.recite_bookings b where b.status <> 'cancelled' and b.slot in (select y.slot from public.recite_bookings y where y.student = public.my_student())
  ) x where x.student = public.my_student()
$$;
-- places close when the time starts: nobody joins half-way; a time is shared by everyone who took it
create or replace function public.recite_book(p_slot text, p_what text) returns text
language plpgsql security definer set search_path = public as $$
declare sid text := public.my_student(); s public.recite_slots; n int; bid text;
begin
  if sid is null then raise exception 'students only'; end if;
  select * into s from public.recite_slots where id = p_slot for update;
  if s.id is null or s.org <> public.student_org(sid) or s.course not in (select public.my_courses()) then raise exception 'not your class'; end if;
  if s.helper_student = sid then raise exception 'own time'; end if;
  if s.starts_at <= now() then raise exception 'started'; end if;
  if exists (select 1 from public.recite_bookings where slot = p_slot and student = sid and status = 'booked') then
    select id into bid from public.recite_bookings where slot = p_slot and student = sid; return bid;
  end if;
  select count(*) into n from public.recite_bookings where slot = p_slot and status <> 'cancelled';
  if n >= s.seats then raise exception 'full'; end if;
  insert into public.recite_bookings (slot, student, org, what) values (p_slot, sid, s.org, left(coalesce(p_what, ''), 200))
    on conflict (slot, student) do update set status = 'booked', what = excluded.what, created_at = now() returning id into bid;
  return bid;
end
$$;
create or replace function public.recite_free() returns table (slot text, taken int)
language sql stable security definer set search_path = public as $$
  select b.slot, count(*)::int from public.recite_bookings b join public.recite_slots s on s.id = b.slot
  where b.status <> 'cancelled' and (public.can_teach(s.org) or (s.org = public.student_org(public.my_student()) and s.course in (select public.my_courses())))
  group by b.slot
$$;
revoke all on function public.recite_offer(text, timestamptz, int, int, text, int) from public;
revoke all on function public.recite_unoffer(text) from public;
revoke all on function public.recite_listening() from public;
revoke all on function public.recite_mark(text, text, text, int, int, int) from public;
revoke all on function public.recite_turns() from public;
grant execute on function public.recite_offer(text, timestamptz, int, int, text, int) to authenticated;
grant execute on function public.recite_unoffer(text) to authenticated;
grant execute on function public.recite_listening() to authenticated;
grant execute on function public.recite_mark(text, text, text, int, int, int) to authenticated;
grant execute on function public.recite_turns() to authenticated;
do $$ begin execute 'alter publication supabase_realtime add table public.recite_helpers'; exception when duplicate_object or undefined_object then null; end $$;
-- someone can set the academy up for the main teacher: a head can make another head (still only through an invite, inside their own academy); only the owner takes headship away
create or replace function public.academy_invite_roles(p_org text, p_roles text[]) returns text
language plpgsql security definer set search_path = public as $$
declare c text; r text[];
begin
  select array(select distinct x from unnest(coalesce(p_roles, '{}')) x where x in ('head', 'teacher', 'registrar', 'secretary', 'bursar', 'site', 'editor', 'social')) into r;
  if cardinality(r) = 0 then raise exception 'choose a role'; end if;
  if p_org is null or not coalesce(public.is_owner() or (p_org = public.staff_org() and public.staff_head()), false) then raise exception 'not allowed'; end if;
  if 'head' = any(r) and p_org = 'main' and not public.is_owner() then raise exception 'only the owner makes a head'; end if;
  insert into public.org_invites (org, role, roles) values (p_org, public.role_main(r), r) returning code into c;
  return c;
end
$$;
create or replace function public.staff_set_roles(p_user uuid, p_roles text[]) returns text[]
language plpgsql security definer set search_path = public as $$
declare st public.staff; r text[]; had text[];
begin
  select * into st from public.staff where user_id = p_user for update;
  if st.user_id is null or not coalesce(public.is_owner() or (st.org = public.staff_org() and public.staff_head()), false) then raise exception 'not allowed'; end if;
  select array(select distinct x from unnest(coalesce(p_roles, '{}')) x where x in ('head', 'teacher', 'registrar', 'secretary', 'bursar', 'site', 'editor', 'social')) into r;
  if cardinality(r) = 0 then raise exception 'choose a role'; end if;
  had := case when cardinality(st.roles) > 0 then st.roles else array[st.role] end;
  if not public.is_owner() and ('head' = any(had)) and not ('head' = any(r)) then raise exception 'only the owner changes who is head'; end if;
  if not public.is_owner() and ('head' = any(r)) and not ('head' = any(had)) and st.org = 'main' then raise exception 'only the owner changes who is head'; end if;
  update public.staff set roles = r, role = public.role_main(r) where user_id = p_user;
  return r;
end
$$;
revoke all on function public.academy_invite_roles(text, text[]) from public;
revoke all on function public.staff_set_roles(uuid, text[]) from public;
grant execute on function public.academy_invite_roles(text, text[]) to authenticated;
grant execute on function public.staff_set_roles(uuid, text[]) to authenticated;
-- Version 27: a Trash, so nothing is lost by mistake. Adds new things only; nothing is deleted.
-- what was deleted (a class, a lesson…) is kept here for 3 days, and can be put back
create table if not exists public.trash (
  id text primary key default 'tr' || replace(gen_random_uuid()::text, '-', ''),
  org text not null default coalesce(public.my_org(), 'main'),
  kind text not null check (kind in ('class', 'lesson', 'ar_lesson', 'book', 'notice')),
  title text not null default '',
  data jsonb not null default '{}'::jsonb,
  deleted_by uuid default auth.uid(),
  deleted_at timestamptz not null default now()
);
create index if not exists trash_org_idx on public.trash (org, deleted_at desc);
drop trigger if exists org_stays on public.trash;
create trigger org_stays before update on public.trash for each row execute function public.org_stays();
alter table public.trash enable row level security;
grant select, insert, delete on public.trash to authenticated;
drop policy if exists "staff read trash" on public.trash;
create policy "staff read trash" on public.trash for select to authenticated using (public.can_teach(org) or public.can_site(org));
drop policy if exists "staff put in trash" on public.trash;
create policy "staff put in trash" on public.trash for insert to authenticated with check (public.can_teach(org) or public.can_site(org));
drop policy if exists "staff empty trash" on public.trash;
create policy "staff empty trash" on public.trash for delete to authenticated using (public.can_teach(org) or public.can_site(org));

-- class reminders: said without a clock time, so it's right in every time zone
create or replace function public.reminders_due(p_key text)
returns table (endpoint text, p256dh text, auth text, title text, body text, tag text)
language plpgsql security definer set search_path = public as $$
declare k text; r record;
begin
  if coalesce(length(p_key), 0) < 24 then raise exception 'bad key'; end if;
  select v into k from public.app_keys where app_keys.k = 'reminder';
  if k is null then insert into public.app_keys (k, v) values ('reminder', p_key) on conflict do nothing; select v into k from public.app_keys where app_keys.k = 'reminder'; end if;
  if k <> p_key then raise exception 'bad key'; end if;
  for r in
    select t.*, (now() at time zone t.tz) as loc from public.timetable t
    where extract(dow from (now() at time zone t.tz)) = t.dow
      and t.at_time > (now() at time zone t.tz)::time
      and t.at_time <= ((now() at time zone t.tz) + interval '20 minutes')::time
      and not exists (select 1 from public.reminders_sent x where x.slot = t.id and x.day = (now() at time zone t.tz)::date)
  loop
    insert into public.reminders_sent (slot, day) values (r.id, (r.loc)::date) on conflict do nothing;
    return query
      select s.endpoint, s.p256dh, s.auth,
        'Class starts in 15 minutes'::text,
        coalesce((select c.name from public.classes c where c.id = r.course), case r.course when 'ar' then 'Arabic class' else 'Reading class' end) || case when r.note <> '' then ' · ' || r.note else '' end,
        ('class-' || r.id)::text
      from public.push_subs s
      where ((s.student in (select st.id from public.students st where st.org = r.org
               and (st.course = r.course or exists (select 1 from public.enrolments e where e.student = st.id and e.course = r.course))))
         or (s.student is null and s.org = r.org))
         and not ('reminder' = any(s.off));
  end loop;
end
$$;
revoke all on function public.reminders_due(text) from public;
grant execute on function public.reminders_due(text) to anon, authenticated;
-- Q&A: the teacher chooses when questions are open (hours, in the academy's time zone) and how many a day; reading stays open
create or replace function public.qa_gate(o text) returns json
language plpgsql stable security definer set search_path = public as $$
declare st jsonb; tz text; lim int; f text; t text; nowl timestamp; n int; open boolean := true; why text := '';
begin
  select coalesce(settings, '{}'::jsonb) into st from public.orgs where id = o;
  st := coalesce(st, '{}'::jsonb);
  tz := coalesce(nullif(st -> 'qa_hours' ->> 'tz', ''), nullif(st ->> 'tz', ''), 'Africa/Lusaka');
  begin nowl := now() at time zone tz; exception when others then tz := 'Africa/Lusaka'; nowl := now() at time zone tz; end;
  lim := nullif(st ->> 'qa_limit', '')::int;
  f := st -> 'qa_hours' ->> 'from'; t := st -> 'qa_hours' ->> 'to';
  if f ~ '^\d{2}:\d{2}$' and t ~ '^\d{2}:\d{2}$' then
    if (f <= t and not (nowl::time >= f::time and nowl::time < t::time)) or (f > t and not (nowl::time >= f::time or nowl::time < t::time)) then open := false; why := 'hours'; end if;
  end if;
  select count(*) into n from public.qa_questions q where q.org = o and (q.created_at at time zone tz)::date = nowl::date;
  if open and lim is not null and lim > 0 and n >= lim then open := false; why := 'full'; end if;
  return json_build_object('open', open, 'why', why, 'from', f, 'to', t, 'limit', lim, 'today', n);
end
$$;
create or replace function public.qa_status() returns json
language sql stable security definer set search_path = public as $$
  select public.qa_gate(coalesce(public.student_org(public.my_student()), public.my_org(), 'main'))
$$;
revoke all on function public.qa_gate(text) from public;
revoke all on function public.qa_status() from public;
grant execute on function public.qa_status() to authenticated;
create or replace function public.qa_ask(p_body text, p_audio text, p_secs real, p_topic text, p_ident text, p_voice_public boolean) returns text
language plpgsql security definer set search_path = public as $$
declare sid text := public.my_student(); o text; qid text; g json;
begin
  if sid is null then raise exception 'students only'; end if;
  if not public.qa_open() then raise exception 'Q&A is switched off'; end if;
  if coalesce(length(trim(p_body)), 0) = 0 and p_audio is null then raise exception 'empty'; end if;
  o := public.student_org(sid);
  g := public.qa_gate(o);
  if not (g ->> 'open')::boolean then raise exception '%', case when g ->> 'why' = 'full' then 'qa full' else 'qa closed' end; end if;
  insert into public.qa_questions (org, topic, body, audio, secs, ident, student, voice_public)
    values (o, left(coalesce(p_topic, ''), 40), left(coalesce(p_body, ''), 4000), p_audio, coalesce(p_secs, 0), case when p_ident = 'none' then 'none' else 'shaykh' end,
      case when p_ident = 'none' then null else sid end, coalesce(p_voice_public, false) and p_audio is not null)
    returning id into qid;
  insert into public.qa_askers (question, student, org, seen) values (qid, sid, o, true);
  return qid;
end
$$;
revoke all on function public.qa_ask(text, text, real, text, text, boolean) from public;
grant execute on function public.qa_ask(text, text, real, text, text, boolean) to authenticated;
-- only you (the owner) can give an academy the Mushaf or the Islamic look; the academy may take them away itself
create or replace function public.org_games_owner() returns trigger
language plpgsql security definer set search_path = public as $$
declare k text;
begin
  if not public.is_owner() then
    foreach k in array array['games', 'qa_lock', 'media_paid', 'qa_off_all'] loop
      if coalesce(new.settings -> k, 'null'::jsonb) is distinct from coalesce(old.settings -> k, 'null'::jsonb) then
        new.settings := case when old.settings ? k then jsonb_set(coalesce(new.settings, '{}'::jsonb), array[k], old.settings -> k) else coalesce(new.settings, '{}'::jsonb) - k end;
      end if;
    end loop;
    foreach k in array array['mushaf', 'islamic'] loop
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
create or replace function public.org_head_keys() returns trigger
language plpgsql security definer set search_path = public as $$
declare k text;
begin
  if not (public.is_owner() or public.staff_head()) then
    foreach k in array array['msgHours', 'qa_off', 'qa_limit', 'qa_hours', 'fees_off', 'mushaf', 'islamic'] loop
      if coalesce(new.settings -> k, 'null'::jsonb) is distinct from coalesce(old.settings -> k, 'null'::jsonb) then
        new.settings := case when old.settings ? k then jsonb_set(coalesce(new.settings, '{}'::jsonb), array[k], old.settings -> k) else coalesce(new.settings, '{}'::jsonb) - k end;
      end if;
    end loop;
    if new.active is distinct from old.active then new.active := old.active; end if;
  end if;
  return new;
end
$$;
-- Version 28: the feed. Teachers post (writing, a photo, a video, a voice note, a YouTube link) to the academy or one class,
-- now or at a set time; students react and comment. Adds new things only; nothing is deleted.
create table if not exists public.posts (
  id text primary key default 'p' || replace(gen_random_uuid()::text, '-', ''),
  org text not null default coalesce(public.my_org(), 'main'),
  course text,
  author uuid default auth.uid(),
  author_name text not null default '',
  kind text not null default 'text' check (kind in ('text', 'photo', 'video', 'voice', 'yt')),
  body text not null default '' check (length(body) <= 5000),
  asset text,
  yt text,
  secs real not null default 0,
  allow_dl boolean not null default false,
  comments_on boolean not null default true,
  publish_at timestamptz not null default now(),
  created_at timestamptz not null default now()
);
create index if not exists posts_org_idx on public.posts (org, publish_at desc);
drop trigger if exists org_stays on public.posts;
create trigger org_stays before update on public.posts for each row execute function public.org_stays();
alter table public.posts enable row level security;
grant select, insert, update, delete on public.posts to authenticated;
-- who may see a post: its academy's teachers; its students (the whole academy, or that class) once it's out; their parents
create or replace function public.can_see_post(p_org text, p_course text, p_at timestamptz) returns boolean
language sql stable security definer set search_path = public as $$
  select public.can_teach(p_org)
    or (p_at <= now() and p_org = public.student_org(public.my_student()) and (p_course is null or p_course in (select public.my_courses())))
    or (p_at <= now() and p_org in (select public.kid_orgs()) and (p_course is null or p_course in (select public.kid_courses())))
$$;
revoke all on function public.can_see_post(text, text, timestamptz) from public;
grant execute on function public.can_see_post(text, text, timestamptz) to authenticated;
drop policy if exists "read posts" on public.posts;
create policy "read posts" on public.posts for select to authenticated using (public.can_see_post(org, course, publish_at));
drop policy if exists "teachers post" on public.posts;
create policy "teachers post" on public.posts for insert to authenticated with check (public.can_teach(org) and author = auth.uid());
drop policy if exists "teachers change posts" on public.posts;
create policy "teachers change posts" on public.posts for update to authenticated using (public.can_teach(org)) with check (public.can_teach(org));
drop policy if exists "teachers delete posts" on public.posts;
create policy "teachers delete posts" on public.posts for delete to authenticated using (public.can_teach(org));

create table if not exists public.post_reacts (
  post text not null references public.posts(id) on delete cascade,
  who uuid not null default auth.uid(),
  emoji text not null check (emoji in ('heart', 'like', 'dua', 'mashallah', 'learned')),
  created_at timestamptz not null default now(),
  primary key (post, who)
);
alter table public.post_reacts enable row level security;
grant select, insert, update, delete on public.post_reacts to authenticated;
drop policy if exists "read reacts" on public.post_reacts;
create policy "read reacts" on public.post_reacts for select to authenticated using (post in (select id from public.posts));
drop policy if exists "react" on public.post_reacts;
create policy "react" on public.post_reacts for insert to authenticated with check (who = auth.uid() and post in (select id from public.posts where publish_at <= now()));
drop policy if exists "change my react" on public.post_reacts;
create policy "change my react" on public.post_reacts for update to authenticated using (who = auth.uid()) with check (who = auth.uid());
drop policy if exists "take back my react" on public.post_reacts;
create policy "take back my react" on public.post_reacts for delete to authenticated using (who = auth.uid());

create table if not exists public.post_comments (
  id text primary key default 'pc' || replace(gen_random_uuid()::text, '-', ''),
  post text not null references public.posts(id) on delete cascade,
  who uuid not null default auth.uid(),
  name text not null default '',
  body text not null check (length(trim(body)) between 1 and 1000),
  created_at timestamptz not null default now()
);
create index if not exists post_comments_idx on public.post_comments (post, created_at);
alter table public.post_comments enable row level security;
grant select, insert, delete on public.post_comments to authenticated;
-- the name on a comment is the commenter's real name, set here (nobody can write as someone else)
create or replace function public.post_comment_name() returns trigger
language plpgsql security definer set search_path = public as $$
declare sid text := public.my_student(); nm text;
begin
  new.who := auth.uid();
  if sid is not null then select name into nm from public.students where id = sid; end if;
  if nm is null then select nullif(name, '') into nm from public.staff where user_id = auth.uid() limit 1; end if;
  if nm is null and public.is_owner() then nm := 'Your teacher'; end if;
  new.name := coalesce(nm, '');
  new.created_at := now();
  return new;
end
$$;
drop trigger if exists post_comment_name on public.post_comments;
create trigger post_comment_name before insert on public.post_comments for each row execute function public.post_comment_name();
drop policy if exists "read comments" on public.post_comments;
create policy "read comments" on public.post_comments for select to authenticated using (post in (select id from public.posts));
drop policy if exists "comment" on public.post_comments;
create policy "comment" on public.post_comments for insert to authenticated with check (post in (select id from public.posts where comments_on and publish_at <= now()) and (public.my_student() is not null or public.is_teacher()));
drop policy if exists "delete comments" on public.post_comments;
create policy "delete comments" on public.post_comments for delete to authenticated using (who = auth.uid() or exists (select 1 from public.posts p where p.id = post and public.can_teach(p.org)));

-- a student in more than one academy: every place this phone has been a student is remembered, and they switch between them
create table if not exists public.my_students (
  user_id uuid not null references auth.users(id) on delete cascade,
  student text not null references public.students(id) on delete cascade,
  added_at timestamptz not null default now(),
  primary key (user_id, student)
);
alter table public.my_students enable row level security;
revoke all on public.my_students from anon, authenticated;
create or replace function public.my_students_keep() returns trigger
language plpgsql security definer set search_path = public as $$
begin
  if tg_op = 'DELETE' then
    delete from public.my_students where user_id = old.user_id and student = old.student;
    return old;
  end if;
  insert into public.my_students (user_id, student) values (new.user_id, new.student) on conflict do nothing;
  return new;
end
$$;
drop trigger if exists my_students_keep on public.devices;
create trigger my_students_keep after insert or update of student or delete on public.devices for each row execute function public.my_students_keep();
insert into public.my_students (user_id, student) select user_id, student from public.devices on conflict do nothing;
-- a teacher making a new link for a student: every phone that had them is out, even one now in another academy
create or replace function public.my_students_reset() returns trigger
language plpgsql security definer set search_path = public as $$
begin
  if new.invite is distinct from old.invite then delete from public.my_students where student = new.id; end if;
  return new;
end
$$;
drop trigger if exists my_students_reset on public.students;
create trigger my_students_reset after update of invite on public.students for each row execute function public.my_students_reset();
create or replace function public.my_academies() returns json
language sql stable security definer set search_path = public as $$
  select coalesce(json_agg(json_build_object('student', st.id, 'name', st.name, 'org', st.org, 'org_name', coalesce(o.name, 'Al-Halaqa'), 'logo', o.logo, 'course', st.course, 'current', st.id = public.my_student()) order by m.added_at), '[]'::json)
  from public.my_students m join public.students st on st.id = m.student left join public.orgs o on o.id = st.org
  where m.user_id = auth.uid()
$$;
create or replace function public.switch_academy(p_student text) returns text
language plpgsql security definer set search_path = public as $$
begin
  if not exists (select 1 from public.my_students where user_id = auth.uid() and student = p_student) then raise exception 'not yours'; end if;
  insert into public.devices (user_id, student) values (auth.uid(), p_student) on conflict (user_id) do update set student = excluded.student;
  return (select org from public.students where id = p_student);
end
$$;
revoke all on function public.my_academies() from public;
revoke all on function public.switch_academy(text) from public;
grant execute on function public.my_academies() to authenticated;
grant execute on function public.switch_academy(text) to authenticated;

-- an academy's own pages ("rooms"): the sports field, the masjid, the uniform list… writing, pictures, videos, tables
create table if not exists public.rooms (
  id text primary key default 'rm' || replace(gen_random_uuid()::text, '-', ''),
  org text not null default coalesce(public.my_org(), 'main'),
  course text,
  title text not null default '' check (length(title) <= 80),
  icon text not null default 'home',
  nb jsonb not null default '[]'::jsonb,
  ord int not null default 0,
  updated_at timestamptz not null default now()
);
create index if not exists rooms_org_idx on public.rooms (org, ord);
drop trigger if exists org_stays on public.rooms;
create trigger org_stays before update on public.rooms for each row execute function public.org_stays();
alter table public.rooms enable row level security;
grant select, insert, update, delete on public.rooms to authenticated;
drop policy if exists "read rooms" on public.rooms;
create policy "read rooms" on public.rooms for select to authenticated using (public.can_teach(org) or public.can_site(org) or public.can_see_post(org, course, now() - interval '1 second'));
drop policy if exists "staff write rooms" on public.rooms;
create policy "staff write rooms" on public.rooms for all to authenticated using (public.can_teach(org) or public.can_site(org)) with check (public.can_teach(org) or public.can_site(org));

-- the clips studio uses your paid tools: only you switch it on for an academy (they may switch it off)
create or replace function public.org_games_owner() returns trigger
language plpgsql security definer set search_path = public as $$
declare k text;
begin
  if not public.is_owner() then
    foreach k in array array['games', 'qa_lock', 'media_paid', 'qa_off_all'] loop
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

-- homework with a date to hand it in by: a reminder goes to the student's phone the day before, once, if it isn't handed in yet
create or replace function public.safe_json(t text) returns jsonb language plpgsql immutable as $$
begin
  if t is null or t !~ '^\s*\{' then return null; end if;
  return t::jsonb;
exception when others then return null;
end
$$;
create or replace function public.hw_reminders_due(p_key text)
returns table (endpoint text, p256dh text, auth text, title text, body text, tag text)
language plpgsql security definer set search_path = public as $$
declare k text; r record;
begin
  select v into k from public.app_keys where app_keys.k = 'reminder';
  if k is null or coalesce(length(p_key), 0) < 24 or k <> p_key then raise exception 'bad key'; end if;
  for r in
    select m.id, m.student, (public.safe_json(m.body) ->> 'due')::timestamptz as due, st.course, st.org
    from public.msgs m join public.students st on st.id = m.student
    where m.kind = 'hw' and m.sender = 'teacher' and m.created_at > now() - interval '60 days'
      and public.safe_json(m.body) ? 'due'
      and (public.safe_json(m.body) ->> 'due')::timestamptz between now() and now() + interval '18 hours'
      and not exists (select 1 from public.msgs a where a.student = m.student and a.kind = 'hwans' and public.safe_json(a.body) ->> 'hw' = m.id)
      and not exists (select 1 from public.reminders_sent x where x.slot = 'hw:' || m.id)
  loop
    insert into public.reminders_sent (slot, day) values ('hw:' || r.id, r.due::date) on conflict do nothing;
    return query
      select s.endpoint, s.p256dh, s.auth, '📝 Homework due soon'::text,
        coalesce((select c.name from public.classes c where c.id = r.course), case r.course when 'ar' then 'Arabic class' else 'Reading class' end) || ' · hand it in on time'::text,
        ('hw-' || r.id)::text
      from public.push_subs s where s.student = r.student and not ('reminder' = any(s.off));
  end loop;
end
$$;
revoke all on function public.hw_reminders_due(text) from public;
grant execute on function public.hw_reminders_due(text) to anon, authenticated;
-- Version 29: a quiz made only of multiple-choice questions, set to show results at once, marks itself the moment it's handed in.
-- (A paper with any written question is still marked by you.) Adds new things only; nothing is deleted.
create or replace function public.exam_automark(p_attempt text) returns void
language plpgsql security definer set search_path = public as $$
declare a public.exam_attempts; e public.exams; pp public.exam_papers; paper jsonb; q jsonb; sc real := 0; tot real := 0; mk jsonb := '{}'::jsonb; k text; pick text; w real;
begin
  select * into a from public.exam_attempts where id = p_attempt;
  if a.id is null or a.status <> 'submitted' then return; end if;
  select * into e from public.exams where id = a.exam;
  if e.id is null or coalesce(e.release, '') <> 'now' then return; end if;
  select * into pp from public.exam_papers where exam = a.exam;
  if pp.exam is null then return; end if;
  paper := case when a.version = 'b' and pp.paper_b is not null then pp.paper_b else pp.paper end;
  if jsonb_typeof(paper -> 'qs') is distinct from 'array' or jsonb_array_length(paper -> 'qs') = 0 then return; end if;
  for q in select * from jsonb_array_elements(paper -> 'qs') loop
    if coalesce(q ->> 't', '') <> 'mcq' then return; end if;
    k := pp.keys -> (q ->> 'id') ->> 'a';
    if k is null then return; end if;
    pick := a.answers -> (q ->> 'id') ->> 'pick';
    w := coalesce(nullif(q ->> 'marks', '')::real, 1); tot := tot + w;
    if pick is not null and pick = k then sc := sc + w; mk := mk || jsonb_build_object(q ->> 'id', w); else mk := mk || jsonb_build_object(q ->> 'id', 0); end if;
  end loop;
  insert into public.exam_marks (attempt, student, org, marks, notes, score, out_of, released)
    values (a.id, a.student, a.org, mk, '{}'::jsonb, sc, tot, true) on conflict (attempt) do nothing;
end
$$;
revoke all on function public.exam_automark(text) from public;
create or replace function public.exam_save(p_attempt text, p_answers jsonb, p_done boolean) returns json
language plpgsql security definer set search_path = public as $$
declare a public.exam_attempts;
begin
  select * into a from public.exam_attempts where id = p_attempt and student = public.my_student();
  if a.id is null then raise exception 'not yours'; end if;
  if a.status <> 'open' then raise exception 'already handed in'; end if;
  if now() > a.due_at + interval '2 minutes' then
    update public.exam_attempts set status = 'submitted', submitted_at = a.due_at where id = a.id;
    raise exception 'time is up';
  end if;
  update public.exam_attempts set answers = coalesce(p_answers, answers), status = case when p_done then 'submitted' else 'open' end,
    submitted_at = case when p_done then now() else null end where id = a.id;
  if p_done then perform public.exam_automark(a.id); end if;
  return json_build_object('ok', true, 'saved', now());
end
$$;
revoke all on function public.exam_save(text, jsonb, boolean) from public;
grant execute on function public.exam_save(text, jsonb, boolean) to authenticated;

-- Version 30: Lesson books, your own study. Your teachers' recorded lessons written into chapters and workbooks, with the
-- book's pages and cards. Only you (the owner) can see or change them. Adds new things only; nothing is deleted.
create table if not exists public.lb_books (
  id text primary key, title text not null default '', teacher text not null default '', sort int not null default 0,
  created_at timestamptz not null default now()
);
create table if not exists public.lb_resources (
  id text primary key, book text not null references public.lb_books(id) on delete cascade,
  kind text not null default 'pdf', name text not null default '', status text not null default 'reading', pages int not null default 0,
  created_at timestamptz not null default now()
);
create table if not exists public.lb_pages (
  id text primary key, book text not null references public.lb_books(id) on delete cascade,
  resource text not null references public.lb_resources(id) on delete cascade,
  idx int not null default 0, printed text not null default '', name text not null default '', path text not null default '',
  about text not null default '', body text not null default '', done boolean not null default false
);
create index if not exists lb_pages_book on public.lb_pages (book);
create index if not exists lb_pages_resource on public.lb_pages (resource, idx);
create table if not exists public.lb_lessons (
  id text primary key, book text not null references public.lb_books(id) on delete cascade,
  no int not null default 1, title text not null default '', secs real not null default 0,
  status text not null default 'new', stage text not null default '', progress real not null default 0, err text not null default '',
  video jsonb not null default '{}'::jsonb, transcript jsonb not null default '[]'::jsonb, frames jsonb not null default '[]'::jsonb,
  notes jsonb not null default '[]'::jsonb, chapter jsonb, usage jsonb not null default '{}'::jsonb,
  created_at timestamptz not null default now(), updated_at timestamptz not null default now()
);
create table if not exists public.lb_work (
  lesson text primary key references public.lb_lessons(id) on delete cascade,
  answers jsonb not null default '{}'::jsonb, review jsonb not null default '{}'::jsonb, updated_at timestamptz not null default now()
);
do $$
declare t text;
begin
  foreach t in array array['lb_books', 'lb_resources', 'lb_pages', 'lb_lessons', 'lb_work'] loop
    execute format('alter table public.%I enable row level security', t);
    execute format('drop policy if exists "owner only" on public.%I', t);
    execute format('create policy "owner only" on public.%I for all to authenticated using (public.is_owner()) with check (public.is_owner())', t);
  end loop;
end
$$;

create or replace function public.schema_version() returns int language sql immutable as $$ select 30 $$;
grant execute on function public.schema_version() to anon, authenticated;
notify pgrst, 'reload schema';

-- Al-Halaqa: course classes (Mark as complete) and safer staff invites. 22 Dec 2026.
-- Run once in Supabase (project "Learn how to read") > SQL Editor. Safe to run again.

-- 1. "Mark as complete" is kept as a views record of kind 'done' (the student's own record, like their watching).
alter table public.views drop constraint if exists views_kind_check;
alter table public.views add constraint views_kind_check check (kind in ('lesson', 'hw', 'game', 'done'));

-- 2. A spent invite says so plainly, instead of "This class is private".
create or replace function public.private_signups() returns trigger
language plpgsql security definer set search_path = public as $$
begin
  if coalesce(new.is_anonymous, false) then
    return new;   -- a student's phone opening a join link (it gets nothing until the link is checked)
  end if;
  if not exists (select 1 from public.teachers) then
    return new;   -- the very first account: you
  end if;
  if exists (select 1 from public.org_invites i where i.code = coalesce(new.raw_user_meta_data ->> 'invite', '') and i.used_by is null) then
    return new;   -- someone with an academy invite
  end if;
  if exists (select 1 from public.org_invites i where i.code = coalesce(new.raw_user_meta_data ->> 'invite', '')) then
    raise exception 'This invite link has already been used. Ask the academy for a new one.';
  end if;
  raise exception 'This class is private. Ask the teacher for a join link.';
end $$;

-- 3. What an invite is for, before anyone signs up: the academy, the roles in its own words, and whether it was used.
create or replace function public.invite_info(p_code text) returns jsonb
language sql stable security definer set search_path = public as $$
  select case when i.code is null then null else jsonb_build_object(
    'org', o.name,
    'used', i.used_by is not null,
    'keys', to_jsonb(case when cardinality(i.roles) > 0 then i.roles else array[i.role] end),
    'names', (select coalesce(jsonb_agg(nullif(r.name, '') order by k.n), '[]'::jsonb)
              from unnest(case when cardinality(i.roles) > 0 then i.roles else array[i.role] end) with ordinality k(key, n)
              left join public.org_roles r on r.org = i.org and r.key = k.key)
  ) end
  from (select 1) one
  left join public.org_invites i on i.code = p_code
  left join public.orgs o on o.id = i.org;
$$;
revoke all on function public.invite_info(text) from public;
grant execute on function public.invite_info(text) to anon, authenticated;

-- 4. Claiming an invite: never spent on someone already in that academy, and the new person's name goes on the staff list.
drop function if exists public.claim_staff(text);
create or replace function public.claim_staff(code text, p_name text default null) returns text
language plpgsql security definer set search_path = public as $$
declare i public.org_invites; add text[]; cur text[]; nm text := nullif(left(trim(coalesce(p_name, '')), 60), '');
begin
  if auth.uid() is null or coalesce((auth.jwt() ->> 'is_anonymous')::boolean, false) then raise exception 'sign in first'; end if;
  if public.is_owner() then raise exception 'you are the owner'; end if;
  select * into i from public.org_invites where org_invites.code = claim_staff.code for update;
  if i.code is null then raise exception 'invalid invite'; end if;
  if i.used_by is not null and i.used_by <> auth.uid() then raise exception 'invite already used'; end if;
  if i.used_by is null and exists (select 1 from public.staff where user_id = auth.uid() and org = i.org) then
    raise exception 'already in this academy';   -- the invite stays unused for the person it was made for
  end if;
  if exists (select 1 from public.staff where user_id = auth.uid() and org <> i.org) then raise exception 'already in another academy'; end if;
  update public.org_invites set used_by = auth.uid(), used_at = now() where org_invites.code = i.code;
  add := case when cardinality(i.roles) > 0 then i.roles when i.role = 'media' then array['editor', 'social'] else array[i.role] end;
  select case when cardinality(roles) > 0 then roles else array[role] end into cur from public.staff where user_id = auth.uid();
  cur := array(select distinct x from unnest(coalesce(cur, '{}') || add) x);
  insert into public.staff (user_id, org, role, roles, email, name)
  values (auth.uid(), i.org, public.role_main_in(i.org, cur), cur, coalesce(auth.jwt() ->> 'email', ''), coalesce(nm, ''))
  on conflict (user_id) do update set roles = excluded.roles, role = excluded.role, name = coalesce(nullif(excluded.name, ''), public.staff.name);
  return i.org;
end $$;
revoke all on function public.claim_staff(text, text) from public;
grant execute on function public.claim_staff(text, text) to authenticated;

notify pgrst, 'reload schema';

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

-- posts can quote: someone's words, another post, or a comment
alter table public.posts add column if not exists quote jsonb;
alter table public.posts drop constraint if exists posts_quote_ok;
alter table public.posts add constraint posts_quote_ok check (quote is null or (jsonb_typeof(quote) = 'object' and length(quote::text) < 12000));

-- Lesson books: their pictures are in a private store, for the owner only
insert into storage.buckets (id, name, public) values ('lessonbooks', 'lessonbooks', false) on conflict (id) do update set public = false;
drop policy if exists "lesson books owner only" on storage.objects;
create policy "lesson books owner only" on storage.objects for all to authenticated using (bucket_id = 'lessonbooks' and public.is_owner()) with check (bucket_id = 'lessonbooks' and public.is_owner());

-- Lesson books: a book can be put away for now
alter table public.lb_books add column if not exists hidden boolean not null default false;
notify pgrst, 'reload schema';

-- Lesson books: the study screen (where you stopped, what you've watched, your notes)
alter table public.lb_work add column if not exists watch jsonb not null default '{}'::jsonb;
notify pgrst, 'reload schema';
