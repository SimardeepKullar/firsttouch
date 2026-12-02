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

-- =============================================================================
-- 3. Helper functions: is_dev, is_group_admin, is_group_member
-- =============================================================================
-- Security definer so they can read group_members, which players can't read
-- directly. That also stops a policy on group_members that calls them from
-- looping back into itself. is_admin() is rewritten later, with the policies.

create function is_dev() returns boolean
language sql stable security definer set search_path = public as $$
  select exists (select 1 from profiles where id = auth.uid() and is_dev);
$$;

-- An active admin of the group, or a Dev.
create function is_group_admin(gid uuid) returns boolean
language sql stable security definer set search_path = public as $$
  select is_dev() or exists (
    select 1 from group_members
    where group_id = gid and player_id = auth.uid() and role = 'admin' and active
  );
$$;

-- An active member of the group (admins included), or a Dev.
create function is_group_member(gid uuid) returns boolean
language sql stable security definer set search_path = public as $$
  select is_dev() or exists (
    select 1 from group_members
    where group_id = gid and player_id = auth.uid() and active
  );
$$;

revoke all on function is_dev(), is_group_admin(uuid), is_group_member(uuid)
  from public, anon, authenticated;
grant execute on function is_dev(), is_group_admin(uuid), is_group_member(uuid)
  to authenticated;

-- is_admin() now means "a Dev, or an admin of any group". Only the app uses it,
-- to decide whether to show the Admin tab. Policies use is_group_admin(group_id).
create or replace function is_admin() returns boolean
language sql stable security definer set search_path = public as $$
  select is_dev() or exists (
    select 1 from group_members
    where player_id = auth.uid() and role = 'admin' and active
  );
$$;

-- =============================================================================
-- 4. Policies, views and functions re-pointed at the row's own group
-- =============================================================================
-- A policy must ask about the group of the row it is checking. is_admin() says
-- "admin of some group", which would let an admin of group A into group B.

-- seasons: the group is on the row
drop policy seasons_admin_all on seasons;
create policy seasons_admin_all on seasons
  for all to authenticated
  using (is_group_admin(group_id))
  with check (is_group_admin(group_id));

-- runs: season -> group
drop policy runs_admin_all on runs;
create policy runs_admin_all on runs
  for all to authenticated
  using (exists (select 1 from seasons s
                 where s.id = runs.season_id and is_group_admin(s.group_id)))
  with check (exists (select 1 from seasons s
                      where s.id = runs.season_id and is_group_admin(s.group_id)));

-- season_passes: season -> group
drop policy season_passes_admin_all on season_passes;
create policy season_passes_admin_all on season_passes
  for all to authenticated
  using (exists (select 1 from seasons s
                 where s.id = season_passes.season_id and is_group_admin(s.group_id)))
  with check (exists (select 1 from seasons s
                      where s.id = season_passes.season_id and is_group_admin(s.group_id)));

-- team_assignments: run -> season -> group
drop policy team_assignments_admin_all on team_assignments;
create policy team_assignments_admin_all on team_assignments
  for all to authenticated
  using (exists (select 1 from runs r join seasons s on s.id = r.season_id
                 where r.id = team_assignments.run_id and is_group_admin(s.group_id)))
  with check (exists (select 1 from runs r join seasons s on s.id = r.season_id
                      where r.id = team_assignments.run_id and is_group_admin(s.group_id)));

-- groups: you see the groups you are a member of (a Dev sees all). Nobody writes
-- them directly; create_group() comes in T-86.
grant select on groups to authenticated;
create policy groups_read on groups
  for select to authenticated
  using (is_group_member(id));

-- Is the caller an admin of a group this player belongs to? (A Dev is, for everyone.)
-- Security definer because players and admins can't read group_members themselves.
create function is_admin_of_player(pid uuid) returns boolean
language sql stable security definer set search_path = public as $$
  select is_dev() or exists (
    select 1
    from group_members theirs
    join group_members mine on mine.group_id = theirs.group_id
    where theirs.player_id = pid and theirs.active
      and mine.player_id = auth.uid() and mine.role = 'admin' and mine.active
  );
$$;

revoke all on function is_admin_of_player(uuid) from public, anon, authenticated;
grant execute on function is_admin_of_player(uuid) to authenticated;

-- holidays are one global list until T-84, so only a Dev writes them directly.
-- Group admins use set_holiday_active() (re-pointed below).
drop policy holidays_admin_all on holidays;
create policy holidays_dev_all on holidays
  for all to authenticated
  using (is_dev())
  with check (is_dev());

-- job_errors have no group on the row, so only a Dev reads them (T-58 adds one).
drop policy job_errors_admin_read on job_errors;
create policy job_errors_dev_read on job_errors
  for select to authenticated
  using (is_dev());

