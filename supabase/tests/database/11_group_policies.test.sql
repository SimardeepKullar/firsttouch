-- T-69, phase 3: the admin policies on seasons, runs, season_passes and
-- team_assignments follow the row's own group.
--
-- Cast (ids end in b1..b4), two groups g1 and g2, each with a season and a run:
--   b1 admin of g1     b2 admin of g2     b3 player in g1     b4 Dev (in no group)
begin;
select plan(13);

-- Set-up, as the database owner
select tests.create_user('00000000-0000-0000-0000-0000000002b1', 'a1@test.local',  '{"full_name":"Admin One"}');
select tests.create_user('00000000-0000-0000-0000-0000000002b2', 'a2@test.local',  '{"full_name":"Admin Two"}');
select tests.create_user('00000000-0000-0000-0000-0000000002b3', 'p1@test.local',  '{"full_name":"Player One"}');
select tests.create_user('00000000-0000-0000-0000-0000000002b4', 'dev@test.local', '{"full_name":"Dev"}');

update profiles set is_dev = true where id = '00000000-0000-0000-0000-0000000002b4';

insert into groups (id, name) values
  ('00000000-0000-0000-0000-0000000002a1', 'Group one'),
  ('00000000-0000-0000-0000-0000000002a2', 'Group two');

insert into group_members (group_id, player_id, role) values
  ('00000000-0000-0000-0000-0000000002a1', '00000000-0000-0000-0000-0000000002b1', 'admin'),
  ('00000000-0000-0000-0000-0000000002a2', '00000000-0000-0000-0000-0000000002b2', 'admin'),
  ('00000000-0000-0000-0000-0000000002a1', '00000000-0000-0000-0000-0000000002b3', 'player');

insert into seasons (id, group_id, name, type, starts_on, ends_on, default_location, default_start_time) values
  ('00000000-0000-0000-0000-0000000002c1', '00000000-0000-0000-0000-0000000002a1', 'Season one', 'indoor', '2030-01-01', '2030-12-31', 'Field one', '07:00'),
  ('00000000-0000-0000-0000-0000000002c2', '00000000-0000-0000-0000-0000000002a2', 'Season two', 'indoor', '2030-01-01', '2030-12-31', 'Field two', '07:00');

insert into runs (id, season_id, run_date, start_time, location) values
  ('00000000-0000-0000-0000-0000000002d1', '00000000-0000-0000-0000-0000000002c1', '2031-03-01', '07:00', 'Field one'),
  ('00000000-0000-0000-0000-0000000002d2', '00000000-0000-0000-0000-0000000002c2', '2031-03-02', '07:00', 'Field two');

insert into season_passes (season_id, player_id) values
  ('00000000-0000-0000-0000-0000000002c1', '00000000-0000-0000-0000-0000000002b3'),
  ('00000000-0000-0000-0000-0000000002c2', '00000000-0000-0000-0000-0000000002b2');

insert into team_assignments (run_id, player_id, team, slot) values
  ('00000000-0000-0000-0000-0000000002d1', '00000000-0000-0000-0000-0000000002b3', 'blue', 1),
  ('00000000-0000-0000-0000-0000000002d2', '00000000-0000-0000-0000-0000000002b2', 'red',  1);

-- The admin of g1
select tests.act_as('00000000-0000-0000-0000-0000000002b1');

select isnt_empty($$update seasons set name = 'Renamed' where id = '00000000-0000-0000-0000-0000000002c1' returning id$$, 'an admin can update a season of their own group');
select is_empty($$update seasons set name = 'Renamed' where id = '00000000-0000-0000-0000-0000000002c2' returning id$$, 'an admin cannot update a season of another group');
select throws_ok(
  $$insert into seasons (group_id, name, type, starts_on, ends_on, default_location, default_start_time)
    values ('00000000-0000-0000-0000-0000000002a2', 'Sneaky', 'indoor', '2030-01-01', '2030-12-31', 'x', '07:00')$$,
  '42501', null, 'an admin cannot create a season in another group'
);

select isnt_empty($$update runs set location = 'New field' where id = '00000000-0000-0000-0000-0000000002d1' returning id$$, 'an admin can update a run of their own group');
select is_empty($$update runs set location = 'New field' where id = '00000000-0000-0000-0000-0000000002d2' returning id$$, 'an admin cannot update a run of another group');
select throws_ok(
  $$insert into runs (season_id, run_date, start_time, location)
    values ('00000000-0000-0000-0000-0000000002c2', '2031-03-09', '07:00', 'x')$$,
  '42501', null, 'an admin cannot create a run in another group'
);

select is((select count(*)::int from season_passes where season_id = '00000000-0000-0000-0000-0000000002c1'), 1, 'an admin sees the passes of their own group');
select is((select count(*)::int from season_passes where season_id = '00000000-0000-0000-0000-0000000002c2'), 0, 'an admin cannot see the passes of another group');
select throws_ok(
  $$insert into season_passes (season_id, player_id)
    values ('00000000-0000-0000-0000-0000000002c2', '00000000-0000-0000-0000-0000000002b3')$$,
  '42501', null, 'an admin cannot write a pass in another group'
);

select is((select count(*)::int from team_assignments where run_id = '00000000-0000-0000-0000-0000000002d1'), 1, 'an admin sees the teams of their own group''s runs');
select is((select count(*)::int from team_assignments where run_id = '00000000-0000-0000-0000-0000000002d2'), 0, 'an admin cannot see the teams of another group''s runs');

-- The Dev is admin everywhere
reset role;
select tests.act_as('00000000-0000-0000-0000-0000000002b4');

select isnt_empty($$update seasons set name = 'Dev edit' where id = '00000000-0000-0000-0000-0000000002c2' returning id$$, 'a Dev can update a season of any group');
select is((select count(*)::int from team_assignments where run_id in ('00000000-0000-0000-0000-0000000002d1', '00000000-0000-0000-0000-0000000002d2')), 2, 'a Dev sees the teams of every group');

select * from finish();
rollback;
