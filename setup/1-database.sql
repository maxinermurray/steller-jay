-- Steller Jay: run this ONCE in Supabase (SQL Editor, paste everything, Run).
-- The last line shows your family invite code.

create schema if not exists private;
revoke all on schema private from public;
grant usage on schema private to authenticated;

-- People -------------------------------------------------------------------
create table private.invite (only_row boolean primary key default true check (only_row), code text not null);
insert into private.invite (code) values ('jay-' || substr(md5(gen_random_uuid()::text), 1, 10));

create table public.profiles (
  id uuid primary key references auth.users on delete cascade,
  name text not null check (char_length(trim(name)) between 1 and 40),
  is_owner boolean not null default false,
  created_at timestamptz not null default now()
);

-- Nobody can make an account without the invite code. The first account is the owner.
create function private.handle_new_user() returns trigger language plpgsql security definer set search_path = '' as $$
begin
  if new.raw_user_meta_data->>'invite' is distinct from (select code from private.invite) then
    raise exception 'That invite code is not right';
  end if;
  insert into public.profiles (id, name, is_owner)
  values (new.id, left(trim(coalesce(new.raw_user_meta_data->>'name', '')), 40), not exists (select 1 from public.profiles));
  return new;
end $$;
create trigger on_auth_user_created after insert on auth.users for each row execute function private.handle_new_user();

create function private.is_member() returns boolean language sql stable security definer set search_path = '' as
  $$ select exists (select 1 from public.profiles where id = (select auth.uid())) $$;
create function private.is_owner() returns boolean language sql stable security definer set search_path = '' as
  $$ select exists (select 1 from public.profiles where id = (select auth.uid()) and is_owner) $$;
revoke all on function private.handle_new_user(), private.is_member(), private.is_owner() from public;
grant execute on function private.is_member(), private.is_owner() to authenticated;

-- Posts, hearts and comments -----------------------------------------------
create table public.birds (
  id uuid primary key default gen_random_uuid(),
  author uuid not null default auth.uid() references public.profiles on delete cascade,
  name text not null default '' check (char_length(name) <= 100),
  place text not null check (place ~ '^[A-Z]{2}$'),
  date date not null,
  note text not null default '' check (char_length(note) <= 2000),
  photo text check (photo is null or split_part(photo, '/', 1) = author::text),
  info jsonb check (info is null or char_length(info::text) <= 8000),
  scene boolean not null default false, -- the photo shows the place, not the bird
  notified boolean not null default false,
  created_at timestamptz not null default now(),
  check (not scene or (trim(name) <> '' and photo is not null))
);
create table public.hearts (
  post uuid not null references public.birds on delete cascade,
  author uuid not null default auth.uid() references public.profiles on delete cascade,
  created_at timestamptz not null default now(),
  primary key (post, author)
);
create table public.comments (
  id uuid primary key default gen_random_uuid(),
  post uuid not null references public.birds on delete cascade,
  author uuid not null default auth.uid() references public.profiles on delete cascade,
  text text not null check (char_length(trim(text)) between 1 and 1000),
  created_at timestamptz not null default now()
);
create index on public.birds (created_at desc);
create index on public.comments (post);

-- Who may do what: members see everything, change only their own; the owner may also remove posts and comments.
alter table public.profiles enable row level security;
alter table public.birds enable row level security;
alter table public.hearts enable row level security;
alter table public.comments enable row level security;
revoke all on public.profiles, public.birds, public.hearts, public.comments from anon, authenticated;
grant select on public.profiles, public.birds, public.hearts, public.comments to authenticated;
grant update (name) on public.profiles to authenticated;
grant insert (name, place, date, note, photo, info, scene), update (name, place, date, note, photo, info, scene), delete on public.birds to authenticated;
grant insert (post), delete on public.hearts to authenticated;
grant insert (post, text), delete on public.comments to authenticated;

