-- WPIK ACCOUNTS hardening migration 002
-- Run after 001_initial_schema.sql in the Supabase SQL Editor.
-- This closes direct journal-posting paths and adds a CEO-controlled confidential report gate.

-- Do not allow direct edits to journal entries or journal lines from browser clients.
drop policy if exists "CEO or assistant update drafts" on public.journal_entries;
revoke update, delete on public.journal_entries from authenticated;
revoke update, delete on public.journal_lines from authenticated;

-- Every inserted journal line must lock and verify its parent is still a draft.
create or replace function public.guard_wpik_journal_line()
returns trigger
language plpgsql
security definer
set search_path = public, pg_temp
as $$
declare
  v_status text;
begin
  if not public.is_wpik_staff() then
    raise exception 'Not authorized';
  end if;
  select status into v_status
  from public.journal_entries
  where id = new.journal_entry_id
  for update;
  if not found or v_status <> 'draft' then
    raise exception 'Journal lines can only be added to an existing draft entry';
  end if;
  return new;
end;
$$;

drop trigger if exists wpik_guard_journal_line on public.journal_lines;
create trigger wpik_guard_journal_line
before insert on public.journal_lines
for each row execute function public.guard_wpik_journal_line();

-- Posting must run with controlled elevated privileges because direct UPDATE is revoked.
create or replace function public.post_journal_entry(p_entry_id uuid)
returns void
language plpgsql
security definer
set search_path = public, pg_temp
as $$
declare
  v_debits numeric(18,2);
  v_credits numeric(18,2);
  v_status text;
begin
  if auth.uid() is null or not public.is_wpik_staff() then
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
  where id = p_entry_id and status = 'draft';

  if not found then
    raise exception 'Journal entry could not be posted';
  end if;

  insert into public.audit_log(actor_id, action, table_name, record_id, details)
  values (auth.uid(), 'POST_JOURNAL', 'journal_entries', p_entry_id,
          jsonb_build_object('total', v_debits, 'currency', 'UGX'));
end;
$$;

revoke all on function public.post_journal_entry(uuid) from public;
grant execute on function public.post_journal_entry(uuid) to authenticated;

-- A report remains confidential unless the CEO has explicitly approved the assistant's request.
create table if not exists public.confidential_reports (
  id uuid primary key default gen_random_uuid(),
  title text not null,
  report_period_start date,
  report_period_end date,
  report_data jsonb not null,
  created_by uuid not null references auth.users(id),
  created_at timestamptz not null default now(),
  constraint valid_report_period check (
    report_period_end is null or report_period_start is null or report_period_end >= report_period_start
  )
);

alter table public.approval_requests
  add column if not exists report_id uuid references public.confidential_reports(id);

alter table public.confidential_reports enable row level security;

drop policy if exists "assistant creates approval request" on public.approval_requests;
create policy "assistant requests report access"
on public.approval_requests for insert to authenticated
with check (
  public.current_wpik_role() = 'assistant_ceo'
  and requested_by = auth.uid()
  and report_id is not null
  and status = 'pending'
);

drop policy if exists "CEO decides approval request" on public.approval_requests;
create policy "CEO decides approval request"
on public.approval_requests for update to authenticated
using (public.current_wpik_role() = 'ceo')
with check (
  public.current_wpik_role() = 'ceo'
  and decided_by = auth.uid()
  and status in ('approved','rejected')
);

create policy "CEO manages confidential reports"
on public.confidential_reports for all to authenticated
using (public.current_wpik_role() = 'ceo')
with check (public.current_wpik_role() = 'ceo' and created_by = auth.uid());

create policy "Assistant reads approved confidential reports"
on public.confidential_reports for select to authenticated
using (
  public.current_wpik_role() = 'assistant_ceo'
  and exists (
    select 1
    from public.approval_requests r
    where r.report_id = confidential_reports.id
      and r.requested_by = auth.uid()
      and r.status = 'approved'
  )
);

-- Reports cannot be created or read by clients through this table.
revoke all on public.confidential_reports from anon;
grant select, insert, update, delete on public.confidential_reports to authenticated;
