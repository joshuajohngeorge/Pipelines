# Migration plan: Figma Make → Supabase + Vercel

Status as of Dec 3, 2026. Goal for this week: foundation in place so next semester starts with wiring pages to live data, not setup.

## What's done (this branch)

- [x] Database schema, row-level security, public job-board view: `supabase/migrations/`
- [x] Nightly listing-expiry job (`pg_cron`) + admin "needs re-verifying" view
- [x] `logos` storage bucket (public read, admin write)
- [x] Seed data: trades, resource categories, clearly-labeled `[SAMPLE]` listings
- [x] `submit-form` Edge Function: Turnstile check → insert → email team via Resend
- [x] Frontend Supabase client + typed query helpers: `frontend/src/lib/supabase.ts`
- [x] Vercel config (SPA routing, security headers, asset caching): `frontend/vercel.json`
- [x] Migrations tested against Postgres 16: anon sees only live listings, can't read or write submissions; partners can't self-publish or touch other orgs; expiry job works

## Design decision: forms go through an Edge Function

The original README had the public inserting into `submissions` directly. That can't enforce the CAPTCHA, so the public has **no** insert access. The site calls `submitForm()` → `submit-form` function, which verifies Turnstile, writes with the service role, and emails the team.

## Remaining setup (needs account access — do these with the shared Enactus login)

### 1. Supabase project (~15 min)
1. supabase.com → New project, org = Enactus account, region `us-east-2` (Ohio) or nearest. Save the DB password in the team password manager.
2. Dashboard → Integrations → **Cron** → enable (needed before migrations run).
3. Locally:
   ```bash
   npx supabase login
   npx supabase link --project-ref <ref>
   npx supabase db push            # applies migrations
   npx supabase db push --include-seed   # optional: sample data for demos
   ```
4. Auth → URL Configuration: Site URL = `https://<domain>`, add `http://localhost:5173` and Vercel preview URLs (`https://*-<team>.vercel.app/**`) to redirect URLs.
5. Auth → Providers → Email: keep enabled, **turn off "Allow new users to sign up"** (admins are invited, not self-registered).
6. Invite the first admin: Auth → Users → Invite. Then in SQL editor:
   ```sql
   insert into public.profiles (id, role, full_name)
   select id, 'admin', 'Your Name' from auth.users where email = 'you@illinois.edu';
   ```

### 2. Form email + spam protection (~15 min)
1. Cloudflare → Turnstile → Add site (domain + `localhost`). Copy site key + secret.
2. resend.com → API key. After the domain is live, verify it in Resend (adds DNS records) so mail comes from `hello@<domain>`.
3. Set function secrets and deploy:
   ```bash
   npx supabase secrets set TURNSTILE_SECRET_KEY=... RESEND_API_KEY=... \
     TEAM_INBOX=team@example.com FROM_EMAIL="Pipelines <hello@<domain>>" \
     ALLOWED_ORIGINS=https://<domain>,http://localhost:5173
   npx supabase functions deploy submit-form
   ```

### 3. Frontend into the repo (blocker: need the Figma Make export)
1. Figma Make → export/download code (or "Push to GitHub"). Put it in `frontend/` so `package.json` sits next to `vercel.json`.
2. `cd frontend && npm i @supabase/supabase-js` and make sure there's a `build` script that outputs `dist/` (Vite default).
3. Replace hard-coded sample data on JobBoard / Resources / Contact with the helpers in `src/lib/supabase.ts`.

### 4. Vercel (~10 min)
1. vercel.com → Add New Project → import `joshuajohngeorge/Pipelines`, **Root Directory = `frontend`**.
2. Environment variables: `VITE_SUPABASE_URL`, `VITE_SUPABASE_ANON_KEY`, `VITE_TURNSTILE_SITE_KEY`.
3. Deploy. Every PR now gets a preview URL.
4. Consider moving the repo and Vercel project to shared Enactus accounts so access survives team turnover. Check Vercel's current Hobby-plan terms (personal, non-commercial use) before launch.

### 5. Domain + DNS
1. Register the domain (see options below) on the shared Enactus account, auto-renew **on**, WHOIS privacy **on**.
2. Vercel → Project → Settings → Domains → add `<domain>` and `www.<domain>` (redirect www → apex).
3. At the registrar, add the records Vercel shows (apex `A` record + `www` CNAME), or point nameservers to Vercel.
4. Add Resend's DNS records (SPF/DKIM) so form notification emails don't land in spam.
5. Update Supabase Auth Site URL and `ALLOWED_ORIGINS` to the final domain.

## Next semester (from README roadmap)
- Job board + detail page on live data
- Resources page
- Contact form wired to `submitForm()` with Turnstile widget
- Admin page: magic-link login, add/edit/approve, review queue (`listings_needing_review`)
- Before launch: `delete from organizations where name like '[SAMPLE]%'; delete from resources where name like '[SAMPLE]%';`

## Cost
Everything above fits free tiers (Supabase Free, Vercel Hobby, Resend 3k emails/mo, Turnstile free). Only real cost is the domain (~$10–15/yr for `.org`/`.com`). Note: Supabase pauses inactive free-tier projects — if it's paused after break, restore it from the dashboard (data is kept).
