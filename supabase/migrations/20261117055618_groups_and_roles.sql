-- T-69: groups and per-group roles.
-- Order of this file (it matters, see the notes in each section):
--   1. new tables   2. copy the data   3. helper functions
--   4. policies, views and functions re-pointed at the group
--   5. drop the old columns from profiles   6. guard trigger and admin functions


-- =============================================================================
-- 1. New tables
-- =============================================================================

create table groups (
  id          uuid primary key default gen_random_uuid(),
  name        text not null,
  created_by  uuid references profiles on delete set null,
  created_at  timestamptz not null default now()
);

create table group_members (
  group_id    uuid not null references groups on delete cascade,
  player_id   uuid not null references profiles on delete cascade,
  role        user_role not null default 'player',
  plays       boolean not null default true,
  stars       smallint not null default 3 check (stars between 1 and 5),
  position    "position" not null default 'attack',
  active      boolean not null default true,
  created_at  timestamptz not null default now(),
  primary key (group_id, player_id)
);

alter table groups        enable row level security;
alter table group_members enable row level security;

-- Supabase gives new tables broad default grants. Take them all away; the
-- policies and grants these tables need are added further down.
revoke all on groups, group_members from anon, authenticated;

-- =============================================================================
-- 2. Copy the existing data into one group
-- =============================================================================

-- The Dev flag. Set by hand in the Supabase dashboard; it makes someone admin in
-- every group.
alter table profiles add column is_dev boolean not null default false;

-- Dev already has people and seasons; they all go into one group. On a fresh
-- local database there is nothing yet, so no group is made (the seed makes one).
-- The group's creator is the earliest-created admin.
with new_group as (
  insert into groups (name, created_by)
  select 'Brampton Weekend Football',
         (select id from profiles where role = 'admin' order by created_at limit 1)
  where exists (select 1 from profiles) or exists (select 1 from seasons)
  returning id
)
insert into group_members (group_id, player_id, role, plays, stars, position, active, created_at)
select g.id, p.id, p.role, p.plays, p.stars, p.position, p.active, p.created_at
from new_group g
cross join profiles p;

-- Every season belongs to a group. Add the column (empty allowed for now), put
-- the existing seasons in the group made above, then forbid empty.
alter table seasons add column group_id uuid references groups on delete cascade;

update seasons set group_id = (select id from groups order by created_at limit 1);

alter table seasons alter column group_id set not null;

create index seasons_group_id_idx on seasons (group_id);
