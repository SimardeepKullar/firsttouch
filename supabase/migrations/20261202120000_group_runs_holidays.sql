-- T-84: scope runs and holidays to a group.
-- Two groups can play on the same Saturday, and one group switching off a holiday
-- must not cancel another group's run. Spec: Data model (runs, seasons, holidays).

-- =============================================================================
-- 1. runs: a date is unique per season, not across the whole app
-- =============================================================================
alter table runs drop constraint runs_run_date_key;
alter table runs add constraint runs_season_id_run_date_key unique (season_id, run_date);

-- =============================================================================
-- 2. seasons: real dates, no overlaps inside a group, one current season per group
-- =============================================================================
-- An exclusion constraint is like a unique constraint for "overlaps": no two rows
-- may have the same group_id AND date ranges that overlap (&&). '[]' counts both
-- the first and the last day, so two seasons can't share even one day.
-- btree_gist lets a gist index compare plain values such as group_id with "=".
create extension if not exists btree_gist with schema extensions;

alter table seasons
  alter column starts_on set not null,
  alter column ends_on set not null;

alter table seasons add constraint seasons_no_overlap
  exclude using gist (group_id with =, daterange(starts_on, ends_on, '[]') with &&);

drop index one_current_season;
create unique index one_current_season on seasons (group_id) where is_current;

-- =============================================================================
-- 3. holidays: one list per group, off by default
-- =============================================================================
-- Existing rows were one global list. Every group gets its own copy, keeping each
-- row's current "active" so runs already created on holiday Mondays stay in step.
alter table holidays drop constraint holidays_pkey;
alter table holidays add column group_id uuid references groups on delete cascade;

insert into holidays (group_id, holiday_date, name, active)
select g.id, h.holiday_date, h.name, h.active
from holidays h
cross join groups g
where h.group_id is null;

delete from holidays where group_id is null;

alter table holidays alter column group_id set not null;
alter table holidays add primary key (group_id, holiday_date);
alter table holidays alter column active set default false;   -- D6

-- Read: your own groups' holidays. Direct writes stay Dev-only (holidays_dev_all);
-- group admins use set_holiday_active().
drop policy holidays_read on holidays;
create policy holidays_member_read on holidays
  for select to authenticated
  using (is_group_member(group_id));

-- =============================================================================
-- 4. Functions: now work inside one group
-- =============================================================================
drop function fill_holidays(int);
drop function set_holiday_active(date, boolean);

-- Adds a year's holiday Mondays to one group, switched off. Never touches a row that
-- is already there, so an admin's switch survives. Internal: only the database owner
-- and generate_season_runs / the yearly job call it, never the app.
create function fill_holidays(group_id uuid, y int) returns void
language sql as $$
  insert into holidays (group_id, holiday_date, name)
  select fill_holidays.group_id, holiday_date, name from ontario_monday_holidays(y)
  on conflict on constraint holidays_pkey do nothing;   -- named: a column list would clash with the parameter names
$$;

revoke all on function fill_holidays(uuid, int) from public, anon, authenticated;

-- Creates a run for every Saturday, Sunday and switched-on holiday in the season, in
-- its own group only. (Refusing an ended season arrives with ended_at in T-85.)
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

  for y in extract(year from s.starts_on)::int .. extract(year from s.ends_on)::int loop
    perform fill_holidays(s.group_id, y);
  end loop;

  insert into runs (season_id, run_date, start_time, location)
  select s.id, d::date, s.default_start_time, s.default_location
  from generate_series(s.starts_on::timestamp, s.ends_on::timestamp, interval '1 day') d
  where extract(isodow from d) in (6, 7)
     or (extract(isodow from d) = 1
         and exists (select 1 from holidays h
                     where h.group_id = s.group_id
                       and h.holiday_date = d::date and h.active))
  on conflict on constraint runs_season_id_run_date_key do nothing;

  get diagnostics created = row_count;
  return created;
end;
$$;

-- Switches one group's holiday Monday on or off. On: adds its run if the date falls in
-- one of that group's seasons that already has runs. Off: deletes that group's run.
create function set_holiday_active(group_id uuid, holiday_date date, active boolean) returns void
language plpgsql security definer set search_path = public as $$
declare
  s seasons%rowtype;
begin
  if not is_group_admin(set_holiday_active.group_id) then
    raise exception 'admin only' using errcode = '42501';
  end if;

  update holidays h
     set active = set_holiday_active.active
   where h.group_id = set_holiday_active.group_id
     and h.holiday_date = set_holiday_active.holiday_date;
  if not found then
    raise exception 'holiday % not found', set_holiday_active.holiday_date;
  end if;

  if set_holiday_active.active then
    select * into s
    from seasons se
    where se.group_id = set_holiday_active.group_id
      and set_holiday_active.holiday_date between se.starts_on and se.ends_on
      and exists (select 1 from runs r where r.season_id = se.id);

    if found then
      insert into runs (season_id, run_date, start_time, location)
      values (s.id, set_holiday_active.holiday_date, s.default_start_time, s.default_location)
      on conflict (season_id, run_date) do nothing;
    end if;
  else
    delete from runs r
    using seasons se
    where se.id = r.season_id
      and se.group_id = set_holiday_active.group_id
      and r.run_date = set_holiday_active.holiday_date;
  end if;
end;
$$;

revoke all on function set_holiday_active(uuid, date, boolean) from public, anon, authenticated;
grant execute on function set_holiday_active(uuid, date, boolean) to authenticated;
