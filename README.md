# NON MTG QUEEN

Responsive React + Vite + Tailwind community website backed by Supabase Auth, PostgreSQL, private Storage, and Supabase Edge Functions. The Pages frontend is deployed at [non-mtg-queen.pages.dev](https://non-mtg-queen.pages.dev), connected to Supabase project `xihesbbbdvvhzvaibzvb`.

## Local frontend

1. Copy `.env.example` to `.env`.
2. Set `VITE_SUPABASE_URL` and `VITE_SUPABASE_PUBLISHABLE_KEY` from the Supabase project API settings. Do not put a secret/service-role key, database password, or Resend key in a `VITE_` variable.
3. Run `npm install` and `npm run dev`.

## Supabase deployment

The initial schema, self-review hardening, and service-role grants were applied to the live project in the Supabase Dashboard. Confirm the current remote migration history before applying anything:

```powershell
supabase login
supabase link --project-ref xihesbbbdvvhzvaibzvb
supabase migration list
```

If these migrations are still pending, apply them in the Supabase Dashboard SQL Editor in order:

1. `supabase/migrations/20261113000000_add_broker_email_to_submissions.sql`
2. `supabase/migrations/20261114000000_add_vip_revocation.sql`
3. `supabase/migrations/20261115000000_admin_allowlist_email_otp.sql`
4. `supabase/migrations/20261116000000_secure_admin_allowlist.sql`

Do not rerun the initial schema or hardening migrations on the live project unless you have checked their status first. Supabase Dashboard SQL Editor runs do not automatically populate CLI migration history; reconcile the migration history before using `supabase db push` to avoid reapplying already-installed migrations.

The initial migration creates the tables, member ID trigger, RLS policies, review/bootstrap RPCs, private storage bucket and policies. The self-review hardening migration prevents administrators from reviewing their own submissions and limits remarks. The service-role grant migration limits privileged backend access to the required tables. The broker email migration adds a validated optional broker email field. The VIP revocation migration adds an atomic admin-only revocation action with an audit entry and notification. The allowlist/OTP migration delays new profile creation until email confirmation. The secure allowlist migration stores the two permitted administrator email addresses in a server-only database table, demotes any other existing administrator, and makes database authorization and one-time bootstrap use that table. It does not remove existing profile or mobile data. The `trader-verification` bucket accepts private JPG, PNG, and WebP files up to 5 MB.

After verifying and applying the pending migrations, deploy the existing functions (do not create duplicates):

```powershell
supabase functions deploy admin-api --project-ref xihesbbbdvvhzvaibzvb
supabase functions deploy email-webhook --project-ref xihesbbbdvvhzvaibzvb
supabase functions deploy public-settings --project-ref xihesbbbdvvhzvaibzvb
```

The checked-in `supabase/config.toml` enables JWT verification for `admin-api` and disables gateway JWT verification for `public-settings` and `email-webhook`; the latter functions perform their own server-side checks. Preserve these settings. `admin-api` validates caller JWTs and admin roles, while `email-webhook` requires its dedicated `x-webhook-secret`.

Supabase Edge Functions receive the project URL and server-only service role key from the Supabase runtime. Configure these additional secrets in the Supabase Dashboard (Edge Functions > Secrets):

- `RESEND_API_KEY` — Resend API key. Leave unset until email sending is configured.
- `EMAIL_FROM` — verified sender, for example `NON MTG QUEEN <no-reply@your-verified-domain>`.
- `DATABASE_WEBHOOK_SECRET` — a separate strong secret for registration email webhook validation.

The `admin-api` function also uses the runtime-provided `SUPABASE_ANON_KEY` to validate the caller's access token with Supabase Auth. Keep the service-role key and all mail/webhook secrets out of browser and Cloudflare Pages variables.

Never set the service-role key, database password, Resend key, or either setup/webhook secret in the Cloudflare Pages build environment or browser code. Only the two `VITE_` values above are public.

### First administrator

1. In Supabase **Authentication > URL Configuration**, set the site URL to `https://non-mtg-queen.pages.dev` and allow the deployed reset route `https://non-mtg-queen.pages.dev/reset-password`. For local development, allow `http://localhost:5173/reset-password`.
2. Enable email confirmations and configure a working SMTP provider under **Authentication > SMTP Settings**. Set the **Confirm signup** email template to include `{{ .Token }}` (not only the confirmation URL); the member registration page accepts the six-digit code on `/verify-email`.
3. In **Authentication > Users**, invite `pranavmane205@gmail.com` and `queotexsupport@gmail.com` directly through Supabase Auth. Do not register these accounts through the public member-registration form. The invitees should verify their addresses, then use **Forgot your password?** on `/admin/login` to receive a Supabase Auth password-reset email and set their own passwords at `/reset-password`. Passwords are handled only by Supabase Auth; never put them in SQL, source code, or browser configuration. Other registered addresses can only become regular members.
4. After each invitee has verified their email and their profile exists, use the Supabase Dashboard SQL Editor to retrieve that user's Auth ID:

   ```sql
   select id, email, email_confirmed_at
   from auth.users
   where lower(email) = 'pranavmane205@gmail.com';
   ```

   Confirm `email_confirmed_at` is not null, then execute the one-time bootstrap RPC with the returned ID:

   ```sql
   select public.bootstrap_first_admin('AUTH_USER_UUID'::uuid);
   ```

   Repeat the lookup and RPC once for `queotexsupport@gmail.com`. The private allowlist claim, verified Auth email, matching member profile, maximum of two administrators, and one-time account claim are checked transactionally in the database. The RPC is not executable by `anon` or `authenticated` users.
5. Deploy `admin-api` after applying the migration. There is no public admin registration route or browser-shared setup secret. Set the admin notification email under Admin > Website settings. Customer support remains fixed at `nonmtgqueen.support@gmail.com`.

### Registration email notifications

The database creates a profile and in-app admin notification only after signup email verification. The registration webhook sends a Resend welcome email to the verified member when configured and an additional registration notice to the configured admin email. If Resend credentials are missing, the webhook reports `emailConfigured: false` and does not block account creation. To enable these emails, create a Supabase Database Webhook for `public.profiles` INSERT events that calls:

`https://YOUR_PROJECT_REF.supabase.co/functions/v1/email-webhook`

Add the header `x-webhook-secret` with the same value configured as `DATABASE_WEBHOOK_SECRET`. The function only accepts profile insert events. Member verification and password reset emails are sent by Supabase Auth; configure its SMTP provider and templates separately.

Supabase Auth confirmation and password-reset emails use the SMTP provider configured under **Authentication > SMTP Settings**. They do not use the Edge Function `RESEND_API_KEY` or `EMAIL_FROM`, which are for Resend API notifications. The app expects a six-digit signup code, so keep **Confirm Email** enabled and include `{{ .Token }}` in the Confirm signup template. Signup does not need an email redirect for this OTP flow; password reset does use `/reset-password`.

For Resend SMTP, use a sender on a verified domain and follow Resend's current SMTP setup. Do not assume Resend's test sender can deliver to arbitrary member addresses. Gmail SMTP is an alternative for low-volume testing if the account supports SMTP/app passwords (typically with 2-Step Verification); use the Gmail account as the sender and an App Password as the SMTP credential. Gmail has sending limits and is not recommended for bulk or high-volume production mail. Check Supabase Auth logs and the SMTP provider's logs separately when investigating delivery. Never put SMTP credentials in `VITE_` variables or Cloudflare Pages build variables.

## Security behavior

- Auth sessions use Supabase Auth and its persisted session support. Unverified sessions are cleared and protected routes require email confirmation.
- Signup uses Supabase Auth's six-digit confirmation OTP; the database creates member IDs and profiles after confirmation. Passwords are never copied into app tables.
- Members cannot set role or VIP status, read other profiles/submissions, or directly review applications.
- The private `admin_email_allowlist` table is the server-side source of truth; clients cannot read or modify it. Database triggers, RLS, the one-time bootstrap RPC, the `is_admin` helper, and `admin-api` all check the verified Auth email, claimed allowlist entry, and `profiles.role`. The `admin-api` handler validates every privileged action independently. The bootstrap RPC is not exposed as an Edge Function action.
- Screenshots live in a private bucket under a per-user folder. Admin viewing uses an authenticated Edge Function to return a 60-second signed URL.
- The private VIP invitation is not included in public settings or frontend build data. An Edge Function returns it only after checking the caller's current approved status.
- Email credentials and other privileged values are server-side Supabase Function secrets. Customer-facing templates link to the fixed support address.
- Edge Function CORS allows the deployed Pages site and the two local Vite origins only. CORS is not an authorization mechanism; private actions still require verified bearer tokens and server-side checks.

## Cloudflare Pages

The GitHub repository is connected to the Pages project `non-mtg-queen`, with production branch `main`, automatic deployments enabled, build command `npm run build`, and output directory `dist`. Pages automatically serves the SPA entry point for nested routes when no top-level `404.html` is present; no custom `_redirects` file is needed.

The production build variables are only:

- `VITE_SUPABASE_URL`
- `VITE_SUPABASE_PUBLISHABLE_KEY`

Never add a service-role key, Resend key, admin setup secret, webhook secret, or database password to Cloudflare Pages variables or browser code. Add any custom domain to Supabase Auth's site URL/redirect allowlist before using it for authentication.

Push code changes to `main` to trigger an automatic Pages deployment. Verify the deployment status in Cloudflare Pages and test the home page and direct routes such as `/register`, `/vip-membership`, `/contact`, `/admin/login`, and `/admin/settings`. A successful Pages build does not deploy database migrations or Edge Functions.

## Manual end-to-end verification

Use separate, real accounts and a configured Supabase project; no demo/test credentials are shipped:

1. Register a member and receive a six-digit OTP. Verify valid, invalid, expired, and resent codes; confirm a profile and unique `NMQ-` ID are created only after verification.
2. Confirm unverified users cannot sign in or access protected routes. Sign in, update the profile name, and test password recovery.
3. Submit a Trader ID with and without a JPG/PNG/WebP screenshot. Confirm the screenshot is private and a second pending submission is rejected.
4. Create an ordinary second account and confirm it cannot list other profiles, change role/VIP fields, read admin settings, access admin actions, or retrieve the VIP invite.
5. Invite and verify both allowlisted administrator accounts, bootstrap each once through the SQL Editor, and confirm an unlisted verified member cannot bootstrap or access `/admin` or privileged admin API actions.
6. Confirm the admin dashboard can search/filter members, see submission details, create a short-lived signed screenshot link, and view verification history.
7. Approve a pending member. Confirm status/history/notification persistence, email result feedback, VIP page access, and private invite retrieval.
8. For a separate pending member, reject with a reason and confirm the reason/email/notification. Request resubmission and confirm a new Trader ID submission is accepted.
9. Revoke VIP access and confirm the member can no longer retrieve the invitation.
10. Test mobile layouts and verify unauthenticated requests to private functions fail.

## Current verification and remaining setup

- **Verified:** Cloudflare Pages production build deployed successfully from GitHub. The live homepage connected to Supabase and loaded public settings; direct `/register` navigation worked.
- **Verified locally:** `npm run build` succeeds. It reports an existing large JavaScript chunk warning.
- **Not verified:** Real user registration, email verification, password reset, storage upload, admin bootstrap, review/revocation, VIP invite enforcement, and Resend delivery have not been tested end to end.
- **Pending on Supabase:** verify and apply any pending migrations listed above, deploy the updated Edge Functions, enable Auth email confirmations and configure the `{{ .Token }}` signup template, and set `DATABASE_WEBHOOK_SECRET` plus (when Resend email is enabled) `RESEND_API_KEY` and `EMAIL_FROM` in Supabase Edge Function secrets.
- **Environment limitation:** `npm run lint` currently cannot start because Windows Application Control blocks the installed Oxlint native binding. No reinstall was performed.

Do not treat the backend as production-ready until the manual verification procedure succeeds against the real Supabase and Resend configuration.