-- push_subscriptions: a group's admins read its players' subscriptions.
drop policy push_subscriptions_admin_read on push_subscriptions;
create policy push_subscriptions_admin_read on push_subscriptions
  for select to authenticated
  using (is_admin_of_player(player_id));

-- RSVPs: Plays is read from the run's group (run -> season -> group).
-- Drop the policies first: they call my_plays(), which can't be dropped while they do.
drop policy rsvps_insert_own on rsvps;
drop policy rsvps_update_own on rsvps;
drop policy rsvps_admin_all on rsvps;
drop function my_plays();

-- Does this player play in the group that owns this run? Security definer
-- because policies can't read group_members themselves.
create function player_plays_in_run(rid uuid, pid uuid) returns boolean
language sql stable security definer set search_path = public as $$
  select exists (
    select 1
    from runs r
    join seasons s on s.id = r.season_id
    join group_members gm on gm.group_id = s.group_id
    where r.id = rid and gm.player_id = pid and gm.active and gm.plays
  );
$$;

-- Does the caller play in this run's group?
create function my_plays(rid uuid) returns boolean
language sql stable security definer set search_path = public as $$
  select player_plays_in_run(rid, auth.uid());
$$;

revoke all on function player_plays_in_run(uuid, uuid), my_plays(uuid)
  from public, anon, authenticated;
grant execute on function player_plays_in_run(uuid, uuid), my_plays(uuid)
  to authenticated;

-- A player writes only their own row, while the run is open and before the lock
-- time, and only if they play in the run's group.
create policy rsvps_insert_own on rsvps
  for insert to authenticated
  with check (
    player_id = auth.uid()
    and my_plays(run_id)
    and exists (select 1 from runs r
                where r.id = rsvps.run_id
                  and r.status = 'open'
                  and now() < run_lock_at(r))
  );
create policy rsvps_update_own on rsvps
  for update to authenticated
  using (
    player_id = auth.uid()
    and my_plays(run_id)
    and exists (select 1 from runs r
                where r.id = rsvps.run_id
                  and r.status = 'open'
                  and now() < run_lock_at(r))
  )
  with check (
    player_id = auth.uid()
    and my_plays(run_id)
    and exists (select 1 from runs r
                where r.id = rsvps.run_id
                  and r.status = 'open'
                  and now() < run_lock_at(r))
  );

-- A group's admin can write any RSVP of that group, even after the lock, but never
-- one for a player whose Plays is off there (a manage-only admin like Coach).
create policy rsvps_admin_all on rsvps
  for all to authenticated
  using (exists (select 1 from runs r join seasons s on s.id = r.season_id
                 where r.id = rsvps.run_id and is_group_admin(s.group_id)))
  with check (exists (select 1 from runs r join seasons s on s.id = r.season_id
                      where r.id = rsvps.run_id and is_group_admin(s.group_id))
              and player_plays_in_run(run_id, player_id));

-- The two views read per-group data and show only the viewer's own groups.
-- They run with the owner's rights (no RLS), so each filters by the caller itself.
drop view player_directory;
drop view run_roster;

-- Who is in my groups: names and positions only, never stars.
create view player_directory as
select gm.group_id, p.id, p.full_name, gm.position, gm.plays, (p.id = auth.uid()) as is_me
from group_members gm
join profiles p on p.id = gm.player_id
where gm.active and is_group_member(gm.group_id);

-- Who is going to a run. Stars and the unpaid flag are for that group's admins only.
create view run_roster as
select r.run_id, r.player_id, p.full_name, gm.position,
       case when is_group_admin(s.group_id) then gm.stars end      as stars,
       r.responded_at,
       r.morning_of                                                as flag_morning_of,
       case when is_group_admin(s.group_id)
            then not coalesce(sp.paid, false) end                  as flag_unpaid
from rsvps r
join runs ru           on ru.id = r.run_id
join seasons s         on s.id = ru.season_id
join profiles p        on p.id = r.player_id
join group_members gm  on gm.group_id = s.group_id and gm.player_id = r.player_id
left join season_passes sp
       on sp.season_id = ru.season_id and sp.player_id = r.player_id
where r.going and gm.plays and gm.active and is_group_member(s.group_id);

grant select on player_directory, run_roster to authenticated;

-- generate_season_runs: only an admin of the season's own group (or a Dev).
create or replace function generate_season_runs(season_id uuid) returns integer
language plpgsql security definer set search_path = public as $$
declare
  s       seasons%rowtype;
  y       int;
  created integer;
