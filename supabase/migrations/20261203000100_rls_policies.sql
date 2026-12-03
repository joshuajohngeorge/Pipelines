-- Pipelines: row-level security
-- Public (anon) reads published content only. Submissions are never publicly readable
-- and are inserted only by the submit-form Edge Function (service role, after CAPTCHA).
-- Partners edit only rows tied to their own org. Admins can do everything.

-- ---------- Helpers (security definer so they can read profiles under RLS) ----------
create or replace function public.is_admin()
returns boolean
language sql
stable
security definer
set search_path = ''
as $$
  select exists (
    select 1 from public.profiles p where p.id = auth.uid() and p.role = 'admin'
  );
$$;

create or replace function public.my_org_id()
returns uuid
language sql
stable
security definer
set search_path = ''
as $$
  select p.org_id from public.profiles p where p.id = auth.uid() and p.role = 'partner';
$$;

revoke execute on function public.is_admin() from public;
revoke execute on function public.my_org_id() from public;
grant execute on function public.is_admin() to anon, authenticated;
grant execute on function public.my_org_id() to anon, authenticated;

alter table public.trades              enable row level security;
alter table public.resource_categories enable row level security;
alter table public.organizations       enable row level security;
alter table public.opportunities       enable row level security;
alter table public.resources           enable row level security;
alter table public.submissions         enable row level security;
alter table public.profiles            enable row level security;

-- ---------- Lookup tables ----------
create policy "lookups are public" on public.trades for select using (true);
create policy "admins manage trades" on public.trades for all
  to authenticated using (public.is_admin()) with check (public.is_admin());

create policy "categories are public" on public.resource_categories for select using (true);
create policy "admins manage categories" on public.resource_categories for all
  to authenticated using (public.is_admin()) with check (public.is_admin());

-- ---------- Organizations ----------
create policy "orgs are public" on public.organizations for select using (true);
create policy "admins manage orgs" on public.organizations for all
  to authenticated using (public.is_admin()) with check (public.is_admin());
create policy "partners update own org" on public.organizations for update
  to authenticated using (id = public.my_org_id()) with check (id = public.my_org_id());

-- ---------- Opportunities ----------
create policy "public reads live listings" on public.opportunities for select
  using (status = 'published' and (expires_at is null or expires_at > now()));
create policy "admins manage listings" on public.opportunities for all
  to authenticated using (public.is_admin()) with check (public.is_admin());
create policy "partners read own listings" on public.opportunities for select
  to authenticated using (org_id = public.my_org_id());
-- Partners can create/edit their own listings but cannot self-publish: they submit for review.
create policy "partners insert own listings" on public.opportunities for insert
  to authenticated with check (org_id = public.my_org_id() and status in ('draft', 'pending_review'));
create policy "partners update own listings" on public.opportunities for update
  to authenticated
  using (org_id = public.my_org_id())
  with check (org_id = public.my_org_id() and status in ('draft', 'pending_review', 'archived'));
create policy "partners delete own drafts" on public.opportunities for delete
  to authenticated using (org_id = public.my_org_id() and status = 'draft');

-- ---------- Resources ----------
create policy "public reads published resources" on public.resources for select
  using (is_published);
create policy "admins manage resources" on public.resources for all
  to authenticated using (public.is_admin()) with check (public.is_admin());

-- ---------- Submissions: admins only. No anon policy => anon can't read or write. ----------
create policy "admins manage submissions" on public.submissions for all
  to authenticated using (public.is_admin()) with check (public.is_admin());

-- ---------- Profiles ----------
create policy "users read own profile" on public.profiles for select
  to authenticated using (id = auth.uid() or public.is_admin());
create policy "admins manage profiles" on public.profiles for all
  to authenticated using (public.is_admin()) with check (public.is_admin());
