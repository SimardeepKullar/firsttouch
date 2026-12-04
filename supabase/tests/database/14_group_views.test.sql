-- T-69, phase 3: player_directory and run_roster follow the group.
--
-- Cast (ids end in b1..b6), two groups g1 and g2, each with a run:
--   b1 admin of g1 (5 stars, defend)
--   b2 in both groups: 4 stars + attack in g1, 2 stars + defend in g2
--   b3 player in g2 only        b4 in no group
--   b5 removed from g1 (active = false)        b6 Dev
-- Going: b1, b2, b5 to r1 (g1); b2, b3 to r2 (g2). Nobody has paid.
begin;
select plan(13);

-- Set-up, as the database owner
select tests.create_user('00000000-0000-0000-0000-0000000005b1', 'a1@test.local',      '{"full_name":"Admin One"}');
select tests.create_user('00000000-0000-0000-0000-0000000005b2', 'both@test.local',    '{"full_name":"In Both"}');
select tests.create_user('00000000-0000-0000-0000-0000000005b3', 'p3@test.local',      '{"full_name":"Player Three"}');
select tests.create_user('00000000-0000-0000-0000-0000000005b4', 'nobody@test.local',  '{"full_name":"Nobody"}');
select tests.create_user('00000000-0000-0000-0000-0000000005b5', 'removed@test.local', '{"full_name":"Removed"}');
select tests.create_user('00000000-0000-0000-0000-0000000005b6', 'dev@test.local',     '{"full_name":"Dev"}');

update profiles set is_dev = true where id = '00000000-0000-0000-0000-0000000005b6';

insert into groups (id, name) values
  ('00000000-0000-0000-0000-0000000005a1', 'Group one'),
  ('00000000-0000-0000-0000-0000000005a2', 'Group two');

insert into group_members (group_id, player_id, role, plays, stars, position, active) values
  ('00000000-0000-0000-0000-0000000005a1', '00000000-0000-0000-0000-0000000005b1', 'admin',  true, 5, 'defend', true),
  ('00000000-0000-0000-0000-0000000005a1', '00000000-0000-0000-0000-0000000005b2', 'player', true, 4, 'attack', true),
  ('00000000-0000-0000-0000-0000000005a2', '00000000-0000-0000-0000-0000000005b2', 'player', true, 2, 'defend', true),
  ('00000000-0000-0000-0000-0000000005a2', '00000000-0000-0000-0000-0000000005b3', 'player', true, 3, 'attack', true),
  ('00000000-0000-0000-0000-0000000005a1', '00000000-0000-0000-0000-0000000005b5', 'player', true, 3, 'attack', false);

insert into seasons (id, group_id, name, type, starts_on, ends_on, default_location, default_start_time) values
  ('00000000-0000-0000-0000-0000000005c1', '00000000-0000-0000-0000-0000000005a1', 'Season one', 'indoor', '2030-01-01', '2030-12-31', 'Field one', '07:00'),
  ('00000000-0000-0000-0000-0000000005c2', '00000000-0000-0000-0000-0000000005a2', 'Season two', 'indoor', '2030-01-01', '2030-12-31', 'Field two', '07:00');

insert into runs (id, season_id, run_date, start_time, location) values
  ('00000000-0000-0000-0000-0000000005d1', '00000000-0000-0000-0000-0000000005c1', '2031-07-05', '07:00', 'Field one'),
  ('00000000-0000-0000-0000-0000000005d2', '00000000-0000-0000-0000-0000000005c2', '2031-07-06', '07:00', 'Field two');

insert into rsvps (run_id, player_id, going) values
  ('00000000-0000-0000-0000-0000000005d1', '00000000-0000-0000-0000-0000000005b1', true),
  ('00000000-0000-0000-0000-0000000005d1', '00000000-0000-0000-0000-0000000005b2', true),
  ('00000000-0000-0000-0000-0000000005d1', '00000000-0000-0000-0000-0000000005b5', true),
  ('00000000-0000-0000-0000-0000000005d2', '00000000-0000-0000-0000-0000000005b2', true),
  ('00000000-0000-0000-0000-0000000005d2', '00000000-0000-0000-0000-0000000005b3', true);

-- A player in g2 only
select tests.act_as('00000000-0000-0000-0000-0000000005b3');
select results_eq(
  $$select id from player_directory order by id$$,
  $$values ('00000000-0000-0000-0000-0000000005b2'::uuid), ('00000000-0000-0000-0000-0000000005b3'::uuid)$$,
  'the directory lists only the players of my own group'
);
select is_empty($$select 1 from run_roster where run_id = '00000000-0000-0000-0000-0000000005d1'$$, 'a member of g2 cannot read the g1 roster');
select is((select count(*)::int from run_roster where run_id = '00000000-0000-0000-0000-0000000005d2' and stars is not null), 0, 'a player sees no stars');
select is((select count(*)::int from run_roster where run_id = '00000000-0000-0000-0000-0000000005d2' and flag_unpaid is not null), 0, 'a player sees no unpaid flag');

-- The admin of g1
reset role;
select tests.act_as('00000000-0000-0000-0000-0000000005b1');
select is((select stars::int from run_roster where run_id = '00000000-0000-0000-0000-0000000005d1' and player_id = '00000000-0000-0000-0000-0000000005b2'), 4, 'an admin sees the stars their group gave a player');
select is((select flag_unpaid from run_roster where run_id = '00000000-0000-0000-0000-0000000005d1' and player_id = '00000000-0000-0000-0000-0000000005b2'), true, 'an admin sees the unpaid flag');
select is_empty($$select 1 from run_roster where run_id = '00000000-0000-0000-0000-0000000005d2'$$, 'an admin of g1 cannot read the g2 roster');
select is((select count(*)::int from run_roster where player_id = '00000000-0000-0000-0000-0000000005b5'), 0, 'a removed player is not on the roster');
select is((select count(*)::int from player_directory where id = '00000000-0000-0000-0000-0000000005b5'), 0, 'a removed player is not in the directory');

-- The Dev sees the same player with different stars in each group
reset role;
select tests.act_as('00000000-0000-0000-0000-0000000005b6');
select is((select stars::int from run_roster where run_id = '00000000-0000-0000-0000-0000000005d1' and player_id = '00000000-0000-0000-0000-0000000005b2'), 4, 'stars are per group: 4 in g1');
select is((select stars::int from run_roster where run_id = '00000000-0000-0000-0000-0000000005d2' and player_id = '00000000-0000-0000-0000-0000000005b2'), 2, 'stars are per group: 2 in g2');

-- Someone in no group sees nothing
reset role;
select tests.act_as('00000000-0000-0000-0000-0000000005b4');
select is_empty($$select 1 from player_directory$$, 'someone in no group sees an empty directory');
select is_empty($$select 1 from run_roster$$, 'someone in no group sees an empty roster');

select * from finish();
rollback;
