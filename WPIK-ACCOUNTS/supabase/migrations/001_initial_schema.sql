-- WPIK ACCOUNTS secure backend schema (Supabase PostgreSQL)
-- Apply only after creating a Supabase project and reviewing this migration.
-- Never put service-role keys or user passwords in GitHub.

create extension if not exists pgcrypto;

do $$ begin
  create type public.wpik_role as enum ('ceo','assistant_ceo','client');
exception when duplicate_object then null; end $$;

do $$ begin
  create type public.approval_status as enum ('pending','approved','rejected');
exception when duplicate_object then null; end $$;

create table if not exists public.clients (
  id uuid primary key default gen_random_uuid(),
  account_number text unique not null,
  full_name text not null,
  phone text,
  email text,
  created_by uuid references auth.users(id),
  created_at timestamptz not null default now()
);

create table if not exists public.user_profiles (
  user_id uuid primary key references auth.users(id) on delete cascade,
  role public.wpik_role not null,
  client_id uuid unique references public.clients(id) on delete restrict,
  display_name text not null,
  created_at timestamptz not null default now(),
  constraint client_role_link check (
    (role = 'client' and client_id is not null) or
    (role <> 'client' and client_id is null)
  )
);

create table if not exists public.chart_of_accounts (
  id uuid primary key default gen_random_uuid(),
  code text unique not null,
  name text not null,
  account_type text not null check (account_type in ('asset','liability','equity','income','expense')),
  is_active boolean not null default true,
  created_at timestamptz not null default now()
);

create table if not exists public.journal_entries (
  id uuid primary key default gen_random_uuid(),
  entry_number bigserial unique,
  client_id uuid references public.clients(id),
  entry_date date not null default current_date,
  description text not null,
  reference text,
  status text not null default 'draft' check (status in ('draft','posted','void')),
  created_by uuid not null references auth.users(id),
  posted_by uuid references auth.users(id),
  posted_at timestamptz,
  created_at timestamptz not null default now()
);

create table if not exists public.journal_lines (
  id uuid primary key default gen_random_uuid(),
  journal_entry_id uuid not null references public.journal_entries(id) on delete cascade,
  account_id uuid not null references public.chart_of_accounts(id),
  debit numeric(18,2) not null default 0 check (debit >= 0),
  credit numeric(18,2) not null default 0 check (credit >= 0),
  memo text,
  constraint one_side_per_line check ((debit > 0 and credit = 0) or (credit > 0 and debit = 0))
);

create table if not exists public.approval_requests (
  id uuid primary key default gen_random_uuid(),
  requested_by uuid not null references auth.users(id),
  purpose text not null,
  status public.approval_status not null default 'pending',
  decided_by uuid references auth.users(id),
  decided_at timestamptz,
  created_at timestamptz not null default now()
);

create table if not exists public.audit_log (
  id bigint generated always as identity primary key,
  actor_id uuid references auth.users(id),
  action text not null,
  table_name text not null,
  record_id uuid,
  details jsonb not null default '{}'::jsonb,
  created_at timestamptz not null default now()
);

create or replace function public.current_wpik_role()
returns public.wpik_role
language sql stable security definer
set search_path = public
as $$
  select role from public.user_profiles where user_id = auth.uid()
$$;

create or replace function public.is_wpik_staff()
returns boolean
language sql stable security definer
set search_path = public
as $$
  select coalesce(public.current_wpik_role() in ('ceo','assistant_ceo'), false)
$$;

alter table public.clients enable row level security;
alter table public.user_profiles enable row level security;
alter table public.chart_of_accounts enable row level security;
alter table public.journal_entries enable row level security;
alter table public.journal_lines enable row level security;
alter table public.approval_requests enable row level security;
alter table public.audit_log enable row level security;

-- Client records: CEO/Assistant can read all; clients can read only their own record.
create policy "staff read clients" on public.clients for select to authenticated
using (public.is_wpik_staff());
create policy "client read own client" on public.clients for select to authenticated
using (id = (select client_id from public.user_profiles where user_id = auth.uid()));
create policy "CEO create clients" on public.clients for insert to authenticated
with check (public.current_wpik_role() = 'ceo');
create policy "CEO update clients" on public.clients for update to authenticated
using (public.current_wpik_role() = 'ceo') with check (public.current_wpik_role() = 'ceo');

