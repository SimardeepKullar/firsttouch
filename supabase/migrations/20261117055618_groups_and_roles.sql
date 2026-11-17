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