begin
  select * into s from seasons where id = generate_season_runs.season_id;
  if not found then
    raise exception 'season not found';
  end if;
  if not is_group_admin(s.group_id) then
    raise exception 'admin only' using errcode = '42501';
  end if;
  if s.starts_on is null or s.ends_on is null then
    raise exception 'season needs starts_on and ends_on before runs can be created';
  end if;
  if s.ends_on < s.starts_on then
    raise exception 'season ends_on is before starts_on';
  end if;

  for y in extract(year from s.starts_on)::int .. extract(year from s.ends_on)::int loop
    perform fill_holidays(y);
  end loop;

  insert into runs (season_id, run_date, start_time, location)
  select s.id, d::date, s.default_start_time, s.default_location
  from generate_series(s.starts_on::timestamp, s.ends_on::timestamp, interval '1 day') d
  where extract(isodow from d) in (6, 7)
     or (extract(isodow from d) = 1
         and exists (select 1 from holidays h
                     where h.holiday_date = d::date and h.active))
  on conflict (run_date) do nothing;

  get diagnostics created = row_count;
  return created;
end;
$$;

-- set_holiday_active: the holiday list is global until T-84, so the first check is
-- still "an admin of some group" (the one place is_admin() is kept, on purpose).
-- The run changes are limited to seasons of groups the caller administers.
create or replace function set_holiday_active(holiday_date date, active boolean) returns void
language plpgsql security definer set search_path = public as $$
declare
  s seasons%rowtype;
begin
  if not is_admin() then
    raise exception 'admin only' using errcode = '42501';
  end if;

  update holidays h
     set active = set_holiday_active.active
   where h.holiday_date = set_holiday_active.holiday_date;
  if not found then
    raise exception 'holiday % not found', set_holiday_active.holiday_date;
  end if;

  if set_holiday_active.active then
    select * into s
    from seasons se
    where set_holiday_active.holiday_date between se.starts_on and se.ends_on
      and is_group_admin(se.group_id)
      and exists (select 1 from runs r where r.season_id = se.id)
    order by se.starts_on
    limit 1;

    if found then
      insert into runs (season_id, run_date, start_time, location)
      values (s.id, set_holiday_active.holiday_date, s.default_start_time, s.default_location)
      on conflict (run_date) do nothing;
    end if;
  else
    delete from runs r
    using seasons se
    where se.id = r.season_id
      and is_group_admin(se.group_id)
      and r.run_date = set_holiday_active.holiday_date;
  end if;
end;
$$;

-- profiles: a group's admins read the profiles of its members (a Dev reads all).
-- Nobody edits profiles directly: names change through update_my_name().
drop policy profiles_admin_all on profiles;
create policy profiles_admin_read on profiles
  for select to authenticated
  using (is_admin_of_player(id));
revoke update on profiles from authenticated;

-- The old column guard goes; a guard on group_members replaces it (Phase 4).
drop trigger profiles_guard_columns on profiles;
drop function guard_profile_columns();

-- =============================================================================
-- 5. Drop the old per-person columns from profiles (they live on group_members now)
-- =============================================================================
-- Last on purpose: every view, policy and function above has been re-pointed, so
-- nothing depends on these columns any more.
alter table profiles
  drop column role,
  drop column plays,
  drop column stars,
  drop column position,
  drop column active;

-- =============================================================================
-- 6. group_members: who reads and changes it, the guard, and the admin functions
-- =============================================================================

-- A group's admins (and a Dev) read and change that group's rows. Players read
-- none: they see each other through player_directory, which never shows stars.
-- Nobody inserts or deletes directly; joining and leaving come as functions
-- (T-85, T-86).
grant select, update on group_members to authenticated;

create policy group_members_admin_read on group_members
  for select to authenticated
  using (is_group_admin(group_id));

create policy group_members_admin_update on group_members
  for update to authenticated
  using (is_group_admin(group_id))
  with check (is_group_admin(group_id));

-- The guard: a before-update trigger on every group_members row. Replaces the
-- old guard_profile_columns. The policies already stop players; this also stops
-- any code that runs past RLS (a security definer function, say) from doing what
-- the caller isn't allowed to.
--
-- The last-admin rule is checked row by row, straight away. So a hand-over must
-- promote the new admin before demoting the old one; transfer_admin() does that.
create function guard_group_members() returns trigger
language plpgsql security definer set search_path = public as $$
begin
  if new.group_id is distinct from old.group_id
     or new.player_id is distinct from old.player_id then
    raise exception 'group_id and player_id can''t change';
  end if;

  -- With no signed-in user (the seed, the dashboard) these changes are trusted.
  if auth.uid() is not null
     and not is_group_admin(old.group_id)
     and (new.role, new.plays, new.stars, new.position, new.active)
         is distinct from (old.role, old.plays, old.stars, old.position, old.active) then
    raise exception 'only the group''s admins can change role, plays, stars, position or active'
      using errcode = '42501';
  end if;

  -- An active admin stops being one: someone else must still be an active admin.
  -- Applies to everyone, a Dev and the dashboard included.
  if old.role = 'admin' and old.active
     and not (new.role = 'admin' and new.active) then
    -- Lock the group row so two admins stepping down at once can't both pass.
    perform 1 from groups where id = old.group_id for update;
    if not exists (
      select 1 from group_members
      where group_id = old.group_id
        and player_id <> old.player_id
        and role = 'admin' and active
    ) then
      raise exception 'A group needs at least one admin.';
    end if;
  end if;

  return new;
