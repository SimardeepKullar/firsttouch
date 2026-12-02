-- T-84: runs and holidays belong to a group.
--   * run dates are unique per season, not across the app
--   * seasons in one group can't overlap; one current season per group
--   * holidays are per group (off by default) and set_holiday_active checks that group's admin
-- Dates are in 2036 and 2037 so they can never clash with seed data.
--   2036-02-15 is a Friday: Sat 16, Sun 17, Mon 18 (Family Day), Sat 23, Sun 24.
begin;
select plan(50);

select tests.create_user('00000000-0000-0000-0000-0000000012d1', 'adminA@test.local',  '{"full_name":"Admin A"}');
select tests.create_user('00000000-0000-0000-0000-0000000012d2', 'adminB@test.local',  '{"full_name":"Admin B"}');
select tests.create_user('00000000-0000-0000-0000-0000000012d3', 'playerA@test.local', '{"full_name":"Player A"}');

insert into groups (id, name) values
  ('00000000-0000-0000-0000-0000000012a1', 'Group A'),
  ('00000000-0000-0000-0000-0000000012a2', 'Group B');

insert into group_members (group_id, player_id, role) values
  ('00000000-0000-0000-0000-0000000012a1', '00000000-0000-0000-0000-0000000012d1', 'admin'),
  ('00000000-0000-0000-0000-0000000012a2', '00000000-0000-0000-0000-0000000012d2', 'admin'),
  ('00000000-0000-0000-0000-0000000012a1', '00000000-0000-0000-0000-0000000012d3', 'player');

-- Seasons used by the function tests: the same dates in two groups.
insert into seasons (id, group_id, name, type, starts_on, ends_on, default_location, default_start_time) values
  ('00000000-0000-0000-0000-0000000012b1', '00000000-0000-0000-0000-0000000012a1', 'Season A', 'indoor', '2036-02-15', '2036-02-24', 'A field', '06:30'),
  ('00000000-0000-0000-0000-0000000012b2', '00000000-0000-0000-0000-0000000012a2', 'Season B', 'indoor', '2036-02-15', '2036-02-24', 'B field', '07:15');

-- Season in group A for the constraint tests (Feb 2037).
insert into seasons (id, group_id, name, type, starts_on, ends_on, default_location, default_start_time)
values ('00000000-0000-0000-0000-0000000012c1', '00000000-0000-0000-0000-0000000012a1', 'Constraints A', 'indoor', '2037-02-01', '2037-02-28', 'x', '07:00');

-- ---------------------------------------------------------------------------
-- Constraints (as the owner: these are table rules, not permissions)
-- ---------------------------------------------------------------------------
select lives_ok(
  $$insert into seasons (id, group_id, name, type, starts_on, ends_on, default_location, default_start_time)
    values ('00000000-0000-0000-0000-0000000012c2', '00000000-0000-0000-0000-0000000012a2', 'Constraints B', 'indoor', '2037-02-01', '2037-02-28', 'x', '07:00')$$,
  'the same season dates are fine in two different groups');

select lives_ok(
  $$insert into runs (season_id, run_date, start_time, location) values
      ('00000000-0000-0000-0000-0000000012c1', '2037-02-07', '07:00', 'x'),
      ('00000000-0000-0000-0000-0000000012c2', '2037-02-07', '07:00', 'x')$$,
  'two groups can each have a run on the same Saturday');
select is((select count(*)::int from runs where run_date = '2037-02-07'), 2, 'both runs are there');
select throws_ok(
  $$insert into runs (season_id, run_date, start_time, location)
    values ('00000000-0000-0000-0000-0000000012c1', '2037-02-07', '08:00', 'y')$$,
  '23505', null, 'but one season cannot have two runs on a date');

select throws_ok(
  $$insert into seasons (group_id, name, type, starts_on, ends_on, default_location, default_start_time)
    values ('00000000-0000-0000-0000-0000000012a1', 'Overlap', 'indoor', '2037-02-20', '2037-03-05', 'x', '07:00')$$,
  '23P01', null, 'overlapping seasons in one group are refused');
select throws_ok(
  $$insert into seasons (group_id, name, type, starts_on, ends_on, default_location, default_start_time)
    values ('00000000-0000-0000-0000-0000000012a1', 'Shares a day', 'indoor', '2037-02-28', '2037-03-10', 'x', '07:00')$$,
  '23P01', null, 'sharing even the last day counts as overlapping');
select lives_ok(
  $$insert into seasons (id, group_id, name, type, starts_on, ends_on, default_location, default_start_time)
    values ('00000000-0000-0000-0000-0000000012c3', '00000000-0000-0000-0000-0000000012a1', 'Next', 'indoor', '2037-03-01', '2037-03-31', 'x', '07:00')$$,
  'a season starting the day after another ends is fine');

select throws_ok(
  $$insert into seasons (group_id, name, type, ends_on, default_location, default_start_time)
    values ('00000000-0000-0000-0000-0000000012a1', 'No start', 'indoor', '2038-01-31', 'x', '07:00')$$,
  '23502', null, 'a season needs starts_on');
