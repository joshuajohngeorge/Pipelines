-- Pipelines seed data: lookup tables + clearly-labeled SAMPLE rows for local dev and demos.
-- Sample orgs/listings/resources are fictional. Delete them before launch:
--   delete from public.organizations where name like '[SAMPLE]%';
--   delete from public.resources where name like '[SAMPLE]%';

insert into public.trades (slug, name, sort_order) values
  ('electrical',   'Electrical',          1),
  ('plumbing',     'Plumbing & Pipefitting', 2),
  ('hvac',         'HVAC',                3),
  ('carpentry',    'Carpentry',           4),
  ('welding',      'Welding',             5),
  ('construction', 'General Construction', 6),
  ('cdl',          'CDL / Trucking',      7),
  ('manufacturing','Manufacturing',       8),
  ('automotive',   'Automotive',          9),
  ('other',        'Other',              99)
on conflict (slug) do nothing;

insert into public.resource_categories (slug, name, sort_order) values
  ('housing',        'Housing',              1),
  ('legal-record',   'Legal / Record Help',  2),
  ('ids-documents',  'IDs & Documents',      3),
  ('transportation', 'Transportation',       4),
  ('food',           'Food',                 5),
  ('health',         'Health',               6),
  ('reentry-orgs',   'Reentry Organizations', 7)
on conflict (slug) do nothing;

-- ---------- SAMPLE data ----------
with orgs as (
  insert into public.organizations (name, type, description, city, fair_chance, website_url) values
    ('[SAMPLE] Prairie Electric Co.',     'employer',          'Fictional employer for demos.',          'Champaign', true,  'https://example.com'),
    ('[SAMPLE] Central IL Trades Center', 'training_provider', 'Fictional training provider for demos.', 'Urbana',    false, 'https://example.com')
  returning id, name
)
insert into public.opportunities
  (org_id, trade_id, type, title, description, city, pay_min, pay_max, pay_period, cost, schedule,
   certification, background_policy, transit_accessible, apply_url, status)
select o.id, t.id, v.type::public.opportunity_type, v.title, v.description, v.city,
       v.pay_min, v.pay_max, v.pay_period::public.pay_period, v.cost, v.schedule,
       v.certification, v.background_policy, v.transit, 'https://example.com/apply', 'published'
from (values
  ('[SAMPLE] Prairie Electric Co.', 'electrical', 'job',
   'Electrician Helper', 'Assist licensed electricians on residential jobs.', 'Champaign',
   18.00, 22.00, 'hour', null::numeric, 'Full-time, days', null, 'Background reviewed case by case.', true),
  ('[SAMPLE] Prairie Electric Co.', 'electrical', 'apprenticeship',
   'Electrical Apprentice', 'Paid 4-year apprenticeship.', 'Champaign',
   19.00, 30.00, 'hour', null, 'Full-time + evening classes', 'Journeyman license', 'Background reviewed case by case.', true),
  ('[SAMPLE] Central IL Trades Center', 'welding', 'training',
   'Intro to Welding (8 weeks)', 'Hands-on MIG/TIG basics.', 'Urbana',
   null, null, null, 0, 'Evenings, Mon–Thu', 'AWS entry-level cert', null, true),
  ('[SAMPLE] Central IL Trades Center', 'hvac', 'training',
   'HVAC Fundamentals', '12-week certificate program.', 'Urbana',
   null, null, null, 450, 'Saturdays', 'EPA 608', null, false)
) as v(org_name, trade_slug, type, title, description, city, pay_min, pay_max, pay_period, cost,
       schedule, certification, background_policy, transit)
join orgs o on o.name = v.org_name
join public.trades t on t.slug = v.trade_slug;

insert into public.resources (category_id, name, description, city, website_url, last_verified_at)
select c.id, v.name, v.description, 'Champaign', 'https://example.com', now()
from (values
  ('housing',        '[SAMPLE] Transitional Housing Program', 'Placeholder entry — replace with a verified resource.'),
  ('legal-record',   '[SAMPLE] Record Sealing Clinic',        'Placeholder entry — replace with a verified resource.'),
  ('ids-documents',  '[SAMPLE] State ID Assistance',          'Placeholder entry — replace with a verified resource.'),
  ('transportation', '[SAMPLE] Bus Pass Program',             'Placeholder entry — replace with a verified resource.')
) as v(cat, name, description)
join public.resource_categories c on c.slug = v.cat;