end;
$$;

revoke all on function guard_group_members() from public, anon, authenticated;

create trigger group_members_guard
  before update on group_members
  for each row execute function guard_group_members();

-- Making and removing admins. The parameter names match the spec (PostgREST calls
-- use them), so inside the functions the columns are written gm.group_id and the
-- parameters make_admin.group_id, to tell them apart.
create function make_admin(group_id uuid, player_id uuid) returns void
language plpgsql security definer set search_path = public as $$
begin
  if not is_group_admin(make_admin.group_id) then
    raise exception 'admin only' using errcode = '42501';
  end if;
  update group_members gm
     set role = 'admin'
   where gm.group_id = make_admin.group_id
     and gm.player_id = make_admin.player_id
     and gm.active;
  if not found then
    raise exception 'not an active member of this group';
  end if;
end;
$$;

-- Removing the last admin is refused by the guard ("A group needs at least one admin.").
create function remove_admin(group_id uuid, player_id uuid) returns void
language plpgsql security definer set search_path = public as $$
begin
  if not is_group_admin(remove_admin.group_id) then
    raise exception 'admin only' using errcode = '42501';
  end if;
  update group_members gm
     set role = 'player'
   where gm.group_id = remove_admin.group_id
     and gm.player_id = remove_admin.player_id
     and gm.active;
  if not found then
    raise exception 'not an active member of this group';
  end if;
end;
$$;

-- Hand your own admin role to another member. Promote them first, then step down:
-- the guard checks each row straight away, so the other order would leave the
-- group with no admin for a moment and be refused. A function runs as one
-- transaction, so if either step fails neither happens.
create function transfer_admin(group_id uuid, to_player_id uuid) returns void
language plpgsql security definer set search_path = public as $$
begin
  -- Only someone with their own admin row; a Dev without one has nothing to hand over.
  if not exists (
    select 1 from group_members gm
    where gm.group_id = transfer_admin.group_id
      and gm.player_id = auth.uid()
      and gm.role = 'admin' and gm.active
  ) then
    raise exception 'only an active admin of this group can transfer admin'
      using errcode = '42501';
  end if;

  update group_members gm
     set role = 'admin'
   where gm.group_id = transfer_admin.group_id
     and gm.player_id = transfer_admin.to_player_id
     and gm.active;
  if not found then
    raise exception 'not an active member of this group';
  end if;

  update group_members gm
     set role = 'player'
   where gm.group_id = transfer_admin.group_id
     and gm.player_id = auth.uid();
end;
$$;

revoke all on function make_admin(uuid, uuid), remove_admin(uuid, uuid), transfer_admin(uuid, uuid)
  from public, anon, authenticated;
grant execute on function make_admin(uuid, uuid), remove_admin(uuid, uuid), transfer_admin(uuid, uuid)
  to authenticated;

-- The name of a group where the caller is the only active admin while it still has
-- other active members (the first by name if several), or null. Settings asks this
-- when the Delete account dialog opens, so it can say "Transfer admin first" before
-- Delete is pressed; delete_my_account() uses it too, so the two always agree.
create function my_sole_admin_group() returns text
language sql stable security definer set search_path = public as $$
  select g.name
  from groups g
  join group_members me
    on me.group_id = g.id and me.player_id = auth.uid()
   and me.role = 'admin' and me.active
  where not exists (select 1 from group_members a
                    where a.group_id = g.id and a.player_id <> auth.uid()
                      and a.role = 'admin' and a.active)
    and exists (select 1 from group_members o
                where o.group_id = g.id and o.player_id <> auth.uid() and o.active)
  order by g.name
  limit 1;
$$;

revoke all on function my_sole_admin_group() from public, anon, authenticated;
grant execute on function my_sole_admin_group() to authenticated;

-- delete_my_account: the only admin of a group that still has other active members
-- must hand over first, or the group would be left with nobody to run it.
-- (Resolves disagreement S13.) Grants are kept by create or replace.
create or replace function delete_my_account() returns void
language plpgsql security definer set search_path = public as $$
declare
  group_name text;
begin
  if auth.uid() is null then
    raise exception 'not signed in' using errcode = '42501';
  end if;

  group_name := my_sole_admin_group();
  if group_name is not null then
    raise exception 'Transfer admin first: you''re the only admin of %.', group_name;
  end if;

  delete from auth.users where id = auth.uid();
end;
$$;
