-- Steller Jay update: react to comments with any emoji, and put GIFs in comments.
-- Run this after 3-likes-update.sql. It keeps everything and is safe to run more than once.

-- One emoji per person on each comment. Likes given so far become a heart.
alter table public.comment_hearts add column if not exists emoji text not null default '❤️';
alter table public.comment_hearts drop constraint if exists comment_hearts_emoji_check;
alter table public.comment_hearts add constraint comment_hearts_emoji_check check (char_length(emoji) between 1 and 20 and emoji !~ '[A-Za-z<>&"[:space:]]');
grant insert (comment, emoji), update (emoji) on public.comment_hearts to authenticated;
drop policy if exists "change own" on public.comment_hearts;
create policy "change own" on public.comment_hearts for update to authenticated using (author = (select auth.uid())) with check (author = (select auth.uid()));

-- A GIF is kept as its GIPHY id, width and height. A comment needs words, a GIF, or both.
alter table public.comments add column if not exists gif text;
alter table public.comments drop constraint if exists comments_gif_check;
alter table public.comments add constraint comments_gif_check check (gif ~ '^[A-Za-z0-9]{5,40}/[1-9][0-9]{0,3}/[1-9][0-9]{0,3}$');
alter table public.comments drop constraint if exists comments_text_check;
alter table public.comments add constraint comments_text_check check (char_length(text) <= 1000 and (gif is not null or char_length(trim(text)) > 0));
grant insert (post, text, gif) on public.comments to authenticated;

-- The GIPHY key: the owner saves it in the app, and members' phones use it to search.
create table if not exists private.gif_key (only_row boolean primary key default true check (only_row), key text not null);
create or replace function public.gif_key() returns text language sql stable security definer set search_path = '' as
  $$ select coalesce((select key from private.gif_key where private.is_member()), '') $$;
create or replace function public.save_gif_key(new_key text) returns void language plpgsql security definer set search_path = '' as $$
begin
  if not private.is_owner() then raise exception 'Only the owner can do this'; end if;
  if new_key !~ '^[A-Za-z0-9]{16,80}$' then raise exception 'That does not look like a key'; end if;
  insert into private.gif_key (key) values (new_key) on conflict (only_row) do update set key = excluded.key;
end $$;
revoke all on function public.gif_key(), public.save_gif_key(text) from public, anon;
grant execute on function public.gif_key(), public.save_gif_key(text) to authenticated;
notify pgrst, 'reload schema';

select 'All set! Emoji and GIFs are in.' as "Steller Jay";
