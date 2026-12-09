-- Nudge sync table. Run once in Supabase: SQL Editor -> New query -> paste -> Run.
-- Every task and list is one row; each person only ever sees their own rows.

create table if not exists public.items (
  id          text primary key,
  user_id     uuid not null default auth.uid() references auth.users (id) on delete cascade,
  kind        text not null check (kind in ('task', 'list')),
  data        jsonb not null default '{}'::jsonb,
  updated_at  bigint not null,
  deleted     boolean not null default false
);

create index if not exists items_user_idx on public.items (user_id);

alter table public.items enable row level security;

drop policy if exists "items select own" on public.items;
drop policy if exists "items insert own" on public.items;
drop policy if exists "items update own" on public.items;
drop policy if exists "items delete own" on public.items;

create policy "items select own" on public.items
  for select to authenticated using (auth.uid() = user_id);
create policy "items insert own" on public.items
  for insert to authenticated with check (auth.uid() = user_id);
create policy "items update own" on public.items
  for update to authenticated using (auth.uid() = user_id) with check (auth.uid() = user_id);
create policy "items delete own" on public.items
  for delete to authenticated using (auth.uid() = user_id);

-- Live updates between devices
alter table public.items replica identity full;
do $$
begin
  alter publication supabase_realtime add table public.items;
exception when duplicate_object then null;
end $$;
