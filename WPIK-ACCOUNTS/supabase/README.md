# WPIK ACCOUNTS backend setup

This folder contains a Supabase PostgreSQL starter migration.

## Setup
1. Create a Supabase project.
2. Open SQL Editor and run `supabase/migrations/001_initial_schema.sql`.
3. Configure Supabase Auth users and provision `user_profiles` through a trusted admin/server process. Never allow a browser user to choose their own role.
4. Configure Auth email/password policies, MFA for CEO, backups, and production secrets.
5. Connect the web frontend using the Supabase project URL and publishable/anon key only. Never expose the service-role key in GitHub or browser code.

## Security notes
- Row Level Security is enabled for all application tables.
- Client policies scope reads to the authenticated user's linked client record.
- Staff roles are stored in user_profiles and must be assigned only by a trusted administrator.
- Journal posting checks that total debits equal total credits.
- CEO-only approval decisions are enforced by database policies.
- Have a qualified developer/security reviewer audit the policies and workflow before storing real financial data.

This is a starter schema, not a fully certified accounting product. It still needs tested provisioning, complete accounting workflows, immutable correction/reversal handling, financial statement definitions, backups, monitoring, privacy and legal review.
