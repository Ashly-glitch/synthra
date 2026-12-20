-- Adds Synthra Code: each chat remembers which AI it belongs to ("chat" or "code").
-- Paste into Supabase: SQL Editor > New query > Run. Safe to run more than once.
-- Existing chats stay normal Synthra chats.
alter table public.chats add column if not exists mode text not null default 'chat' check (mode in ('chat', 'code'));
