-- Synthra database
-- Paste this whole file into Supabase: SQL Editor > New query > Run.
-- It is safe to run more than once.

-- ============ Profiles (one per account) ============
create table if not exists public.profiles (
  id          uuid primary key references auth.users (id) on delete cascade,
  first_name  text not null default '',
  last_name   text not null default '',
  email       text not null default '',
  -- free | pro | pro_plus | owner   (owner = unlimited, for you)
  plan        text not null default 'free' check (plan in ('free', 'pro', 'pro_plus', 'owner')),
  created_at  timestamptz not null default now()
);

-- Make a profile automatically when someone signs up,
-- using the first and last name they typed on the sign-up form.
create or replace function public.handle_new_user()
returns trigger
language plpgsql
security definer set search_path = public
as $$
begin
  insert into public.profiles (id, first_name, last_name, email)
  values (
    new.id,
    coalesce(new.raw_user_meta_data ->> 'first_name', ''),
    coalesce(new.raw_user_meta_data ->> 'last_name', ''),
    coalesce(new.email, '')
  )
  on conflict (id) do nothing;
  return new;
end;
$$;

drop trigger if exists on_auth_user_created on auth.users;
create trigger on_auth_user_created
  after insert on auth.users
  for each row execute function public.handle_new_user();

-- ============ Chats and messages ============
create table if not exists public.chats (
  id          uuid primary key default gen_random_uuid(),
  user_id     uuid not null references auth.users (id) on delete cascade,
  title       text not null default 'New chat',
  created_at  timestamptz not null default now(),
  updated_at  timestamptz not null default now()
);
-- Which AI the chat belongs to: normal Synthra or Synthra Code.
alter table public.chats add column if not exists mode text not null default 'chat' check (mode in ('chat', 'code'));
create index if not exists chats_user_created on public.chats (user_id, created_at desc);

create table if not exists public.messages (
  id          bigint generated always as identity primary key,
  chat_id     uuid not null references public.chats (id) on delete cascade,
  user_id     uuid not null references auth.users (id) on delete cascade,
  role        text not null check (role in ('user', 'assistant')),
  content     text not null,
  model       text,
  created_at  timestamptz not null default now()
);
create index if not exists messages_chat on public.messages (chat_id, id);
create index if not exists messages_user_created on public.messages (user_id, created_at);

-- Usage log: one row per new chat and per message sent.
-- Deleting a chat does NOT delete these rows, so limits can't be reset that way.
create table if not exists public.usage_events (
  id          bigint generated always as identity primary key,
  user_id     uuid not null references auth.users (id) on delete cascade,
  kind        text not null check (kind in ('chat', 'message')),
  advanced    boolean not null default false,
  created_at  timestamptz not null default now()
);
create index if not exists usage_user_created on public.usage_events (user_id, created_at);

-- ============ Security rules (Row Level Security) ============
-- People can only ever see their own profile, chats and messages.
-- Nobody can write chats or messages from the website directly:
-- only the "chat" Edge Function can, and it enforces the free limits.
alter table public.profiles enable row level security;
alter table public.chats    enable row level security;
alter table public.messages enable row level security;
alter table public.usage_events enable row level security;

drop policy if exists "read own usage" on public.usage_events;
create policy "read own usage" on public.usage_events
  for select using (auth.uid() = user_id);

drop policy if exists "read own profile" on public.profiles;
create policy "read own profile" on public.profiles
  for select using (auth.uid() = id);

-- People may change their own name, but not their plan.
drop policy if exists "update own name" on public.profiles;
create policy "update own name" on public.profiles
  for update using (auth.uid() = id)
  with check (auth.uid() = id);
revoke update on public.profiles from authenticated, anon;
grant update (first_name, last_name) on public.profiles to authenticated;

drop policy if exists "read own chats" on public.chats;
create policy "read own chats" on public.chats
  for select using (auth.uid() = user_id);

drop policy if exists "delete own chats" on public.chats;
create policy "delete own chats" on public.chats
  for delete using (auth.uid() = user_id);

drop policy if exists "read own messages" on public.messages;
create policy "read own messages" on public.messages
  for select using (auth.uid() = user_id);

-- ============ Table permissions ============
-- Logged-in people may read their own rows (the policies above limit it to their own),
-- delete their own chats, and change their own name. Logged-out visitors get nothing.
grant usage on schema public to authenticated;
grant select on public.profiles, public.chats, public.messages, public.usage_events to authenticated;
grant delete on public.chats to authenticated;
grant update (first_name, last_name) on public.profiles to authenticated;
revoke all on public.profiles, public.chats, public.messages, public.usage_events from anon;
grant usage on schema public to service_role;
grant all on public.profiles, public.chats, public.messages, public.usage_events to service_role;
grant usage, select on all sequences in schema public to service_role;

-- ============ Photos in chats ============
-- Each message remembers where its photos are stored.
alter table public.messages add column if not exists images text[];

-- A private place for the photos: nothing in it has a public link.
insert into storage.buckets (id, name, public, file_size_limit, allowed_mime_types)
values ('chat-photos', 'chat-photos', false, 2500000, array['image/jpeg'])
on conflict (id) do update set public = false, file_size_limit = excluded.file_size_limit, allowed_mime_types = excluded.allowed_mime_types;

-- People can only open photos in their own folder (the folder is named after their account id).
-- Only the "chat" Edge Function can add photos, so the free limits cover them too.
drop policy if exists "read own chat photos" on storage.objects;
create policy "read own chat photos" on storage.objects
  for select to authenticated
  using (bucket_id = 'chat-photos' and (storage.foldername(name))[1] = auth.uid()::text);

-- ============ Make yourself the owner (unlimited) ============
-- After you sign up on your Synthra website, run this line
-- with your own email to remove the limits for your account:
--
--   update public.profiles set plan = 'owner' where email = 'you@example.com';
