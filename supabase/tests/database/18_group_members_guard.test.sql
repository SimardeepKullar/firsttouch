-- T-69, phase 4: the guard trigger on group_members. It backs up the policies
-- (only a group's admins change role, plays, stars, position or active, even for
-- code that runs past RLS), keeps group_id and player_id fixed, and never lets a
-- group lose its last active admin, whoever asks.
--
-- Cast (ids end in c1..c5), three groups g1, g2, g3:
--   c1 admin of g1   c5 admin of g1   c2 player in g1 and g2
--   c3 the only admin of g2           c4 Dev
begin;
select plan(16);

select tests.create_user('00000000-0000-0000-0000-0000000009c1', 'a1@test.local',  '{"full_name":"Admin One"}');
select tests.create_user('00000000-0000-0000-0000-0000000009c2', 'p2@test.local',  '{"full_name":"Player Two"}');
select tests.create_user('00000000-0000-0000-0000-0000000009c3', 'a3@test.local',  '{"full_name":"Admin Three"}');
select tests.create_user('00000000-0000-0000-0000-0000000009c4', 'dev@test.local', '{"full_name":"Dev"}');
select tests.create_user('00000000-0000-0000-0000-0000000009c5', 'a5@test.local',  '{"full_name":"Admin Five"}');

update profiles set is_dev = true where id = '00000000-0000-0000-0000-0000000009c4';

insert into groups (id, name) values
  ('00000000-0000-0000-0000-0000000009a1', 'Group one'),
  ('00000000-0000-0000-0000-0000000009a2', 'Group two'),
  ('00000000-0000-0000-0000-0000000009a3', 'Group three');

insert into group_members (group_id, player_id, role) values
  ('00000000-0000-0000-0000-0000000009a1', '00000000-0000-0000-0000-0000000009c1', 'admin'),
  ('00000000-0000-0000-0000-0000000009a1', '00000000-0000-0000-0000-0000000009c5', 'admin'),
  ('00000000-0000-0000-0000-0000000009a1', '00000000-0000-0000-0000-0000000009c2', 'player'),
  ('00000000-0000-0000-0000-0000000009a2', '00000000-0000-0000-0000-0000000009c3', 'admin'),
  ('00000000-0000-0000-0000-0000000009a2', '00000000-0000-0000-0000-0000000009c2', 'player');

select has_trigger('public', 'group_members', 'group_members_guard', 'group_members has the guard trigger');

-- A player, past RLS: `reset role` makes us the owner (no RLS) but keeps the
-- player's claims, so auth.uid() is still the player. The guard still says no.
select tests.act_as('00000000-0000-0000-0000-0000000009c2');
reset role;
select throws_ok(
  $$update group_members set stars = 5 where group_id = '00000000-0000-0000-0000-0000000009a1' and player_id = '00000000-0000-0000-0000-0000000009c2'$$,
  '42501', 'only the group''s admins can change role, plays, stars, position or active',
  'a player cannot change their own stars, even past RLS'
);
select throws_ok(
  $$update group_members set role = 'admin' where group_id = '00000000-0000-0000-0000-0000000009a1' and player_id = '00000000-0000-0000-0000-0000000009c2'$$,
  '42501', null, 'a player cannot make themselves admin, even past RLS'
);
select throws_ok(
  $$update group_members set plays = false where group_id = '00000000-0000-0000-0000-0000000009a1' and player_id = '00000000-0000-0000-0000-0000000009c2'$$,
  '42501', null, 'a player cannot change their own Plays, even past RLS'
);

-- An admin of another group, past RLS: blocked in g1, fine in their own g2
select tests.act_as('00000000-0000-0000-0000-0000000009c3');
reset role;
select throws_ok(
  $$update group_members set stars = 1 where group_id = '00000000-0000-0000-0000-0000000009a1' and player_id = '00000000-0000-0000-0000-0000000009c2'$$,
  '42501', null, 'an admin of another group cannot change stars here, even past RLS'
);
select lives_ok(
  $$update group_members set stars = 4 where group_id = '00000000-0000-0000-0000-0000000009a2' and player_id = '00000000-0000-0000-0000-0000000009c2'$$,
  'an admin changes stars in their own group'
);

-- Stepping down is fine while another admin remains
select tests.act_as('00000000-0000-0000-0000-0000000009c1');
select lives_ok(
  $$update group_members set role = 'player' where group_id = '00000000-0000-0000-0000-0000000009a1' and player_id = '00000000-0000-0000-0000-0000000009c1'$$,
  'an admin can step down while another admin remains'
);
reset role;
select is(
  (select role::text from group_members where group_id = '00000000-0000-0000-0000-0000000009a1' and player_id = '00000000-0000-0000-0000-0000000009c1'),
  'player', 'the admin who stepped down is now a player'
);

-- Now c5 is the last admin of g1
select tests.act_as('00000000-0000-0000-0000-0000000009c5');
select throws_ok(
  $$update group_members set role = 'player' where group_id = '00000000-0000-0000-0000-0000000009a1' and player_id = '00000000-0000-0000-0000-0000000009c5'$$,
  'P0001', 'A group needs at least one admin.', 'the last admin cannot step down'
);
select throws_ok(
  $$update group_members set active = false where group_id = '00000000-0000-0000-0000-0000000009a1' and player_id = '00000000-0000-0000-0000-0000000009c5'$$,
  'P0001', 'A group needs at least one admin.', 'the last admin cannot be made inactive'
);

-- Not even a Dev can take away g2's only admin
reset role;
select tests.act_as('00000000-0000-0000-0000-0000000009c4');
select throws_ok(
  $$update group_members set role = 'player' where group_id = '00000000-0000-0000-0000-0000000009a2' and player_id = '00000000-0000-0000-0000-0000000009c3'$$,
  'P0001', 'A group needs at least one admin.', 'a Dev cannot demote a group''s last admin'
);

-- No signed-in user (seed, dashboard): trusted for the columns, but not for the
-- last-admin rule or the key columns
reset role;
select set_config('request.jwt.claims', '', true);
select throws_ok(
  $$update group_members set active = false where group_id = '00000000-0000-0000-0000-0000000009a2' and player_id = '00000000-0000-0000-0000-0000000009c3'$$,
  'P0001', 'A group needs at least one admin.', 'with no signed-in user the last admin still cannot be made inactive'
);
select lives_ok(
  $$update group_members set stars = 1 where group_id = '00000000-0000-0000-0000-0000000009a1' and player_id = '00000000-0000-0000-0000-0000000009c2'$$,
  'with no signed-in user stars can change'
);
select throws_ok(
  $$update group_members set group_id = '00000000-0000-0000-0000-0000000009a3' where group_id = '00000000-0000-0000-0000-0000000009a1' and player_id = '00000000-0000-0000-0000-0000000009c2'$$,
  'P0001', 'group_id and player_id can''t change', 'a membership cannot move to another group'
);
select throws_ok(
  $$update group_members set player_id = '00000000-0000-0000-0000-0000000009c4' where group_id = '00000000-0000-0000-0000-0000000009a1' and player_id = '00000000-0000-0000-0000-0000000009c2'$$,
  'P0001', 'group_id and player_id can''t change', 'a membership cannot move to another player'
);

select is(
  (select role::text || ' ' || active::text from group_members where group_id = '00000000-0000-0000-0000-0000000009a1' and player_id = '00000000-0000-0000-0000-0000000009c5'),
  'admin true', 'after the refusals g1''s last admin is still an active admin'
);

select * from finish();
rollback;
