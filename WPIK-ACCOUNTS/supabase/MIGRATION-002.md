# WPIK ACCOUNTS backend — migration 002

Run this migration only after `001_initial_schema.sql` has completed successfully.

It hardens journal posting by removing direct browser UPDATE/DELETE access, locking draft entries while adding lines, and allowing posting only through a balanced-entry RPC. It also introduces a confidential report table where the CEO has full control and an Assistant CEO can read a report only after the CEO approves a request tied to that report.

This is still a starter backend. Before production, a qualified Supabase/PostgreSQL developer must test policies with separate CEO, assistant, and client accounts; implement secure server-side user provisioning; complete accounting statements, reversals, reconciliation, notifications, MFA, backups, and monitoring. Do not store real financial data until that review is complete.