select throws_ok(
  $$insert into seasons (group_id, name, type, starts_on, default_location, default_start_time)
    values ('00000000-0000-0000-0000-0000000012a1', 'No end', 'indoor', '2038-01-01', 'x', '07:00')$$,
  '23502', null, 'a season needs ends_on');

select lives_ok(
  $$update seasons set is_current = true where id = '00000000-0000-0000-0000-0000000012c1'$$,
  'a group can have a current season');
select throws_ok(
  $$update seasons set is_current = true where id = '00000000-0000-0000-0000-0000000012c3'$$,
  '23505', null, 'but not a second one');
select lives_ok(
  $$update seasons set is_current = true where id = '00000000-0000-0000-0000-0000000012c2'$$,
  'another group has its own current season');

select lives_ok(
  $$insert into holidays (group_id, holiday_date, name) values
      ('00000000-0000-0000-0000-0000000012a1', '2037-02-15', 'Family Day'),
      ('00000000-0000-0000-0000-0000000012a2', '2037-02-15', 'Family Day')$$,
  'the same holiday date is fine in two groups');
select throws_ok(
  $$insert into holidays (group_id, holiday_date, name)
    values ('00000000-0000-0000-0000-0000000012a1', '2037-02-15', 'Again')$$,
  '23505', null, 'but not twice in one group');
select is(
  (select active from holidays where group_id = '00000000-0000-0000-0000-0000000012a1' and holiday_date = '2037-02-15'),
  false, 'a new holiday is off until a group admin switches it on');

-- ---------------------------------------------------------------------------
-- The old global signatures are gone, the group ones exist
-- ---------------------------------------------------------------------------
select hasnt_function('public', 'fill_holidays', array['integer'], 'fill_holidays(year) is gone');
select hasnt_function('public', 'set_holiday_active', array['date', 'boolean'], 'set_holiday_active(date, boolean) is gone');
select has_function('public', 'fill_holidays', array['uuid', 'integer'], 'fill_holidays(group, year) exists');
select has_function('public', 'set_holiday_active', array['uuid', 'date', 'boolean'], 'set_holiday_active(group, date, active) exists');

-- ---------------------------------------------------------------------------
-- Who reads and writes holidays directly
-- ---------------------------------------------------------------------------
select tests.act_as('00000000-0000-0000-0000-0000000012d3');
select is((select count(*)::int from holidays where holiday_date = '2037-02-15'), 1, 'a player sees their own group''s holidays only');
select is_empty(
  $$select 1 from holidays where group_id = '00000000-0000-0000-0000-0000000012a2'$$,
  'a player sees nothing of another group''s holidays');
reset role;

select tests.act_as('00000000-0000-0000-0000-0000000012d1');
select is((select count(*)::int from holidays where holiday_date = '2037-02-15'), 1, 'a group admin sees their own group''s holidays only');
select throws_ok(
  $$insert into holidays (group_id, holiday_date, name)
    values ('00000000-0000-0000-0000-0000000012a1', '2037-05-25', 'Typed by hand')$$,
  '42501', null, 'a group admin cannot write holidays directly');
select is_empty(
  $$update holidays set active = true where group_id = '00000000-0000-0000-0000-0000000012a1' returning 1$$,
  'nor update them directly');
reset role;

select tests.act_as_anon();
select throws_ok($$select 1 from holidays$$, '42501', null, 'a signed-out visitor cannot read holidays');
reset role;

-- ---------------------------------------------------------------------------
-- fill_holidays(group, year): internal, so only the owner (and the functions that call it) run it
-- ---------------------------------------------------------------------------
select fill_holidays('00000000-0000-0000-0000-0000000012a1', 2036);
select ok(
  (select count(*) from holidays where group_id = '00000000-0000-0000-0000-0000000012a1' and holiday_date between '2036-01-01' and '2036-12-31') > 0,
  'fill_holidays adds the year''s holiday Mondays to the group');
select is(
  (select count(*)::int from holidays where group_id = '00000000-0000-0000-0000-0000000012a1' and holiday_date between '2036-01-01' and '2036-12-31' and active),
  0, 'all of them arrive switched off');
select is(
  (select count(*)::int from holidays where group_id = '00000000-0000-0000-0000-0000000012a2' and holiday_date between '2036-01-01' and '2036-12-31'),
  0, 'and only in that group');

update holidays set active = true
 where group_id = '00000000-0000-0000-0000-0000000012a1' and name = 'Labour Day' and holiday_date between '2036-01-01' and '2036-12-31';
select fill_holidays('00000000-0000-0000-0000-0000000012a1', 2036);
select is(
  (select active from holidays where group_id = '00000000-0000-0000-0000-0000000012a1' and name = 'Labour Day' and holiday_date between '2036-01-01' and '2036-12-31'),
  true, 'refilling never changes a switch an admin set');

select tests.act_as('00000000-0000-0000-0000-0000000012d1');
select throws_ok($$select fill_holidays('00000000-0000-0000-0000-0000000012a1', 2036)$$, '42501', null, 'a signed-in user cannot call fill_holidays directly');
reset role;
select tests.act_as_anon();
select throws_ok($$select fill_holidays('00000000-0000-0000-0000-0000000012a1', 2036)$$, '42501', null, 'a signed-out visitor cannot call fill_holidays');
reset role;

