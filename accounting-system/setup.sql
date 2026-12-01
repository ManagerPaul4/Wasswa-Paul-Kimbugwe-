-- Manager Paul Accountant database setup
-- Run this script in Supabase Dashboard > SQL Editor.
create extension if not exists pgcrypto;
create table if not exists public.accounts (
 id uuid primary key default gen_random_uuid(),
 code text not null unique,
 name text not null,
 type text not null check (type in ('Asset','Liability','Equity','Income','Expense')),
 created_at timestamptz not null default now()
);
create table if not exists public.journal_entries (
 id uuid primary key default gen_random_uuid(),
 entry_date date not null default current_date,
 reference text,
 memo text not null,
 created_at timestamptz not null default now(),
 user_id uuid not null default auth.uid() references auth.users(id)
);
create table if not exists public.journal_lines (
 id uuid primary key default gen_random_uuid(),
 journal_entry_id uuid not null references public.journal_entries(id) on delete cascade,
 account_id uuid not null references public.accounts(id),
 debit numeric(14,2) not null default 0 check (debit >= 0),
 credit numeric(14,2) not null default 0 check (credit >= 0),
 created_at timestamptz not null default now(),
 check ((debit = 0 and credit > 0) or (credit = 0 and debit > 0))
);
create table if not exists public.customers (
 id uuid primary key default gen_random_uuid(),
 name text not null,
 contact text,
 created_at timestamptz not null default now(),
 user_id uuid not null default auth.uid() references auth.users(id)
);
create table if not exists public.suppliers (
 id uuid primary key default gen_random_uuid(),
 name text not null,
 contact text,
 created_at timestamptz not null default now(),
 user_id uuid not null default auth.uid() references auth.users(id)
);
alter table public.accounts enable row level security;
alter table public.journal_entries enable row level security;
alter table public.journal_lines enable row level security;
alter table public.customers enable row level security;
alter table public.suppliers enable row level security;
-- Accounts are shared reference data for signed-in users.
drop policy if exists "Signed-in users can read accounts" on public.accounts;
create policy "Signed-in users can read accounts" on public.accounts for select to authenticated using (true);
drop policy if exists "Signed-in users can add accounts" on public.accounts;
create policy "Signed-in users can add accounts" on public.accounts for insert to authenticated with check (true);
-- User-owned records.
drop policy if exists "Users manage own journal entries" on public.journal_entries;
create policy "Users manage own journal entries" on public.journal_entries for all to authenticated using (auth.uid() = user_id) with check (auth.uid() = user_id);
drop policy if exists "Users manage own journal lines" on public.journal_lines;
create policy "Users manage own journal lines" on public.journal_lines for all to authenticated using (exists (select 1 from public.journal_entries e where e.id = journal_entry_id and e.user_id = auth.uid())) with check (exists (select 1 from public.journal_entries e where e.id = journal_entry_id and e.user_id = auth.uid()));
drop policy if exists "Users manage own customers" on public.customers;
create policy "Users manage own customers" on public.customers for all to authenticated using (auth.uid() = user_id) with check (auth.uid() = user_id);
drop policy if exists "Users manage own suppliers" on public.suppliers;
create policy "Users manage own suppliers" on public.suppliers for all to authenticated using (auth.uid() = user_id) with check (auth.uid() = user_id);
-- Starter chart of accounts; insert only if the code does not already exist.
insert into public.accounts(code,name,type) values
('1000','Cash at Hand','Asset'),('1010','Bank Account','Asset'),('1100','Accounts Receivable','Asset'),
('1500','Equipment','Asset'),('2000','Accounts Payable','Liability'),('2100','Loans Payable','Liability'),
('3000','Owner Capital','Equity'),('3100','Retained Earnings','Equity'),('4000','Sales Revenue','Income'),
('4100','Service Revenue','Income'),('5000','Rent Expense','Expense'),('5100','Salaries Expense','Expense'),
('5200','Utilities Expense','Expense'),('5300','Transport Expense','Expense')
on conflict (code) do nothing;
