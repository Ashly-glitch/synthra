-- Run this once in Supabase > SQL Editor (it's also part of schema.sql now).
-- ============ Table permissions ============
-- Logged-in people may read their own rows (the policies above limit it to their own),
-- delete their own chats, and change their own name. Logged-out visitors get nothing.
grant usage on schema public to authenticated;
grant select on public.profiles, public.chats, public.messages, public.usage_events to authenticated;
grant delete on public.chats to authenticated;
grant update (first_name, last_name) on public.profiles to authenticated;
revoke all on public.profiles, public.chats, public.messages, public.usage_events from anon;

-- The chat function's server account
grant usage on schema public to service_role;
grant all on public.profiles, public.chats, public.messages, public.usage_events to service_role;
grant usage, select on all sequences in schema public to service_role;