-- Profiles: users can read their own profile; staff can read profiles for operational support.
create policy "read own profile or staff" on public.user_profiles for select to authenticated
using (user_id = auth.uid() or public.is_wpik_staff());
-- No client or assistant policy can insert/change role assignments. Provision profiles
-- through a trusted server/admin workflow only.

create policy "authenticated read chart" on public.chart_of_accounts for select to authenticated
using (true);
create policy "CEO manage chart" on public.chart_of_accounts for all to authenticated
using (public.current_wpik_role() = 'ceo')
with check (public.current_wpik_role() = 'ceo');

-- Staff may read the accounting ledger. Clients see only posted entries tied to their own client_id.
create policy "staff read journal" on public.journal_entries for select to authenticated
using (public.is_wpik_staff());
create policy "client read own posted entries" on public.journal_entries for select to authenticated
using (
  status = 'posted' and
  client_id = (select client_id from public.user_profiles where user_id = auth.uid())
);
create policy "staff create journal" on public.journal_entries for insert to authenticated
with check (public.is_wpik_staff() and created_by = auth.uid());
create policy "CEO or assistant update drafts" on public.journal_entries for update to authenticated
using (public.is_wpik_staff() and status = 'draft')
with check (public.is_wpik_staff());

create policy "staff read journal lines" on public.journal_lines for select to authenticated
using (public.is_wpik_staff());
create policy "client read own posted lines" on public.journal_lines for select to authenticated
using (exists (
  select 1 from public.journal_entries e
  where e.id = journal_entry_id and e.status = 'posted'
    and e.client_id = (select client_id from public.user_profiles where user_id = auth.uid())
));
create policy "staff add journal lines" on public.journal_lines for insert to authenticated
with check (public.is_wpik_staff() and exists (
  select 1 from public.journal_entries e
  where e.id = journal_entry_id and e.status = 'draft'
));

-- Assistant requests confidential reports; only CEO can decide.
create policy "user reads own approval requests or CEO reads all"
on public.approval_requests for select to authenticated
using (requested_by = auth.uid() or public.current_wpik_role() = 'ceo');
create policy "assistant creates approval request"
on public.approval_requests for insert to authenticated
with check (public.current_wpik_role() = 'assistant_ceo' and requested_by = auth.uid());
create policy "CEO decides approval request"
on public.approval_requests for update to authenticated
using (public.current_wpik_role() = 'ceo')
with check (public.current_wpik_role() = 'ceo' and decided_by = auth.uid());

create policy "CEO and assistant read audit log"
on public.audit_log for select to authenticated
using (public.is_wpik_staff());
create policy "authenticated append own audit log"
on public.audit_log for insert to authenticated
with check (actor_id = auth.uid());

-- Posting is allowed only for staff and enforces a balanced double-entry journal.
create or replace function public.post_journal_entry(p_entry_id uuid)
returns void
language plpgsql
security invoker
set search_path = public
as $$
declare
  v_debits numeric(18,2);
  v_credits numeric(18,2);
  v_status text;
begin
  if not public.is_wpik_staff() then
    raise exception 'Not authorized';
  end if;

  select status into v_status
  from public.journal_entries
  where id = p_entry_id
  for update;

  if not found or v_status <> 'draft' then
    raise exception 'Journal entry not found or not in draft status';
  end if;

  select coalesce(sum(debit),0), coalesce(sum(credit),0)
  into v_debits, v_credits
  from public.journal_lines
  where journal_entry_id = p_entry_id;

  if v_debits <= 0 or v_debits <> v_credits then
    raise exception 'Journal must have equal, non-zero total debits and credits';
  end if;

  update public.journal_entries
  set status = 'posted', posted_by = auth.uid(), posted_at = now()
  where id = p_entry_id;

  insert into public.audit_log(actor_id, action, table_name, record_id, details)
  values (auth.uid(), 'POST_JOURNAL', 'journal_entries', p_entry_id,
          jsonb_build_object('total', v_debits));
end;
$$;

grant execute on function public.post_journal_entry(uuid) to authenticated;

-- Seed a starter chart of accounts. Review and tailor before production use.
insert into public.chart_of_accounts(code,name,account_type) values
 ('1000','Cash','asset'),
 ('1100','Bank','asset'),
 ('2000','Accounts Payable','liability'),
 ('3000','Owner Capital','equity'),
 ('4000','Service Income','income'),
 ('5000','Operating Expenses','expense')
on conflict (code) do nothing;
