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