create policy "members read" on public.profiles for select to authenticated using ((select private.is_member()));
create policy "own name" on public.profiles for update to authenticated using (id = (select auth.uid())) with check (id = (select auth.uid()));
create policy "members read" on public.birds for select to authenticated using ((select private.is_member()));
create policy "members post" on public.birds for insert to authenticated with check (author = (select auth.uid()) and (select private.is_member()));
create policy "own posts" on public.birds for update to authenticated using (author = (select auth.uid())) with check (author = (select auth.uid()));
create policy "own or owner" on public.birds for delete to authenticated using (author = (select auth.uid()) or (select private.is_owner()));
create policy "members read" on public.hearts for select to authenticated using ((select private.is_member()));
create policy "members heart" on public.hearts for insert to authenticated with check (author = (select auth.uid()) and (select private.is_member()));
create policy "own hearts" on public.hearts for delete to authenticated using (author = (select auth.uid()));
create policy "members read" on public.comments for select to authenticated using ((select private.is_member()));
create policy "members comment" on public.comments for insert to authenticated with check (author = (select auth.uid()) and (select private.is_member()));
create policy "own or owner" on public.comments for delete to authenticated using (author = (select auth.uid()) or (select private.is_owner()));

alter publication supabase_realtime add table public.birds, public.hearts, public.comments, public.profiles;

-- Photos: a private folder only members can open ----------------------------
insert into storage.buckets (id, name, public, file_size_limit, allowed_mime_types)
values ('photos', 'photos', false, 5242880, array['image/jpeg']);
create policy "members see photos" on storage.objects for select to authenticated using (bucket_id = 'photos' and (select private.is_member()));
create policy "members add photos" on storage.objects for insert to authenticated
  with check (bucket_id = 'photos' and (storage.foldername(name))[1] = (select auth.uid())::text and (select private.is_member()));
create policy "remove photos" on storage.objects for delete to authenticated
  using (bucket_id = 'photos' and ((storage.foldername(name))[1] = (select auth.uid())::text or (select private.is_owner())));

-- Bird identification costs money, so each person gets 40 a day ---------------
create table private.ai_uses (author uuid not null references public.profiles on delete cascade, at timestamptz not null default now());
create index on private.ai_uses (author, at);
create function public.use_ai() returns text language plpgsql security definer set search_path = '' as $$
begin
  if not private.is_member() then return 'not_member'; end if;
  if (select count(*) from private.ai_uses where author = auth.uid() and at > now() - interval '1 day') >= 40 then return 'limit'; end if;
  insert into private.ai_uses (author) values (auth.uid());
  return 'ok';
end $$;
create function public.invite_code() returns text language sql stable security definer set search_path = '' as
  $$ select code from private.invite where private.is_owner() $$;
revoke all on function public.use_ai(), public.invite_code() from public, anon;
grant execute on function public.use_ai(), public.invite_code() to authenticated;

-- Notifications: which phones asked for them. Only the helper function can read these tables.
create table public.push_subs (
  endpoint text primary key check (char_length(endpoint) < 1000 and endpoint ~ '^https://([a-z0-9-]+\.)*(push\.apple\.com|googleapis\.com|push\.services\.mozilla\.com|notify\.windows\.com)/'),
  author uuid not null references public.profiles on delete cascade,
  p256dh text not null check (char_length(p256dh) < 200),
  auth text not null check (char_length(auth) < 100)
);
create table public.push_keys (only_row boolean primary key default true check (only_row), public text not null, private jsonb not null);
alter table public.push_subs enable row level security;
alter table public.push_keys enable row level security;
revoke all on public.push_subs, public.push_keys from anon, authenticated;
grant select, insert, update, delete on public.push_subs, public.push_keys to service_role;
grant select, update on public.birds to service_role;
grant select on public.profiles to service_role;
create function public.save_push(endpoint text, p256dh text, auth text) returns void language plpgsql security definer set search_path = '' as $$
begin
  if not private.is_member() then raise exception 'Members only'; end if;
  insert into public.push_subs as s (endpoint, author, p256dh, auth) values ($1, (select auth.uid()), $2, $3)
  on conflict on constraint push_subs_pkey do update set author = excluded.author, p256dh = excluded.p256dh, auth = excluded.auth;
end $$;
create function public.drop_push(endpoint text) returns void language sql security definer set search_path = '' as
  $$ delete from public.push_subs s where s.endpoint = $1 and s.author = (select auth.uid()) $$;
revoke all on function public.save_push(text, text, text), public.drop_push(text) from public, anon;
grant execute on function public.save_push(text, text, text), public.drop_push(text) to authenticated;

select code as "Your family invite code" from private.invite;
