-- Applied to the nyansatek-misc Supabase project (uhjqhclfjqjbnaqqeutt) on 2026-12-09.
-- Full-Body Photo Studio: cloud copy of the photo library and the "continue on any laptop" state.
-- Same design as Passport (pp_*): one studio account per allowed email, no per-user rows.
create table if not exists public.fb_allowed (email text primary key);
alter table public.fb_allowed enable row level security;
revoke all on public.fb_allowed from anon, authenticated;
-- the studio login that already syncs Passport can sync Full-Body too
insert into public.fb_allowed(email) select lower(email) from public.pp_allowed on conflict do nothing;

create or replace function public.fb_ok() returns boolean
language sql stable security definer set search_path = public as $$
  select exists (select 1 from public.fb_allowed a where lower(a.email) = lower(coalesce(auth.jwt() ->> 'email','')));
$$;
revoke all on function public.fb_ok() from public, anon;
grant execute on function public.fb_ok() to authenticated;

create table if not exists public.fb_photos (
  id text primary key,
  taken_at timestamptz not null default now(),
  pw numeric not null,
  ph numeric not null,
  fill boolean not null default false,
  name text not null default '',
  pid text not null default '',
  path text not null,
  created_at timestamptz not null default now()
);
create table if not exists public.fb_state (
  key text primary key,
  value jsonb,
  updated_at timestamptz not null default now()
);
alter table public.fb_photos enable row level security;
alter table public.fb_state enable row level security;
revoke all on public.fb_photos, public.fb_state from anon;
grant select, insert, update, delete on public.fb_photos, public.fb_state to authenticated;
create policy fb_photos_all on public.fb_photos for all to authenticated using (public.fb_ok()) with check (public.fb_ok());
create policy fb_state_all on public.fb_state for all to authenticated using (public.fb_ok()) with check (public.fb_ok());

create or replace function public.fb_touch() returns trigger language plpgsql set search_path = public as $$
begin new.updated_at := now(); return new; end $$;
create trigger fb_state_touch before update on public.fb_state for each row execute function public.fb_touch();

-- private bucket; full-body photos are bigger than passport ones
insert into storage.buckets (id, name, public, file_size_limit, allowed_mime_types)
values ('fullbody-photos', 'fullbody-photos', false, 8388608, array['image/jpeg'])
on conflict (id) do update set public = false, file_size_limit = 8388608, allowed_mime_types = array['image/jpeg'];
create policy fb_obj_all on storage.objects for all to authenticated
  using (bucket_id = 'fullbody-photos' and public.fb_ok())
  with check (bucket_id = 'fullbody-photos' and public.fb_ok());
