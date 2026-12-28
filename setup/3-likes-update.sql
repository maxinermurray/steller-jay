-- Steller Jay update: likes on comments, notices for likes and comments, and only the author can delete.
-- Run this after 1-database.sql. It keeps every post and is safe to run more than once.

-- Only the person who wrote a post or comment can delete it.
drop policy if exists "own or owner" on public.birds;
drop policy if exists "own delete" on public.birds;
create policy "own delete" on public.birds for delete to authenticated using (author = (select auth.uid()));
drop policy if exists "own or owner" on public.comments;
drop policy if exists "own delete" on public.comments;
create policy "own delete" on public.comments for delete to authenticated using (author = (select auth.uid()));
drop policy if exists "remove photos" on storage.objects;
create policy "remove photos" on storage.objects for delete to authenticated
  using (bucket_id = 'photos' and (storage.foldername(name))[1] = (select auth.uid())::text);

-- Likes on comments.
create table if not exists public.comment_hearts (
  comment uuid not null references public.comments on delete cascade,
  author uuid not null default auth.uid() references public.profiles on delete cascade,
  created_at timestamptz not null default now(),
  primary key (comment, author)
);
alter table public.comment_hearts enable row level security;
revoke all on public.comment_hearts from anon, authenticated;
grant select, insert (comment), delete on public.comment_hearts to authenticated;
drop policy if exists "members read" on public.comment_hearts;
create policy "members read" on public.comment_hearts for select to authenticated using ((select private.is_member()));
drop policy if exists "members heart" on public.comment_hearts;
create policy "members heart" on public.comment_hearts for insert to authenticated with check (author = (select auth.uid()) and (select private.is_member()));
drop policy if exists "own hearts" on public.comment_hearts;
create policy "own hearts" on public.comment_hearts for delete to authenticated using (author = (select auth.uid()));

-- Notices: each comment, and each person's like on a post, is announced once. Older comments count as announced.
alter table public.comments add column if not exists notified boolean not null default true;
alter table public.comments alter column notified set default false;
create table if not exists public.heart_notices (
  post uuid not null references public.birds on delete cascade,
  author uuid not null references public.profiles on delete cascade,
  primary key (post, author)
);
alter table public.heart_notices enable row level security;
revoke all on public.heart_notices from anon, authenticated;
grant select, insert on public.heart_notices to service_role;
grant select, update on public.comments to service_role;
grant select on public.hearts to service_role;

do $$ begin
  if not exists (select 1 from pg_publication_tables where pubname = 'supabase_realtime' and schemaname = 'public' and tablename = 'comment_hearts') then
    alter publication supabase_realtime add table public.comment_hearts;
  end if;
end $$;
notify pgrst, 'reload schema';

select 'All set! The update is in.' as "Steller Jay";
