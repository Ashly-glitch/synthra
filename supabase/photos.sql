-- Adds photos to chats. Paste into Supabase: SQL Editor > New query > Run. Safe to run more than once.
-- Existing chats and messages aren't changed.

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
