-- Pipelines: core schema
-- Tables: organizations, trades, opportunities, resource_categories, resources, submissions, profiles

-- ---------- Enums ----------
create type public.org_type as enum ('employer', 'training_provider', 'union', 'nonprofit', 'government', 'other');
create type public.opportunity_type as enum ('job', 'apprenticeship', 'training');
create type public.listing_status as enum ('draft', 'pending_review', 'published', 'expired', 'archived');
create type public.pay_period as enum ('hour', 'week', 'month', 'year', 'total');
create type public.submission_kind as enum ('contact', 'partner_interest', 'listing_submission');
create type public.user_role as enum ('admin', 'partner');

-- ---------- Shared trigger: keep updated_at current ----------
create or replace function public.set_updated_at()
returns trigger
language plpgsql
as $$
begin
  new.updated_at := now();
  return new;
end;
$$;

-- ---------- Lookup tables ----------
create table public.trades (
  id         smallint generated always as identity primary key,
  slug       text not null unique,
  name       text not null,
  sort_order smallint not null default 0
);

create table public.resource_categories (
  id         smallint generated always as identity primary key,
  slug       text not null unique,
  name       text not null,
  sort_order smallint not null default 0
);

-- ---------- Organizations ----------
create table public.organizations (
  id            uuid primary key default gen_random_uuid(),
  name          text not null,
  type          public.org_type not null default 'employer',
  description   text,
  website_url   text,
  contact_name  text,
  contact_email text,
  contact_phone text,
  address       text,
  city          text,
  fair_chance   boolean not null default false,  -- set only from what the employer confirms
  logo_path     text,                            -- path in the `logos` storage bucket
  created_at    timestamptz not null default now(),
  updated_at    timestamptz not null default now()
);
create trigger organizations_updated_at before update on public.organizations
  for each row execute function public.set_updated_at();

-- ---------- Opportunities (jobs, apprenticeships, training) ----------
create table public.opportunities (
  id                 uuid primary key default gen_random_uuid(),
  org_id             uuid not null references public.organizations(id) on delete cascade,
  trade_id           smallint references public.trades(id) on delete set null,
  type               public.opportunity_type not null,
  title              text not null,
  description        text,
  city               text,
  address            text,
  pay_min            numeric(10,2),
  pay_max            numeric(10,2),
  pay_period         public.pay_period,
  cost               numeric(10,2),             -- for training programs; 0 = free
  schedule           text,                      -- e.g. 'Full-time, days'
  requirements       text,
  certification      text,                      -- credential earned, if any
  background_policy  text,                      -- employer-confirmed wording only
  transit_accessible boolean,
  apply_url          text,
  apply_instructions text,
  status             public.listing_status not null default 'draft',
  published_at       timestamptz,
  expires_at         timestamptz,
  last_verified_at   timestamptz,
  created_by         uuid references auth.users(id) on delete set null,
  created_at         timestamptz not null default now(),
  updated_at         timestamptz not null default now(),
  constraint pay_range_valid check (pay_min is null or pay_max is null or pay_min <= pay_max)
);
create index opportunities_status_expires_idx on public.opportunities (status, expires_at);
create index opportunities_org_idx on public.opportunities (org_id);
create index opportunities_trade_idx on public.opportunities (trade_id);
create index opportunities_search_idx on public.opportunities
  using gin (to_tsvector('english', coalesce(title, '') || ' ' || coalesce(description, '')));
create trigger opportunities_updated_at before update on public.opportunities
  for each row execute function public.set_updated_at();

-- Stamp published_at the first time a listing goes live, and default expiry to 60 days out.
create or replace function public.opportunities_on_publish()
returns trigger
language plpgsql
as $$
begin
  if new.status = 'published' and (tg_op = 'INSERT' or old.status is distinct from 'published') then
    new.published_at := coalesce(new.published_at, now());
    new.expires_at := coalesce(new.expires_at, now() + interval '60 days');
    new.last_verified_at := coalesce(new.last_verified_at, now());
  end if;
  return new;
end;
$$;
create trigger opportunities_publish before insert or update on public.opportunities
  for each row execute function public.opportunities_on_publish();

-- ---------- Resources directory ----------
create table public.resources (
  id               uuid primary key default gen_random_uuid(),
  category_id      smallint not null references public.resource_categories(id),
  name             text not null,
  description      text,
  website_url      text,
  phone            text,
  email            text,
  address          text,
  city             text,
  hours            text,
  is_published     boolean not null default true,
  last_verified_at timestamptz,
  created_at       timestamptz not null default now(),
  updated_at       timestamptz not null default now()
);
create index resources_category_idx on public.resources (category_id);
create trigger resources_updated_at before update on public.resources
  for each row execute function public.set_updated_at();

-- ---------- Form submissions (write-only for the public, via Edge Function) ----------
create table public.submissions (
  id         uuid primary key default gen_random_uuid(),
  kind       public.submission_kind not null,
  name       text,
  email      text,
  phone      text,
  org_name   text,
  message    text not null check (char_length(message) <= 5000),
  payload    jsonb not null default '{}'::jsonb,   -- extra fields for listing submissions
  handled    boolean not null default false,
  created_at timestamptz not null default now()
);
create index submissions_unhandled_idx on public.submissions (created_at desc) where not handled;

-- ---------- Profiles: login -> role + org ----------
create table public.profiles (
  id         uuid primary key references auth.users(id) on delete cascade,
  role       public.user_role not null default 'partner',
  org_id     uuid references public.organizations(id) on delete set null,
  full_name  text,
  created_at timestamptz not null default now(),
  constraint partner_has_org check (role = 'admin' or org_id is not null)
);
