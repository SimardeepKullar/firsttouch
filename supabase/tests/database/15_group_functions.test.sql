-- T-69, phase 3: generate_season_runs and set_holiday_active only act inside
-- groups the caller administers.
--
-- Cast (ids end in b1..b4), two groups g1 and g2:
--   b1 admin of g1   b2 admin of g2   b3 Dev   b4 player in g1
-- Season s1 (g1): Sat 2036-03-01 .. Fri 2036-03-14  -> 4 weekend days
-- Season s2 (g2): Tue 2036-04-01 .. Mon 2036-04-14  -> 4 weekend days
-- Holiday Mondays 2036-03-03 (in s1) and 2036-04-07 (in s2), both switched off.
begin;
select plan(12);

-- Set-up, as the database owner
select tests.create_user('00000000-0000-0000-0000-0000000006b1', 'a1@test.local',  '{"full_name":"Admin One"}');
select tests.create_user('00000000-0000-0000-0000-0000000006b2', 'a2@test.local',  '{"full_name":"Admin Two"}');
select tests.create_user('00000000-0000-0000-0000-0000000006b3', 'dev@test.local', '{"full_name":"Dev"}');
select tests.create_user('00000000-0000-0000-0000-0000000006b4', 'p4@test.local',  '{"full_name":"Player Four"}');

update profiles set is_dev = true where id = '00000000-0000-0000-0000-0000000006b3';

insert into groups (id, name) values
  ('00000000-0000-0000-0000-0000000006a1', 'Group one'),
  ('00000000-0000-0000-0000-0000000006a2', 'Group two');

insert into group_members (group_id, player_id, role) values
  ('00000000-0000-0000-0000-0000000006a1', '00000000-0000-0000-0000-0000000006b1', 'admin'),
  ('00000000-0000-0000-0000-0000000006a2', '00000000-0000-0000-0000-0000000006b2', 'admin'),
  ('00000000-0000-0000-0000-0000000006a1', '00000000-0000-0000-0000-0000000006b4', 'player');

insert into seasons (id, group_id, name, type, starts_on, ends_on, default_location, default_start_time) values
  ('00000000-0000-0000-0000-0000000006c1', '00000000-0000-0000-0000-0000000006a1', 'Season one', 'indoor', '2036-03-01', '2036-03-14', 'Field one', '07:00'),
  ('00000000-0000-0000-0000-0000000006c2', '00000000-0000-0000-0000-0000000006a2', 'Season two', 'indoor', '2036-04-01', '2036-04-14', 'Field two', '07:00');

insert into holidays (group_id, holiday_date, name, active) values
  ('00000000-0000-0000-0000-0000000006a1', '2036-03-03', 'Test Monday one', false),
  ('00000000-0000-0000-0000-0000000006a2', '2036-04-07', 'Test Monday two', false);

-- generate_season_runs: only an admin of the season's group (or a Dev)
select tests.act_as('00000000-0000-0000-0000-0000000006b1');
select throws_ok(
  $$select generate_season_runs('00000000-0000-0000-0000-0000000006c2')$$,
  '42501', 'admin only', 'an admin of g1 cannot create runs for a g2 season'
);
select is(generate_season_runs('00000000-0000-0000-0000-0000000006c1'), 4, 'an admin creates the runs of their own group''s season');

reset role;
select tests.act_as('00000000-0000-0000-0000-0000000006b4');
select throws_ok(
  $$select generate_season_runs('00000000-0000-0000-0000-0000000006c1')$$,
  '42501', 'admin only', 'a player cannot create runs'
);

reset role;
select tests.act_as('00000000-0000-0000-0000-0000000006b3');
select is(generate_season_runs('00000000-0000-0000-0000-0000000006c2'), 4, 'a Dev can create runs for any group''s season');

-- set_holiday_active: the run changes stay inside the caller's own groups
reset role;
select tests.act_as('00000000-0000-0000-0000-0000000006b1');
select throws_ok($$select set_holiday_active('00000000-0000-0000-0000-0000000006a2', '2036-04-07', true)$$, '42501', 'admin only', 'an admin of g1 cannot switch on a g2 holiday');
select is((select count(*)::int from runs where run_date = '2036-04-07'), 0, 'so no run is added to a g2 season');

reset role;
select tests.act_as('00000000-0000-0000-0000-0000000006b2');
select lives_ok($$select set_holiday_active('00000000-0000-0000-0000-0000000006a2', '2036-04-07', true)$$, 'an admin of g2 switches the holiday on');
select is((select count(*)::int from runs where run_date = '2036-04-07'), 1, 'it adds the run to their own season');

reset role;
select tests.act_as('00000000-0000-0000-0000-0000000006b1');
select throws_ok($$select set_holiday_active('00000000-0000-0000-0000-0000000006a2', '2036-04-07', false)$$, '42501', 'admin only', 'an admin of g1 cannot switch a g2 holiday off');
select is((select count(*)::int from runs where run_date = '2036-04-07'), 1, 'so no run is deleted from a g2 season');

select lives_ok($$select set_holiday_active('00000000-0000-0000-0000-0000000006a1', '2036-03-03', true)$$, 'an admin switches on a holiday inside their own season');
select is((select count(*)::int from runs where run_date = '2036-03-03'), 1, 'and that run is added');

select * from finish();
rollback;