-- ---------------------------------------------------------------------------
-- generate_season_runs
-- ---------------------------------------------------------------------------
select tests.act_as('00000000-0000-0000-0000-0000000012d3');
select throws_ok($$select generate_season_runs('00000000-0000-0000-0000-0000000012b1')$$, '42501', 'admin only', 'a player cannot generate runs');
reset role;
select tests.act_as_anon();
select throws_ok($$select generate_season_runs('00000000-0000-0000-0000-0000000012b1')$$, '42501', null, 'a signed-out visitor cannot generate runs');
reset role;
select tests.act_as('00000000-0000-0000-0000-0000000012d2');
select throws_ok($$select generate_season_runs('00000000-0000-0000-0000-0000000012b1')$$, '42501', 'admin only', 'an admin of another group cannot generate runs');
reset role;

select tests.act_as('00000000-0000-0000-0000-0000000012d1');
select is(generate_season_runs('00000000-0000-0000-0000-0000000012b1'), 4, 'group A: four weekend days, Family Day is off by default');
reset role;
select results_eq(
  $$select run_date from runs where season_id = '00000000-0000-0000-0000-0000000012b1' order by 1$$,
  $$values ('2036-02-16'::date), ('2036-02-17'), ('2036-02-23'), ('2036-02-24')$$,
  'only Saturdays and Sundays, no holiday run');

-- Group B switches Family Day on before generating (the row has to exist first).
select fill_holidays('00000000-0000-0000-0000-0000000012a2', 2036);
update holidays set active = true
 where group_id = '00000000-0000-0000-0000-0000000012a2' and holiday_date = '2036-02-18';

select tests.act_as('00000000-0000-0000-0000-0000000012d2');
select is(generate_season_runs('00000000-0000-0000-0000-0000000012b2'), 5, 'group B: the same weekends plus its switched-on holiday');
reset role;
select is((select count(*)::int from runs where season_id = '00000000-0000-0000-0000-0000000012b2' and run_date = '2036-02-18'), 1, 'group B has a Family Day run');
select is((select count(*)::int from runs where season_id = '00000000-0000-0000-0000-0000000012b1' and run_date = '2036-02-18'), 0, 'group A does not');
select is((select count(*)::int from runs where run_date = '2036-02-16'), 2, 'both groups have a run on the same Saturday');

select tests.act_as('00000000-0000-0000-0000-0000000012d1');
select is(generate_season_runs('00000000-0000-0000-0000-0000000012b1'), 0, 'running again creates nothing new');
reset role;

-- ---------------------------------------------------------------------------
-- set_holiday_active(group, date, active)
-- ---------------------------------------------------------------------------
select tests.act_as('00000000-0000-0000-0000-0000000012d2');
select throws_ok($$select set_holiday_active('00000000-0000-0000-0000-0000000012a1', '2036-02-18', true)$$, '42501', 'admin only', 'an admin of group B cannot switch group A''s holiday');
reset role;
select tests.act_as('00000000-0000-0000-0000-0000000012d3');
select throws_ok($$select set_holiday_active('00000000-0000-0000-0000-0000000012a1', '2036-02-18', true)$$, '42501', 'admin only', 'a player cannot switch a holiday');
reset role;
select tests.act_as_anon();
select throws_ok($$select set_holiday_active('00000000-0000-0000-0000-0000000012a1', '2036-02-18', true)$$, '42501', null, 'a signed-out visitor cannot switch a holiday');
reset role;
select tests.act_as('00000000-0000-0000-0000-0000000012d1');
select throws_ok($$select set_holiday_active('00000000-0000-0000-0000-0000000012a1', '2036-06-04', true)$$, 'P0001', null, 'an unknown holiday date is refused');

select set_holiday_active('00000000-0000-0000-0000-0000000012a1', '2036-02-18', true);
reset role;
select results_eq(
  $$select start_time, location from runs where season_id = '00000000-0000-0000-0000-0000000012b1' and run_date = '2036-02-18'$$,
  $$values ('06:30'::time, 'A field'::text)$$,
  'group A switching Family Day on adds its run with the season''s time and address');
select is((select count(*)::int from runs where season_id = '00000000-0000-0000-0000-0000000012b2' and run_date = '2036-02-18'), 1,
  'group B''s run is untouched');

select tests.act_as('00000000-0000-0000-0000-0000000012d1');
select set_holiday_active('00000000-0000-0000-0000-0000000012a1', '2036-02-18', false);
reset role;
select is((select count(*)::int from runs where season_id = '00000000-0000-0000-0000-0000000012b1' and run_date = '2036-02-18'), 0,
  'switching it off in group A deletes group A''s run');
select is((select count(*)::int from runs where season_id = '00000000-0000-0000-0000-0000000012b2' and run_date = '2036-02-18'), 1,
  'and leaves group B''s run');
select is(
  (select active from holidays where group_id = '00000000-0000-0000-0000-0000000012a2' and holiday_date = '2036-02-18'),
  true, 'and group B''s holiday stays on');

select * from finish();
rollback;
