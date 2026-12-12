-- Lifecycle states: "trial" and "on_hold" list statuses, plus the per-row
-- trial limit (episodes/chapters/pages to try before deciding).
--
-- Run in the Supabase SQL editor. Run each `alter type` statement on its own
-- (Postgres can't use a new enum value in the same transaction that adds it),
-- e.g. select one statement at a time and press Run. Every statement is
-- idempotent, so re-running is safe.

alter type list_status add value if not exists 'trial';
alter type list_status add value if not exists 'on_hold';

alter type written_media_status add value if not exists 'trial';
alter type written_media_status add value if not exists 'on_hold';

alter table shows add column if not exists trial_limit integer;
alter table written_media add column if not exists trial_limit integer;
