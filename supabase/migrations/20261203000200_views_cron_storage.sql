-- Pipelines: public job-board view, listing expiry job, logo storage bucket

-- ---------- Public job board view ----------
-- security_invoker = true means the caller's RLS applies, so anon only ever sees
-- published, unexpired listings (the filter below is belt-and-braces).
create or replace view public.public_opportunities
with (security_invoker = true) as
select
  o.id,
  o.type,
  o.title,
  o.description,
  o.city,
  o.address,
  o.pay_min,
  o.pay_max,
  o.pay_period,
  o.cost,
  o.schedule,
  o.requirements,
  o.certification,
  o.background_policy,
  o.transit_accessible,
  o.apply_url,
  o.apply_instructions,
  o.published_at,
  o.expires_at,
  o.last_verified_at,
  t.slug  as trade_slug,
  t.name  as trade_name,
  org.id          as org_id,
  org.name        as org_name,
  org.type        as org_type,
  org.fair_chance as fair_chance,
  org.logo_path   as org_logo_path,
  org.website_url as org_website_url,
  to_tsvector('english', coalesce(o.title, '') || ' ' || coalesce(o.description, '') || ' ' || org.name) as search
from public.opportunities o
join public.organizations org on org.id = o.org_id
left join public.trades t on t.id = o.trade_id
where o.status = 'published'
  and (o.expires_at is null or o.expires_at > now());

grant select on public.public_opportunities to anon, authenticated;

-- ---------- Listing expiry ----------
create or replace function public.expire_stale_listings()
returns integer
language plpgsql
security definer
set search_path = ''
as $$
declare
  n integer;
begin
  update public.opportunities
     set status = 'expired'
   where status = 'published'
     and expires_at is not null
     and expires_at <= now();
  get diagnostics n = row_count;
  return n;
end;
$$;
revoke execute on function public.expire_stale_listings() from public, anon, authenticated;

-- Admin view: what needs re-verifying (expiring within 14 days or not verified in 60 days)
create or replace view public.listings_needing_review
with (security_invoker = true) as
select o.id, o.title, org.name as org_name, o.status, o.expires_at, o.last_verified_at
from public.opportunities o
join public.organizations org on org.id = o.org_id
where o.status in ('published', 'pending_review')
  and (
    o.status = 'pending_review'
    or o.expires_at <= now() + interval '14 days'
    or o.last_verified_at is null
    or o.last_verified_at <= now() - interval '60 days'
  )
order by o.status desc, o.expires_at nulls first;

revoke all on public.listings_needing_review from anon;
grant select on public.listings_needing_review to authenticated;  -- RLS still limits rows

-- Run nightly at 08:00 UTC (2-3am Central). pg_cron must be enabled (Dashboard > Integrations > Cron).
create extension if not exists pg_cron;
select cron.schedule('expire-stale-listings', '0 8 * * *', $$select public.expire_stale_listings()$$);

-- ---------- Storage: public bucket for org logos and flyers ----------
insert into storage.buckets (id, name, public)
values ('logos', 'logos', true)
on conflict (id) do nothing;

create policy "admins upload logos" on storage.objects for insert
  to authenticated with check (bucket_id = 'logos' and public.is_admin());
create policy "admins update logos" on storage.objects for update
  to authenticated using (bucket_id = 'logos' and public.is_admin());
create policy "admins delete logos" on storage.objects for delete
  to authenticated using (bucket_id = 'logos' and public.is_admin());
