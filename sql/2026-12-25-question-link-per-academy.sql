-- The question link belongs to an academy: what comes in through it is read by that academy's own teachers and managers.
alter table public.asks add column if not exists org text;
create index if not exists asks_org_idx on public.asks (org, used, created_at);
drop policy if exists "academy reads its asks" on public.asks;
create policy "academy reads its asks" on public.asks for select to authenticated using (org is not null and public.can_class(org));
drop policy if exists "academy tidies its asks" on public.asks;
create policy "academy tidies its asks" on public.asks for update to authenticated using (org is not null and public.can_class(org)) with check (org is not null and public.can_class(org));
-- Anyone may send one. The academy comes from the link (its id, or its name on links made before this).
create or replace function public.ask_add(p_body text, p_kind text, p_org text, p_name text) returns void
language plpgsql security definer set search_path = public as $$
declare o text; t text := left(trim(coalesce(p_body, '')), 600);
begin
  if length(t) < 2 then raise exception 'empty'; end if;
  select id into o from public.orgs where id = nullif(p_org, '') and id <> 'main';
  if o is null and coalesce(p_name, '') <> '' then
    select min(id) into o from public.orgs where lower(name) = lower(trim(p_name)) and id <> 'main' having count(*) = 1;
  end if;
  insert into public.asks (body, kind, org) values (t, case when p_kind in ('question', 'news', 'confession') then p_kind else 'question' end, o);
end $$;
revoke all on function public.ask_add(text, text, text, text) from public;
grant execute on function public.ask_add(text, text, text, text) to anon, authenticated;
-- Accounts the owner lets use the paid tools (captions, Shorts). Nobody can add themselves: there are no policies on it.
create table if not exists public.paid_users (user_id uuid primary key, created_at timestamptz not null default now());
alter table public.paid_users enable row level security;
revoke all on public.paid_users from anon, authenticated;
create or replace function public.can_pay() returns boolean language sql stable security definer set search_path = public as $$
  select public.is_owner() or exists (select 1 from public.paid_users where user_id = auth.uid())
    or (public.media_org() = 'main' and coalesce((select (settings ->> 'media_paid')::boolean from public.orgs where id = 'main'), false))
$$;
