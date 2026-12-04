-- T-69, phase 3: my_plays(run_id) and the RSVP policies follow the run's group.
--
-- Cast (ids end in b1..b6), two groups g1 and g2, each with an open run:
--   b1 plays in g1 but not in g2   b2 player in g1   b3 in no group
--   b4 admin of g1 with plays = false   b5 plays in g2   b6 Dev
begin;
select plan(11);

-- Set-up, as the database owner
select tests.create_user('00000000-0000-0000-0000-0000000004b1', 'p1@test.local',    '{"full_name":"Player One"}');
select tests.create_user('00000000-0000-0000-0000-0000000004b2', 'p2@test.local',    '{"full_name":"Player Two"}');
select tests.create_user('00000000-0000-0000-0000-0000000004b3', 'p3@test.local',    '{"full_name":"Player Three"}');
select tests.create_user('00000000-0000-0000-0000-0000000004b4', 'coach@test.local', '{"full_name":"Coach"}');
select tests.create_user('00000000-0000-0000-0000-0000000004b5', 'p5@test.local',    '{"full_name":"Player Five"}');
select tests.create_user('00000000-0000-0000-0000-0000000004b6', 'dev@test.local',   '{"full_name":"Dev"}');

update profiles set is_dev = true where id = '00000000-0000-0000-0000-0000000004b6';

insert into groups (id, name) values
  ('00000000-0000-0000-0000-0000000004a1', 'Group one'),
  ('00000000-0000-0000-0000-0000000004a2', 'Group two');

insert into group_members (group_id, player_id, role, plays) values
  ('00000000-0000-0000-0000-0000000004a1', '00000000-0000-0000-0000-0000000004b1', 'player', true),
  ('00000000-0000-0000-0000-0000000004a2', '00000000-0000-0000-0000-0000000004b1', 'player', false),
  ('00000000-0000-0000-0000-0000000004a1', '00000000-0000-0000-0000-0000000004b2', 'player', true),
  ('00000000-0000-0000-0000-0000000004a1', '00000000-0000-0000-0000-0000000004b4', 'admin',  false),
  ('00000000-0000-0000-0000-0000000004a2', '00000000-0000-0000-0000-0000000004b5', 'player', true);

insert into seasons (id, group_id, name, type, starts_on, ends_on, default_location, default_start_time) values
  ('00000000-0000-0000-0000-0000000004c1', '00000000-0000-0000-0000-0000000004a1', 'Season one', 'indoor', '2030-01-01', '2030-12-31', 'Field one', '07:00'),
  ('00000000-0000-0000-0000-0000000004c2', '00000000-0000-0000-0000-0000000004a2', 'Season two', 'indoor', '2030-01-01', '2030-12-31', 'Field two', '07:00');

insert into runs (id, season_id, run_date, start_time, location) values
  ('00000000-0000-0000-0000-0000000004d1', '00000000-0000-0000-0000-0000000004c1', '2031-06-01', '07:00', 'Field one'),
  ('00000000-0000-0000-0000-0000000004d2', '00000000-0000-0000-0000-0000000004c2', '2031-06-02', '07:00', 'Field two');

-- Player one: plays in g1, not in g2
select tests.act_as('00000000-0000-0000-0000-0000000004b1');
select lives_ok(
  $$insert into rsvps (run_id, player_id, going) values ('00000000-0000-0000-0000-0000000004d1', '00000000-0000-0000-0000-0000000004b1', true)$$,
  'plays = true in g1 lets a player RSVP to a g1 run'
);
select throws_ok(
  $$insert into rsvps (run_id, player_id, going) values ('00000000-0000-0000-0000-0000000004d2', '00000000-0000-0000-0000-0000000004b1', true)$$,
  '42501', null, 'plays = false in g2 blocks the same player from a g2 run'
);
select isnt_empty(
  $$update rsvps set going = false where run_id = '00000000-0000-0000-0000-0000000004d1' and player_id = '00000000-0000-0000-0000-0000000004b1' returning run_id$$,
  'a player can change their own RSVP in a group where they play'
);

-- A member of g1 only
reset role;
select tests.act_as('00000000-0000-0000-0000-0000000004b2');
select throws_ok(
  $$insert into rsvps (run_id, player_id, going) values ('00000000-0000-0000-0000-0000000004d2', '00000000-0000-0000-0000-0000000004b2', true)$$,
  '42501', null, 'a member of g1 cannot RSVP to a g2 run'
);

-- Someone in no group
reset role;
select tests.act_as('00000000-0000-0000-0000-0000000004b3');
select throws_ok(
  $$insert into rsvps (run_id, player_id, going) values ('00000000-0000-0000-0000-0000000004d1', '00000000-0000-0000-0000-0000000004b3', true)$$,
  '42501', null, 'someone in no group cannot RSVP'
);

-- The manage-only admin of g1
reset role;
select tests.act_as('00000000-0000-0000-0000-0000000004b4');
select lives_ok(
  $$insert into rsvps (run_id, player_id, going) values ('00000000-0000-0000-0000-0000000004d1', '00000000-0000-0000-0000-0000000004b2', true)$$,
  'an admin can RSVP for a player of their own group'
);
select throws_ok(
  $$insert into rsvps (run_id, player_id, going) values ('00000000-0000-0000-0000-0000000004d2', '00000000-0000-0000-0000-0000000004b5', true)$$,
  '42501', null, 'an admin of g1 cannot RSVP for a player in g2'
);
select throws_ok(
  $$insert into rsvps (run_id, player_id, going) values ('00000000-0000-0000-0000-0000000004d1', '00000000-0000-0000-0000-0000000004b4', true)$$,
  '42501', null, 'an admin with plays = false cannot RSVP for themselves'
);

-- The Dev
reset role;
select tests.act_as('00000000-0000-0000-0000-0000000004b6');
select lives_ok(
  $$insert into rsvps (run_id, player_id, going) values ('00000000-0000-0000-0000-0000000004d2', '00000000-0000-0000-0000-0000000004b5', true)$$,
  'a Dev can RSVP for a player in any group'
);

-- my_plays(run_id) itself: player one plays in g1 and not in g2
reset role;
select tests.act_as('00000000-0000-0000-0000-0000000004b1');
select is(my_plays('00000000-0000-0000-0000-0000000004d1'), true,  'my_plays is true for a run in a group where I play');
select is(my_plays('00000000-0000-0000-0000-0000000004d2'), false, 'my_plays is false for a run in a group where I do not play');

select * from finish();
rollback;
