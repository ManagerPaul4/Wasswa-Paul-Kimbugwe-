-- Manager Paul Accountant: expanded database setup
-- Run the whole script in Supabase SQL Editor. Safe to run more than once.
create extension if not exists pgcrypto;
create table if not exists public.accounts (
 id uuid primary key default gen_random_uuid(), code text not null unique, name text not null,
 type text not null check (type in ('Asset','Liability','Equity','Income','Expense')), created_at timestamptz not null default now()
);
create table if not exists public.journal_entries (
 id uuid primary key default gen_random_uuid(), entry_date date not null default current_date, reference text, memo text not null,
 created_at timestamptz not null default now(), user_id uuid not null default auth.uid() references auth.users(id)
);
create table if not exists public.journal_lines (
 id uuid primary key default gen_random_uuid(), journal_entry_id uuid not null references public.journal_entries(id) on delete cascade,
 account_id uuid not null references public.accounts(id), debit numeric(14,2) not null default 0 check (debit >= 0),
 credit numeric(14,2) not null default 0 check (credit >= 0), created_at timestamptz not null default now(),
 check ((debit = 0 and credit > 0) or (credit = 0 and debit > 0))
);
create table if not exists public.customers (
 id uuid primary key default gen_random_uuid(), name text not null, contact text, created_at timestamptz not null default now(),
 user_id uuid not null default auth.uid() references auth.users(id)
);
create table if not exists public.suppliers (
 id uuid primary key default gen_random_uuid(), name text not null, contact text, created_at timestamptz not null default now(),
 user_id uuid not null default auth.uid() references auth.users(id)
);
create table if not exists public.cashbook (
 id uuid primary key default gen_random_uuid(), entry_date date not null default current_date,
 kind text not null check(kind in ('receipt','payment')), cash_account uuid references public.accounts(id),
 amount numeric(14,2) not null check(amount > 0), reference text, description text not null,
 category text not null default 'general', created_at timestamptz not null default now(), user_id uuid not null default auth.uid() references auth.users(id)
);
create table if not exists public.invoices (
 id uuid primary key default gen_random_uuid(), doc_no text not null, party_id uuid references public.customers(id),
 doc_date date not null default current_date, due_date date, amount numeric(14,2) not null check(amount > 0),
 status text not null default 'Unpaid' check(status in ('Unpaid','Part-paid','Paid')), description text not null,
 created_at timestamptz not null default now(), user_id uuid not null default auth.uid() references auth.users(id)
);
create table if not exists public.purchases (
 id uuid primary key default gen_random_uuid(), doc_no text not null, party_id uuid references public.suppliers(id),
 doc_date date not null default current_date, due_date date, amount numeric(14,2) not null check(amount > 0),
 status text not null default 'Unpaid' check(status in ('Unpaid','Part-paid','Paid')), description text not null,
 created_at timestamptz not null default now(), user_id uuid not null default auth.uid() references auth.users(id)
);
alter table public.accounts enable row level security;
alter table public.journal_entries enable row level security;
alter table public.journal_lines enable row level security;
alter table public.customers enable row level security;
alter table public.suppliers enable row level security;
alter table public.invoices enable row level security;
alter table public.purchases enable row level security;
drop policy if exists "Signed-in users can read accounts" on public.accounts;
create policy "Signed-in users can read accounts" on public.accounts for select to authenticated using (true);
drop policy if exists "Signed-in users can add accounts" on public.accounts;
create policy "Signed-in users can add accounts" on public.accounts for insert to authenticated with check (true);
drop policy if exists "Users manage own journal entries" on public.journal_entries;
create policy "Users manage own journal entries" on public.journal_entries for all to authenticated using (auth.uid()=user_id) with check (auth.uid()=user_id);
drop policy if exists "Users manage own journal lines" on public.journal_lines;
create policy "Users manage own journal lines" on public.journal_lines for all to authenticated using (exists(select 1 from public.journal_entries e where e.id=journal_entry_id and e.user_id=auth.uid())) with check (exists(select 1 from public.journal_entries e where e.id=journal_entry_id and e.user_id=auth.uid()));
drop policy if exists "Users manage own customers" on public.customers;
create policy "Users manage own customers" on public.customers for all to authenticated using (auth.uid()=user_id) with check (auth.uid()=user_id);
drop policy if exists "Users manage own suppliers" on public.suppliers;
create policy "Users manage own suppliers" on public.suppliers for all to authenticated using (auth.uid()=user_id) with check (auth.uid()=user_id);
-- The existing cashbook object in this project may be a VIEW. Only enable RLS
-- and create a policy when cashbook is an actual table/partitioned table.
do $
begin
 if exists (
   select 1 from pg_class c
   join pg_namespace n on n.oid=c.relnamespace
   where n.nspname='public' and c.relname='cashbook' and c.relkind in ('r','p')
 ) then
   execute 'alter table public.cashbook enable row level security';
   execute 'drop policy if exists "Users manage own cashbook" on public.cashbook';
   execute 'create policy "Users manage own cashbook" on public.cashbook for all to authenticated using (auth.uid()=user_id) with check (auth.uid()=user_id)';
 end if;
end $;
drop policy if exists "Users manage own invoices" on public.invoices;
create policy "Users manage own invoices" on public.invoices for all to authenticated using (auth.uid()=user_id) with check (auth.uid()=user_id);
drop policy if exists "Users manage own purchases" on public.purchases;
create policy "Users manage own purchases" on public.purchases for all to authenticated using (auth.uid()=user_id) with check (auth.uid()=user_id);
insert into public.accounts(code,name,type) values
('1000','Cash at Hand','Asset'),('1010','Bank Account','Asset'),('1100','Accounts Receivable','Asset'),
('1500','Equipment','Asset'),('2000','Accounts Payable','Liability'),('2100','Loans Payable','Liability'),
('3000','Owner Capital','Equity'),('3100','Retained Earnings','Equity'),('4000','Sales Revenue','Income'),
('4100','Service Revenue','Income'),('5000','Rent Expense','Expense'),('5100','Salaries Expense','Expense'),
('5200','Utilities Expense','Expense'),('5300','Transport Expense','Expense')
on conflict(code) do nothing;
